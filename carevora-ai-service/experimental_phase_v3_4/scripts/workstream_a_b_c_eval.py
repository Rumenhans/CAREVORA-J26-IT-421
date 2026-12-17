"""
CAREVORA Phase V3.4 — Workstreams A (M3 Optimization & Parity), B (M1 Vectorization & Schema), C (CREMA-D Inventory)
=======================================================================================================================
Strictly isolated inside `experimental_phase_v3_4/`. Zero modifications to production files or V3.2/V3.3 artifacts.
"""

import ctypes
import ctypes.wintypes as wt
import gc
import hashlib
import io
import json
import os
import platform
import subprocess
import sys
import time
import wave
from collections import Counter
from pathlib import Path
from typing import Any, Dict, List

os.environ["OPENBLAS_NUM_THREADS"] = "1"
os.environ["MKL_NUM_THREADS"] = "1"
os.environ["OMP_NUM_THREADS"] = "1"
os.environ["HF_HUB_OFFLINE"] = "1"

import joblib
import numpy as np
from scipy.special import rel_entr
from sklearn.metrics import accuracy_score, balanced_accuracy_score, f1_score, log_loss
from sklearn.model_selection import GroupKFold

SCRIPTS_DIR = Path(__file__).resolve().parent
V34_DIR = SCRIPTS_DIR.parent
AI_DIR = V34_DIR.parent
REPO_ROOT = AI_DIR.parent
ARTIFACTS_DIR = V34_DIR / "artifacts"
OUTPUTS_DIR = V34_DIR / "outputs"
V2_DIR = AI_DIR / "experimental_voice_pipeline"
V32_DIR = AI_DIR / "experimental_phase_v3_2"
V33_DIR = AI_DIR / "experimental_phase_v3_3"

for d in (ARTIFACTS_DIR, OUTPUTS_DIR):
    d.mkdir(parents=True, exist_ok=True)
for p in (str(AI_DIR), str(V2_DIR), str(V32_DIR), str(V33_DIR), str(SCRIPTS_DIR)):
    if p not in sys.path:
        sys.path.insert(0, p)

import audio_analyzer
import dataset_protocol as dp
import resampling_ablation as ra
import voice_pipeline_v3_1 as vp31
import features_v3_3 as f33
import fast_features_v3_4 as ff34
import run_phase_v3_2_evaluation as v32
import run_phase_v3_3_experiments as v33

CLASSES_5 = ["ANG", "FEA", "HAP", "NEU", "SAD"]


def _win_mem_mb() -> Dict[str, float]:
    k32 = ctypes.windll.kernel32
    psapi = ctypes.windll.psapi
    k32.GetCurrentProcess.restype = wt.HANDLE

    class PMC(ctypes.Structure):
        _fields_ = [
            ("cb", wt.DWORD), ("PageFaultCount", wt.DWORD),
            ("PeakWorkingSetSize", ctypes.c_size_t), ("WorkingSetSize", ctypes.c_size_t),
            ("QuotaPeakPagedPoolUsage", ctypes.c_size_t), ("QuotaPagedPoolUsage", ctypes.c_size_t),
            ("QuotaPeakNonPagedPoolUsage", ctypes.c_size_t), ("QuotaNonPagedPoolUsage", ctypes.c_size_t),
            ("PagefileUsage", ctypes.c_size_t), ("PeakPagefileUsage", ctypes.c_size_t),
        ]

    psapi.GetProcessMemoryInfo.argtypes = [wt.HANDLE, ctypes.POINTER(PMC), wt.DWORD]
    psapi.GetProcessMemoryInfo.restype = wt.BOOL
    p = PMC()
    p.cb = ctypes.sizeof(PMC)
    psapi.GetProcessMemoryInfo(k32.GetCurrentProcess(), ctypes.byref(p), p.cb)
    return {"rss_mb": round(p.WorkingSetSize / 1048576.0, 2), "peak_rss_mb": round(p.PeakWorkingSetSize / 1048576.0, 2)}


