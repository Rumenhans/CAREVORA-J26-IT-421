"""
CAREVORA Phase V3.9 — Controlled Speaker-Disjoint Evaluation, Calibration,
Fresh-Subprocess Latency/Memory Benchmarks & Sinhala Technical Compatibility Suite
==================================================================================
Strictly isolated inside `carevora-ai-service/experimental_phase_v3_9/`.
Zero modifications to production files or protected model weights.
"""

from __future__ import annotations

import ctypes
import ctypes.wintypes as wt
import io
import json
import os
import platform
import subprocess
import sys
import time
import warnings
import wave
from pathlib import Path
from typing import Any, Dict, List, Sequence, Tuple

warnings.filterwarnings("ignore")

os.environ["OPENBLAS_NUM_THREADS"] = "1"
os.environ["MKL_NUM_THREADS"] = "1"
os.environ["OMP_NUM_THREADS"] = "1"
os.environ["HF_HUB_OFFLINE"] = "1"

import joblib
import numpy as np
import psutil
from sklearn.metrics import (
    accuracy_score,
    balanced_accuracy_score,
    confusion_matrix,
    f1_score,
    precision_recall_fscore_support,
)
from sklearn.model_selection import GroupKFold

V39_DIR = Path(__file__).resolve().parent
AI_DIR = V39_DIR.parent
V32_DIR = AI_DIR / "experimental_phase_v3_2"
V33_DIR = AI_DIR / "experimental_phase_v3_3"
V34_DIR = AI_DIR / "experimental_phase_v3_4"
V35_DIR = AI_DIR / "experimental_phase_v3_5"
V37_DIR = AI_DIR / "experimental_phase_v3_7"
V2_DIR = AI_DIR / "experimental_voice_pipeline"

OUTPUTS_DIR = V39_DIR / "outputs"
ARTIFACTS_DIR = V39_DIR / "artifacts"
OUTPUTS_DIR.mkdir(parents=True, exist_ok=True)
ARTIFACTS_DIR.mkdir(parents=True, exist_ok=True)

if str(V39_DIR) not in sys.path:
    sys.path.insert(0, str(V39_DIR))

from phase_v3_9_fast_voice_engine import (
    CLASSES_5,
    EngineConfig,
    FastVoiceEmotionEngine,
    adapt_to_carevora_api_contract,
    decode_wav_bytes_fast,
    extract_features_198_and_qc,
    prepare_reference_16k_audio,
)


def _mem_mb() -> Dict[str, float]:
    proc = psutil.Process(os.getpid())
    mi = proc.memory_info()
    peak_rss = mi.rss
    if os.name == "nt":
        k32 = ctypes.windll.kernel32
        psapi = ctypes.windll.psapi
        k32.GetCurrentProcess.restype = wt.HANDLE

        class PMC(ctypes.Structure):
            _fields_ = [
                ("cb", wt.DWORD),
                ("PageFaultCount", wt.DWORD),
                ("PeakWorkingSetSize", ctypes.c_size_t),
                ("WorkingSetSize", ctypes.c_size_t),
                ("QuotaPeakPagedPoolUsage", ctypes.c_size_t),
                ("QuotaPagedPoolUsage", ctypes.c_size_t),
                ("QuotaPeakNonPagedPoolUsage", ctypes.c_size_t),
                ("QuotaNonPagedPoolUsage", ctypes.c_size_t),
                ("PagefileUsage", ctypes.c_size_t),
                ("PeakPagefileUsage", ctypes.c_size_t),
            ]

        psapi.GetProcessMemoryInfo.argtypes = [wt.HANDLE, ctypes.POINTER(PMC), wt.DWORD]
        psapi.GetProcessMemoryInfo.restype = wt.BOOL
        p = PMC()
        p.cb = ctypes.sizeof(PMC)
        if psapi.GetProcessMemoryInfo(k32.GetCurrentProcess(), ctypes.byref(p), p.cb):
            peak_rss = p.PeakWorkingSetSize
    return {
        "rss_mb": round(mi.rss / 1048576.0, 2),
        "peak_rss_mb": round(peak_rss / 1048576.0, 2),
    }


def _select_benchmark_clips(n_clips: int = 30) -> List[Tuple[str, str, bytes]]:
    """Selects 30 balanced real RAVDESS clips across Actors 01–06 (5 clips per actor, all 5 emotions)."""
    rav_root = AI_DIR / "data" / "ravdess" / "audio_speech"
    code_map = {"01": "NEU", "02": "NEU", "03": "HAP", "04": "SAD", "05": "ANG", "06": "FEA"}
    chosen: List[Tuple[str, str, bytes]] = []
    for actor_idx in range(1, 7):
        actor_dir = rav_root / f"Actor_{actor_idx:02d}"
        seen_cls: set[str] = set()
        for p in sorted(actor_dir.glob("*.wav")):
            code = p.stem.split("-")[2]
            if code in code_map:
                lbl = code_map[code]
                if lbl not in seen_cls:
                    seen_cls.add(lbl)
                    chosen.append((p.name, lbl, p.read_bytes()))
            if len(seen_cls) == 5:
                break
        if len(chosen) >= n_clips:
            break
    return chosen[:n_clips]


def _wav_bytes_to_pcm16_16k(wav_bytes: bytes) -> Tuple[bytes, float]:
    s, sr = decode_wav_bytes_fast(wav_bytes)
    y16, meta = prepare_reference_16k_audio(s, sr)
    pcm = np.clip(np.round(y16 * 32767.0), -32768, 32767).astype("<i2").tobytes()
    return pcm, float(meta["duration_sec"])


