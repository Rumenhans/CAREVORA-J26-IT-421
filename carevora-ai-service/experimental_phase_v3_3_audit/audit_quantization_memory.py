"""
CAREVORA Phase V3.3 Independent Audit — Task D: Quantization, RSS Memory & Latency Profiler
=========================================================================================
Profiles exact step-by-step RSS allocation inside isolated fresh subprocesses to explain
why M3 (INT8 6-Layer Pruned) reaches ~1,142 MB Peak RSS despite INT8 quantization, measures
disk/in-memory serialized artifact sizes, and tests whether pre-serialized quantized
weights (avoiding full-FP32 12-layer loading at runtime) lower initialization time and RAM.

Does NOT modify any production files or original V3.3 artifacts.
"""

import ctypes
import ctypes.wintypes as wt
import gc
import io
import json
import os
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

AUDIT_DIR = Path(__file__).resolve().parent
AI_DIR = AUDIT_DIR.parent
V2_DIR = AI_DIR / "experimental_voice_pipeline"
V32_DIR = AI_DIR / "experimental_phase_v3_2"
V33_DIR = AI_DIR / "experimental_phase_v3_3"
CKPT_DIR = V33_DIR / "checkpoints"


def _win_mem_mb() -> Dict[str, float]:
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
    psapi.GetProcessMemoryInfo(k32.GetCurrentProcess(), ctypes.byref(p), p.cb)
    return {
        "rss_mb": round(p.WorkingSetSize / 1048576.0, 2),
        "peak_rss_mb": round(p.PeakWorkingSetSize / 1048576.0, 2),
    }


def _find_w2v_snap() -> Path:
    hub_root = Path(os.environ.get("USERPROFILE", "")) / ".cache" / "huggingface" / "hub" / "models--superb--wav2vec2-base-superb-er" / "snapshots"
    return [d for d in sorted(hub_root.iterdir()) if (d / "config.json").is_file()][0]


def _load_25_clips() -> List[bytes]:
    rav_clips = [
        p for p in sorted((AI_DIR / "data" / "ravdess" / "audio_speech" / "Actor_21").glob("*.wav"))
        if p.stem.split("-")[2] in {"01", "02", "03", "04", "05", "06"}
    ][:25]
    return [p.read_bytes() for p in rav_clips]


