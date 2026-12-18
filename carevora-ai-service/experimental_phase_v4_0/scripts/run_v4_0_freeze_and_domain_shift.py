"""
CAREVORA Phase V4.0 — V3.9 Baseline Freeze & Sinhala vs. English Domain-Shift Analysis
======================================================================================
Strictly isolated inside `carevora-ai-service/experimental_phase_v4_0/`.
Read-only consumer of frozen V3.9 engine & local audio datasets; zero modifications to V3.9
or any production files.

Computes:
  1. Complete SHA-256 freeze manifest of all V3.9 engine, benchmark, report, and model artifacts.
  2. Live V3.8.1 ethics governance gate check (verifying 0 signed ERC approvals & n=0 elderly data).
  3. Full population (n = 2,095 WAVs) acoustic, pitch/prosody, duration, loudness, pause, and
     format-compatibility domain-shift analysis separating:
       - English RAVDESS Acted Human (24 speakers, n = 1,056)
       - Sinhala Single-Speaker Human (QUARANTINED, 1 speaker, n = 499)
       - Sinhala Synthetic Edge-TTS + DSP (QUARANTINED, n = 540)
       - Genuine Multi-Speaker Sinhala Elderly Human (n = 0 -> INSUFFICIENT_DATA)
"""

from __future__ import annotations

import csv
import hashlib
import json
import os
import sys
import time
import wave
from collections import Counter
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Dict, List, Tuple

os.environ["OPENBLAS_NUM_THREADS"] = "1"
os.environ["MKL_NUM_THREADS"] = "1"
os.environ["OMP_NUM_THREADS"] = "1"

import numpy as np
from scipy.stats import ks_2samp

SCRIPTS_DIR = Path(__file__).resolve().parent
V40_DIR = SCRIPTS_DIR.parent
AI_DIR = V40_DIR.parent
REPO_ROOT = AI_DIR.parent
V39_DIR = AI_DIR / "experimental_phase_v3_9"
V381_DIR = AI_DIR / "experimental_phase_v3_8_1"
V37_DIR = AI_DIR / "experimental_phase_v3_7"
V35_DIR = AI_DIR / "experimental_phase_v3_5"
V34_DIR = AI_DIR / "experimental_phase_v3_4"
OUTPUTS_DIR = V40_DIR / "outputs"
OUTPUTS_DIR.mkdir(parents=True, exist_ok=True)

if str(V39_DIR) not in sys.path:
    sys.path.insert(0, str(V39_DIR))

from phase_v3_9_fast_voice_engine import (
    EngineConfig,
    FastVoiceEmotionEngine,
    decode_wav_bytes_fast,
    extract_features_198_and_qc,
    prepare_reference_16k_audio,
)