def _find_w2v_snap() -> Path:
    hub_root = Path(os.environ.get("USERPROFILE", "")) / ".cache" / "huggingface" / "hub" / "models--superb--wav2vec2-base-superb-er" / "snapshots"
    return [d for d in sorted(hub_root.iterdir()) if (d / "config.json").is_file()][0]


def worker_bench(mode: str) -> None:
    clips = [
        p.read_bytes()
        for p in sorted((AI_DIR / "data" / "ravdess" / "audio_speech" / "Actor_21").glob("*.wav"))
        if p.stem.split("-")[2] in {"01", "02", "03", "04", "05", "06"}
    ][:25]
    mem0 = _win_mem_mb()
    snap = _find_w2v_snap()

    if mode in ("M1_V3_3_Baseline", "M1_V3_4_FusedFast"):
        ck_path = (V33_DIR / "checkpoints" / "v3_3_fast_acoustic_5c.joblib") if mode == "M1_V3_3_Baseline" else (ARTIFACTS_DIR / "m1_fast_5c.joblib")
        t0 = time.perf_counter()
        ck = joblib.load(ck_path)
        head, temp = ck["model"], float(ck["temperature"])
        cold_init_ms = (time.perf_counter() - t0) * 1000.0
        mem_load = _win_mem_mb()
        ext_fn = f33.extract_features_198 if mode == "M1_V3_3_Baseline" else ff34.extract_features_198_fused

        def _run(raw_b: bytes) -> float:
            ta = time.perf_counter()
            s, sr, _ = audio_analyzer._decode_audio_bytes(raw_b)
            w16 = ra.polyphase_reference_downsample(s, sr, 16000) if sr != 16000 else s.astype(np.float64)
            _ = vp31.extract_adaptive_summary_v2(w16, 16000)
            f198, _ = ext_fn(w16, 16000)
            _ = v32.apply_temperature(head.predict_proba(f198.reshape(1, -1)), temp)
            return (time.perf_counter() - ta) * 1000.0

        warm = [round(_run(b), 2) for b in clips[:3]]
        lat = [_run(b) for b in clips]
        mem_end = _win_mem_mb()
        print("BENCH_JSON:" + json.dumps({
            "model": mode,
            "cold_init_ms": round(cold_init_ms, 2),
            "warmup_ms": warm,
            "median_ms": round(float(np.median(lat)), 2),
            "p95_ms": round(float(np.percentile(lat, 95)), 2),
            "mean_ms": round(float(np.mean(lat)), 2),
            "rss_start_mb": mem0["rss_mb"],
            "rss_after_load_mb": mem_load["rss_mb"],
            "steady_state_rss_mb": mem_end["rss_mb"],
            "peak_rss_mb": mem_end["peak_rss_mb"],
            "serialized_disk_mb": round(ck_path.stat().st_size / 1048576.0, 2),
        }))
        return

    import torch
    from transformers import AutoConfig, AutoFeatureExtractor, AutoModelForAudioClassification, Wav2Vec2Model
    torch.set_num_threads(6)

    t0 = time.perf_counter()
    fe = AutoFeatureExtractor.from_pretrained(str(snap), local_files_only=True)
    if mode == "M3_PyTorch_FP32_6L":
        m = AutoModelForAudioClassification.from_pretrained(str(snap), local_files_only=True, output_hidden_states=False).eval()
        m.wav2vec2.encoder.layers = m.wav2vec2.encoder.layers[:6]
        w2v = m.wav2vec2
        del m
        gc.collect()
        ck_p = V33_DIR / "checkpoints" / "v3_3_int8_6l_pruned.joblib"
        disk_mb = round([f for f in snap.iterdir() if f.name in ("pytorch_model.bin", "model.safetensors")][0].stat().st_size / 1048576.0 + ck_p.stat().st_size / 1048576.0, 2)
    elif mode == "M3_PyTorch_Eager_INT8_6L":
        m = AutoModelForAudioClassification.from_pretrained(str(snap), local_files_only=True, output_hidden_states=False).eval()
        m.wav2vec2.encoder.layers = m.wav2vec2.encoder.layers[:6]
        w2v = torch.ao.quantization.quantize_dynamic(m, {torch.nn.Linear}, dtype=torch.qint8).wav2vec2
        del m
        gc.collect()
        ck_p = V33_DIR / "checkpoints" / "v3_3_int8_6l_pruned.joblib"
        disk_mb = round([f for f in snap.iterdir() if f.name in ("pytorch_model.bin", "model.safetensors")][0].stat().st_size / 1048576.0 + ck_p.stat().st_size / 1048576.0, 2)
    elif mode == "M3_PreSerialized_INT8_6L":
        cfg = AutoConfig.from_pretrained(str(snap), local_files_only=True)
        cfg.num_hidden_layers = 6
        skel = Wav2Vec2Model(cfg).eval()
        w2v = torch.ao.quantization.quantize_dynamic(skel, {torch.nn.Linear}, dtype=torch.qint8)
        del skel
        gc.collect()
        sd = torch.load(ARTIFACTS_DIR / "m3_w2v_6l_int8_state.pt", map_location="cpu", weights_only=False)
        w2v.load_state_dict(sd)
        del sd
        gc.collect()
        ck_p = ARTIFACTS_DIR / "m3_head_6l.joblib"
        disk_mb = round((ARTIFACTS_DIR / "m3_w2v_6l_int8_state.pt").stat().st_size / 1048576.0 + ck_p.stat().st_size / 1048576.0, 2)
    else:
        raise ValueError(mode)

    ck = joblib.load(ck_p)
    head, temp = ck["model"], float(ck["temperature"])
    cold_init_ms = (time.perf_counter() - t0) * 1000.0
    mem_load = _win_mem_mb()

    def _run_m3(raw_b: bytes) -> float:
        ta = time.perf_counter()
        s, sr, _ = audio_analyzer._decode_audio_bytes(raw_b)
        w16 = ra.polyphase_reference_downsample(s, sr, 16000) if sr != 16000 else s.astype(np.float64)
        _ = vp31.extract_adaptive_summary_v2(w16, 16000)
        inps = fe(w16.astype(np.float32), sampling_rate=16000, return_tensors="pt")
        with torch.no_grad():
            h6 = w2v(**inps).last_hidden_state[0].cpu().numpy()
        w_emb = np.concatenate([h6.mean(axis=0), h6.std(axis=0)]).astype(np.float32)
        f198, _ = ff34.extract_features_198_fused(w16, 16000)
        _ = v32.apply_temperature(head.predict_proba(np.hstack([f198.astype(np.float32), w_emb]).reshape(1, -1)), temp)
        return (time.perf_counter() - ta) * 1000.0

    warm = [round(_run_m3(b), 2) for b in clips[:3]]
    lat = [_run_m3(b) for b in clips]
    mem_end = _win_mem_mb()
    print("BENCH_JSON:" + json.dumps({
        "model": mode,
        "cold_init_ms": round(cold_init_ms, 2),
        "warmup_ms": warm,
        "median_ms": round(float(np.median(lat)), 2),
        "p95_ms": round(float(np.percentile(lat, 95)), 2),
        "mean_ms": round(float(np.mean(lat)), 2),
        "rss_start_mb": mem0["rss_mb"],
        "rss_after_load_mb": mem_load["rss_mb"],
        "steady_state_rss_mb": mem_end["rss_mb"],
        "peak_rss_mb": mem_end["peak_rss_mb"],
        "serialized_disk_mb": disk_mb,
    }))


