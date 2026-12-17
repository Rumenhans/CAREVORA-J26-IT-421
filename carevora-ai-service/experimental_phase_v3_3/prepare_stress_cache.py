"""
CAREVORA Phase V3.3 — Quiet, Far-Field, Background Noise & Negative Safety Cache Builder
=======================================================================================
Evaluates `Actors 21-24` (n=176 5C) under 7 acoustic regimes + 60 non-speech safety negatives:
  1. Legacy Production Pipeline (hardcoded RMS gate)
  2. V3.1 Combined Pipeline (P2 Adaptive VAD/SNR gate + 6C RAVDESS quarantined)
  3. V3.3 P2 Adaptive VAD Gate + AGC + INT8 Quantized Wav2Vec2 & 198-dim Prosody extraction

Zero test leakage: Actors 21-24 features are cached only for evaluation by models trained
strictly on Actors 01-16 and calibrated on Actors 17-20.
"""

import json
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
from sklearn.metrics import accuracy_score, f1_score, recall_score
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
import voice_pipeline_v3_1 as vp31
import features_v3_3 as f33

CLASSES_5 = ["ANG", "FEA", "HAP", "NEU", "SAD"]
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
    raise FileNotFoundError("Wav2Vec2 local cache missing")


def _eval_prod_and_v31_one_clip(raw_wav: bytes, pipe: str, q_sin: bool) -> Dict[str, Any]:
    with audio_analyzer.use_voice_pipeline_override(pipeline=pipe, quarantine_sinhala=q_sin):
        res = audio_analyzer.analyze_vocal_affect(audio_bytes=raw_wav)
    ap = str(res.get("acoustic_profile", "INSUFFICIENT"))
    rel = bool(res.get("is_reliable", False))
    p_map = res.get("probabilities") or {}
    # Strictly respect 5C vs DIS: if DIS top-1 on 5C eval, treat as unmatched/rejected for 5C unless renorm diagnostic
    accepted = rel and (ap in CLASSES_5)
    row = [float(p_map.get(c, 0.0)) for c in CLASSES_5]
    s = sum(row)
    probs = [x / s for x in row] if s > 1e-9 else [0.2] * 5
    return {
        "accepted": accepted,
        "pred": ap if accepted else "__REJECTED__",
        "top1_raw": ap,
        "status": str(res.get("status", "")),
        "probs": probs,
    }


