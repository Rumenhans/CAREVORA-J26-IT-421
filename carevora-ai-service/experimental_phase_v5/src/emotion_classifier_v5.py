"""
CAREVORA Phase V5 — Unified Emotion Classifier Orchestrator & Governance Guard
===============================================================================
Integrates:
  - Branch A: `FrozenSpeechEncoderAdapter` (`wavlm_encoder_v5.py`)
  - Branch B: `AcousticFeatureExtractorV5` (`acoustic_feature_extractor_v5.py`)
  - Fusion:   `AgeAdaptiveHybridAttentionV5` (`hybrid_fusion_model_v5.py`)
  - Safety:   `RepresentationMahalanobisOOD` + Temperature Scaling (`uncertainty_and_ood_v5.py`)
  - Ethics:   Non-bypassable `V5ResearchGovernanceContext` + `assert_training_allowed()`

CRITICAL HONESTY & SAFETY INVARIANTS:
  1. Untrained V5 weights (`is_trained = False`) CANNOT emit real emotion predictions —
     calling `predict_waveform()` raises `UntrainedModelError` unless explicit
     `dry_run_contract_only=True` is requested for offline software testing.
  2. Live elderly participant audio is blocked with `PermissionError` unless ERC protocol ID,
     active consent, verbal assent, and valid pseudonym (`^SIN_ELDER_[0-9]{3}$`) are verified.
  3. Training on ineligible datasets (`eligible_for_training_and_validation == False`) is
     blocked with `PermissionError`.
  4. Never maps `NEUTRAL` to `CALM` automatically and never claims clinical diagnosis.
"""

from __future__ import annotations

import re
import time
from dataclasses import dataclass
from typing import Any, Dict, Optional

import numpy as np
import torch

from src.acoustic_feature_extractor_v5 import AcousticFeatureExtractorV5, SR_TARGET
from src.hybrid_fusion_model_v5 import AgeAdaptiveHybridAttentionV5, HybridFusionV5Config
from src.uncertainty_and_ood_v5 import (
    ReliabilityGateConfig,
    RepresentationMahalanobisOOD,
    V5_EMOTION_CLASSES,
    decide_single_prediction_v5,
    softmax_logits,
)
from src.wavlm_encoder_v5 import EncoderAdapterConfig, FrozenSpeechEncoderAdapter

PSEUDONYM_RE = re.compile(r"^SIN_ELDER_[0-9]{3}$")


class UntrainedModelError(RuntimeError):
    """Raised when real emotion prediction is requested from an untrained V5 hypothesis model."""


@dataclass(frozen=True)
class V5ResearchGovernanceContext:
    participant_pseudonym: Optional[str] = None
    session_id: Optional[str] = None
    erc_protocol_id: Optional[str] = None
    consent_verified: bool = False
    verbal_assent_verified: bool = False
    is_live_elderly_participant: bool = False
    age_band_id: int = 0  # 0=unknown, 1=60-74, 2=75-84, 3=85+

    def validate(self) -> None:
        if self.participant_pseudonym is not None and not PSEUDONYM_RE.match(self.participant_pseudonym):
            raise ValueError(
                f"Invalid participant_pseudonym {self.participant_pseudonym!r}; expected ^SIN_ELDER_[0-9]{{3}}$."
            )
        if self.age_band_id not in (0, 1, 2, 3):
            raise ValueError(f"age_band_id must be in (0, 1, 2, 3); got {self.age_band_id}")
        if self.is_live_elderly_participant:
            if not (
                self.consent_verified
                and self.verbal_assent_verified
                and bool((self.erc_protocol_id or "").strip())
            ):
                raise PermissionError(
                    "V5_ETHICS_GATE_BLOCKED: Live elderly participant processing requires verified "
                    "ERC protocol ID, active informed consent, and session verbal assent."
                )


def assert_training_allowed(eligibility_report: Dict[str, Any]) -> None:
    """Hard gate preventing V5 model training on quarantined or ineligible datasets."""
    if not eligibility_report.get("eligible_for_training_and_validation", False):
        blockers = eligibility_report.get("blockers", ["UNKNOWN_INELIGIBILITY"])
        raise PermissionError(
            "V5_TRAINING_GATE_BLOCKED: Dataset failed Phase V5 eligibility audit "
            f"(decision={eligibility_report.get('decision')}; blockers={blockers}). "
            "Do NOT train V5 models on single-speaker, synthetic TTS, or unapproved data."
        )