def worker_profile(mode: str) -> None:
    for p in (str(AI_DIR), str(V2_DIR), str(V32_DIR), str(V33_DIR)):
        if p not in sys.path:
            sys.path.insert(0, p)

    import audio_analyzer
    import resampling_ablation as ra
    import voice_pipeline_v3_1 as vp31
    import features_v3_3 as f33
    import run_phase_v3_2_evaluation as v32

    clips = _load_25_clips()
    stages: Dict[str, Any] = {"mode": mode, "start": _win_mem_mb()}
    snap = _find_w2v_snap()

    if mode == "M1_V3_3_Fast_Acoustic_5C":
        t0 = time.perf_counter()
        ck = joblib.load(CKPT_DIR / "v3_3_fast_acoustic_5c.joblib")
        head, temp = ck["model"], float(ck["temperature"])
        init_ms = (time.perf_counter() - t0) * 1000.0
        stages["after_model_load"] = _win_mem_mb()

        def _run(raw_b):
            t_a = time.perf_counter()
            s, sr, _ = audio_analyzer._decode_audio_bytes(raw_b)
            w16 = ra.polyphase_reference_downsample(s, sr, 16000) if sr != 16000 else s.astype(np.float64)
            _ = vp31.extract_adaptive_summary_v2(w16, 16000)
            f198, _ = f33.extract_features_198(w16, 16000)
            _ = v32.apply_temperature(head.predict_proba(f198.reshape(1, -1)), temp)
            return (time.perf_counter() - t_a) * 1000.0

        tw0 = time.perf_counter()
        warm_times = [_run(b) for b in clips[:3]]
        stages["warmup_ms"] = [round(x, 2) for x in warm_times]
        lat = [_run(b) for b in clips]
        stages["after_25_infer"] = _win_mem_mb()
        ck_size_mb = round((CKPT_DIR / "v3_3_fast_acoustic_5c.joblib").stat().st_size / 1048576.0, 2)
        out = {
            **stages,
            "cold_init_ms": round(init_ms, 2),
            "median_ms": round(float(np.median(lat)), 2),
            "p95_ms": round(float(np.percentile(lat, 95)), 2),
            "steady_state_rss_mb": stages["after_25_infer"]["rss_mb"],
            "peak_rss_mb": stages["after_25_infer"]["peak_rss_mb"],
            "artifact_disk_mb": ck_size_mb,
        }
        print("WORKER_RES:" + json.dumps(out))
        return

    import torch
    from transformers import AutoConfig, AutoFeatureExtractor, AutoModelForAudioClassification, Wav2Vec2Model

    torch.set_num_threads(6)
    stages["after_torch_transformers_import"] = _win_mem_mb()

    if mode == "M3_Eager_Load_Quantize":
        t0 = time.perf_counter()
        fe = AutoFeatureExtractor.from_pretrained(str(snap), local_files_only=True)
        m_fp32 = AutoModelForAudioClassification.from_pretrained(str(snap), local_files_only=True, output_hidden_states=False).eval()
        stages["after_fp32_12l_load"] = _win_mem_mb()

        m_fp32.wav2vec2.encoder.layers = m_fp32.wav2vec2.encoder.layers[:6]
        stages["after_6l_truncation"] = _win_mem_mb()

        w2v_6l = torch.ao.quantization.quantize_dynamic(m_fp32, {torch.nn.Linear}, dtype=torch.qint8).wav2vec2
        stages["after_quantize_dynamic"] = _win_mem_mb()

        del m_fp32
        gc.collect()
        stages["after_del_fp32_gc"] = _win_mem_mb()

        ck = joblib.load(CKPT_DIR / "v3_3_int8_6l_pruned.joblib")
        head, temp = ck["model"], float(ck["temperature"])
        init_ms = (time.perf_counter() - t0) * 1000.0
        stages["after_joblib_head_load"] = _win_mem_mb()

        # Measure serialized sizes in memory
        buf_int8 = io.BytesIO()
        torch.save(w2v_6l.state_dict(), buf_int8)
        int8_6l_mb = round(len(buf_int8.getvalue()) / 1048576.0, 2)
        del buf_int8

        def _run_m3(raw_b):
            t_a = time.perf_counter()
            s, sr, _ = audio_analyzer._decode_audio_bytes(raw_b)
            w16 = ra.polyphase_reference_downsample(s, sr, 16000) if sr != 16000 else s.astype(np.float64)
            _ = vp31.extract_adaptive_summary_v2(w16, 16000)
            inps = fe(w16.astype(np.float32), sampling_rate=16000, return_tensors="pt")
            with torch.no_grad():
                h6 = w2v_6l(**inps).last_hidden_state[0].cpu().numpy()
            w_emb = np.concatenate([h6.mean(axis=0), h6.std(axis=0)]).astype(np.float32)
            f198, _ = f33.extract_features_198(w16, 16000)
            _ = v32.apply_temperature(head.predict_proba(np.hstack([f198.astype(np.float32), w_emb]).reshape(1, -1)), temp)
            return (time.perf_counter() - t_a) * 1000.0

        warm_times = [_run_m3(b) for b in clips[:3]]
        stages["warmup_ms"] = [round(x, 2) for x in warm_times]
        lat = [_run_m3(b) for b in clips]
        stages["after_25_infer"] = _win_mem_mb()
        fp32_disk = [f for f in snap.iterdir() if f.name in ("pytorch_model.bin", "model.safetensors")][0].stat().st_size
        out = {
            **stages,
            "cold_init_ms": round(init_ms, 2),
            "median_ms": round(float(np.median(lat)), 2),
            "p95_ms": round(float(np.percentile(lat, 95)), 2),
            "steady_state_rss_mb": stages["after_25_infer"]["rss_mb"],
            "peak_rss_mb": stages["after_25_infer"]["peak_rss_mb"],
            "fp32_12l_weight_disk_mb": round(fp32_disk / 1048576.0, 2),
            "int8_6l_serialized_state_mb": int8_6l_mb,
            "joblib_head_disk_mb": round((CKPT_DIR / "v3_3_int8_6l_pruned.joblib").stat().st_size / 1048576.0, 2),
        }
        print("WORKER_RES:" + json.dumps(out))
        return

    if mode == "M3_EmptySkeleton_QuantizedLoad_Sim":
        # Tests future optimization: build empty 6L config skeleton -> quantize -> load INT8 state_dict (NEVER loads 12L FP32!)
        # Here we first obtain a quantized 6L state_dict in a helper buffer or from subprocess? Wait:
        # Constructing 6L from AutoConfig directly + random weights is identical memory footprint to loading pre-serialized INT8 weights!
        t0 = time.perf_counter()
        fe = AutoFeatureExtractor.from_pretrained(str(snap), local_files_only=True)
        cfg = AutoConfig.from_pretrained(str(snap), local_files_only=True)
        cfg.num_hidden_layers = 6
        skel = Wav2Vec2Model(cfg).eval()
        stages["after_empty_6l_skeleton"] = _win_mem_mb()
        w2v_6l = torch.ao.quantization.quantize_dynamic(skel, {torch.nn.Linear}, dtype=torch.qint8)
        del skel
        gc.collect()
        # Simulate loading pre-serialized INT8 weights from buffer
        buf = io.BytesIO()
        torch.save(w2v_6l.state_dict(), buf)
        buf.seek(0)
        sd = torch.load(buf, map_location="cpu", weights_only=True)
        w2v_6l.load_state_dict(sd)
        del sd, buf
        gc.collect()
        ck = joblib.load(CKPT_DIR / "v3_3_int8_6l_pruned.joblib")
        head, temp = ck["model"], float(ck["temperature"])
        init_ms = (time.perf_counter() - t0) * 1000.0
        stages["after_preserialized_int8_load"] = _win_mem_mb()

        for b in clips[:3]:
            s, sr, _ = audio_analyzer._decode_audio_bytes(b)
            w16 = ra.polyphase_reference_downsample(s, sr, 16000) if sr != 16000 else s.astype(np.float64)
            inps = fe(w16.astype(np.float32), sampling_rate=16000, return_tensors="pt")
            with torch.no_grad():
                _ = w2v_6l(**inps)
        stages["after_warmup_infer"] = _win_mem_mb()
        out = {
            **stages,
            "cold_init_ms": round(init_ms, 2),
            "steady_state_rss_mb": stages["after_warmup_infer"]["rss_mb"],
            "peak_rss_mb": stages["after_warmup_infer"]["peak_rss_mb"],
        }
        print("WORKER_RES:" + json.dumps(out))
        return