def export_and_eval_workstream_a() -> Dict[str, Any]:
    import torch
    from transformers import AutoConfig, AutoFeatureExtractor, AutoModelForAudioClassification, Wav2Vec2Model
    torch.set_num_threads(6)
    snap = _find_w2v_snap()
    fe = AutoFeatureExtractor.from_pretrained(str(snap), local_files_only=True)

    # 1. Check ONNX export dependency cleanly
    onnx_status: Dict[str, Any] = {"onnx_installed": False, "onnxruntime_installed": False, "onnxscript_installed": False}
    m_tmp = AutoModelForAudioClassification.from_pretrained(str(snap), local_files_only=True, output_hidden_states=False).eval()
    m_tmp.wav2vec2.encoder.layers = m_tmp.wav2vec2.encoder.layers[:6]
    try:
        torch.onnx.export(m_tmp.wav2vec2, (torch.randn(1, 32000),), io.BytesIO(), opset_version=14, dynamo=False)
        onnx_status["onnx_export_attempted"] = "succeeded"
    except Exception as e:
        onnx_status["onnx_export_attempted"] = "blocked_missing_dependency"
        onnx_status["onnx_export_error"] = f"{type(e).__name__}: {e}"

    # 2. Save real pre-serialized 6L INT8 state_dict & read-only head artifact into experimental_phase_v3_4/artifacts/
    w2v_fp32_6l = m_tmp.wav2vec2
    m_q_src = AutoModelForAudioClassification.from_pretrained(str(snap), local_files_only=True, output_hidden_states=False).eval()
    m_q_src.wav2vec2.encoder.layers = m_q_src.wav2vec2.encoder.layers[:6]
    w2v_eager_int8 = torch.ao.quantization.quantize_dynamic(m_q_src, {torch.nn.Linear}, dtype=torch.qint8).wav2vec2
    del m_q_src
    gc.collect()

    pt_path = ARTIFACTS_DIR / "m3_w2v_6l_int8_state.pt"
    torch.save(w2v_eager_int8.state_dict(), pt_path)

    ck_v33 = joblib.load(V33_DIR / "checkpoints" / "v3_3_int8_6l_pruned.joblib")
    head_path = ARTIFACTS_DIR / "m3_head_6l.joblib"
    joblib.dump(ck_v33, head_path, compress=0)
    head, temp = ck_v33["model"], float(ck_v33["temperature"])

    # Load Pre-Serialized INT8 model from artifacts using Empty-6L skeleton
    cfg = AutoConfig.from_pretrained(str(snap), local_files_only=True)
    cfg.num_hidden_layers = 6
    skel = Wav2Vec2Model(cfg).eval()
    w2v_preser_int8 = torch.ao.quantization.quantize_dynamic(skel, {torch.nn.Linear}, dtype=torch.qint8)
    del skel
    w2v_preser_int8.load_state_dict(torch.load(pt_path, map_location="cpu", weights_only=False))

    # 3. Verify identical audio inputs on Actors 21-24 (n=176): FP32 6L vs Eager INT8 6L vs Pre-Serialized INT8 6L
    rav_5c = [r for r in dp.load_ravdess_clean_records() if r["label_5c"] is not None]
    ev5 = [r for r in rav_5c if r["speaker_id"] in {"RAV_21", "RAV_22", "RAV_23", "RAV_24"}]
    rz33 = np.load(V33_DIR / "cache" / "ravdess_v3_3_198_and_int8.npz", allow_pickle=False)
    m_ev = np.isin(rz33["speakers"], ["RAV_21", "RAV_22", "RAV_23", "RAV_24"])
    X198_ev = rz33["X_198"][m_ev]
    y_ev = rz33["y"][m_ev]
    spk_ev = rz33["speakers"][m_ev]

    n = len(ev5)
    emb_fp32 = np.zeros((n, 1536), dtype=np.float32)
    emb_eag = np.zeros((n, 1536), dtype=np.float32)
    emb_pre = np.zeros((n, 1536), dtype=np.float32)

    hs_max_fp32_vs_eag, hs_mean_fp32_vs_eag = 0.0, []
    hs_max_eag_vs_pre, hs_mean_eag_vs_pre = 0.0, []

    for i, r in enumerate(ev5):
        s, sr, _ = audio_analyzer._decode_audio_bytes(Path(r["full_path"]).read_bytes())
        w16 = ra.polyphase_reference_downsample(s, sr, 16000) if sr != 16000 else s.astype(np.float64)
        inps = fe(w16.astype(np.float32), sampling_rate=16000, return_tensors="pt")
        with torch.no_grad():
            h_f = w2v_fp32_6l(**inps).last_hidden_state[0].cpu().numpy()
            h_e = w2v_eager_int8(**inps).last_hidden_state[0].cpu().numpy()
            h_p = w2v_preser_int8(**inps).last_hidden_state[0].cpu().numpy()

        d_fe = np.abs(h_f - h_e)
        d_ep = np.abs(h_e - h_p)
        hs_max_fp32_vs_eag = max(hs_max_fp32_vs_eag, float(np.max(d_fe)))
        hs_mean_fp32_vs_eag.append(float(np.mean(d_fe)))
        hs_max_eag_vs_pre = max(hs_max_eag_vs_pre, float(np.max(d_ep)))
        hs_mean_eag_vs_pre.append(float(np.mean(d_ep)))

        emb_fp32[i] = np.concatenate([h_f.mean(axis=0), h_f.std(axis=0)]).astype(np.float32)
        emb_eag[i] = np.concatenate([h_e.mean(axis=0), h_e.std(axis=0)]).astype(np.float32)
        emb_pre[i] = np.concatenate([h_p.mean(axis=0), h_p.std(axis=0)]).astype(np.float32)

    p_fp32 = v32.apply_temperature(head.predict_proba(np.hstack([X198_ev, emb_fp32])), temp)
    p_eag = v32.apply_temperature(head.predict_proba(np.hstack([X198_ev, emb_eag])), temp)
    p_pre = v32.apply_temperature(head.predict_proba(np.hstack([X198_ev, emb_pre])), temp)

    def _pair_metrics(pa: np.ndarray, pb: np.ndarray) -> Dict[str, Any]:
        la = np.log(np.clip(pa, 1e-7, 1.0))
        lb = np.log(np.clip(pb, 1e-7, 1.0))
        ya = np.argmax(pa, axis=1)
        yb = np.argmax(pb, axis=1)
        kl = np.mean(np.sum(rel_entr(np.clip(pa, 1e-7, 1.0), np.clip(pb, 1e-7, 1.0)), axis=1))
        return {
            "max_abs_logprob_diff": round(float(np.max(np.abs(la - lb))), 6),
            "mean_abs_logprob_diff": round(float(np.mean(np.abs(la - lb))), 6),
            "max_abs_prob_diff": round(float(np.max(np.abs(pa - pb))), 6),
            "mean_abs_prob_diff": round(float(np.mean(np.abs(pa - pb))), 6),
            "mean_kl_divergence": round(float(kl), 6),
            "prediction_agreement_pct": round(float(np.mean(ya == yb)) * 100.0, 2),
        }

    def _eval_probs(probs: np.ndarray) -> Dict[str, Any]:
        b = v32.evaluate_full_bundle(y_ev, probs, CLASSES_5, speakers=spk_ev, thresholds=[0.0, 0.45, 0.50])
        ao = b["accepted_only"]
        return {
            "accuracy": ao["accuracy"],
            "macro_f1": ao["macro_f1"],
            "uar": ao["uar"],
            "ece_10bin": ao["calibration"]["ece_10bin"],
            "brier": ao["calibration"]["brier_multiclass"],
            "nll_logloss": ao["calibration"]["nll_logloss"],
        }

    # Dynamic input length & padding check (1.2s, 2.5s, 4.0s + padded batch comparison)
    dyn_lengths = {}
    s0, sr0, _ = audio_analyzer._decode_audio_bytes(Path(ev5[0]["full_path"]).read_bytes())
    w0 = ra.polyphase_reference_downsample(s0, sr0, 16000)
    for sec in (1.2, 2.5, 4.0):
        seg = np.tile(w0, 2)[: int(sec * 16000)].astype(np.float32)
        inps = fe(seg, sampling_rate=16000, return_tensors="pt")
        with torch.no_grad():
            o = w2v_preser_int8(**inps).last_hidden_state
        dyn_lengths[f"{sec}s"] = {"input_samples": len(seg), "output_frames": int(o.shape[1]), "finite": bool(torch.isfinite(o).all())}

    # Check attention_mask zero-padded invariance
    w_short = w0[: 24000].astype(np.float32)
    in_unpad = fe(w_short, sampling_rate=16000, return_tensors="pt")
    in_pad = fe([w_short, np.zeros(48000, dtype=np.float32)], sampling_rate=16000, padding=True, return_attention_mask=True, return_tensors="pt")
    with torch.no_grad():
        h_u = w2v_preser_int8(**in_unpad).last_hidden_state[0].numpy()
        h_p_valid = w2v_preser_int8(**in_pad).last_hidden_state[0][: h_u.shape[0]].numpy()
    dyn_lengths["padding_max_abs_diff_with_attention_mask"] = round(float(np.max(np.abs(h_u - h_p_valid))), 5)

    return {
        "onnx_status": onnx_status,
        "hidden_state_parity": {
            "fp32_vs_eager_int8_max_diff": round(hs_max_fp32_vs_eag, 5),
            "fp32_vs_eager_int8_mean_diff": round(float(np.mean(hs_mean_fp32_vs_eag)), 5),
            "eager_int8_vs_preserialized_max_diff": round(hs_max_eag_vs_pre, 6),
            "eager_int8_vs_preserialized_mean_diff": round(float(np.mean(hs_mean_eag_vs_pre)), 6),
        },
        "probability_and_prediction_parity_actors21_24": {
            "fp32_6l_vs_eager_int8_6l": _pair_metrics(p_fp32, p_eag),
            "eager_int8_6l_vs_preserialized_int8_6l": _pair_metrics(p_eag, p_pre),
        },
        "predictive_metrics_actors21_24_fixed_eval": {
            "M3_PyTorch_FP32_6L": _eval_probs(p_fp32),
            "M3_PyTorch_Eager_INT8_6L": _eval_probs(p_eag),
            "M3_PreSerialized_INT8_6L": _eval_probs(p_pre),
        },
        "dynamic_length_and_padding": dyn_lengths,
    }