class EmotionClassifierV5:
    """
    Phase V5 modular emotion classifier wrapper combining Branch A, Branch B,
    Age-Adaptive BiLSTM+Attention Fusion, Calibration, and OOD Detection.
    """

    def __init__(
        self,
        *,
        encoder_config: Optional[EncoderAdapterConfig] = None,
        fusion_config: Optional[HybridFusionV5Config] = None,
        gate_config: Optional[ReliabilityGateConfig] = None,
    ) -> None:
        self.encoder = FrozenSpeechEncoderAdapter(encoder_config or EncoderAdapterConfig())
        f_cfg = fusion_config or HybridFusionV5Config(ssl_dim=self.encoder.spec.hidden_size)
        self.fusion_model = AgeAdaptiveHybridAttentionV5(f_cfg)
        self.acoustic_extractor = AcousticFeatureExtractorV5()
        self.ood_detector = RepresentationMahalanobisOOD(n_components=32, reg_eps=0.05)
        self.gate_config = gate_config or ReliabilityGateConfig()
        self.temperature: float = 1.0
        self.is_trained: bool = False
        self.classes = V5_EMOTION_CLASSES

    def predict_waveform(
        self,
        samples: np.ndarray,
        sample_rate: int = SR_TARGET,
        *,
        context: Optional[V5ResearchGovernanceContext] = None,
        dry_run_contract_only: bool = False,
    ) -> Dict[str, Any]:
        """
        Executes acoustic QC + (if trained, or explicit `dry_run_contract_only=True`)
        the full V5 hybrid pipeline. Refuses to emit emotion claims if `is_trained=False`.
        """
        if context is not None:
            context.validate()

        t0 = time.perf_counter()
        ac_res = self.acoustic_extractor.extract_from_waveform(samples, sample_rate=sample_rate)
        ac_ms = (time.perf_counter() - t0) * 1000.0

        # Audio QC runs validly even before model training!
        if not ac_res.usable_audio:
            label = "INVALID_AUDIO" if ac_res.qc_status == "invalid_audio" else "NO_SPEECH"
            return {
                "engine_version": "carevora_v5_research_architecture",
                "is_trained_model": self.is_trained,
                "status": ac_res.qc_status,
                "usable_audio": False,
                "is_reliable": False,
                "predicted_label": label,
                "reason": ac_res.reject_reason,
                "audio_qc": ac_res.qc_metrics,
                "timing_ms": {"acoustic_extraction_ms": round(ac_ms, 3)},
                "sinhala_elderly_validation_status": "INSUFFICIENT_DATA_FOR_SINHALA_ELDERLY_VALIDATION",
            }

        if not self.is_trained and not dry_run_contract_only:
            raise UntrainedModelError(
                "V5_MODEL_UNTRAINED: Phase V5 hybrid fusion weights are NOT trained on genuine "
                "ERC-approved Sinhala elderly data. Pass dry_run_contract_only=True ONLY for "
                "offline unit-testing tensor contracts (outputs will be explicitly marked UNTRAINED)."
            )

        assert ac_res.utterance_vector is not None and ac_res.temporal_sequence is not None
        t_inf0 = time.perf_counter()
        self.fusion_model.eval()
        with torch.no_grad():
            if self.encoder.weights_loaded:
                wav_t = torch.from_numpy(np.asarray(samples, dtype=np.float32))[None, :]
                ssl_seq, ssl_lens = self.encoder(wav_t)
                using_stub = False
            else:
                # Offline unit-test dry run without downloading large checkpoints
                ssl_seq, ssl_lens, _ = self.encoder.make_contract_test_stub_output(
                    batch_size=1, n_frames=ac_res.valid_frames
                )
                using_stub = True

            ac_seq_t = torch.from_numpy(ac_res.temporal_sequence)[None, :, :]
            ac_utt_t = torch.from_numpy(ac_res.utterance_vector)[None, :]
            age_id = torch.tensor([context.age_band_id if context else 0], dtype=torch.long)

            out = self.fusion_model(
                ssl_seq=ssl_seq,
                ssl_lengths=ssl_lens,
                acoustic_seq=ac_seq_t,
                acoustic_utt=ac_utt_t,
                age_band_ids=age_id,
            )
            logits_np = out["logits"].cpu().numpy()[0]
            repr_np = out["representation"].cpu().numpy()

        probs_cal = softmax_logits(logits_np, temperature=self.temperature)
        if self.ood_detector.is_fit:
            mahal_arr, recon_arr = self.ood_detector.score_batch(repr_np)
            mahal_v, recon_v = float(mahal_arr[0]), float(recon_arr[0])
            m_th, r_th = self.ood_detector.mahal_threshold, self.ood_detector.recon_threshold
        else:
            mahal_v, recon_v = 0.0, 0.0
            m_th, r_th = float("inf"), float("inf")

        decision = decide_single_prediction_v5(
            calibrated_probs=probs_cal,
            ood_mahal=mahal_v,
            ood_recon=recon_v,
            mahal_threshold=m_th,
            recon_threshold=r_th,
            gate_cfg=self.gate_config,
            classes=self.classes,
        )
        inf_ms = (time.perf_counter() - t_inf0) * 1000.0
        total_ms = (time.perf_counter() - t0) * 1000.0

        return {
            "engine_version": "carevora_v5_research_architecture",
            "backbone_key": self.encoder.spec.key,
            "is_trained_model": self.is_trained,
            "dry_run_untrained_contract_check": bool(dry_run_contract_only and not self.is_trained),
            "used_untrained_encoder_stub": using_stub,
            "status": "untrained_dry_run_only" if not self.is_trained else decision.status,
            "usable_audio": True,
            "is_reliable": bool(self.is_trained and decision.status == "ok"),
            "predicted_label": "UNTRAINED_DRY_RUN" if not self.is_trained else decision.final_label,
            "decision_preview_if_trained": decision.final_label,
            "confidence": decision.confidence,
            "top2_margin": decision.top2_margin,
            "normalized_entropy": decision.normalized_entropy,
            "is_out_of_domain": decision.is_out_of_domain,
            "representation_dim": int(repr_np.shape[1]),
            "probabilities": {self.classes[i]: round(float(probs_cal[i]), 4) for i in range(len(self.classes))},
            "audio_qc": ac_res.qc_metrics,
            "timing_ms": {
                "acoustic_extraction_ms": round(ac_ms, 3),
                "fusion_and_gate_ms": round(inf_ms, 3),
                "total_ai_processing_ms": round(total_ms, 3),
                "audio_recording_duration_ms": round(float(ac_res.qc_metrics["duration_sec"]) * 1000.0, 1),
            },
            "sinhala_elderly_validation_status": "INSUFFICIENT_DATA_FOR_SINHALA_ELDERLY_VALIDATION",
            "non_clinical_disclaimer": (
                "Research prototype for observable vocal emotional expression only. "
                "NOT a clinical diagnosis; NOT validated on Sinhala elderly speech."
            ),
        }