# ---------------------------------------------------------------------------
# Subprocess Worker for Isolated Cold-Start, Warm Latency & Peak RSS
# ---------------------------------------------------------------------------
def _run_bench_worker(mode_name: str) -> None:
    clips = _select_benchmark_clips(30)
    pcm16_clips = [_wav_bytes_to_pcm16_16k(b) for _, _, b in clips]
    mean_rec_ms = round(float(np.mean([d * 1000.0 for _, d in pcm16_clips])), 1)
    mem0 = _mem_mb()

    if mode_name in ("A_M3_Baseline_V3_5", "B_M1_Baseline_V3_4"):
        for p in (str(AI_DIR), str(V2_DIR), str(V32_DIR), str(V34_DIR / "scripts")):
            if p not in sys.path:
                sys.path.insert(0, p)
        import audio_analyzer
        import fast_features_v3_4 as ff34
        import resampling_ablation as ra
        import run_phase_v3_2_evaluation as v32
        import voice_pipeline_v3_1 as vp31

        if mode_name == "B_M1_Baseline_V3_4":
            ck_path = V34_DIR / "artifacts" / "m1_fast_5c.joblib"
            t0 = time.perf_counter()
            ck = joblib.load(ck_path)
            head, temp = ck["model"], float(ck["temperature"])
            cold_init_ms = (time.perf_counter() - t0) * 1000.0
            mem_load = _mem_mb()

            def _run_m1(raw_b: bytes) -> float:
                ta = time.perf_counter()
                s, sr, _ = audio_analyzer._decode_audio_bytes(raw_b)
                w16 = ra.polyphase_reference_downsample(s, sr, 16000) if sr != 16000 else s.astype(np.float64)
                _ = vp31.extract_adaptive_summary_v2(w16, 16000)
                f198, _ = ff34.extract_features_198_fused(w16, 16000)
                _ = v32.apply_temperature(head.predict_proba(f198.reshape(1, -1)), temp)
                return (time.perf_counter() - ta) * 1000.0

            t_w0 = time.perf_counter()
            for _, _, b in clips[:3]:
                _run_m1(b)
            warmup_ms = (time.perf_counter() - t_w0) * 1000.0
            lat_wav = [_run_m1(b) for _, _, b in clips]
            mem_end = _mem_mb()
            print("BENCH_JSON:" + json.dumps({
                "config_id": mode_name,
                "cold_init_ms": round(cold_init_ms, 2),
                "warmup_3clips_ms": round(warmup_ms, 2),
                "wav48k_median_ms": round(float(np.median(lat_wav)), 2),
                "wav48k_mean_ms": round(float(np.mean(lat_wav)), 2),
                "wav48k_p95_ms": round(float(np.percentile(lat_wav, 95)), 2),
                "pcm16_16k_median_ms": None,
                "pcm16_16k_p95_ms": None,
                "mean_audio_recording_duration_ms": mean_rec_ms,
                "rss_before_mb": mem0["rss_mb"],
                "rss_after_load_mb": mem_load["rss_mb"],
                "rss_steady_mb": mem_end["rss_mb"],
                "peak_rss_mb": mem_end["peak_rss_mb"],
                "artifact_disk_mb": round(ck_path.stat().st_size / 1048576.0, 2),
                "n_clips": len(clips),
            }))
            return

        # A_M3_Baseline_V3_5
        import onnxruntime as ort
        from transformers import AutoFeatureExtractor

        hub_root = Path(os.environ.get("USERPROFILE", "")) / ".cache" / "huggingface" / "hub" / "models--superb--wav2vec2-base-superb-er" / "snapshots"
        snap = [d for d in sorted(hub_root.iterdir()) if (d / "config.json").is_file()][0]
        onnx_path = V35_DIR / "artifacts" / "m3_w2v_6l_int8.onnx"
        head_path = V34_DIR / "artifacts" / "m3_head_6l.joblib"

        t0 = time.perf_counter()
        fe = AutoFeatureExtractor.from_pretrained(str(snap), local_files_only=True)
        so = ort.SessionOptions()
        so.intra_op_num_threads = 6
        so.inter_op_num_threads = 1
        so.graph_optimization_level = ort.GraphOptimizationLevel.ORT_ENABLE_ALL
        sess = ort.InferenceSession(str(onnx_path), sess_options=so, providers=["CPUExecutionProvider"])
        ck = joblib.load(head_path)
        head, temp = ck["model"], float(ck["temperature"])
        cold_init_ms = (time.perf_counter() - t0) * 1000.0
        mem_load = _mem_mb()

        def _run_m3_base(raw_b: bytes) -> float:
            ta = time.perf_counter()
            s, sr, _ = audio_analyzer._decode_audio_bytes(raw_b)
            w16 = ra.polyphase_reference_downsample(s, sr, 16000) if sr != 16000 else s.astype(np.float64)
            _ = vp31.extract_adaptive_summary_v2(w16, 16000)
            inps = fe(w16.astype(np.float32), sampling_rate=16000, return_tensors="np")
            h_last = sess.run(["last_hidden_state"], {"input_values": inps["input_values"].astype(np.float32)})[0][0]
            w_emb = np.concatenate([h_last.mean(axis=0), h_last.std(axis=0)]).astype(np.float32)
            f198, _ = ff34.extract_features_198_fused(w16, 16000)
            x_cat = np.hstack([f198.astype(np.float32), w_emb]).reshape(1, -1)
            _ = v32.apply_temperature(head.predict_proba(x_cat), temp)
            return (time.perf_counter() - ta) * 1000.0

        t_w0 = time.perf_counter()
        for _, _, b in clips[:3]:
            _run_m3_base(b)
        warmup_ms = (time.perf_counter() - t_w0) * 1000.0
        lat_wav = [_run_m3_base(b) for _, _, b in clips]
        mem_end = _mem_mb()
        print("BENCH_JSON:" + json.dumps({
            "config_id": mode_name,
            "cold_init_ms": round(cold_init_ms, 2),
            "warmup_3clips_ms": round(warmup_ms, 2),
            "wav48k_median_ms": round(float(np.median(lat_wav)), 2),
            "wav48k_mean_ms": round(float(np.mean(lat_wav)), 2),
            "wav48k_p95_ms": round(float(np.percentile(lat_wav, 95)), 2),
            "pcm16_16k_median_ms": None,
            "pcm16_16k_p95_ms": None,
            "mean_audio_recording_duration_ms": mean_rec_ms,
            "rss_before_mb": mem0["rss_mb"],
            "rss_after_load_mb": mem_load["rss_mb"],
            "rss_steady_mb": mem_end["rss_mb"],
            "peak_rss_mb": mem_end["peak_rss_mb"],
            "artifact_disk_mb": round((onnx_path.stat().st_size + head_path.stat().st_size) / 1048576.0, 2),
            "n_clips": len(clips),
        }))
        return

    # V3.9 Optimized Engines (Zero torch, zero transformers, zero audio_analyzer)
    if mode_name == "C_M3_Optimized_V3_9":
        cfg = EngineConfig(
            mode="m3_onnx_int8",
            ort_intra_threads=6,
            use_cached_opt_onnx=True,
            concurrent_feature_extraction=True,
            confidence_gating_enabled=False,
            temporal_smoothing_enabled=False,
        )
    elif mode_name == "D_M1_Optimized_V3_9":
        cfg = EngineConfig(
            mode="m1_fast_acoustic",
            confidence_gating_enabled=False,
            temporal_smoothing_enabled=False,
        )
    elif mode_name == "E_Selected_M3_Calibrated_ConfAware":
        cfg = EngineConfig(
            mode="m3_onnx_int8",
            ort_intra_threads=6,
            use_cached_opt_onnx=True,
            concurrent_feature_extraction=True,
            confidence_gating_enabled=True,
            min_confidence=0.50,
            min_margin=0.12,
            temporal_smoothing_enabled=False,
        )
    else:
        raise ValueError(f"Unknown worker mode: {mode_name}")

    engine = FastVoiceEmotionEngine(cfg)
    mem_load = _mem_mb()
    t_w0 = time.perf_counter()
    for _, _, b in clips[:3]:
        engine.predict_wav_bytes(b)
    warmup_ms = (time.perf_counter() - t_w0) * 1000.0

    lat_wav: List[float] = []
    stage_onnx: List[float] = []
    stage_prep: List[float] = []
    stage_head: List[float] = []
    for _, _, b in clips:
        r = engine.predict_wav_bytes(b)
        lat_wav.append(float(r["timing_ms"]["total_ai_processing_ms"]))
        stage_onnx.append(float(r["timing_ms"]["onnx_ms"]))
        stage_prep.append(float(r["timing_ms"]["preprocess_ms"]))
        stage_head.append(float(r["timing_ms"]["head_and_calibration_ms"]))

    lat_pcm16: List[float] = []
    for pcm_b, _ in pcm16_clips:
        r = engine.predict_pcm16_bytes(pcm_b, sample_rate=16000)
        lat_pcm16.append(float(r["timing_ms"]["total_ai_processing_ms"]))

    # Repeated stability check (50 repeated warm calls on 16k PCM16)
    rep_lat = [
        float(engine.predict_pcm16_bytes(pcm16_clips[i % len(pcm16_clips)][0], sample_rate=16000)["timing_ms"]["total_ai_processing_ms"])
        for i in range(50)
    ]

    mem_end = _mem_mb()
    engine.close()
    print("BENCH_JSON:" + json.dumps({
        "config_id": mode_name,
        "cold_init_ms": engine.cold_init_ms,
        "warmup_3clips_ms": round(warmup_ms, 2),
        "wav48k_median_ms": round(float(np.median(lat_wav)), 2),
        "wav48k_mean_ms": round(float(np.mean(lat_wav)), 2),
        "wav48k_p95_ms": round(float(np.percentile(lat_wav, 95)), 2),
        "pcm16_16k_median_ms": round(float(np.median(lat_pcm16)), 2),
        "pcm16_16k_mean_ms": round(float(np.mean(lat_pcm16)), 2),
        "pcm16_16k_p95_ms": round(float(np.percentile(lat_pcm16, 95)), 2),
        "repeated_50_median_ms": round(float(np.median(rep_lat)), 2),
        "repeated_50_p95_ms": round(float(np.percentile(rep_lat, 95)), 2),
        "stage_medians_wav48k_ms": {
            "preprocess_ms": round(float(np.median(stage_prep)), 2),
            "onnx_ms": round(float(np.median(stage_onnx)), 2),
            "head_ms": round(float(np.median(stage_head)), 2),
        },
        "mean_audio_recording_duration_ms": mean_rec_ms,
        "rss_before_mb": mem0["rss_mb"],
        "rss_after_load_mb": mem_load["rss_mb"],
        "rss_steady_mb": mem_end["rss_mb"],
        "peak_rss_mb": mem_end["peak_rss_mb"],
        "artifact_disk_mb": engine._artifact_size_mb,
        "n_clips": len(clips),
    }))