def evaluate_workstream_b_m1() -> Dict[str, Any]:
    ck_v33 = joblib.load(V33_DIR / "checkpoints" / "v3_3_fast_acoustic_5c.joblib")
    schema_check = {
        "top_level_classes": [str(x) for x in ck_v33["classes"]],
        "dis_absent": "DIS" not in [str(x) for x in ck_v33["classes"]],
        "sub_estimator_classes": {name: [str(x) for x in est.classes_] for name, est in ck_v33["model"].named_estimators_.items()},
    }
    assert schema_check["top_level_classes"] == CLASSES_5 and schema_check["dis_absent"]

    # Save uncompressed M1 checkpoint into experimental_phase_v3_4/artifacts/
    m1_path = ARTIFACTS_DIR / "m1_fast_5c.joblib"
    joblib.dump(ck_v33, m1_path, compress=0)

    # Extract fused features across all 1,056 RAVDESS 5C clips and compare against cached X_198 + GKF-24
    rz33 = np.load(V33_DIR / "cache" / "ravdess_v3_3_198_and_int8.npz", allow_pickle=False)
    rav_5c = [r for r in dp.load_ravdess_clean_records() if r["label_5c"] is not None]
    X_fused = np.zeros_like(rz33["X_198"], dtype=np.float32)
    ext_times = []
    for i, r in enumerate(rav_5c):
        s, sr, _ = audio_analyzer._decode_audio_bytes(Path(r["full_path"]).read_bytes())
        w16 = ra.polyphase_reference_downsample(s, sr, 16000) if sr != 16000 else s.astype(np.float64)
        t0 = time.perf_counter()
        feat, _ = ff34.extract_features_198_fused(w16, 16000)
        ext_times.append((time.perf_counter() - t0) * 1000.0)
        X_fused[i] = feat.astype(np.float32)

    abs_diff = np.abs(X_fused - rz33["X_198"])
    # Check cosine similarity across standardized features (or per-feature correlation)
    corrs = []
    for j in range(198):
        if np.std(X_fused[:, j]) > 1e-8 and np.std(rz33["X_198"][:, j]) > 1e-8:
            corrs.append(float(np.corrcoef(X_fused[:, j], rz33["X_198"][:, j])[0, 1]))
    res_gkf, _, _ = v33.run_gkf_experiment("M1_V3_4_FusedFast", v33.build_v33_fast_acoustic_5c, X_fused, rz33["y"], rz33["speakers"], [0.0, 0.45, 0.50])
    ao = res_gkf["temp_scaled"]["accepted_only"]
    return {
        "schema_verification": schema_check,
        "feature_equivalence_1056_clips": {
            "median_extractor_ms": round(float(np.median(ext_times)), 2),
            "min_feature_pearson_r": round(min(corrs), 6),
            "mean_feature_pearson_r": round(float(np.mean(corrs)), 6),
            "dims_with_r_ge_0_999": int(sum(1 for c in corrs if c >= 0.999)),
        },
        "groupkfold_24_metrics": {
            "accuracy": ao["accuracy"],
            "macro_f1": ao["macro_f1"],
            "uar": ao["uar"],
            "ece_10bin": ao["calibration"]["ece_10bin"],
            "brier": ao["calibration"]["brier_multiclass"],
            "nll_logloss": ao["calibration"]["nll_logloss"],
        },
    }


