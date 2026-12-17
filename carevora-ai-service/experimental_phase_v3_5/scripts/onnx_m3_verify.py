"""
CAREVORA Phase V3.5 — Section B & C: M3 ONNX Export, CPU ORT INT8 Parity & Resource Benchmarking
===============================================================================================
Strictly isolated inside `experimental_phase_v3_5/`. Zero retraining, zero production edits.
Uses existing `experimental_phase_v3_4/artifacts/m3_w2v_6l_int8_state.pt` and `m3_head_6l.joblib`.
Exports 6-layer Wav2Vec2 to ONNX FP32 + dynamically quantizes MatMul/Gemm linear layers to INT8
to match PyTorch `{nn.Linear}` INT8 architecture, executes real CPU ONNX Runtime inference,
caches `Actors 01-24` ONNX INT8 embeddings for zero-leakage GKF-24 & RIR validation, and runs
fresh-subprocess RSS / latency benchmarks.
"""

import ctypes
import ctypes.wintypes as wt
import gc
import importlib
import json
import os
import platform
import subprocess
import sys
import time
from pathlib import Path
from typing import Any, Dict, List

os.environ["OPENBLAS_NUM_THREADS"] = "1"
os.environ["MKL_NUM_THREADS"] = "1"
os.environ["OMP_NUM_THREADS"] = "1"
os.environ["HF_HUB_OFFLINE"] = "1"

import joblib
import numpy as np
import psutil
from scipy.special import rel_entr
from sklearn.metrics import accuracy_score, balanced_accuracy_score, f1_score, log_loss

SCRIPTS_DIR = Path(__file__).resolve().parent
V35_DIR = SCRIPTS_DIR.parent
AI_DIR = V35_DIR.parent
REPO_ROOT = AI_DIR.parent
V34_DIR = AI_DIR / "experimental_phase_v3_4"
V33_DIR = AI_DIR / "experimental_phase_v3_3"
V32_DIR = AI_DIR / "experimental_phase_v3_2"
V2_DIR = AI_DIR / "experimental_voice_pipeline"

ARTIFACTS_DIR = V35_DIR / "artifacts"
CACHE_DIR = V35_DIR / "cache"
OUTPUTS_DIR = V35_DIR / "outputs"
for d in (ARTIFACTS_DIR, CACHE_DIR, OUTPUTS_DIR):
    d.mkdir(parents=True, exist_ok=True)

for p in (str(AI_DIR), str(V2_DIR), str(V32_DIR), str(V33_DIR), str(V34_DIR / "scripts")):
    if p not in sys.path:
        sys.path.insert(0, p)

import audio_analyzer
import dataset_protocol as dp
import resampling_ablation as ra
import voice_pipeline_v3_1 as vp31
import fast_features_v3_4 as ff34
import run_phase_v3_2_evaluation as v32

CLASSES_5 = ["ANG", "FEA", "HAP", "NEU", "SAD"]


def _mem_mb() -> Dict[str, float]:
    proc = psutil.Process(os.getpid())
    mi = proc.memory_info()
    # Also read Win32 exact PeakWorkingSetSize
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
    return {
        "rss_mb": round(mi.rss / 1048576.0, 2),
        "peak_rss_mb": round(p.PeakWorkingSetSize / 1048576.0, 2),
        "vms_mb": round(mi.vms / 1048576.0, 2),
    }


def _find_w2v_snap() -> Path:
    hub_root = Path(os.environ.get("USERPROFILE", "")) / ".cache" / "huggingface" / "hub" / "models--superb--wav2vec2-base-superb-er" / "snapshots"
    return [d for d in sorted(hub_root.iterdir()) if (d / "config.json").is_file()][0]


def _make_ort_session(model_path: Path, threads: int = 6):
    import onnxruntime as ort
    so = ort.SessionOptions()
    so.intra_op_num_threads = threads
    so.inter_op_num_threads = 1
    so.graph_optimization_level = ort.GraphOptimizationLevel.ORT_ENABLE_ALL
    return ort.InferenceSession(str(model_path), sess_options=so, providers=["CPUExecutionProvider"])