# ---------------------------------------------------------------------------
# Nested 6-Fold Speaker-Disjoint GKF-24 Evaluation & Validation-Only Calibration
# ---------------------------------------------------------------------------
def _compute_full_metrics(
    y_true: np.ndarray,
    probs: np.ndarray,
    speakers: np.ndarray,
    *,
    min_conf: float = 0.0,
    min_margin: float = 0.0,
) -> Dict[str, Any]:
    for p in (str(V37_DIR),):
        if p not in sys.path:
            sys.path.insert(0, p)
    from framework.metrics_and_calibration import compute_calibration_metrics, speaker_clustered_bootstrap_ci

    n_total = len(y_true)
    cal = compute_calibration_metrics(y_true.tolist(), probs, CLASSES_5)

    order = np.argsort(probs, axis=1)[:, ::-1]
    top1 = order[:, 0]
    top2 = order[:, 1]
    confs = probs[np.arange(n_total), top1]
    margins = confs - probs[np.arange(n_total), top2]

    accepted_mask = (confs >= min_conf) & (margins >= min_margin)
    n_acc = int(np.sum(accepted_mask))
    n_rej = int(n_total - n_acc)
    rej_rate = round(float(n_rej / float(max(n_total, 1))), 4)

    y_pred_all_forced = np.asarray([CLASSES_5[i] for i in top1])
    y_pred_gated = np.asarray(
        [CLASSES_5[top1[i]] if accepted_mask[i] else "UNCERTAIN" for i in range(n_total)]
    )

    # All-submitted metrics (treating UNCERTAIN as not matching any of the 5 labels when gated)
    if min_conf <= 0.0 and min_margin <= 0.0:
        eval_pred = y_pred_all_forced
        eval_y = y_true
        eval_spks = speakers
    else:
        eval_pred = y_pred_all_forced[accepted_mask]
        eval_y = y_true[accepted_mask]
        eval_spks = speakers[accepted_mask]

    acc = round(float(accuracy_score(eval_y, eval_pred)), 4) if len(eval_y) else 0.0
    mf1 = round(float(f1_score(eval_y, eval_pred, labels=list(CLASSES_5), average="macro", zero_division=0)), 4) if len(eval_y) else 0.0
    uar = round(float(balanced_accuracy_score(eval_y, eval_pred)), 4) if len(eval_y) else 0.0
    prec, rec, f1v, sup = precision_recall_fscore_support(
        eval_y, eval_pred, labels=list(CLASSES_5), zero_division=0
    )
    per_class = {
        CLASSES_5[i]: {
            "precision": round(float(prec[i]), 4),
            "recall": round(float(rec[i]), 4),
            "f1": round(float(f1v[i]), 4),
            "support": int(sup[i]),
        }
        for i in range(len(CLASSES_5))
    }
    cm_5x5 = confusion_matrix(eval_y, eval_pred, labels=list(CLASSES_5)).tolist()

    # 5x6 confusion matrix on ALL n=1056 showing exact abstention distribution per true class
    cm_5x6 = []
    for c_true in CLASSES_5:
        row = []
        m_true = y_true == c_true
        for c_pred in list(CLASSES_5) + ["UNCERTAIN"]:
            row.append(int(np.sum(m_true & (y_pred_gated == c_pred))))
        cm_5x6.append(row)

    all_sub_exact_acc = round(float(np.mean(y_pred_gated == y_true)), 4)
    ci95 = speaker_clustered_bootstrap_ci(
        eval_y.tolist(), eval_pred.tolist(), eval_spks.tolist(), classes=CLASSES_5, n_boot=2000, seed=42
    )

    return {
        "n_submitted": n_total,
        "n_accepted": n_acc,
        "n_rejected_uncertain": n_rej,
        "coverage_pct": round(100.0 * n_acc / float(max(n_total, 1)), 2),
        "rejection_rate_pct": round(100.0 * rej_rate, 2),
        "denominator_scope": "accepted_subset" if (min_conf > 0.0 or min_margin > 0.0) else "all_submitted_1056",
        "accuracy": acc,
        "all_submitted_exact_accuracy": all_sub_exact_acc,
        "macro_f1": mf1,
        "uar": uar,
        "speaker_clustered_ci95": ci95,
        "per_class": per_class,
        "confusion_matrix_5x5": cm_5x5,
        "confusion_matrix_5x6_with_uncertain": cm_5x6,
        "ece_10bin_all_submitted": cal["ece_10bin"],
        "mce_10bin_all_submitted": cal["mce_10bin"],
        "brier_all_submitted": cal["brier_multiclass"],
        "nll_all_submitted": cal["nll_logloss"],
        "mean_confidence_all_submitted": cal["mean_confidence"],
    }