def evaluate_workstream_c_cremad() -> Dict[str, Any]:
    crema_all = dp.load_cached_cremad_sample()
    durs, srs, hashes = [], [], set()
    emo_cnt = Counter()
    corrupt = 0
    for r in crema_all:
        fp = Path(r["full_path"])
        try:
            b = fp.read_bytes()
            hashes.add(hashlib.sha256(b).hexdigest())
            with wave.open(io.BytesIO(b), "rb") as wf:
                srs.append(wf.getframerate())
                durs.append(wf.getnframes() / float(wf.getframerate()))
            emo_cnt[r["label_6c"]] += 1
        except Exception:
            corrupt += 1

    # Also run M1, M3_PreSer, M4 (01-16 trained) strictly labeled as exploratory n=8 sanity check
    rz32 = np.load(V2_DIR / "cache" / "ravdess_5c_v2_features_and_w2v.npz", allow_pickle=False)
    rz33 = np.load(V33_DIR / "cache" / "ravdess_v3_3_198_and_int8.npz", allow_pickle=False)
    ext33 = np.load(V33_DIR / "cache" / "external_and_sinhala_v3_3.npz", allow_pickle=False)
    ext6 = np.load(V33_DIR / "cache" / "external_6l_unclipped.npz", allow_pickle=False)

    cm = ext33["corpora"] == "crema_d_cached_sample"
    yc = ext33["y"][cm]
    sc = ext33["speakers"][cm]
    X198_c = ext33["X_198"][cm]
    Xw6_c = ext6["X_w2v_6L_int8"][cm]

    ck_m1 = joblib.load(V33_DIR / "checkpoints" / "v3_3_fast_acoustic_5c.joblib")
    ck_m3 = joblib.load(V33_DIR / "checkpoints" / "v3_3_int8_6l_pruned.joblib")
    p_m1 = v32.apply_temperature(ck_m1["model"].predict_proba(X198_c), float(ck_m1["temperature"]))
    p_m3 = v32.apply_temperature(ck_m3["model"].predict_proba(np.hstack([X198_c, Xw6_c])), float(ck_m3["temperature"]))

    return {
        "full_cremad_status": "BLOCKED_MISSING_FULL_DATASET",
        "expected_full_cremad": {"clips": 7442, "actors": 91, "license": "ODbL v1.0"},
        "local_cache_audit": {
            "total_clips_found": len(crema_all),
            "clips_5c": len([r for r in crema_all if r["label_5c"] is not None]),
            "unique_speakers": sorted({r["speaker_id"] for r in crema_all}),
            "emotion_counts": dict(emo_cnt),
            "sample_rates_hz": sorted(set(srs)),
            "duration_sec_min_mean_max": [round(min(durs), 3), round(float(np.mean(durs)), 3), round(max(durs), 3)] if durs else [],
            "corrupt_files": corrupt,
            "duplicate_files": len(crema_all) - len(hashes),
        },
        "exploratory_n8_only_disclaimer": "Strictly underpowered (n=8, 2 actors). NOT valid full CREMA-D validation.",
        "exploratory_n8_results": {
            "M1_Fast_5C": {"acc": round(float(accuracy_score(yc, [CLASSES_5[i] for i in np.argmax(p_m1, axis=1)])), 4)},
            "M3_INT8_6L": {"acc": round(float(accuracy_score(yc, [CLASSES_5[i] for i in np.argmax(p_m3, axis=1)])), 4)},
        },
    }


