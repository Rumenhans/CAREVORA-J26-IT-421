"""
CAREVORA Phase V5 — Future Speaker-Independent Training & Evaluation Preflight Runner
======================================================================================
Demonstrates Phase V5 Stage 6 end-to-end readiness WITHOUT training on ineligible data
and WITHOUT downloading large pretrained models:
  1. Audits local corpora through `dataset_eligibility_v5.py` -> proves training HALTS cleanly
     with `INSUFFICIENT_DATA_FOR_SINHALA_ELDERLY_VALIDATION`.
  2. Audits all 3 Branch A pretrained encoders (`WavLM Base+`, `HuBERT Base`, `XLS-R 300M`)
     for local cache and hardware feasibility (zero unapproved downloads).
  3. Reports exact parameter counts for all `E2`–`E7` PyTorch architectures.
  4. Benchmarks ONLY valid non-trained runtime components: Branch B `AcousticFeatureExtractorV5`
     and untrained `AgeAdaptiveHybridAttentionV5` CPU forward-pass overhead (explicitly labeled
     `CONTRACT_OVERHEAD_ONLY_NOT_TRAINED_MODEL`).
"""

from __future__ import annotations

import json
import os
import sys
from pathlib import Path

os.environ.setdefault("OPENBLAS_NUM_THREADS", "1")
os.environ.setdefault("MKL_NUM_THREADS", "1")
os.environ.setdefault("OMP_NUM_THREADS", "1")

import numpy as np
import torch

SCRIPTS_DIR = Path(__file__).resolve().parent
V5_DIR = SCRIPTS_DIR.parent
AI_DIR = V5_DIR.parent
OUTPUTS_DIR = V5_DIR / "outputs"
OUTPUTS_DIR.mkdir(parents=True, exist_ok=True)

if str(V5_DIR) not in sys.path:
    sys.path.insert(0, str(V5_DIR))

from src.acoustic_feature_extractor_v5 import AcousticFeatureExtractorV5, SR_TARGET
from src.dataset_eligibility_v5 import UtteranceMetadataRecord
from src.evaluation_engine_v5 import (
    V5_EXPERIMENTS_E1_TO_E7,
    benchmark_cpu_latency_and_memory,
    run_gated_v5_training_pipeline_preflight,
)
from src.hybrid_fusion_model_v5 import (
    AgeAdaptiveHybridAttentionV5,
    EncoderBiLSTMHeadV5,
    EncoderMLPHeadV5,
    HybridFusionV5Config,
    LateAcousticFusionV5,
    count_model_parameters,
)
from src.wavlm_encoder_v5 import BACKBONE_REGISTRY, inspect_backbone_availability