def main():
    torch.set_num_threads(6)
    snap = _find_w2v_snapshot()
    fe = AutoFeatureExtractor.from_pretrained(str(snap), local_files_only=True)
    m_fp32 = AutoModelForAudioClassification.from_pretrained(str(snap), local_files_only=True, output_hidden_states=True).eval()
    w2v_int8 = torch.ao.quantization.quantize_dynamic(m_fp32, {torch.nn.Linear}, dtype=torch.qint8).wav2vec2

    rav_5c = [r for r in dp.load_ravdess_clean_records() if r["label_5c"] is not None]
    ev5 = [r for r in rav_5c if r["speaker_id"] in {"RAV_21", "RAV_22", "RAV_23", "RAV_24"}]
    n = len(ev5)
    ys = np.asarray([r["label_5c"] for r in ev5])
    spks = np.asarray([r["speaker_id"] for r in ev5])

    # Decode clean waveforms at 16 kHz once
    clean_w16 = []
    for r in ev5:
        s, sr, _ = audio_analyzer._decode_audio_bytes(Path(r["full_path"]).read_bytes())
        w16 = ra.polyphase_reference_downsample(s, sr, 16000) if sr != 16000 else s.astype(np.float64)
        clean_w16.append(w16)

    stress_arrays: Dict[str, Any] = {"y": ys, "speakers": spks}
    prod_v31_summary: Dict[str, Any] = {}

    for cond in STRESS_CONDITIONS:
        print(f"[Stress] Running condition={cond} across n={n} clips...", flush=True)
        X198 = np.zeros((n, 198), dtype=np.float32)
        Xw_agc = np.zeros((n, 1536), dtype=np.float32)
        Xw_masked_agc = np.zeros((n, 1536), dtype=np.float32)
        p2_pass = np.zeros(n, dtype=bool)
        p2_snr = np.zeros(n, dtype=np.float32)

        leg_acc_m, leg_preds, leg_probs = [], [], []
        v31_acc_m, v31_preds, v31_probs = [], [], []

        for i in range(n):
            w_st = f33.apply_stress_transform(clean_w16[i], cond, seed_idx=i)
            wav_b = f33.wav_bytes_16k(w_st, 16000)

            # Production & V3.1 end-to-end
            r_leg = _eval_prod_and_v31_one_clip(wav_b, "legacy", False)
            r_v31 = _eval_prod_and_v31_one_clip(wav_b, "v3_1_p2", True)
            leg_acc_m.append(r_leg["accepted"])
            leg_preds.append(r_leg["pred"])
            leg_probs.append(r_leg["probs"])
            v31_acc_m.append(r_v31["accepted"])
            v31_preds.append(r_v31["pred"])
            v31_probs.append(r_v31["probs"])

            # P2 adaptive VAD + SNR summary
            adap = vp31.extract_adaptive_summary_v2(w_st, 16000)
            p2_pass[i] = bool(adap.get("usable_audio", False))
            p2_snr[i] = float(adap.get("snr_ratio", 0.0) or 0.0)

            # V3.3 enhanced prosody (internal active AGC built-in) + Active-AGC INT8 W2V
            res198 = f33.extract_features_198(w_st, 16000)
            if res198 is not None:
                X198[i] = res198[0].astype(np.float32)

            w_agc = f33.normalize_for_w2v_active_agc(w_st)
            inps = fe(w_agc, sampling_rate=16000, return_tensors="pt")
            with torch.no_grad():
                out = w2v_int8(**inps, output_hidden_states=False)
                h12 = out.last_hidden_state[0].cpu().numpy()
            Xw_agc[i] = np.concatenate([h12.mean(axis=0), h12.std(axis=0)]).astype(np.float32)
            Xw_masked_agc[i] = f33.active_masked_w2v_pool(h12, w_agc.astype(np.float64))

        stress_arrays[f"{cond}__X_198"] = X198
        stress_arrays[f"{cond}__X_w2v_int8_agc"] = Xw_agc
        stress_arrays[f"{cond}__X_w2v_int8_masked_agc"] = Xw_masked_agc
        stress_arrays[f"{cond}__p2_vad_pass"] = p2_pass
        stress_arrays[f"{cond}__p2_snr"] = p2_snr

        def _summ(acc_list, pred_list, probs_list):
            am = np.asarray(acc_list, dtype=bool)
            yp = np.asarray(pred_list)
            all_acc = float(accuracy_score(ys, yp))
            all_mf1 = float(f1_score(ys, yp, labels=CLASSES_5, average="macro", zero_division=0))
            cov = float(np.mean(am))
            acc_only = float(accuracy_score(ys[am], yp[am])) if np.any(am) else 0.0
            mf1_only = float(f1_score(ys[am], yp[am], labels=CLASSES_5, average="macro", zero_division=0)) if np.any(am) else 0.0
            return {
                "coverage": round(cov, 4),
                "rejection_rate": round(1.0 - cov, 4),
                "all_submitted_acc": round(all_acc, 4),
                "all_submitted_mf1": round(all_mf1, 4),
                "accepted_acc": round(acc_only, 4),
                "accepted_mf1": round(mf1_only, 4),
                "probs": np.asarray(probs_list, dtype=np.float32).tolist(),
                "accepted_mask": am.tolist(),
                "preds": pred_list,
            }

        prod_v31_summary[cond] = {
            "p2_vad_pass_rate": round(float(np.mean(p2_pass)), 4),
            "p2_median_snr": round(float(np.median(p2_snr)), 2),
            "legacy_prod": _summ(leg_acc_m, leg_preds, leg_probs),
            "v3_1_quarantined": _summ(v31_acc_m, v31_preds, v31_probs),
        }
        print(
            f"  [{cond}] P2_VAD_pass={prod_v31_summary[cond]['p2_vad_pass_rate']*100:.1f}%, "
            f"Legacy AllAcc={prod_v31_summary[cond]['legacy_prod']['all_submitted_acc']*100:.1f}% (Rej={prod_v31_summary[cond]['legacy_prod']['rejection_rate']*100:.1f}%), "
            f"V3.1 AllAcc={prod_v31_summary[cond]['v3_1_quarantined']['all_submitted_acc']*100:.1f}%",
            flush=True,
        )

    # Negative Safety Suite (60 non-speech clips)
    print("[Safety] Testing 60 negative non-speech fixtures (silence, white noise, 60Hz hum, clicks)...", flush=True)
    neg_clips = f33.generate_safety_negative_clips(seed=42)
    safety_res: Dict[str, Dict[str, int]] = {}
    for item in neg_clips:
        kind = item["kind"]
        d = safety_res.setdefault(kind, {"total": 0, "legacy_rejected": 0, "v31_rejected": 0, "v33_p2_rejected": 0})
        d["total"] += 1
        wb = f33.wav_bytes_16k(item["samples"], 16000)
        with audio_analyzer.use_voice_pipeline_override(pipeline="legacy", quarantine_sinhala=False):
            rl = audio_analyzer.analyze_vocal_affect(audio_bytes=wb)
        with audio_analyzer.use_voice_pipeline_override(pipeline="v3_1_p2", quarantine_sinhala=True):
            rv = audio_analyzer.analyze_vocal_affect(audio_bytes=wb)
        adap = vp31.extract_adaptive_summary_v2(item["samples"], 16000)
        if not bool(rl.get("is_reliable", False)) or rl.get("acoustic_profile") == "INSUFFICIENT":
            d["legacy_rejected"] += 1
        if not bool(rv.get("is_reliable", False)) or rv.get("acoustic_profile") == "INSUFFICIENT":
            d["v31_rejected"] += 1
        if not bool(adap.get("usable_audio", False)):
            d["v33_p2_rejected"] += 1

    np.savez_compressed(CACHE_DIR / "actors21_24_stress_v3_3.npz", **stress_arrays)
    (CACHE_DIR / "prod_v31_stress_and_safety.json").write_text(
        json.dumps({"stress": prod_v31_summary, "negative_safety_suite": safety_res}, indent=2),
        encoding="utf-8",
    )
    print("DONE stress & negative safety cache!", flush=True)


if __name__ == "__main__":
    main()