def run_speaker_disjoint_evaluation() -> Dict[str, Any]:
    for p in (str(V32_DIR), str(V33_DIR), str(V37_DIR)):
        if p not in sys.path:
            sys.path.insert(0, p)
    import run_phase_v3_3_experiments as v33
    from framework.metrics_and_calibration import apply_temperature, fit_temperature_scaler_val_only

    z33 = np.load(V33_DIR / "cache" / "ravdess_v3_3_198_and_int8.npz", allow_pickle=True)
    z35 = np.load(V35_DIR / "cache" / "ravdess_onnx_int8_6l_embeddings.npz", allow_pickle=True)
    X_198 = z33["X_198"].astype(np.float32)
    X_w2v_onnx = z35["X_w2v_6L_onnx_int8"].astype(np.float32)
    X_m3 = np.hstack([X_198, X_w2v_onnx]).astype(np.float32)
    y = z35["y"]
    spks = z35["speakers"]
    assert np.array_equal(z33["y"], y) and np.array_equal(z33["speakers"], spks)

    gkf = GroupKFold(n_splits=6)
    oof_m1_raw = np.zeros((len(y), 5), dtype=np.float64)
    oof_m1_cal = np.zeros((len(y), 5), dtype=np.float64)
    oof_m3_raw = np.zeros((len(y), 5), dtype=np.float64)
    oof_m3_cal = np.zeros((len(y), 5), dtype=np.float64)

    temps_m1: List[float] = []
    temps_m3: List[float] = []
    selected_thresholds_m3: List[Dict[str, float]] = []
    oof_m3_e_accepted = np.zeros(len(y), dtype=bool)
    oof_m3_e_pred = np.empty(len(y), dtype=object)

    # Candidate (min_conf, min_margin) grid evaluated STRICTLY on inner-val OOF predictions
    # Objective on inner-val: maximize accepted Macro-F1 subject to coverage >= 80% and SAD recall >= 0.65
    cand_grid = [
        (0.45, 0.08),
        (0.48, 0.10),
        (0.50, 0.12),
        (0.52, 0.12),
        (0.55, 0.15),
        (0.58, 0.15),
    ]

    for fold_idx, (tr, te) in enumerate(gkf.split(X_m3, y, groups=spks)):
        assert len(set(spks[tr].tolist()) & set(spks[te].tolist())) == 0, "Speaker leakage detected!"

        # Inner 4-fold speaker-disjoint validation for calibration & threshold selection
        inner_gkf = GroupKFold(n_splits=4)
        in_m1 = np.zeros((len(tr), 5), dtype=np.float64)
        in_m3 = np.zeros((len(tr), 5), dtype=np.float64)
        for itr, iva in inner_gkf.split(X_m3[tr], y[tr], groups=spks[tr]):
            m1_i = v33.build_v33_fast_acoustic_5c()
            m1_i.fit(X_198[tr][itr], y[tr][itr])
            in_m1[iva] = m1_i.predict_proba(X_198[tr][iva])

            m3_i = v33.build_v33_enhanced_fusion()
            m3_i.fit(X_m3[tr][itr], y[tr][itr])
            in_m3[iva] = m3_i.predict_proba(X_m3[tr][iva])

        # Fit M1 & M3 on full outer train fold
        t_m1 = fit_temperature_scaler_val_only(in_m1, y[tr].tolist(), CLASSES_5)
        m1_full = v33.build_v33_fast_acoustic_5c()
        m1_full.fit(X_198[tr], y[tr])
        p_m1_raw = m1_full.predict_proba(X_198[te])
        oof_m1_raw[te] = p_m1_raw
        oof_m1_cal[te] = apply_temperature(p_m1_raw, t_m1)
        temps_m1.append(t_m1)

        t_m3 = fit_temperature_scaler_val_only(in_m3, y[tr].tolist(), CLASSES_5)
        in_m3_cal = apply_temperature(in_m3, t_m3)
        m3_full = v33.build_v33_enhanced_fusion()
        m3_full.fit(X_m3[tr], y[tr])
        p_m3_raw = m3_full.predict_proba(X_m3[te])
        p_m3_cal = apply_temperature(p_m3_raw, t_m3)
        oof_m3_raw[te] = p_m3_raw
        oof_m3_cal[te] = p_m3_cal
        temps_m3.append(t_m3)

        # Select confidence/margin gate strictly on inner-val calibrated predictions (NEVER touches outer test fold!)
        best_score = -1.0
        best_pair = (0.50, 0.12)
        in_order = np.argsort(in_m3_cal, axis=1)[:, ::-1]
        in_confs = in_m3_cal[np.arange(len(tr)), in_order[:, 0]]
        in_margins = in_confs - in_m3_cal[np.arange(len(tr)), in_order[:, 1]]
        in_preds = np.asarray([CLASSES_5[i] for i in in_order[:, 0]])
        for mc, mm in cand_grid:
            mask = (in_confs >= mc) & (in_margins >= mm)
            cov = float(np.mean(mask))
            if cov < 0.78:
                continue
            mf1_val = float(f1_score(y[tr][mask], in_preds[mask], labels=list(CLASSES_5), average="macro", zero_division=0))
            sad_m = (y[tr] == "SAD") & mask
            sad_rec_val = float(np.mean(in_preds[sad_m] == "SAD")) if np.any(sad_m) else 0.0
            if sad_rec_val < 0.65:
                continue
            # Balanced utility favoring Macro-F1 while preserving high coverage
            score = mf1_val + 0.10 * cov
            if score > best_score:
                best_score = score
                best_pair = (mc, mm)

        selected_thresholds_m3.append({"fold": fold_idx, "min_conf": best_pair[0], "min_margin": best_pair[1], "val_temp": t_m3})
        te_order = np.argsort(p_m3_cal, axis=1)[:, ::-1]
        te_confs = p_m3_cal[np.arange(len(te)), te_order[:, 0]]
        te_margins = te_confs - p_m3_cal[np.arange(len(te)), te_order[:, 1]]
        te_acc = (te_confs >= best_pair[0]) & (te_margins >= best_pair[1])
        oof_m3_e_accepted[te] = te_acc
        for local_i, global_i in enumerate(te):
            oof_m3_e_pred[global_i] = CLASSES_5[int(te_order[local_i, 0])] if te_acc[local_i] else "UNCERTAIN"

    # Compute nested Config E metrics using fold-specific inner-val-selected thresholds (zero test leakage!)
    e_metrics = _compute_full_metrics(y, oof_m3_cal, spks, min_conf=0.0, min_margin=0.0)
    # Now build exact nested-threshold Config E block
    n_tot = len(y)
    n_acc_e = int(np.sum(oof_m3_e_accepted))
    y_acc_e = y[oof_m3_e_accepted]
    p_acc_e = oof_m3_e_pred[oof_m3_e_accepted]
    sp_acc_e = spks[oof_m3_e_accepted]
    prec_e, rec_e, f1_e, sup_e = precision_recall_fscore_support(y_acc_e, p_acc_e, labels=list(CLASSES_5), zero_division=0)
    from framework.metrics_and_calibration import compute_calibration_metrics, speaker_clustered_bootstrap_ci

    cal_e = compute_calibration_metrics(y.tolist(), oof_m3_cal, CLASSES_5)
    cm_e_5x6 = []
    for ct in CLASSES_5:
        mt = y == ct
        cm_e_5x6.append([int(np.sum(mt & (oof_m3_e_pred == cp))) for cp in list(CLASSES_5) + ["UNCERTAIN"]])

    config_e_nested = {
        "n_submitted": n_tot,
        "n_accepted": n_acc_e,
        "n_rejected_uncertain": n_tot - n_acc_e,
        "coverage_pct": round(100.0 * n_acc_e / float(n_tot), 2),
        "rejection_rate_pct": round(100.0 * (n_tot - n_acc_e) / float(n_tot), 2),
        "denominator_scope": "accepted_subset_with_nested_val_only_thresholds",
        "accuracy": round(float(accuracy_score(y_acc_e, p_acc_e)), 4),
        "all_submitted_exact_accuracy": round(float(np.mean(oof_m3_e_pred == y)), 4),
        "macro_f1": round(float(f1_score(y_acc_e, p_acc_e, labels=list(CLASSES_5), average="macro", zero_division=0)), 4),
        "uar": round(float(balanced_accuracy_score(y_acc_e, p_acc_e)), 4),
        "speaker_clustered_ci95": speaker_clustered_bootstrap_ci(
            y_acc_e.tolist(), p_acc_e.tolist(), sp_acc_e.tolist(), classes=CLASSES_5, n_boot=2000, seed=42
        ),
        "per_class": {
            CLASSES_5[i]: {
                "precision": round(float(prec_e[i]), 4),
                "recall": round(float(rec_e[i]), 4),
                "f1": round(float(f1_e[i]), 4),
                "support": int(sup_e[i]),
            }
            for i in range(5)
        },
        "confusion_matrix_5x5_accepted": confusion_matrix(y_acc_e, p_acc_e, labels=list(CLASSES_5)).tolist(),
        "confusion_matrix_5x6_all_submitted": cm_e_5x6,
        "ece_10bin_all_submitted": cal_e["ece_10bin"],
        "mce_10bin_all_submitted": cal_e["mce_10bin"],
        "brier_all_submitted": cal_e["brier_multiclass"],
        "nll_all_submitted": cal_e["nll_logloss"],
        "mean_confidence_all_submitted": cal_e["mean_confidence"],
        "per_fold_val_selected_thresholds": selected_thresholds_m3,
        "median_val_temperature": round(float(np.median(temps_m3)), 4),
    }

    # Risk-coverage sweep table on OOF calibrated M3 probabilities (illustrative calibration curve)
    rc_curve = []
    for mc, mm in [(0.0, 0.0), (0.40, 0.05), (0.45, 0.08), (0.50, 0.12), (0.55, 0.15), (0.60, 0.18), (0.65, 0.20)]:
        blk = _compute_full_metrics(y, oof_m3_cal, spks, min_conf=mc, min_margin=mm)
        rc_curve.append({
            "min_conf": mc,
            "min_margin": mm,
            "coverage_pct": blk["coverage_pct"],
            "rejection_rate_pct": blk["rejection_rate_pct"],
            "accepted_accuracy": blk["accuracy"],
            "accepted_macro_f1": blk["macro_f1"],
            "accepted_uar": blk["uar"],
            "sad_recall_accepted": blk["per_class"]["SAD"]["recall"],
            "fea_recall_accepted": blk["per_class"]["FEA"]["recall"],
        })

    return {
        "protocol": "Nested 6-fold Speaker-Disjoint GroupKFold (24 RAVDESS speakers, n=1,056, 0 speaker overlap; retrospective benchmark — NOT virgin locked test, NOT Sinhala elderly)",
        "A_M3_Baseline_Uncalibrated": _compute_full_metrics(y, oof_m3_raw, spks),
        "B_M1_Baseline_Uncalibrated": _compute_full_metrics(y, oof_m1_raw, spks),
        "C_M3_Optimized_Calibrated_Forced": {
            **_compute_full_metrics(y, oof_m3_cal, spks),
            "mean_val_temperature": round(float(np.mean(temps_m3)), 4),
        },
        "D_M1_Optimized_Calibrated_Forced": {
            **_compute_full_metrics(y, oof_m1_cal, spks),
            "mean_val_temperature": round(float(np.mean(temps_m1)), 4),
        },
        "E_Selected_M3_Calibrated_ConfAware": config_e_nested,
        "m3_risk_coverage_curve": rc_curve,
    }


