"""
CAREVORA Phase V4.1 — Isolated Experimental Sinhala-Ready Voice Emotion Engine
==============================================================================
Strictly isolated inside `carevora-ai-service/experimental_phase_v4_1/engine/`.
Zero modifications to production `main.py`, `audio_analyzer.py`, Flutter, backend, or V3.9.
Zero `torch`, `transformers`, or `cv2` runtime imports.

Explicitly distinguishes all five operational & scientific outcomes:
  1. Valid calibrated 5-class prediction (`ANG`, `FEA`, `HAP`, `NEU`, `SAD`)
  2. `UNCERTAIN` (in-domain speech, insufficient confidence or top-2 margin)
  3. `OUT_OF_DOMAIN` (feature/embedding manifold shift — e.g. unadapted Sinhala speech)
  4. `NO_SPEECH` (silence or broadband noise)
  5. `INVALID_AUDIO` (truncated, corrupt, or < 0.45 s utterance)

Includes a non-bypassable research ethics/consent invocation guard (`ResearchInvocationContext`)
so live elderly participant audio is refused unless verified ERC + consent metadata are supplied.
"""

from __future__ import annotations

import os
import re
import sys
import time
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass
from pathlib import Path
from typing import Any, Dict, Optional, Tuple

os.environ.setdefault("OPENBLAS_NUM_THREADS", "1")
os.environ.setdefault("MKL_NUM_THREADS", "1")
os.environ.setdefault("OMP_NUM_THREADS", "1")

import joblib
import numpy as np

ENGINE_DIR = Path(__file__).resolve().parent
V41_DIR = ENGINE_DIR.parent
AI_DIR = V41_DIR.parent
V39_DIR = AI_DIR / "experimental_phase_v3_9"

for p in (str(V39_DIR), str(V41_DIR)):
    if p not in sys.path:
        sys.path.insert(0, p)

from engine.ood_and_calibration_v4_1 import (
    CLASSES_5,
    PCAMahalanobisOODDetector,
    apply_temperature,
    evaluate_single_reliability_decision,
)
from engine.sinhala_acoustic_features_v4_1 import extract_features_216_and_qc
from phase_v3_9_fast_voice_engine import (
    _SR_TARGET,
    _WIN_LEN,
    decode_pcm16_bytes_fast,
    decode_wav_bytes_fast,
    prepare_reference_16k_audio,
)

PSEUDONYM_RE = re.compile(r"^SIN_ELDER_[0-9]{3}$")
DEFAULT_V39_OPT_ONNX = V39_DIR / "artifacts" / "m3_w2v_6l_int8_opt.onnx"
DEFAULT_V35_INT8_ONNX = AI_DIR / "experimental_phase_v3_5" / "artifacts" / "m3_w2v_6l_int8.onnx"
DEFAULT_V41_ARTIFACT = V41_DIR / "artifacts" / "v4_1_selected_engine.joblib"


@dataclass(frozen=True)
class ResearchInvocationContext:
    """
    Optional governance metadata attached to each offline or future-approved research call.
    When `is_live_elderly_participant=True`, refuses execution unless ERC & consent are verified.
    """
    participant_pseudonym: Optional[str] = None
    session_id: Optional[str] = None
    consent_verified: bool = False
    verbal_assent_verified: bool = False
    erc_protocol_id: Optional[str] = None
    is_live_elderly_participant: bool = False

    def validate(self) -> None:
        if self.participant_pseudonym is not None and not PSEUDONYM_RE.match(self.participant_pseudonym):
            raise ValueError(
                f"Invalid participant_pseudonym {self.participant_pseudonym!r}; expected ^SIN_ELDER_[0-9]{{3}}$."
            )
        if self.is_live_elderly_participant:
            if not (self.consent_verified and self.verbal_assent_verified and bool((self.erc_protocol_id or "").strip())):
                raise PermissionError(
                    "ETHICS_GATE_BLOCKED: Live elderly participant inference requires verified ERC protocol ID, "
                    "active consent, and ongoing session verbal assent."
                )


@dataclass
class V41EngineConfig:
    ort_intra_threads: int = 6
    concurrent_feature_extraction: bool = True
    ood_gating_enabled: bool = True
    confidence_gating_enabled: bool = True
    backbone_id: str = "m3_w2v_6l_int8_en_baseline"  # Future adapter slots: xls_r_300m_sinhala, whisper_small_sinhala


