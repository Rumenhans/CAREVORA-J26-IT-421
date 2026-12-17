"""
CAREVORA Phase V3.3 — Isolated Feature & Quantized Wav2Vec2 Cache Builder
=========================================================================
Extracts in one reproducible pass:
  1. RAVDESS 5-class (n=1,056, 24 human speakers):
     - `X_198`: original 177-dim + 21 targeted SAD-NEU pause/shimmer/tilt features
     - `X_w2v_6L_int8`: INT8 quantized Wav2Vec2 layer 6 mean+std (1536-dim)
     - `X_w2v_8L_int8`: INT8 quantized Wav2Vec2 layer 8 mean+std (1536-dim)
     - `X_w2v_12L_int8`: INT8 quantized Wav2Vec2 layer 12 uniform mean+std (1536-dim)
     - `X_w2v_12L_int8_masked`: INT8 layer 12 active-energy-masked mean+std (1536-dim)
     - `X_w2v_9_12_int8_masked`: INT8 weighted mean of layers 9..12 active-masked (1536-dim)
  2. External / Provenance-Separated Audit Sets:
     - CREMA-D cached sample (n=8 5C, 2 real speakers)
     - Sinhala Jithara (n=499, 1 speaker SIN_01 — single-speaker only)
     - Sinhala Edge-TTS Multispeaker (n=540, 2 synthetic TTS voices)
"""

import csv
import os
import sys
import time
from pathlib import Path
from typing import Any, Dict, List, Tuple

os.environ["OPENBLAS_NUM_THREADS"] = "1"
os.environ["MKL_NUM_THREADS"] = "1"
os.environ["OMP_NUM_THREADS"] = "1"
os.environ["HF_HUB_OFFLINE"] = "1"

import numpy as np
import torch
from transformers import AutoFeatureExtractor, AutoModelForAudioClassification

CURRENT_DIR = Path(__file__).resolve().parent
AI_DIR = CURRENT_DIR.parent
V2_DIR = AI_DIR / "experimental_voice_pipeline"
CACHE_DIR = CURRENT_DIR / "cache"
CACHE_DIR.mkdir(parents=True, exist_ok=True)

for p in (str(AI_DIR), str(V2_DIR), str(CURRENT_DIR)):
    if p not in sys.path:
        sys.path.insert(0, p)

import audio_analyzer
import dataset_protocol as dp
import resampling_ablation as ra
import vocal_feature_extractor as vfe
import features_v3_3 as f33


def _find_w2v_snapshot() -> Path:
    hub_root = Path(os.environ.get("USERPROFILE", "")) / ".cache" / "huggingface" / "hub" / "models--superb--wav2vec2-base-superb-er" / "snapshots"
    for child in sorted(hub_root.iterdir()):
        if (child / "config.json").is_file() and (
            (child / "pytorch_model.bin").is_file() or (child / "model.safetensors").is_file()
        ):
            return child
    raise FileNotFoundError(f"Missing cached Wav2Vec2 snapshot under {hub_root}")


def _extract_batch_from_records(
    records: List[Dict[str, Any]],
    fe,
    w2v_int8_backbone,
    tag: str,
    use_agc_w2v: bool = False,
) -> Dict[str, Any]:
    n = len(records)
    X_198 = np.zeros((n, 198), dtype=np.float32)
    X_w6 = np.zeros((n, 1536), dtype=np.float32)
    X_w8 = np.zeros((n, 1536), dtype=np.float32)
    X_w12 = np.zeros((n, 1536), dtype=np.float32)
    X_w12_m = np.zeros((n, 1536), dtype=np.float32)
    X_w9_12_m = np.zeros((n, 1536), dtype=np.float32)
    ys, spks, corpora, provs = [], [], [], []
    times_ms = []

    layer_weights = np.array([0.15, 0.20, 0.30, 0.35], dtype=np.float64)

    for i, rec in enumerate(records):
        raw = Path(rec["full_path"]).read_bytes()
        s, sr, _ = audio_analyzer._decode_audio_bytes(raw)
        w16 = ra.polyphase_reference_downsample(s, sr, 16000) if sr != 16000 else s.astype(np.float64)

        res198 = f33.extract_features_198(w16, 16000)
        if res198 is not None:
            X_198[i] = res198[0].astype(np.float32)

        w_in = f33.normalize_for_w2v_active_agc(w16) if use_agc_w2v else w16.astype(np.float32)
        t0 = time.perf_counter()
        inps = fe(w_in, sampling_rate=16000, return_tensors="pt")
        with torch.no_grad():
            out = w2v_int8_backbone(**inps, output_hidden_states=True)
            hs_all = out.hidden_states  # tuple of 13 tensors: [0..12], each (1, T, 768)

        h6 = hs_all[6][0].cpu().numpy()
        h8 = hs_all[8][0].cpu().numpy()
        h12 = hs_all[12][0].cpu().numpy()

        X_w6[i] = np.concatenate([h6.mean(axis=0), h6.std(axis=0)]).astype(np.float32)
        X_w8[i] = np.concatenate([h8.mean(axis=0), h8.std(axis=0)]).astype(np.float32)
        X_w12[i] = np.concatenate([h12.mean(axis=0), h12.std(axis=0)]).astype(np.float32)
        X_w12_m[i] = f33.active_masked_w2v_pool(h12, w16)

        # Layer-weighted sum (layers 9, 10, 11, 12 normalized per frame then active-masked pooled)
        h_blend = np.zeros_like(h12, dtype=np.float64)
        for lw, lidx in zip(layer_weights, (9, 10, 11, 12)):
            hl = hs_all[lidx][0].cpu().numpy().astype(np.float64)
            # Layer-level zero-mean unit-std stabilization so deeper scale doesn't dominate
            hl_norm = (hl - np.mean(hl)) / max(float(np.std(hl)), 1e-6)
            h_blend += lw * hl_norm
        X_w9_12_m[i] = f33.active_masked_w2v_pool(h_blend.astype(np.float32), w16)
        times_ms.append((time.perf_counter() - t0) * 1000.0)

        ys.append(rec["label_5c"])
        spks.append(rec["speaker_id"])
        corpora.append(rec.get("corpus", tag))
        provs.append(rec.get("provenance_tier", tag))

        if (i + 1) % 200 == 0 or (i + 1) == n:
            print(f"  [{tag}] {i+1}/{n} processed (median W2V INT8={np.median(times_ms):.1f} ms)", flush=True)

    return {
        "X_198": X_198,
        "X_w2v_6L_int8": X_w6,
        "X_w2v_8L_int8": X_w8,
        "X_w2v_12L_int8": X_w12,
        "X_w2v_12L_int8_masked": X_w12_m,
        "X_w2v_9_12_int8_masked": X_w9_12_m,
        "y": np.asarray(ys),
        "speakers": np.asarray(spks),
        "corpora": np.asarray(corpora),
        "provenances": np.asarray(provs),
        "median_int8_ms": np.asarray([float(np.median(times_ms))], dtype=np.float32),
    }