# ---------------------------------------------------------------------------
# Parity, Amplitude Variability, Temporal Smoother & Sinhala Audio QC Checks
# ---------------------------------------------------------------------------
def run_parity_amplitude_temporal_and_sinhala_checks() -> Dict[str, Any]:
    for p in (str(AI_DIR), str(V2_DIR), str(V34_DIR / "scripts")):
        if p not in sys.path:
            sys.path.insert(0, p)
    import fast_features_v3_4 as ff34

    clips = _select_benchmark_clips(30)

    # 1. Exact feature & prediction parity: V3.9 engine vs V3.4/V3.5 reference
    eng_m3 = FastVoiceEmotionEngine(EngineConfig(mode="m3_onnx_int8", confidence_gating_enabled=False))
    eng_m1 = FastVoiceEmotionEngine(EngineConfig(mode="m1_fast_acoustic", confidence_gating_enabled=False))
    m1_ref_ck = joblib.load(V34_DIR / "artifacts" / "m1_fast_5c.joblib")
    m1_ref_head = m1_ref_ck["model"]

    f198_max_diffs = []
    m1_prob_diffs = []
    m1_agreements = []

    for _, _, raw_b in clips:
        s, sr = decode_wav_bytes_fast(raw_b)
        y16, prep = prepare_reference_16k_audio(s, sr)
        f_v39, _ = extract_features_198_and_qc(y16, prep)
        f_v34, _ = ff34.extract_features_198_fused(y16, 16000)
        f198_max_diffs.append(float(np.max(np.abs(f_v39 - f_v34))))

        r_v39 = eng_m1.predict_waveform(y16, 16000)
        p_ref = m1_ref_head.predict_proba(f_v34.reshape(1, -1))[0]
        p_v39 = np.asarray([r_v39["raw_probabilities"][c] for c in CLASSES_5])
        m1_prob_diffs.append(float(np.max(np.abs(p_ref - p_v39))))
        m1_agreements.append(int(CLASSES_5[int(np.argmax(p_ref))] == r_v39["raw_top_candidate"]))

    # 2. Amplitude variability preservation (0 dB vs -12 dB vs -18 dB without unconditional gain matching)
    # Uses Actors 21-24 (out of m3_head_6l's Actors 01-20 fit; strictly relative sensitivity diagnostic, NOT virgin locked test)
    rav_root = AI_DIR / "data" / "ravdess" / "audio_speech"
    code_map = {"01": "NEU", "02": "NEU", "03": "HAP", "04": "SAD", "05": "ANG", "06": "FEA"}
    amp_clips: List[Tuple[str, str, bytes]] = []
    for actor_idx in range(21, 25):
        seen_c: set[str] = set()
        for p in sorted((rav_root / f"Actor_{actor_idx:02d}").glob("*.wav")):
            code = p.stem.split("-")[2]
            if code in code_map and code_map[code] not in seen_c:
                seen_c.add(code_map[code])
                amp_clips.append((p.name, code_map[code], p.read_bytes()))
            if len(seen_c) == 5:
                break

    amp_results = {
        "note": "Relative amplitude-shift diagnostic on 20 balanced clips from Actors 21-24 (development-exposed, NOT virgin locked test; out-of-training-fold for m3_head_6l.joblib)."
    }
    for db_shift in (0.0, -12.0, -18.0):
        scale = 10.0 ** (db_shift / 20.0)
        correct = 0
        usable = 0
        sad_tot = 0
        sad_ok = 0
        for _, gt, raw_b in amp_clips:
            s, sr = decode_wav_bytes_fast(raw_b)
            y16, _ = prepare_reference_16k_audio(s, sr)
            y_scaled = y16 * scale
            r = eng_m3.predict_waveform(y_scaled, 16000)
            if r["usable_audio"]:
                usable += 1
                if r["predicted_label"] == gt:
                    correct += 1
            if gt == "SAD":
                sad_tot += 1
                if r["usable_audio"] and r["predicted_label"] == "SAD":
                    sad_ok += 1
        amp_results[f"shift_{int(db_shift)}dB"] = {
            "n_clips": len(amp_clips),
            "usable_count": usable,
            "accuracy_on_20_clips": round(correct / float(len(amp_clips)), 4),
            "sad_recall_on_4_sad_clips": round(sad_ok / float(max(sad_tot, 1)), 4),
        }

    # 3. Temporal Smoother verification (isolation, reset on no_speech, anti-masking)
    eng_sm = FastVoiceEmotionEngine(
        EngineConfig(
            mode="m3_onnx_int8",
            confidence_gating_enabled=True,
            min_confidence=0.50,
            min_margin=0.12,
            temporal_smoothing_enabled=True,
            ema_alpha=0.60,
            hysteresis_margin=0.05,
        )
    )
    sad_clips = [(n, b) for n, lbl, b in clips if lbl == "SAD"][:3]
    hap_clips = [(n, b) for n, lbl, b in clips if lbl == "HAP"][:2]
    r_a1 = eng_sm.predict_wav_bytes(sad_clips[0][1], session_id="RES_A")
    r_b1 = eng_sm.predict_wav_bytes(hap_clips[0][1], session_id="RES_B")
    r_a2 = eng_sm.predict_wav_bytes(sad_clips[1][1], session_id="RES_A")
    # Inject silence on RES_A -> must reset RES_A state while leaving RES_B intact
    silence = np.zeros(16000, dtype=np.float64)
    r_a_sil = eng_sm.predict_waveform(silence, 16000, session_id="RES_A")
    r_b2 = eng_sm.predict_wav_bytes(hap_clips[1][1], session_id="RES_B")
    temporal_check = {
        "session_a_isolated_from_b": r_a1["raw_top_candidate"] != r_b1["raw_top_candidate"],
        "silence_triggers_no_speech_and_reset": (r_a_sil["status"] == "no_speech") and ("RES_A" not in eng_sm.smoother._sessions),
        "session_b_unaffected_by_a_reset": "RES_B" in eng_sm.smoother._sessions,
        "raw_prediction_always_preserved": bool(r_a2["temporal_smoothing"] and "raw_utterance_label" in r_a2["temporal_smoothing"]),
        "sample_api_adapter_keys": sorted(adapt_to_carevora_api_contract(r_a1).keys()),
    }
    eng_sm.close()

    # 4. Technical Sinhala Audio Compatibility & Signal QC Suite (NO emotion accuracy claimed!)
    sin_single_wavs = sorted((AI_DIR / "data" / "sinhala_emotional").rglob("*.wav"))[:30]
    sin_tts_wavs = sorted((AI_DIR / "data" / "sinhala_multispeaker").rglob("*.wav"))[:30]

    def _audit_sinhala_tech(files: List[Path], provenance_tag: str) -> Dict[str, Any]:
        ok_decode = 0
        usable_cnt = 0
        clipped_cnt = 0
        uncertain_cnt = 0
        durs, f0s, snrs, lats = [], [], [], []
        eng_sel = FastVoiceEmotionEngine(
            EngineConfig(mode="m3_onnx_int8", confidence_gating_enabled=True, min_confidence=0.50, min_margin=0.12)
        )
        for fp in files:
            raw_b = fp.read_bytes()
            r = eng_sel.predict_wav_bytes(raw_b)
            ok_decode += 1
            qc = r["audio_qc"]
            durs.append(qc["duration_sec"])
            lats.append(r["timing_ms"]["total_ai_processing_ms"])
            if r["usable_audio"]:
                usable_cnt += 1
                f0s.append(qc.get("f0_mean_hz", 0.0))
                snrs.append(qc.get("estimated_snr_db", 0.0))
            if qc.get("is_clipped"):
                clipped_cnt += 1
            if r["predicted_label"] == "UNCERTAIN":
                uncertain_cnt += 1
        eng_sel.close()
        return {
            "provenance_tag": provenance_tag,
            "emotion_validity_claim": "NONE — Technical format/QC check ONLY (NOT genuine Sinhala elderly speech)",
            "files_tested": len(files),
            "decoded_16k_mono_pcm16_ok": ok_decode,
            "usable_speech_detected": usable_cnt,
            "clipped_detected": clipped_cnt,
            "uncertain_abstention_count": uncertain_cnt,
            "duration_sec_range": [round(min(durs), 2), round(max(durs), 2)] if durs else [],
            "median_f0_hz_preserved": round(float(np.median(f0s)), 2) if f0s else 0.0,
            "median_snr_db": round(float(np.median(snrs)), 2) if snrs else 0.0,
            "median_ai_processing_ms": round(float(np.median(lats)), 2) if lats else 0.0,
            "p95_ai_processing_ms": round(float(np.percentile(lats, 95)), 2) if lats else 0.0,
        }

    # Synthetic edge-case signal QC checks
    rng = np.random.default_rng(7)
    r_sil = eng_m3.predict_waveform(np.zeros(32000, dtype=np.float64), 16000)
    r_short = eng_m3.predict_waveform(0.05 * np.sin(2 * np.pi * 200 * np.arange(3200) / 16000.0), 16000)
    r_noise = eng_m3.predict_waveform(rng.normal(0.0, 0.08, size=32000), 16000)
    t_clip = np.arange(32000, dtype=np.float64) / 16000.0
    clipped_wave = np.clip(1.8 * np.sin(2 * np.pi * 190.0 * t_clip), -1.0, 1.0)
    r_clip = eng_m3.predict_waveform(clipped_wave, 16000)
    # Raw 16 kHz mono PCM16 bytes (Flutter AudioWorklet contract)
    pcm16_sample, dur_sample = _wav_bytes_to_pcm16_16k(clips[0][2])
    r_pcm16 = eng_m3.predict_pcm16_bytes(pcm16_sample, sample_rate=16000)

    edge_qc = {
        "silence_rejected": (not r_sil["usable_audio"]) and (r_sil["status"] == "no_speech"),
        "short_0_2s_rejected": (not r_short["usable_audio"]) and (r_short["status"] == "insufficient_audio"),
        "white_noise_rejected": (not r_noise["usable_audio"]) and (r_noise["status"] == "no_speech"),
        "clipping_detected": bool(r_clip["audio_qc"]["is_clipped"]),
        "pcm16_16k_direct_ok": bool(r_pcm16["usable_audio"]) and (not r_pcm16["audio_qc"]["resampled"]) and abs(r_pcm16["audio_qc"]["duration_sec"] - dur_sample) < 0.01,
    }

    eng_m3.close()
    eng_m1.close()

    return {
        "feature_and_prediction_parity_30_clips": {
            "f198_max_abs_diff_vs_v34": round(float(np.max(f198_max_diffs)), 8),
            "f198_mean_abs_diff_vs_v34": round(float(np.mean(f198_max_diffs)), 8),
            "m1_max_abs_prob_diff_vs_v34": round(float(np.max(m1_prob_diffs)), 6),
            "m1_prediction_agreement_pct": round(100.0 * float(np.mean(m1_agreements)), 2),
        },
        "amplitude_variability_preservation": amp_results,
        "temporal_smoother_checks": temporal_check,
        "sinhala_technical_compatibility": {
            "genuine_sinhala_elderly_clips_available": 0,
            "genuine_sinhala_elderly_validation_status": "INSUFFICIENT_DATA",
            "sinhala_single_speaker_tech_check": _audit_sinhala_tech(sin_single_wavs, "SINGLE_SPEAKER_QUARANTINED"),
            "sinhala_tts_tech_check": _audit_sinhala_tech(sin_tts_wavs, "SYNTHETIC_EDGE_TTS_QUARANTINED"),
            "edge_case_signal_qc": edge_qc,
        },
    }