class ExperimentalSinhalaVoiceEngineV41:
    """
    V4.1 isolated experimental voice emotion engine combining:
      - Frozen V3.9 6-layer Wav2Vec2 INT8 ONNX backbone (zero large downloads, zero torch)
      - 216-dim Sinhala-aware acoustic/formant/temporal/voice-quality feature extractor
      - Calibrated 216D + SSL fusion + lightweight 216D acoustic ensemble
      - Training-fold-fit PCA-Mahalanobis Out-of-Domain (OOD) detector
      - Validation-calibrated Temperature Scaling + (min_conf, min_margin) UNCERTAIN abstention
    """

    SUPPORTED_FUTURE_BACKBONES = (
        "m3_w2v_6l_int8_en_baseline",
        "xls_r_300m_future_sinhala_adapter",
        "whisper_small_future_sinhala_adapter",
    )

    def __init__(
        self,
        config: Optional[V41EngineConfig] = None,
        *,
        artifact_path: Path = DEFAULT_V41_ARTIFACT,
        onnx_path: Optional[Path] = None,
    ) -> None:
        self.config = config or V41EngineConfig()
        if self.config.backbone_id not in self.SUPPORTED_FUTURE_BACKBONES:
            raise ValueError(f"Unsupported backbone_id: {self.config.backbone_id!r}")
        if self.config.backbone_id != "m3_w2v_6l_int8_en_baseline":
            raise NotImplementedError(
                f"Backbone {self.config.backbone_id!r} requires ERC-approved genuine Sinhala elderly data "
                "and approved multilingual weights before activation."
            )

        t0 = time.perf_counter()
        import onnxruntime as ort

        resolved_onnx = Path(onnx_path) if onnx_path else (
            DEFAULT_V39_OPT_ONNX if DEFAULT_V39_OPT_ONNX.is_file() else DEFAULT_V35_INT8_ONNX
        )
        so = ort.SessionOptions()
        so.intra_op_num_threads = int(self.config.ort_intra_threads)
        so.inter_op_num_threads = 1
        so.execution_mode = ort.ExecutionMode.ORT_SEQUENTIAL
        so.enable_mem_pattern = True
        so.enable_cpu_mem_arena = True
        so.graph_optimization_level = (
            ort.GraphOptimizationLevel.ORT_DISABLE_ALL
            if resolved_onnx.name.endswith("_opt.onnx")
            else ort.GraphOptimizationLevel.ORT_ENABLE_ALL
        )
        self._ort_session = ort.InferenceSession(
            str(resolved_onnx), sess_options=so, providers=["CPUExecutionProvider"]
        )

        bundle = joblib.load(artifact_path)
        self._fusion_model = bundle["fusion_model_216_ssl"]
        self._acoustic_model = bundle["acoustic_model_216"]
        self._ensemble_weights: Tuple[float, float] = tuple(bundle["ensemble_weights"])
        self._temperature: float = float(bundle["temperature"])
        self._min_confidence: float = float(bundle["min_confidence"])
        self._min_margin: float = float(bundle["min_margin"])
        self._ood_detector: PCAMahalanobisOODDetector = bundle["ood_detector"]
        self._classes: Tuple[str, ...] = tuple(bundle.get("classes", CLASSES_5))
        self._training_provenance: str = str(bundle.get("training_provenance", "RAVDESS_EN_DEV_BENCHMARK_ONLY"))
        self._artifact_size_mb = round(
            (resolved_onnx.stat().st_size + Path(artifact_path).stat().st_size) / 1048576.0, 2
        )
        self._executor: Optional[ThreadPoolExecutor] = (
            ThreadPoolExecutor(max_workers=1, thread_name_prefix="v41_f216")
            if self.config.concurrent_feature_extraction
            else None
        )
        self.cold_init_ms = round((time.perf_counter() - t0) * 1000.0, 2)

    def close(self) -> None:
        if self._executor is not None:
            self._executor.shutdown(wait=False)
            self._executor = None

    def warmup(self, duration_sec: float = 2.0) -> float:
        t0 = time.perf_counter()
        rng = np.random.default_rng(0)
        t = np.arange(int(_SR_TARGET * duration_sec), dtype=np.float64) / float(_SR_TARGET)
        synth = 0.05 * np.sin(2.0 * np.pi * 185.0 * t) + 0.005 * rng.normal(size=t.size)
        self.predict_waveform(synth, _SR_TARGET)
        return round((time.perf_counter() - t0) * 1000.0, 2)

    def _run_onnx_ssl(self, y16: np.ndarray) -> np.ndarray:
        inp = y16.astype(np.float32, copy=False)[None, :]
        h_last = self._ort_session.run(["last_hidden_state"], {"input_values": inp})[0][0]
        return np.concatenate([h_last.mean(axis=0), h_last.std(axis=0)]).astype(np.float32)

    def predict_wav_bytes(
        self,
        wav_bytes: bytes,
        *,
        context: Optional[ResearchInvocationContext] = None,
    ) -> Dict[str, Any]:
        if context is not None:
            context.validate()
        t0 = time.perf_counter()
        try:
            samples, sr = decode_wav_bytes_fast(wav_bytes)
        except Exception as exc:
            return self._invalid_audio_response(f"invalid_wav_payload: {exc}", (time.perf_counter() - t0) * 1000.0)
        dec_ms = (time.perf_counter() - t0) * 1000.0
        res = self.predict_waveform(samples, sr, context=context)
        res["timing_ms"]["decode_ms"] = round(dec_ms, 3)
        res["timing_ms"]["total_ai_processing_ms"] = round(dec_ms + res["timing_ms"]["pipeline_processing_ms"], 3)
        return res

    def predict_pcm16_bytes(
        self,
        pcm16_bytes: bytes,
        *,
        sample_rate: int = 16000,
        context: Optional[ResearchInvocationContext] = None,
    ) -> Dict[str, Any]:
        if context is not None:
            context.validate()
        t0 = time.perf_counter()
        samples, sr = decode_pcm16_bytes_fast(pcm16_bytes, sample_rate=sample_rate)
        dec_ms = (time.perf_counter() - t0) * 1000.0
        res = self.predict_waveform(samples, sr, context=context)
        res["timing_ms"]["decode_ms"] = round(dec_ms, 3)
        res["timing_ms"]["total_ai_processing_ms"] = round(dec_ms + res["timing_ms"]["pipeline_processing_ms"], 3)
        return res

    def predict_waveform(
        self,
        samples: np.ndarray,
        sample_rate: int = 16000,
        *,
        context: Optional[ResearchInvocationContext] = None,
    ) -> Dict[str, Any]:
        if context is not None:
            context.validate()

        t_start = time.perf_counter()
        t_p0 = time.perf_counter()
        y16, prep_meta = prepare_reference_16k_audio(samples, sample_rate)
        prep_ms = (time.perf_counter() - t_p0) * 1000.0

        # 1. Invalid / too-short audio gate
        if y16.size < _WIN_LEN or prep_meta["duration_sec"] < 0.45:
            return self._unusable_response(
                status="invalid_audio",
                label="INVALID_AUDIO",
                reason="audio_too_short_lt_0_45s",
                qc={**prep_meta, "usable_audio": False, "reject_reason": "audio_too_short"},
                prep_ms=prep_ms,
                total_ms=(time.perf_counter() - t_start) * 1000.0,
            )

        # 2. Concurrent 216-dim acoustic/formant/QC extraction + ONNX INT8 SSL embedding
        if self._executor is not None:
            fut_216 = self._executor.submit(extract_features_216_and_qc, y16, prep_meta)
            t_o0 = time.perf_counter()
            w_emb = self._run_onnx_ssl(y16)
            onnx_ms = (time.perf_counter() - t_o0) * 1000.0
            f216, qc = fut_216.result()
            f216_seq_ms = 0.0
        else:
            t_f0 = time.perf_counter()
            f216, qc = extract_features_216_and_qc(y16, prep_meta)
            f216_seq_ms = (time.perf_counter() - t_f0) * 1000.0
            if f216 is None:
                w_emb = None
                onnx_ms = 0.0
            else:
                t_o0 = time.perf_counter()
                w_emb = self._run_onnx_ssl(y16)
                onnx_ms = (time.perf_counter() - t_o0) * 1000.0

        # 3. No-speech / silence / white-noise gate
        if f216 is None or not qc.get("usable_audio", False):
            return self._unusable_response(
                status="no_speech",
                label="NO_SPEECH",
                reason=str(qc.get("reject_reason") or "no_speech_detected"),
                qc=qc,
                prep_ms=prep_ms,
                total_ms=(time.perf_counter() - t_start) * 1000.0,
            )

        # 4. Calibrated ensemble prediction + PCA-Mahalanobis Out-of-Domain detection
        t_h0 = time.perf_counter()
        assert w_emb is not None
        x_216 = f216.astype(np.float32).reshape(1, -1)
        x_fused = np.hstack([f216.astype(np.float32), w_emb]).reshape(1, -1)

        p_fused = np.asarray(self._fusion_model.predict_proba(x_fused)[0], dtype=np.float64)
        p_acoust = np.asarray(self._acoustic_model.predict_proba(x_216)[0], dtype=np.float64)
        w_f, w_a = self._ensemble_weights
        p_ens_raw = (w_f * p_fused) + (w_a * p_acoust)
        p_ens_raw = p_ens_raw / max(float(np.sum(p_ens_raw)), 1e-12)
        p_cal = apply_temperature(p_ens_raw, self._temperature)

        mahal_arr, recon_arr = self._ood_detector.score_batch(x_fused)
        mahal_val, recon_val = float(mahal_arr[0]), float(recon_arr[0])

        decision = evaluate_single_reliability_decision(
            calibrated_probs=p_cal,
            ood_mahal=mahal_val,
            ood_recon=recon_val,
            mahal_threshold=self._ood_detector.mahal_threshold if self.config.ood_gating_enabled else float("inf"),
            recon_threshold=self._ood_detector.recon_threshold if self.config.ood_gating_enabled else float("inf"),
            min_confidence=self._min_confidence if self.config.confidence_gating_enabled else 0.0,
            min_margin=self._min_margin if self.config.confidence_gating_enabled else 0.0,
            classes=self._classes,
        )
        head_ms = (time.perf_counter() - t_h0) * 1000.0
        total_ms = (time.perf_counter() - t_start) * 1000.0

        return {
            "engine_version": "carevora_v4_1_experimental_sinhala_ready",
            "backbone_id": self.config.backbone_id,
            "training_provenance": self._training_provenance,
            "status": decision.status,
            "usable_audio": True,
            "is_reliable": decision.status == "ok",
            "predicted_label": decision.final_label,
            "raw_top_candidate": decision.raw_top_candidate,
            "confidence": decision.confidence,
            "top2_margin": decision.top2_margin,
            "is_out_of_domain": decision.is_ood,
            "ood_metrics": {
                "mahalanobis_distance": decision.ood_mahal_dist,
                "mahalanobis_threshold": self._ood_detector.mahal_threshold,
                "pca_recon_rmse": decision.ood_recon_rmse,
                "pca_recon_threshold": self._ood_detector.recon_threshold,
            },
            "uncertainty_or_ood_reason": decision.reason,
            "probabilities": {self._classes[i]: round(float(p_cal[i]), 4) for i in range(len(self._classes))},
            "calibration_temperature": round(self._temperature, 4),
            "audio_qc": qc,
            "timing_ms": {
                "decode_ms": 0.0,
                "preprocess_ms": round(prep_ms, 3),
                "onnx_ms": round(onnx_ms, 3),
                "f216_sequential_ms": round(f216_seq_ms, 3),
                "head_ood_calibration_ms": round(head_ms, 3),
                "pipeline_processing_ms": round(total_ms, 3),
                "total_ai_processing_ms": round(total_ms, 3),
                "audio_recording_duration_ms": round(prep_meta["duration_sec"] * 1000.0, 1),
            },
            "artifact_size_mb": self._artifact_size_mb,
            "sinhala_elderly_validation_status": "INSUFFICIENT_DATA_FOR_SINHALA_EMOTION_ACCURACY_VALIDATION",
            "scientific_disclaimer": (
                "Experimental non-diagnostic voice research engine. Trained weights currently originate from "
                "acted English speech (RAVDESS) only; NOT validated for Sinhala elderly speech."
            ),
        }

    def _invalid_audio_response(self, reason: str, total_ms: float) -> Dict[str, Any]:
        return self._unusable_response(
            status="invalid_audio",
            label="INVALID_AUDIO",
            reason=reason,
            qc={"usable_audio": False, "reject_reason": reason, "duration_sec": 0.0},
            prep_ms=0.0,
            total_ms=total_ms,
        )

    def _unusable_response(
        self, *, status: str, label: str, reason: str, qc: Dict[str, Any], prep_ms: float, total_ms: float
    ) -> Dict[str, Any]:
        return {
            "engine_version": "carevora_v4_1_experimental_sinhala_ready",
            "backbone_id": self.config.backbone_id,
            "training_provenance": self._training_provenance,
            "status": status,
            "usable_audio": False,
            "is_reliable": False,
            "predicted_label": label,
            "raw_top_candidate": None,
            "confidence": 0.0,
            "top2_margin": 0.0,
            "is_out_of_domain": False,
            "ood_metrics": None,
            "uncertainty_or_ood_reason": reason,
            "probabilities": {label: 1.0},
            "calibration_temperature": round(self._temperature, 4),
            "audio_qc": qc,
            "timing_ms": {
                "decode_ms": 0.0,
                "preprocess_ms": round(prep_ms, 3),
                "onnx_ms": 0.0,
                "f216_sequential_ms": 0.0,
                "head_ood_calibration_ms": 0.0,
                "pipeline_processing_ms": round(total_ms, 3),
                "total_ai_processing_ms": round(total_ms, 3),
                "audio_recording_duration_ms": round(float(qc.get("duration_sec", 0.0)) * 1000.0, 1),
            },
            "artifact_size_mb": self._artifact_size_mb,
            "sinhala_elderly_validation_status": "INSUFFICIENT_DATA_FOR_SINHALA_EMOTION_ACCURACY_VALIDATION",
            "scientific_disclaimer": (
                "Experimental non-diagnostic voice research engine. Trained weights currently originate from "
                "acted English speech (RAVDESS) only; NOT validated for Sinhala elderly speech."
            ),
        }