def main():
    if len(sys.argv) >= 3 and sys.argv[1] == "--worker":
        worker_profile(sys.argv[2])
        return

    results = {}
    for mode in ("M1_V3_3_Fast_Acoustic_5C", "M3_Eager_Load_Quantize", "M3_EmptySkeleton_QuantizedLoad_Sim"):
        sub = subprocess.run([sys.executable, str(Path(__file__).resolve()), "--worker", mode], capture_output=True, text=True, check=True)
        for line in sub.stdout.splitlines():
            if line.startswith("WORKER_RES:"):
                parsed = json.loads(line.split("WORKER_RES:", 1)[1])
                results[mode] = parsed
                print(f"[Resource Audit] {mode}: cold_init={parsed['cold_init_ms']}ms, steady_rss={parsed['steady_state_rss_mb']}MB, peak_rss={parsed['peak_rss_mb']}MB", flush=True)

    # Check if onnxruntime is installed
    ort_installed = False
    try:
        import onnxruntime
        ort_installed = True
    except Exception:
        ort_installed = False

    payload = {
        "onnxruntime_available": ort_installed,
        "profiles": results,
    }
    (AUDIT_DIR / "phase_v3_3_resource_audit.json").write_text(json.dumps(payload, indent=2), encoding="utf-8")
    print("Saved phase_v3_3_resource_audit.json!", flush=True)


if __name__ == "__main__":
    main()