def _metrics_block(y_true: np.ndarray, probs: np.ndarray) -> Dict[str, Any]:
    yp = np.asarray([CLASSES_5[i] for i in np.argmax(probs, axis=1)])
    cal = v32.compute_calibration_details(y_true, probs, CLASSES_5)
    return {
        "accuracy": round(float(accuracy_score(y_true, yp)), 4),
        "macro_f1": round(float(f1_score(y_true, yp, labels=CLASSES_5, average="macro", zero_division=0)), 4),
        "uar": round(float(balanced_accuracy_score(y_true, yp)), 4),
        "ece_10bin": cal["ece_10bin"],
        "brier": cal["brier_multiclass"],
        "nll": cal["nll_logloss"],
        "mean_confidence": cal["mean_confidence"],
    }


def _pair_diff(name_a: str, name_b: str, emb_a: np.ndarray, emb_b: np.ndarray, p_a: np.ndarray, p_b: np.ndarray) -> Dict[str, Any]:
    lp_a = np.log(np.clip(p_a, 1e-7, 1.0))
    lp_b = np.log(np.clip(p_b, 1e-7, 1.0))
    pa = np.argmax(p_a, axis=1)
    pb = np.argmax(p_b, axis=1)
    kl = [float(np.sum(rel_entr(np.clip(p_a[i], 1e-7, 1.0), np.clip(p_b[i], 1e-7, 1.0)))) for i in range(len(p_a))]
    return {
        "pair": f"{name_a}_vs_{name_b}",
        "embedding_max_abs_diff": round(float(np.max(np.abs(emb_a - emb_b))), 6),
        "embedding_mean_abs_diff": round(float(np.mean(np.abs(emb_a - emb_b))), 6),
        "max_abs_logprob_diff": round(float(np.max(np.abs(lp_a - lp_b))), 6),
        "mean_abs_logprob_diff": round(float(np.mean(np.abs(lp_a - lp_b))), 6),
        "max_abs_prob_diff": round(float(np.max(np.abs(p_a - p_b))), 6),
        "mean_abs_prob_diff": round(float(np.mean(np.abs(p_a - p_b))), 6),
        "mean_kl_divergence": round(float(np.mean(kl)), 6),
        "prediction_agreement_pct": round(float(np.mean(pa == pb) * 100.0), 2),
        "samples": int(len(p_a)),
    }