def _load_sinhala_records() -> List[Dict[str, Any]]:
    items: List[Dict[str, Any]] = []
    # 1. Single-speaker human (SIN_01)
    p1 = AI_DIR / "data" / "sinhala_emotional" / "sinhala_manifest.csv"
    if p1.is_file():
        with open(p1, "r", encoding="utf-8") as f:
            for row in csv.DictReader(f):
                fp = AI_DIR / row["rel_path"]
                if fp.is_file() and row["label"] in {"ANG", "FEA", "HAP", "NEU", "SAD"}:
                    items.append({
                        "corpus": "sinhala_single_speaker_jithara",
                        "full_path": str(fp),
                        "label_5c": row["label"],
                        "speaker_id": row.get("actor_id", "SIN_01"),
                        "provenance_tier": "SINGLE_SPEAKER_HUMAN_SIN_01",
                    })
    # 2. Synthetic Edge Neural TTS (2 underlying voices)
    p2 = AI_DIR / "data" / "sinhala_multispeaker" / "sinhala_multispeaker_manifest.csv"
    if p2.is_file():
        with open(p2, "r", encoding="utf-8") as f:
            for row in csv.DictReader(f):
                fp = AI_DIR / row["rel_path"]
                if fp.is_file() and row["label"] in {"ANG", "FEA", "HAP", "NEU", "SAD"}:
                    items.append({
                        "corpus": "sinhala_edge_tts_multispeaker",
                        "full_path": str(fp),
                        "label_5c": row["label"],
                        "speaker_id": row.get("speaker_id", "SIN_TTS"),
                        "provenance_tier": "SYNTHETIC_EDGE_TTS_NOT_HUMAN",
                    })
    return items


def main():
    torch.set_num_threads(6)
    snap = _find_w2v_snapshot()
    fe = AutoFeatureExtractor.from_pretrained(str(snap), local_files_only=True)
    m_fp32 = AutoModelForAudioClassification.from_pretrained(str(snap), local_files_only=True, output_hidden_states=True).eval()
    m_int8 = torch.ao.quantization.quantize_dynamic(m_fp32, {torch.nn.Linear}, dtype=torch.qint8)
    w2v_int8 = m_int8.wav2vec2

    rav_5c = [r for r in dp.load_ravdess_clean_records() if r["label_5c"] is not None]
    out_rav = CACHE_DIR / "ravdess_v3_3_198_and_int8.npz"
    print(f"[1/2] Extracting RAVDESS V3.3 representations (n={len(rav_5c)})...", flush=True)
    d_rav = _extract_batch_from_records(rav_5c, fe, w2v_int8, tag="RAVDESS_5C", use_agc_w2v=False)
    np.savez_compressed(out_rav, **d_rav)
    print(f"Saved {out_rav} ({out_rav.stat().st_size} bytes)", flush=True)

    crema_5c = [r for r in dp.load_cached_cremad_sample() if r["label_5c"] is not None]
    sin_all = _load_sinhala_records()
    ext_records = crema_5c + sin_all
    out_ext = CACHE_DIR / "external_and_sinhala_v3_3.npz"
    print(f"[2/2] Extracting CREMA-D (n={len(crema_5c)}) + Sinhala Single/TTS (n={len(sin_all)})...", flush=True)
    d_ext = _extract_batch_from_records(ext_records, fe, w2v_int8, tag="EXT_SINHALA", use_agc_w2v=True)
    np.savez_compressed(out_ext, **d_ext)
    print(f"Saved {out_ext} ({out_ext.stat().st_size} bytes)", flush=True)


if __name__ == "__main__":
    main()