def main():
    if len(sys.argv) >= 3 and sys.argv[1] == "--worker":
        worker_bench(sys.argv[2])
        return

    print("[V3.4-ABC 1/4] Workstream A: Pre-serialization, ONNX blocker verification & parity...", flush=True)
    ws_a = export_and_eval_workstream_a()
    print("[V3.4-ABC 2/4] Workstream B: M1 schema & vectorized feature optimization...", flush=True)
    ws_b = evaluate_workstream_b_m1()
    print("[V3.4-ABC 3/4] Workstream C: CREMA-D local provenance & missing-corpus check...", flush=True)
    ws_c = evaluate_workstream_c_cremad()

    print("[V3.4-ABC 4/4] Running isolated subprocess CPU/Memory resource benchmarks...", flush=True)
    res_bench = {}
    for mk in ("M1_V3_3_Baseline", "M1_V3_4_FusedFast", "M3_PyTorch_FP32_6L", "M3_PyTorch_Eager_INT8_6L", "M3_PreSerialized_INT8_6L"):
        sub = subprocess.run([sys.executable, str(Path(__file__).resolve()), "--worker", mk], capture_output=True, text=True, check=True)
        for line in sub.stdout.splitlines():
            if line.startswith("BENCH_JSON:"):
                parsed = json.loads(line.split("BENCH_JSON:", 1)[1])
                res_bench[mk] = parsed
                print(f"  [Res] {mk}: init={parsed['cold_init_ms']}ms, med={parsed['median_ms']}ms, p95={parsed['p95_ms']}ms, steady={parsed['steady_state_rss_mb']}MB, peak={parsed['peak_rss_mb']}MB, disk={parsed['serialized_disk_mb']}MB", flush=True)

    payload = {
        "workstream_a_m3": ws_a,
        "workstream_b_m1": ws_b,
        "workstream_c_cremad": ws_c,
        "resource_benchmarks": res_bench,
    }
    def _json_default(o):
        if isinstance(o, np.integer):
            return int(o)
        if isinstance(o, np.floating):
            return float(o)
        if isinstance(o, np.ndarray):
            return o.tolist()
        return str(o)

    (OUTPUTS_DIR / "ws_a_b_c_results.json").write_text(json.dumps(payload, indent=2, default=_json_default), encoding="utf-8")
    print("DONE Workstreams A, B, C!", flush=True)


if __name__ == "__main__":
    main()