def worker_bench(mode: str) -> None:
    clips = [
        p.read_bytes()
        for p in sorted((AI_DIR / "data" / "ravdess" / "audio_speech" / "Actor_21").glob("*.wav"))
        if p.stem.split("-")[2] in {"01", "02", "03", "04", "05", "06"}
    ][:25]
    mem0 = _mem_mb()
    snap = _find_w2v_snap()

    if mode == "M1_V3_4_FusedFast":
        ck_path = V34_DIR / "artifacts" / "m1_fast_5c.joblib"
        t0 = time.perf_counter()
        ck = joblib.load(ck_path)
        head, temp = ck["model"], float(ck["temperature"])
        cold_init_ms = (time.perf_counter() - t0) * 1000.0
        mem_load = _mem_mb()

        def _run(raw_b: bytes) -> float:
            ta = time.perf_counter()
            s, sr, _ = audio_analyzer._decode_audio_bytes(raw_b)
            w16 = ra.polyphase_reference_downsample(s, sr, 16000) if sr != 16000 else s.astype(np.float64)
            _ = vp31.extract_adaptive_summary_v2(w16, 16000)
            f198, _ = ff34.extract_features_198_fused(w16, 16000)
            _ = v32.apply_temperature(head.predict_proba(f198.reshape(1, -1)), temp)
            return (time.perf_counter() - ta) * 1000.0

        for b in clips[:3]:
            _run(b)
        lat = [_run(b) for b in clips]
        mem_end = _mem_mb()
        print("BENCH_JSON:" + json.dumps({
            "model": mode,
            "cold_init_ms": round(cold_init_ms, 2),
            "median_e2e_ms": round(float(np.median(lat)), 2),
            "mean_e2e_ms": round(float(np.mean(lat)), 2),
            "p95_e2e_ms": round(float(np.percentile(lat, 95)), 2),
            "rss_before_mb": mem0["rss_mb"],
            "rss_after_load_mb": mem_load["rss_mb"],
            "rss_steady_mb": mem_end["rss_mb"],
            "peak_rss_mb": mem_end["peak_rss_mb"],
            "artifact_disk_mb": round(ck_path.stat().st_size / 1048576.0, 2),
        }))
        return

    if mode in ("M3_ONNX_FP32_6L", "M3_ONNX_INT8_6L"):
        from transformers import AutoFeatureExtractor
        onnx_path = ARTIFACTS_DIR / ("m3_w2v_6l_fp32.onnx" if mode == "M3_ONNX_FP32_6L" else "m3_w2v_6l_int8.onnx")
        head_path = V34_DIR / "artifacts" / "m3_head_6l.joblib"
        t0 = time.perf_counter()
        fe = AutoFeatureExtractor.from_pretrained(str(snap), local_files_only=True)
        sess = _make_ort_session(onnx_path, threads=6)
        ck = joblib.load(head_path)
        head, temp = ck["model"], float(ck["temperature"])
        cold_init_ms = (time.perf_counter() - t0) * 1000.0
        mem_load = _mem_mb()

        def _run_ort(raw_b: bytes) -> float:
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

        for b in clips[:3]:
            _run_ort(b)
        lat = [_run_ort(b) for b in clips]
        mem_end = _mem_mb()
        print("BENCH_JSON:" + json.dumps({
            "model": mode,
            "cold_init_ms": round(cold_init_ms, 2),
            "median_e2e_ms": round(float(np.median(lat)), 2),
            "mean_e2e_ms": round(float(np.mean(lat)), 2),
            "p95_e2e_ms": round(float(np.percentile(lat, 95)), 2),
            "rss_before_mb": mem0["rss_mb"],
            "rss_after_load_mb": mem_load["rss_mb"],
            "rss_steady_mb": mem_end["rss_mb"],
            "peak_rss_mb": mem_end["peak_rss_mb"],
            "artifact_disk_mb": round((onnx_path.stat().st_size + head_path.stat().st_size) / 1048576.0, 2),
            "backbone_disk_mb": round(onnx_path.stat().st_size / 1048576.0, 2),
            "head_disk_mb": round(head_path.stat().st_size / 1048576.0, 2),
        }))
        return

    import torch
    from transformers import AutoConfig, AutoFeatureExtractor, AutoModelForAudioClassification, Wav2Vec2Model
    torch.set_num_threads(6)
    head_path = V34_DIR / "artifacts" / "m3_head_6l.joblib"
    if mode == "M4_PyTorch_INT8_8L":
        head_path = V33_DIR / "checkpoints" / "v3_3_int8_6l_pruned.joblib"  # head dims match 198+1536

    t0 = time.perf_counter()
    fe = AutoFeatureExtractor.from_pretrained(str(snap), local_files_only=True)
    if mode == "M3_PyTorch_PreSerialized_INT8_6L":
        cfg = AutoConfig.from_pretrained(str(snap), local_files_only=True)
        cfg.num_hidden_layers = 6
        skel = Wav2Vec2Model(cfg).eval()
        w2v = torch.ao.quantization.quantize_dynamic(skel, {torch.nn.Linear}, dtype=torch.qint8)
        state = torch.load(V34_DIR / "artifacts" / "m3_w2v_6l_int8_state.pt", map_location="cpu", weights_only=False)
        w2v.load_state_dict(state)
        del skel, state
        disk_mb = round(((V34_DIR / "artifacts" / "m3_w2v_6l_int8_state.pt").stat().st_size + head_path.stat().st_size) / 1048576.0, 2)
    else:
        m = AutoModelForAudioClassification.from_pretrained(str(snap), local_files_only=True, output_hidden_states=False).eval()
        layers_n = 8 if mode == "M4_PyTorch_INT8_8L" else 6
        m.wav2vec2.encoder.layers = m.wav2vec2.encoder.layers[:layers_n]
        if mode in ("M3_PyTorch_Eager_INT8_6L", "M4_PyTorch_INT8_8L"):
            w2v = torch.ao.quantization.quantize_dynamic(m, {torch.nn.Linear}, dtype=torch.qint8).wav2vec2
            del m
        else:
            w2v = m.wav2vec2
        disk_mb = round((sum(f.stat().st_size for f in snap.glob("*.bin")) + sum(f.stat().st_size for f in snap.glob("*.safetensors")) + head_path.stat().st_size) / 1048576.0, 2)
    gc.collect()
    ck = joblib.load(head_path)
    head, temp = ck["model"], float(ck["temperature"])
    cold_init_ms = (time.perf_counter() - t0) * 1000.0
    mem_load = _mem_mb()

    def _run_pt(raw_b: bytes) -> float:
        ta = time.perf_counter()
        s, sr, _ = audio_analyzer._decode_audio_bytes(raw_b)
        w16 = ra.polyphase_reference_downsample(s, sr, 16000) if sr != 16000 else s.astype(np.float64)
        _ = vp31.extract_adaptive_summary_v2(w16, 16000)
        inps = fe(w16.astype(np.float32), sampling_rate=16000, return_tensors="pt")
        with torch.no_grad():
            h_last = w2v(**inps).last_hidden_state[0].cpu().numpy()
        w_emb = np.concatenate([h_last.mean(axis=0), h_last.std(axis=0)]).astype(np.float32)
        f198, _ = ff34.extract_features_198_fused(w16, 16000)
        x_cat = np.hstack([f198.astype(np.float32), w_emb]).reshape(1, -1)
        _ = v32.apply_temperature(head.predict_proba(x_cat), temp)
        return (time.perf_counter() - ta) * 1000.0

    for b in clips[:3]:
        _run_pt(b)
    lat = [_run_pt(b) for b in clips]
    mem_end = _mem_mb()
    print("BENCH_JSON:" + json.dumps({
        "model": mode,
        "cold_init_ms": round(cold_init_ms, 2),
        "median_e2e_ms": round(float(np.median(lat)), 2),
        "mean_e2e_ms": round(float(np.mean(lat)), 2),
        "p95_e2e_ms": round(float(np.percentile(lat, 95)), 2),
        "rss_before_mb": mem0["rss_mb"],
        "rss_after_load_mb": mem_load["rss_mb"],
        "rss_steady_mb": mem_end["rss_mb"],
        "peak_rss_mb": mem_end["peak_rss_mb"],
        "artifact_disk_mb": disk_mb,
    }))