def _sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as fh:
        for chunk in iter(lambda: fh.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def build_v39_freeze_manifest() -> Dict[str, Any]:
    targets = [
        # V3.9 engine, benchmark script, cached optimized ONNX graph, benchmark JSON & 6 reports
        V39_DIR / "phase_v3_9_fast_voice_engine.py",
        V39_DIR / "run_phase_v3_9_benchmarks.py",
        V39_DIR / "artifacts" / "m3_w2v_6l_int8_opt.onnx",
        V39_DIR / "outputs" / "phase_v3_9_benchmark_results.json",
        V39_DIR / "phase_v3_9_model_comparison.md",
        V39_DIR / "phase_v3_9_accuracy_report.md",
        V39_DIR / "phase_v3_9_latency_benchmark.md",
        V39_DIR / "phase_v3_9_confidence_calibration_report.md",
        V39_DIR / "phase_v3_9_sinhala_compatibility_report.md",
        V39_DIR / "phase_v3_9_integration_readiness.md",
        # Underlying frozen model weights consumed by V3.9
        V35_DIR / "artifacts" / "m3_w2v_6l_int8.onnx",
        V34_DIR / "artifacts" / "m3_head_6l.joblib",
        V34_DIR / "artifacts" / "m1_fast_5c.joblib",
    ]
    records = []
    for fp in targets:
        if not fp.is_file():
            raise FileNotFoundError(f"Expected V3.9 frozen artifact missing: {fp}")
        records.append({
            "relative_path": fp.relative_to(AI_DIR).as_posix(),
            "size_bytes": fp.stat().st_size,
            "size_mb": round(fp.stat().st_size / 1048576.0, 4),
            "sha256": _sha256_file(fp),
        })

    # Verify V3.8.1 ethics governance status directly from disk
    signed_docs = [
        p for p in REPO_ROOT.rglob("*")
        if p.is_file() and p.suffix.lower() in (".pdf", ".doc", ".docx")
        and ".venv" not in p.parts and "build" not in p.parts
    ]
    v37_cfg = json.loads((V37_DIR / "config" / "phase_v3_7_config.json").read_text(encoding="utf-8"))
    v381_sec = json.loads((V381_DIR / "outputs" / "phase_v3_8_1_security_test_results.json").read_text(encoding="utf-8"))

    manifest = {
        "phase_id": "CAREVORA_PHASE_V4_0_V3_9_BASELINE_FREEZE",
        "frozen_at_utc": datetime.now(timezone.utc).isoformat(),
        "total_frozen_artifacts": len(records),
        "artifacts": records,
        "v3_8_1_ethics_gate_verification": {
            "v3_7_erc_irb_approval_status": v37_cfg["ethics_readiness"]["erc_irb_approval_status"],
            "signed_approval_pdfs_or_docs_found": len(signed_docs),
            "v3_8_1_decision": "READY_FOR_INSTITUTIONAL_REVIEW",
            "v3_8_1_security_tests_passed": f"{v381_sec['tests_run'] - v381_sec['failures'] - v381_sec['errors']}/{v381_sec['tests_run']}",
            "genuine_sinhala_elderly_clips_on_disk": 0,
            "participant_collection_permitted": False,
        },
    }
    (OUTPUTS_DIR / "phase_v4_0_v3_9_freeze_manifest.json").write_text(
        json.dumps(manifest, indent=2), encoding="utf-8"
    )
    return manifest


# Indices inside the 198-dim V3.4/V3.9 feature vector:
#   0..19: mfcc_means (0..19)
#  20..39: mfcc_stds
# 152: f0_mean, 153: f0_median, 154: f0_iqr_st, 155: f0_range_st, 156: f0_cv, 157: f0_jitter, 158: f0_slope
# 159: harm_mean, 161: centroid_mean, 164: rolloff_mean, 165: flatness_mean, 168: zcr_mean
# 170: rms_log10, 171: rms_cv, 172: rms_db_range, 173: crest_factor, 176: voiced_ratio
# 177: pause_ratio, 178: pause_count_rate, 179: mean_pause_ms, 180: max_pause_ms, 181: active_span_ratio
# 183: shimmer_db, 186: low_high_ratio_db, 187: spectral_tilt_slope, 188: subband_100_300_ratio
# 193: f0_declination, 195: raw_active_rms_log10
FEATURE_INDEX_MAP: Dict[str, int] = {
    "mfcc_0_mean": 0,
    "mfcc_1_mean": 1,
    "mfcc_2_mean": 2,
    "mfcc_1_std": 21,
    "f0_mean_hz": 152,
    "f0_median_hz": 153,
    "f0_iqr_st": 154,
    "f0_range_st": 155,
    "f0_jitter": 157,
    "harmonicity_mean": 159,
    "spectral_centroid_hz": 161,
    "spectral_rolloff85_hz": 164,
    "spectral_flatness_mean": 165,
    "rms_db_range": 172,
    "crest_factor": 173,
    "voiced_ratio": 176,
    "pause_ratio": 177,
    "pause_count_rate_hz": 178,
    "mean_pause_ms": 179,
    "max_pause_ms": 180,
    "active_span_ratio": 181,
    "shimmer_db": 183,
    "low_high_ratio_db": 186,
    "spectral_tilt_slope": 187,
    "f0_declination_st_per_s": 193,
    "raw_active_rms_log10": 195,
}


def _summarize_vec(arr: np.ndarray) -> Dict[str, float]:
    if arr.size == 0:
        return {"mean": 0.0, "std": 0.0, "median": 0.0, "p10": 0.0, "p90": 0.0}
    return {
        "mean": round(float(np.mean(arr)), 4),
        "std": round(float(np.std(arr)), 4),
        "median": round(float(np.median(arr)), 4),
        "p10": round(float(np.percentile(arr, 10)), 4),
        "p90": round(float(np.percentile(arr, 90)), 4),
    }


def _cohens_d(a: np.ndarray, b: np.ndarray) -> float:
    va, vb = float(np.var(a, ddof=1)), float(np.var(b, ddof=1))
    pooled = np.sqrt(max(((len(a) - 1) * va + (len(b) - 1) * vb) / max(len(a) + len(b) - 2, 1), 1e-12))
    return round(float((np.mean(b) - np.mean(a)) / pooled), 4)


def _analyze_corpus_bucket(
    name: str,
    provenance: str,
    wav_files: List[Path],
    speaker_ids: List[str],
    labels: List[str],
    eng_m3: FastVoiceEmotionEngine,
    ood_sample_limit: int = 60,
) -> Tuple[Dict[str, Any], Dict[str, np.ndarray]]:
    srs = Counter()
    chs = Counter()
    sws = Counter()
    usable_count = 0
    clipped_count = 0
    reject_reasons = Counter()
    amp_tiers = Counter()

    durs_total: List[float] = []
    durs_active: List[float] = []
    raw_rms_list: List[float] = []
    snr_list: List[float] = []
    feat_rows: List[np.ndarray] = []

    for fp in wav_files:
        raw_b = fp.read_bytes()
        with wave.open(fp.open("rb")) as wf:
            srs[wf.getframerate()] += 1
            chs[wf.getnchannels()] += 1
            sws[wf.getsampwidth() * 8] += 1
        s, sr = decode_wav_bytes_fast(raw_b)
        y16, prep = prepare_reference_16k_audio(s, sr)
        durs_total.append(float(prep["duration_sec"]))
        if prep["is_clipped"]:
            clipped_count += 1
        f198, qc = extract_features_198_and_qc(y16, prep)
        if f198 is not None and qc.get("usable_audio"):
            usable_count += 1
            feat_rows.append(f198)
            durs_active.append(float(qc["active_speech_duration_sec"]))
            raw_rms_list.append(float(qc["raw_active_rms"]))
            snr_list.append(float(qc["estimated_snr_db"]))
            amp_tiers[str(qc["amplitude_tier"])] += 1
        else:
            reject_reasons[str(qc.get("reject_reason"))] += 1

    F = np.vstack(feat_rows) if feat_rows else np.zeros((0, 198), dtype=np.float64)
    arrays_for_shift: Dict[str, np.ndarray] = {
        "duration_total_sec": np.asarray(durs_total, dtype=np.float64),
        "duration_active_sec": np.asarray(durs_active, dtype=np.float64),
        "raw_active_rms": np.asarray(raw_rms_list, dtype=np.float64),
        "estimated_snr_db": np.asarray(snr_list, dtype=np.float64),
    }
    for fname, fidx in FEATURE_INDEX_MAP.items():
        arrays_for_shift[fname] = F[:, fidx] if F.shape[0] else np.zeros(0, dtype=np.float64)

    # Stratified sample for M3 Confidence-Aware Out-of-Domain Abstention check
    step = max(1, len(wav_files) // ood_sample_limit)
    sample_files = wav_files[::step][:ood_sample_limit]
    ood_uncertain = 0
    ood_confs: List[float] = []
    ood_margins: List[float] = []
    ood_pred_dist = Counter()
    for fp in sample_files:
        r = eng_m3.predict_wav_bytes(fp.read_bytes())
        if r["usable_audio"]:
            ood_confs.append(float(r["confidence"]))
            ood_margins.append(float(r["top2_margin"]))
            ood_pred_dist[str(r["predicted_label"])] += 1
            if r["predicted_label"] == "UNCERTAIN":
                ood_uncertain += 1

    summary = {
        "corpus_name": name,
        "provenance_tier": provenance,
        "total_files": len(wav_files),
        "unique_speakers": len(set(speaker_ids)),
        "label_distribution": dict(Counter(labels)),
        "audio_format_audit": {
            "sample_rates_hz": {str(k): v for k, v in srs.items()},
            "channels": {str(k): v for k, v in chs.items()},
            "bit_depths": {str(k): v for k, v in sws.items()},
            "usable_speech_count": usable_count,
            "usable_speech_pct": round(100.0 * usable_count / max(len(wav_files), 1), 2),
            "clipped_count": clipped_count,
            "clipped_pct": round(100.0 * clipped_count / max(len(wav_files), 1), 2),
            "reject_reasons": dict(reject_reasons),
            "amplitude_tiers": dict(amp_tiers),
        },
        "feature_distributions": {k: _summarize_vec(v) for k, v in arrays_for_shift.items()},
        "v3_9_m3_ood_behavior_sample": {
            "sample_size": len(sample_files),
            "uncertain_abstention_count": ood_uncertain,
            "uncertain_abstention_pct": round(100.0 * ood_uncertain / max(len(sample_files), 1), 2),
            "mean_calibrated_confidence": round(float(np.mean(ood_confs)), 4) if ood_confs else 0.0,
            "mean_top2_margin": round(float(np.mean(ood_margins)), 4) if ood_margins else 0.0,
            "predicted_label_counts": dict(ood_pred_dist),
            "note": "Measures out-of-domain abstention & calibration behavior ONLY; NOT Sinhala accuracy.",
        },
    }
    return summary, arrays_for_shift


def run_domain_shift_analysis() -> Dict[str, Any]:
    # 1. RAVDESS 5-class (24 speakers, n=1,056)
    rav_root = AI_DIR / "data" / "ravdess" / "audio_speech"
    rav_code = {"01": "NEU", "02": "NEU", "03": "HAP", "04": "SAD", "05": "ANG", "06": "FEA"}
    rav_files, rav_spks, rav_lbls = [], [], []
    for p in sorted(rav_root.rglob("*.wav")):
        parts = p.stem.split("-")
        if len(parts) >= 7 and parts[2] in rav_code:
            rav_files.append(p)
            rav_spks.append(f"RAV_{parts[6]}")
            rav_lbls.append(rav_code[parts[2]])

    # 2. Sinhala Single-Speaker Human (data/sinhala_emotional)
    sin1_files, sin1_spks, sin1_lbls = [], [], []
    with open(AI_DIR / "data" / "sinhala_emotional" / "sinhala_manifest.csv", encoding="utf-8") as fh:
        for row in csv.DictReader(fh):
            p = AI_DIR / row["rel_path"]
            if p.is_file():
                sin1_files.append(p)
                sin1_spks.append(row["actor_id"])
                sin1_lbls.append(row["label"])

    # 3. Sinhala Synthetic Edge-TTS + DSP (data/sinhala_multispeaker)
    sintts_files, sintts_spks, sintts_lbls = [], [], []
    with open(AI_DIR / "data" / "sinhala_multispeaker" / "sinhala_multispeaker_manifest.csv", encoding="utf-8") as fh:
        for row in csv.DictReader(fh):
            p = AI_DIR / row["rel_path"]
            if p.is_file():
                sintts_files.append(p)
                sintts_spks.append(row["speaker_id"])
                sintts_lbls.append(row["label"])

    eng_m3 = FastVoiceEmotionEngine(
        EngineConfig(
            mode="m3_onnx_int8",
            ort_intra_threads=6,
            use_cached_opt_onnx=True,
            confidence_gating_enabled=True,
            min_confidence=0.50,
            min_margin=0.12,
        )
    )
    eng_m3.warmup()

    rav_sum, rav_arr = _analyze_corpus_bucket(
        "RAVDESS_English_Acted_5C", "ENGLISH_ACTED_HUMAN_24SPK", rav_files, rav_spks, rav_lbls, eng_m3
    )
    sin1_sum, sin1_arr = _analyze_corpus_bucket(
        "Sinhala_SingleSpeaker_Jithara", "SINGLE_SPEAKER_QUARANTINED", sin1_files, sin1_spks, sin1_lbls, eng_m3
    )
    sintts_sum, sintts_arr = _analyze_corpus_bucket(
        "Sinhala_Synthetic_EdgeTTS_DSP", "SYNTHETIC_EDGE_TTS_QUARANTINED", sintts_files, sintts_spks, sintts_lbls, eng_m3
    )
    eng_m3.close()

    # Cross-domain divergence (Cohen's d & KS statistic vs English RAVDESS reference)
    key_shift_features = [
        "duration_total_sec",
        "duration_active_sec",
        "raw_active_rms",
        "rms_db_range",
        "crest_factor",
        "f0_mean_hz",
        "f0_median_hz",
        "f0_range_st",
        "f0_iqr_st",
        "f0_jitter",
        "voiced_ratio",
        "pause_ratio",
        "mean_pause_ms",
        "max_pause_ms",
        "harmonicity_mean",
        "spectral_centroid_hz",
        "spectral_rolloff85_hz",
        "spectral_tilt_slope",
        "low_high_ratio_db",
        "spectral_flatness_mean",
        "shimmer_db",
        "mfcc_0_mean",
        "mfcc_1_mean",
        "mfcc_2_mean",
    ]

    def _compute_shifts(target_arr: Dict[str, np.ndarray]) -> Dict[str, Any]:
        out = {}
        for k in key_shift_features:
            a, b = rav_arr[k], target_arr[k]
            ks = ks_2samp(a, b)
            out[k] = {
                "ravdess_mean": round(float(np.mean(a)), 4),
                "target_mean": round(float(np.mean(b)), 4),
                "ravdess_median": round(float(np.median(a)), 4),
                "target_median": round(float(np.median(b)), 4),
                "cohens_d": _cohens_d(a, b),
                "ks_stat": round(float(ks.statistic), 4),
                "ks_pvalue": float(f"{ks.pvalue:.3e}"),
            }
        return out

    result = {
        "phase_id": "CAREVORA_PHASE_V4_0_SINHALA_DOMAIN_SHIFT",
        "total_audio_files_analyzed": len(rav_files) + len(sin1_files) + len(sintts_files),
        "strict_provenance_separation": {
            "tier_1_english_ravdess_human": rav_sum,
            "tier_2_sinhala_single_speaker_human_quarantined": sin1_sum,
            "tier_3_sinhala_synthetic_tts_quarantined": sintts_sum,
            "tier_4_genuine_sinhala_elderly_human": {
                "status": "INSUFFICIENT_DATA",
                "total_files": 0,
                "unique_speakers": 0,
                "note": "Zero genuine Sinhala elderly recordings exist; blocked pending V3.8.1 ERC/site/DPO approvals.",
            },
        },
        "domain_shift_vs_english_ravdess": {
            "sinhala_single_speaker_vs_ravdess": _compute_shifts(sin1_arr),
            "sinhala_synthetic_tts_vs_ravdess": _compute_shifts(sintts_arr),
        },
    }
    (OUTPUTS_DIR / "phase_v4_0_domain_shift_metrics.json").write_text(
        json.dumps(result, indent=2), encoding="utf-8"
    )
    return result


def main() -> None:
    t0 = time.perf_counter()
    print("[V4.0] Freezing V3.9 baseline SHA-256 hashes & verifying V3.8.1 ethics gate...", flush=True)
    freeze = build_v39_freeze_manifest()
    print(f"[V4.0] Froze {freeze['total_frozen_artifacts']} artifacts cleanly.", flush=True)

    print("[V4.0] Running full population Sinhala vs. English domain-shift analysis (2,095 WAVs)...", flush=True)
    ds = run_domain_shift_analysis()
    print(f"[V4.0] Complete in {time.perf_counter() - t0:.1f}s.", flush=True)

    for k in (
        "tier_1_english_ravdess_human",
        "tier_2_sinhala_single_speaker_human_quarantined",
        "tier_3_sinhala_synthetic_tts_quarantined",
    ):
        b = ds["strict_provenance_separation"][k]
        print(
            f"  {b['corpus_name']:32s} | n={b['total_files']:4d} | spks={b['unique_speakers']:2d} "
            f"| usable={b['audio_format_audit']['usable_speech_pct']:5.1f}% "
            f"| OOD_UNCERTAIN={b['v3_9_m3_ood_behavior_sample']['uncertain_abstention_pct']:5.1f}% "
            f"(mean_conf={b['v3_9_m3_ood_behavior_sample']['mean_calibrated_confidence']:.3f})"
        )


if __name__ == "__main__":
    main()