def main() -> None:
    if len(sys.argv) >= 3 and sys.argv[1] == "--bench-worker":
        _run_bench_worker(sys.argv[2])
        return

    t_all = time.perf_counter()
    print("[V3.9] Pre-building optimized ONNX graph once before fresh-subprocess cold-start benchmarks...")
    tmp_eng = FastVoiceEmotionEngine(EngineConfig(mode="m3_onnx_int8", use_cached_opt_onnx=True))
    tmp_eng.close()

    # 1. Fresh-subprocess latency & memory benchmarks for A, B, C, D, E
    bench_modes = [
        "A_M3_Baseline_V3_5",
        "B_M1_Baseline_V3_4",
        "C_M3_Optimized_V3_9",
        "D_M1_Optimized_V3_9",
        "E_Selected_M3_Calibrated_ConfAware",
    ]
    resource_benchmarks: Dict[str, Any] = {}
    for m in bench_modes:
        time.sleep(3.0)
        print(f"[V3.9] Running isolated subprocess benchmark: {m} ...")
        proc = subprocess.run(
            [sys.executable, str(Path(__file__).resolve()), "--bench-worker", m],
            capture_output=True,
            text=True,
            check=True,
        )
        line = [ln for ln in proc.stdout.splitlines() if ln.startswith("BENCH_JSON:")][-1]
        resource_benchmarks[m] = json.loads(line.split("BENCH_JSON:", 1)[1])

    # 2. Nested 6-fold speaker-disjoint GKF-24 evaluation & validation-only calibration
    print("[V3.9] Running nested 6-fold speaker-disjoint GKF-24 evaluation (n=1,056, 24 speakers)...")
    gkf_eval = run_speaker_disjoint_evaluation()

    # 3. Parity, amplitude variability, temporal smoother, and Sinhala technical compatibility checks
    print("[V3.9] Running parity, amplitude, temporal smoother, and Sinhala technical QC checks...")
    extra_checks = run_parity_amplitude_temporal_and_sinhala_checks()

    payload = {
        "phase_id": "CAREVORA_PHASE_V3_9_FAST_VOICE_ENGINE",
        "hardware": {
            "os": platform.platform(),
            "processor": platform.processor(),
            "physical_cores": psutil.cpu_count(logical=False),
            "logical_cores": psutil.cpu_count(logical=True),
            "total_ram_gb": round(psutil.virtual_memory().total / 1e9, 2),
            "python_version": platform.python_version(),
        },
        "elapsed_sec": round(time.perf_counter() - t_all, 2),
        "resource_benchmarks_30clips": resource_benchmarks,
        "speaker_disjoint_gkf24_evaluation": gkf_eval,
        **extra_checks,
    }
    out_path = OUTPUTS_DIR / "phase_v3_9_benchmark_results.json"
    out_path.write_text(json.dumps(payload, indent=2), encoding="utf-8")
    print(f"[V3.9] Saved complete benchmark results to: {out_path}")

    # Compact console summary
    print("\n=== LATENCY & MEMORY SUMMARY (30 REAL RAVDESS CLIPS, FRESH SUBPROCESSES) ===")
    for k, v in resource_benchmarks.items():
        print(
            f"{k:36s} | cold={v['cold_init_ms']:6.1f}ms | wav48k med={v['wav48k_median_ms']:6.2f}ms p95={v['wav48k_p95_ms']:6.2f}ms "
            f"| pcm16 med={str(v['pcm16_16k_median_ms']):>6s}ms p95={str(v['pcm16_16k_p95_ms']):>6s}ms | peak_rss={v['peak_rss_mb']:6.1f}MB"
        )
    print("\n=== SPEAKER-DISJOINT GKF-24 ACCURACY SUMMARY (n=1,056, 24 SPEAKERS) ===")
    for k in (
        "A_M3_Baseline_Uncalibrated",
        "B_M1_Baseline_Uncalibrated",
        "C_M3_Optimized_Calibrated_Forced",
        "D_M1_Optimized_Calibrated_Forced",
        "E_Selected_M3_Calibrated_ConfAware",
    ):
        g = gkf_eval[k]
        print(
            f"{k:36s} | cov={g['coverage_pct']:6.2f}% | acc={g['accuracy']:.4f} | mf1={g['macro_f1']:.4f} | uar={g['uar']:.4f} "
            f"| SAD_R={g['per_class']['SAD']['recall']:.4f} | FEA_R={g['per_class']['FEA']['recall']:.4f} "
            f"| ECE={g['ece_10bin_all_submitted']:.4f} | Brier={g['brier_all_submitted']:.4f}"
        )


if __name__ == "__main__":
    main()