def main() -> None:
    torch.set_num_threads(6)

    # 1. Run preflight eligibility gate on all local Sinhala & elderly corpus slots (must HALT!)
    preflight_genuine_elderly = run_gated_v5_training_pipeline_preflight(
        [], dataset_name="genuine_sinhala_elderly_care_home_corpus"
    )

    # Representative quarantined single-speaker Sinhala record check
    sin1_sample_recs = [
        UtteranceMetadataRecord(
            clip_id=f"sin1_{i:03d}",
            speaker_id="SIN_01",
            session_id="SIN_01_S1",
            audio_sha256=f"sha_sin1_{i:03d}",
            language="si-LK",
            speaker_age_years=None,
            is_synthetic=False,
            erc_protocol_id=None,
            consent_verified=False,
            verbal_assent_verified=False,
            vocal_expression_label=["HAPPY", "SAD", "ANGRY", "FEAR", "NEU"][i % 5],
            self_reported_state=None,
            annotator_ratings=(["HAPPY", "SAD", "ANGRY", "FEAR", "NEU"][i % 5],),
            audio_qc_passed=True,
        )
        for i in range(10)
    ]
    preflight_sin1 = run_gated_v5_training_pipeline_preflight(
        sin1_sample_recs, dataset_name="data/sinhala_emotional (single_speaker_sample)"
    )

    # Representative quarantined synthetic Edge-TTS record check
    tts_sample_recs = [
        UtteranceMetadataRecord(
            clip_id=f"tts_{i:03d}",
            speaker_id=f"TTS_{i % 8:02d}",
            session_id=f"TTS_S{i % 8:02d}",
            audio_sha256=f"sha_tts_{i:03d}",
            language="si-LK",
            speaker_age_years=None,
            is_synthetic=True,
            erc_protocol_id=None,
            consent_verified=False,
            verbal_assent_verified=False,
            vocal_expression_label=["HAPPY", "SAD", "ANGRY", "FEAR", "NEU"][i % 5],
            self_reported_state=None,
            annotator_ratings=(),
            audio_qc_passed=True,
        )
        for i in range(10)
    ]
    preflight_tts = run_gated_v5_training_pipeline_preflight(
        tts_sample_recs, dataset_name="data/sinhala_multispeaker (synthetic_tts_sample)"
    )

    assert preflight_genuine_elderly["training_executed"] is False
    assert preflight_sin1["training_executed"] is False
    assert preflight_tts["training_executed"] is False

    # 2. Backbone local cache & resource feasibility audit
    backbone_audit = {k: inspect_backbone_availability(k) for k in BACKBONE_REGISTRY}

    # 3. Exact architecture parameter counts (heads/fusion only; frozen SSL encoder params listed separately)
    arch_param_counts = {
        "E2_WavLM_BasePlus_MLP_head": count_model_parameters(EncoderMLPHeadV5(ssl_dim=768)),
        "E3_WavLM_BasePlus_BiLSTM_head": count_model_parameters(EncoderBiLSTMHeadV5(ssl_dim=768)),
        "E4_WavLM_BasePlus_LateAcousticFusion_head": count_model_parameters(LateAcousticFusionV5(ssl_dim=768)),
        "E5_WavLM_BasePlus_AgeAdaptiveHybridAttention_head": count_model_parameters(
            AgeAdaptiveHybridAttentionV5(HybridFusionV5Config(ssl_dim=768))
        ),
        "E6_HuBERT_Base_LateAcousticFusion_head": count_model_parameters(LateAcousticFusionV5(ssl_dim=768)),
        "E7_XLSR_300M_LateAcousticFusion_head": count_model_parameters(LateAcousticFusionV5(ssl_dim=1024)),
        "E7_XLSR_300M_AgeAdaptiveHybridAttention_head": count_model_parameters(
            AgeAdaptiveHybridAttentionV5(HybridFusionV5Config(ssl_dim=1024))
        ),
    }

    # 4. Valid CPU micro-benchmarks of Branch B Acoustic Extractor + Untrained E5 Head Forward Pass
    extractor = AcousticFeatureExtractorV5()
    t = np.arange(SR_TARGET * 3, dtype=np.float64) / float(SR_TARGET)
    # Realistic speech-like modulated harmonic signal (3.0 s, voiced + silent pauses)
    env = 0.5 * (1.0 + np.sin(2.0 * np.pi * 2.5 * t)) * ((t > 0.3) & (t < 2.7))
    synth_voice = env * (
        0.06 * np.sin(2.0 * np.pi * 165.0 * t)
        + 0.03 * np.sin(2.0 * np.pi * 330.0 * t)
        + 0.015 * np.sin(2.0 * np.pi * 495.0 * t)
    ) + np.random.default_rng(42).normal(0.0, 0.002, size=t.size)

    ac_res = extractor.extract_from_waveform(synth_voice, SR_TARGET)
    assert ac_res.usable_audio and ac_res.utterance_vector is not None and ac_res.temporal_sequence is not None

    branch_b_bench = benchmark_cpu_latency_and_memory(
        lambda: extractor.extract_from_waveform(synth_voice, SR_TARGET),
        n_warmup=2,
        n_runs=15,
        audio_duration_ms=3000.0,
    )

    e5_model = AgeAdaptiveHybridAttentionV5(HybridFusionV5Config(ssl_dim=768)).eval()
    ssl_dummy = torch.randn(1, ac_res.valid_frames, 768)
    ssl_lens = torch.tensor([ac_res.valid_frames], dtype=torch.long)
    ac_seq_t = torch.from_numpy(ac_res.temporal_sequence)[None, :, :]
    ac_utt_t = torch.from_numpy(ac_res.utterance_vector)[None, :]
    age_t = torch.tensor([2], dtype=torch.long)

    def _e5_head_forward():
        with torch.no_grad():
            return e5_model(ssl_dummy, ssl_lens, ac_seq_t, ac_utt_t, age_t)

    e5_head_bench = benchmark_cpu_latency_and_memory(
        _e5_head_forward,
        n_warmup=3,
        n_runs=15,
        audio_duration_ms=3000.0,
    )

    payload = {
        "phase_id": "CAREVORA_PHASE_V5_PREFLIGHT_AND_ARCHITECTURE_TELEMETRY",
        "training_executed": False,
        "sinhala_elderly_validation_status": "INSUFFICIENT_DATA_FOR_SINHALA_ELDERLY_VALIDATION",
        "preflight_gates": {
            "genuine_sinhala_elderly": preflight_genuine_elderly,
            "quarantined_sinhala_1spk": preflight_sin1,
            "quarantined_sinhala_tts": preflight_tts,
        },
        "backbone_availability": backbone_audit,
        "registered_experiments": [e.__dict__ for e in V5_EXPERIMENTS_E1_TO_E7],
        "head_parameter_counts": arch_param_counts,
        "valid_offline_component_benchmarks": {
            "note": "Measures Branch B acoustic extraction and untrained E5 fusion head forward-pass compute overhead ONLY (excludes uncached Branch A SSL encoder; zero accuracy claims).",
            "branch_b_acoustic_extractor_3s_clip": branch_b_bench,
            "e5_fusion_head_only_3s_clip_untrained": e5_head_bench,
        },
    }
    out_path = OUTPUTS_DIR / "phase_v5_preflight_and_architecture_telemetry.json"
    out_path.write_text(json.dumps(payload, indent=2), encoding="utf-8")
    print(json.dumps({
        "preflight_genuine_decision": preflight_genuine_elderly["decision"],
        "preflight_sin1_blockers": len(preflight_sin1["eligibility_audit"]["blockers"]),
        "preflight_tts_blockers": len(preflight_tts["eligibility_audit"]["blockers"]),
        "e5_head_params": arch_param_counts["E5_WavLM_BasePlus_AgeAdaptiveHybridAttention_head"]["total_params"],
        "branch_b_3s_median_ms": branch_b_bench["ai_latency_median_ms"],
        "e5_head_3s_median_ms": e5_head_bench["ai_latency_median_ms"],
    }, indent=2))


if __name__ == "__main__":
    main()