def run_sub_bench(mode: str) -> Dict[str, Any]:
    proc = subprocess.run(
        [sys.executable, __file__, "--bench", mode],
        capture_output=True, text=True, check=True, cwd=str(AI_DIR),
    )
    for ln in proc.stdout.splitlines():
        if ln.startswith("BENCH_JSON:"):
            return json.loads(ln[len("BENCH_JSON:"):])
    raise RuntimeError(f"Missing BENCH_JSON for {mode}: {proc.stdout}\n{proc.stderr}")


def main():
    if len(sys.argv) >= 3 and sys.argv[1] == "--bench":
        worker_bench(sys.argv[2])
        return

    print("[V3.5 B] Recording isolated dependency manifest...", flush=True)
    pkg_versions = {}
    for pkg in ("onnx", "onnxscript", "onnx_ir", "onnxruntime", "transformers", "torch", "librosa", "sklearn", "scipy", "numpy", "psutil", "matplotlib"):
        try:
            mod = importlib.import_module(pkg)
            pkg_versions[pkg] = getattr(mod, "__version__", "installed")
        except Exception as exc:
            pkg_versions[pkg] = f"MISSING ({exc})"

    import torch
    import onnx
    import onnxruntime as ort
    from onnxruntime.quantization import QuantType, quantize_dynamic
    from transformers import AutoConfig, AutoFeatureExtractor, AutoModelForAudioClassification, Wav2Vec2Model

    print(f"[V3.5 C 1/4] Exporting 6-layer Wav2Vec2 FP32 ONNX & dynamic INT8 ONNX (ORT {ort.__version__})...", flush=True)
    snap = _find_w2v_snap()
    fe = AutoFeatureExtractor.from_pretrained(str(snap), local_files_only=True)
    m_base = AutoModelForAudioClassification.from_pretrained(str(snap), local_files_only=True, output_hidden_states=False).eval()
    m_base.wav2vec2.encoder.layers = m_base.wav2vec2.encoder.layers[:6]
    w2v_fp32 = m_base.wav2vec2.eval()

    fp32_onnx = ARTIFACTS_DIR / "m3_w2v_6l_fp32.onnx"
    int8_onnx = ARTIFACTS_DIR / "m3_w2v_6l_int8.onnx"
    dummy = torch.randn(1, 32000)

    t_exp0 = time.perf_counter()
    try:
        torch.onnx.export(
            w2v_fp32,
            (dummy,),
            str(fp32_onnx),
            opset_version=14,
            dynamo=False,
            input_names=["input_values"],
            output_names=["last_hidden_state"],
            dynamic_axes={"input_values": {0: "batch", 1: "seq"}, "last_hidden_state": {0: "batch", 1: "frames"}},
        )
        export_method = "torch.onnx.export(opset=14, dynamo=False)"
    except Exception as exc_legacy:
        torch.onnx.export(
            w2v_fp32,
            (dummy,),
            str(fp32_onnx),
            opset_version=18,
            input_names=["input_values"],
            output_names=["last_hidden_state"],
            dynamic_shapes={"input_values": {0: torch.export.Dim("batch"), 1: torch.export.Dim("seq")}},
        )
        export_method = f"torch.onnx.export(opset=18, dynamo=True) [fallback after: {exc_legacy}]"

    onnx_model_proto = onnx.load(str(fp32_onnx))
    onnx.checker.check_model(onnx_model_proto)
    del onnx_model_proto
    export_ms = (time.perf_counter() - t_exp0) * 1000.0

    t_q0 = time.perf_counter()
    quantize_dynamic(
        str(fp32_onnx),
        str(int8_onnx),
        weight_type=QuantType.QInt8,
        op_types_to_quantize=["MatMul", "Gemm"],
    )
    quant_ms = (time.perf_counter() - t_q0) * 1000.0

    sess_fp32 = _make_ort_session(fp32_onnx, threads=6)
    sess_int8 = _make_ort_session(int8_onnx, threads=6)

    # Load V3.4 pre-serialized PyTorch INT8 6L + frozen head
    cfg = AutoConfig.from_pretrained(str(snap), local_files_only=True)
    cfg.num_hidden_layers = 6
    skel = Wav2Vec2Model(cfg).eval()
    w2v_pt_int8 = torch.ao.quantization.quantize_dynamic(skel, {torch.nn.Linear}, dtype=torch.qint8)
    w2v_pt_int8.load_state_dict(torch.load(V34_DIR / "artifacts" / "m3_w2v_6l_int8_state.pt", map_location="cpu", weights_only=False))
    head_ck = joblib.load(V34_DIR / "artifacts" / "m3_head_6l.joblib")
    head, temp = head_ck["model"], float(head_ck["temperature"])

    print("[V3.5 C 2/4] Verifying dynamic sequence lengths & numerical edge cases...", flush=True)
    dyn_checks = []
    for sec in (1.2, 2.5, 4.0):
        wav = np.sin(2.0 * np.pi * 220.0 * np.linspace(0.0, sec, int(16000 * sec))).astype(np.float32) * 0.2
        inps_np = fe(wav, sampling_rate=16000, return_tensors="np")["input_values"].astype(np.float32)
        o_fp32 = sess_fp32.run(["last_hidden_state"], {"input_values": inps_np})[0][0]
        o_int8 = sess_int8.run(["last_hidden_state"], {"input_values": inps_np})[0][0]
        with torch.no_grad():
            p_fp32 = w2v_fp32(torch.from_numpy(inps_np)).last_hidden_state[0].cpu().numpy()
        dyn_checks.append({
            "duration_s": sec,
            "frames": int(o_int8.shape[0]),
            "ort_fp32_vs_pt_fp32_max_diff": round(float(np.max(np.abs(o_fp32 - p_fp32))), 6),
            "ort_int8_vs_pt_fp32_max_diff": round(float(np.max(np.abs(o_int8 - p_fp32))), 6),
            "all_finite": bool(np.all(np.isfinite(o_int8))),
        })

    print("[V3.5 C 3/4] Running parity on Actors 21-24 (n=176) & caching ALL RAVDESS ONNX INT8 embeddings (n=1,056)...", flush=True)
    rav_5c = [r for r in dp.load_ravdess_clean_records() if r["label_5c"] is not None]
    rz33 = np.load(V33_DIR / "cache" / "ravdess_v3_3_198_and_int8.npz", allow_pickle=False)
    y_all = rz33["y"]
    spk_all = rz33["speakers"]
    X198_all = rz33["X_198"]
    Xw6_pt_int8_all = rz33["X_w2v_6L_int8"]
    assert len(rav_5c) == len(y_all) == 1056

    n_all = len(rav_5c)
    Xw6_onnx_int8_all = np.zeros((n_all, 1536), dtype=np.float32)

    ev_indices = [i for i, s in enumerate(spk_all) if s in {f"RAV_{k:02d}" for k in range(21, 25)}]
    ev_pt_fp32_emb, ev_ort_fp32_emb = [], []
    t_all0 = time.perf_counter()
    for i, rec in enumerate(rav_5c):
        raw_b = Path(rec["full_path"]).read_bytes()
        s, sr, _ = audio_analyzer._decode_audio_bytes(raw_b)
        w16 = ra.polyphase_reference_downsample(s, sr, 16000) if sr != 16000 else s.astype(np.float64)
        inps_np = fe(w16.astype(np.float32), sampling_rate=16000, return_tensors="np")["input_values"].astype(np.float32)

        o_int8 = sess_int8.run(["last_hidden_state"], {"input_values": inps_np})[0][0]
        Xw6_onnx_int8_all[i] = np.concatenate([o_int8.mean(axis=0), o_int8.std(axis=0)]).astype(np.float32)

        if i in ev_indices:
            o_fp32 = sess_fp32.run(["last_hidden_state"], {"input_values": inps_np})[0][0]
            ev_ort_fp32_emb.append(np.concatenate([o_fp32.mean(axis=0), o_fp32.std(axis=0)]).astype(np.float32))
            with torch.no_grad():
                p_fp = w2v_fp32(torch.from_numpy(inps_np)).last_hidden_state[0].cpu().numpy()
            ev_pt_fp32_emb.append(np.concatenate([p_fp.mean(axis=0), p_fp.std(axis=0)]).astype(np.float32))

        if (i + 1) % 200 == 0 or (i + 1) == n_all:
            print(f"    ONNX INT8 embedding extraction: {i + 1}/{n_all} ({time.perf_counter() - t_all0:.1f}s)", flush=True)

    np.savez_compressed(
        CACHE_DIR / "ravdess_onnx_int8_6l_embeddings.npz",
        X_w2v_6L_onnx_int8=Xw6_onnx_int8_all,
        y=y_all,
        speakers=spk_all,
    )

    ev_idx_arr = np.asarray(ev_indices, dtype=np.int64)
    y_ev = y_all[ev_idx_arr]
    X198_ev = X198_all[ev_idx_arr]
    emb_pt_fp32 = np.vstack(ev_pt_fp32_emb)
    emb_pt_int8 = Xw6_pt_int8_all[ev_idx_arr]
    emb_ort_fp32 = np.vstack(ev_ort_fp32_emb)
    emb_ort_int8 = Xw6_onnx_int8_all[ev_idx_arr]

    p_pt_fp32 = v32.apply_temperature(head.predict_proba(np.hstack([X198_ev, emb_pt_fp32])), temp)
    p_pt_int8 = v32.apply_temperature(head.predict_proba(np.hstack([X198_ev, emb_pt_int8])), temp)
    p_ort_fp32 = v32.apply_temperature(head.predict_proba(np.hstack([X198_ev, emb_ort_fp32])), temp)
    p_ort_int8 = v32.apply_temperature(head.predict_proba(np.hstack([X198_ev, emb_ort_int8])), temp)

    ev_metrics = {
        "M3_PyTorch_FP32_6L": _metrics_block(y_ev, p_pt_fp32),
        "M3_PyTorch_PreSerialized_INT8_6L": _metrics_block(y_ev, p_pt_int8),
        "M3_ONNX_FP32_6L": _metrics_block(y_ev, p_ort_fp32),
        "M3_ONNX_INT8_6L": _metrics_block(y_ev, p_ort_int8),
    }
    parity_pairs = [
        _pair_diff("PyTorch_FP32", "ONNX_FP32", emb_pt_fp32, emb_ort_fp32, p_pt_fp32, p_ort_fp32),
        _pair_diff("PyTorch_INT8", "ONNX_INT8", emb_pt_int8, emb_ort_int8, p_pt_int8, p_ort_int8),
        _pair_diff("PyTorch_FP32", "ONNX_INT8", emb_pt_fp32, emb_ort_int8, p_pt_fp32, p_ort_int8),
        _pair_diff("ONNX_FP32", "ONNX_INT8", emb_ort_fp32, emb_ort_int8, p_ort_fp32, p_ort_int8),
    ]

    print("[V3.5 C 4/4] Running isolated subprocess CPU latency & RSS benchmarks...", flush=True)
    bench_modes = [
        "M1_V3_4_FusedFast",
        "M3_PyTorch_FP32_6L",
        "M3_PyTorch_Eager_INT8_6L",
        "M3_PyTorch_PreSerialized_INT8_6L",
        "M3_ONNX_FP32_6L",
        "M3_ONNX_INT8_6L",
        "M4_PyTorch_INT8_8L",
    ]
    benchmarks = {}
    for bm in bench_modes:
        benchmarks[bm] = run_sub_bench(bm)
        print(f"    Bench {bm}: median={benchmarks[bm]['median_e2e_ms']}ms, steady={benchmarks[bm]['rss_steady_mb']}MB, peak={benchmarks[bm]['peak_rss_mb']}MB, disk={benchmarks[bm]['artifact_disk_mb']}MB", flush=True)

    pt_disk_mb = round(((V34_DIR / "artifacts" / "m3_w2v_6l_int8_state.pt").stat().st_size + (V34_DIR / "artifacts" / "m3_head_6l.joblib").stat().st_size) / 1048576.0, 2)
    head_disk_mb = round((V34_DIR / "artifacts" / "m3_head_6l.joblib").stat().st_size / 1048576.0, 2)
    onnx_fp32_mb = round(fp32_onnx.stat().st_size / 1048576.0, 2)
    onnx_int8_mb = round(int8_onnx.stat().st_size / 1048576.0, 2)

    out = {
        "phase": "CAREVORA Phase V3.5",
        "python_executable": sys.executable,
        "python_version": platform.python_version(),
        "machine": platform.machine(),
        "cpu_count": os.cpu_count(),
        "dependencies": pkg_versions,
        "onnx_export": {
            "status": "VERIFIED",
            "export_method": export_method,
            "quantization_method": "onnxruntime.quantization.quantize_dynamic(weight_type=QuantType.QInt8, op_types_to_quantize=['MatMul','Gemm'])",
            "export_time_ms": round(export_ms, 2),
            "quantize_time_ms": round(quant_ms, 2),
            "providers_used": sess_int8.get_providers(),
            "dynamic_length_checks": dyn_checks,
            "sizes_mb": {
                "m3_w2v_6l_fp32_onnx": onnx_fp32_mb,
                "m3_w2v_6l_int8_onnx": onnx_int8_mb,
                "m3_preserialized_pt_int8": round((V34_DIR / "artifacts" / "m3_w2v_6l_int8_state.pt").stat().st_size / 1048576.0, 2),
                "m3_head_joblib": head_disk_mb,
                "total_preser_pt_int8_plus_head": pt_disk_mb,
                "total_onnx_int8_plus_head": round(onnx_int8_mb + head_disk_mb, 2),
            },
        },
        "actors_21_24_frozen_head_eval": ev_metrics,
        "parity_comparisons_actors_21_24": parity_pairs,
        "resource_benchmarks_25clips": benchmarks,
    }
    (OUTPUTS_DIR / "phase_v3_5_onnx_verification.json").write_text(json.dumps(out, indent=2), encoding="utf-8")
    print("[V3.5 C] Saved outputs/phase_v3_5_onnx_verification.json cleanly.", flush=True)


if __name__ == "__main__":
    main()
