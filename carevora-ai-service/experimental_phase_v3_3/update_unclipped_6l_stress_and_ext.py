"""
CAREVORA Phase V3.3 — Consistent Unclipped 6L INT8 Stress & External Extraction
==============================================================================
Fixes the preprocessing discrepancy where `prepare_stress_cache.py` and `EXT_SINHALA`
used `normalize_for_w2v_active_agc` (which hard-clipped waveform peaks at +-1.0 and shifted
Wav2Vec2 activations to cosine=0.937 even on clean speech), and extracts matching unclipped
6-layer INT8 Wav2Vec2 embeddings for our top neural candidate `M3_V3_3_INT8_6L_Pruned`
across all 7 acoustic stress regimes + external CREMA-D / Sinhala sets.
"""

import csv
import gc
import os
import sys
import time
from pathlib import Path
from typing import Any, Dict, List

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

for p in (str(AI_DIR), str(V2_DIR), str(CURRENT_DIR)):
    if p not in sys.path:
        sys.path.insert(0, p)

import audio_analyzer
import dataset_protocol as dp
import resampling_ablation as ra
import features_v3_3 as f33

STRESS_CONDITIONS = [
    "clean_0db",
    "quiet_-18db",
    "quiet_-24db",
    "far_field_room_rt60_15db",
    "pink_noise_20db_snr",
    "pink_noise_10db_snr",
    "pink_noise_5db_snr",
]


def _find_w2v_snapshot() -> Path:
    hub_root = Path(os.environ.get("USERPROFILE", "")) / ".cache" / "huggingface" / "hub" / "models--superb--wav2vec2-base-superb-er" / "snapshots"
    for child in sorted(hub_root.iterdir()):
        if (child / "config.json").is_file():
            return child
    raise FileNotFoundError("Missing local Wav2Vec2 snapshot")


def _load_sinhala_records() -> List[Dict[str, Any]]:
    items: List[Dict[str, Any]] = []
    for p_rel, corp, col_spk, tier in [
        ("data/sinhala_emotional/sinhala_manifest.csv", "sinhala_single_speaker_jithara", "actor_id", "SINGLE_SPEAKER_HUMAN_SIN_01"),
        ("data/sinhala_multispeaker/sinhala_multispeaker_manifest.csv", "sinhala_edge_tts_multispeaker", "speaker_id", "SYNTHETIC_EDGE_TTS_NOT_HUMAN"),
    ]:
        p = AI_DIR / p_rel
        if p.is_file():
            with open(p, "r", encoding="utf-8") as f:
                for row in csv.DictReader(f):
                    fp = AI_DIR / row["rel_path"]
                    if fp.is_file() and row["label"] in {"ANG", "FEA", "HAP", "NEU", "SAD"}:
                        items.append({
                            "corpus": corp,
                            "full_path": str(fp),
                            "label_5c": row["label"],
                            "speaker_id": row.get(col_spk, corp),
                            "provenance_tier": tier,
                        })
    return items


def main():
    torch.set_num_threads(6)
    snap = _find_w2v_snapshot()
    fe = AutoFeatureExtractor.from_pretrained(str(snap), local_files_only=True)
    m_fp32 = AutoModelForAudioClassification.from_pretrained(str(snap), local_files_only=True, output_hidden_states=False).eval()
    m_fp32.wav2vec2.encoder.layers = m_fp32.wav2vec2.encoder.layers[:6]
    w2v_6l = torch.ao.quantization.quantize_dynamic(m_fp32, {torch.nn.Linear}, dtype=torch.qint8).wav2vec2
    del m_fp32
    gc.collect()

    rav_5c = [r for r in dp.load_ravdess_clean_records() if r["label_5c"] is not None]
    ev5 = [r for r in rav_5c if r["speaker_id"] in {"RAV_21", "RAV_22", "RAV_23", "RAV_24"}]
    clean_w16 = []
    for r in ev5:
        s, sr, _ = audio_analyzer._decode_audio_bytes(Path(r["full_path"]).read_bytes())
        w16 = ra.polyphase_reference_downsample(s, sr, 16000) if sr != 16000 else s.astype(np.float64)
        clean_w16.append(w16)

    n = len(ev5)
    out_stress: Dict[str, Any] = {}
    for cond in STRESS_CONDITIONS:
        t0 = time.perf_counter()
        X6 = np.zeros((n, 1536), dtype=np.float32)
        for i in range(n):
            w_st = f33.apply_stress_transform(clean_w16[i], cond, seed_idx=i)
            inps = fe(w_st.astype(np.float32), sampling_rate=16000, return_tensors="pt")
            with torch.no_grad():
                h6 = w2v_6l(**inps).last_hidden_state[0].cpu().numpy()
            X6[i] = np.concatenate([h6.mean(axis=0), h6.std(axis=0)]).astype(np.float32)
        out_stress[f"{cond}__X_w2v_6L_int8"] = X6
        print(f"  [6L Stress] {cond} extracted in {time.perf_counter()-t0:.1f}s", flush=True)

    np.savez_compressed(CACHE_DIR / "actors21_24_stress_6l_unclipped.npz", **out_stress)

    crema_5c = [r for r in dp.load_cached_cremad_sample() if r["label_5c"] is not None]
    sin_all = _load_sinhala_records()
    ext_records = crema_5c + sin_all
    ne = len(ext_records)
    X6_ext = np.zeros((ne, 1536), dtype=np.float32)
    t0 = time.perf_counter()
    for i, rec in enumerate(ext_records):
        s, sr, _ = audio_analyzer._decode_audio_bytes(Path(rec["full_path"]).read_bytes())
        w16 = ra.polyphase_reference_downsample(s, sr, 16000) if sr != 16000 else s.astype(np.float64)
        inps = fe(w16.astype(np.float32), sampling_rate=16000, return_tensors="pt")
        with torch.no_grad():
            h6 = w2v_6l(**inps).last_hidden_state[0].cpu().numpy()
        X6_ext[i] = np.concatenate([h6.mean(axis=0), h6.std(axis=0)]).astype(np.float32)
        if (i + 1) % 300 == 0 or (i + 1) == ne:
            print(f"  [6L Ext] {i+1}/{ne} ({time.perf_counter()-t0:.1f}s)", flush=True)

    np.savez_compressed(CACHE_DIR / "external_6l_unclipped.npz", X_w2v_6L_int8=X6_ext)
    print("DONE 6L unclipped stress & external caches!", flush=True)


if __name__ == "__main__":
    main()
