"""
CAREVORA Phase V3.6.1 — M3 Evaluation Integrity Audit, Controlled 40-Clip Paired Ablation,
DIS/Confused Investigation & Audio Processing Audit
==========================================================================================
Strictly isolated evaluation-only script inside `experimental_phase_v3_6_1/`.
Zero modifications to production code (`main.py`, `audio_analyzer.py`, Flutter),
zero modifications to trained model weights, zero new filters or thresholds introduced.
"""

from __future__ import annotations

import hashlib
import io
import json
import math
import os
import sys
import time
import warnings
import wave
from collections import Counter
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple

warnings.filterwarnings("ignore")

os.environ["OPENBLAS_NUM_THREADS"] = "1"
os.environ["MKL_NUM_THREADS"] = "1"
os.environ["OMP_NUM_THREADS"] = "1"
os.environ["HF_HUB_OFFLINE"] = "1"

import joblib
import numpy as np
import onnxruntime as ort
from scipy.signal import resample_poly, sosfilt
from sklearn.metrics import (
    accuracy_score,
    balanced_accuracy_score,
    classification_report,
    confusion_matrix,
    f1_score,
)

SCRIPTS_DIR = Path(__file__).resolve().parent
V361_DIR = SCRIPTS_DIR.parent
AI_DIR = V361_DIR.parent
REPO_ROOT = AI_DIR.parent
V35_DIR = AI_DIR / "experimental_phase_v3_5"
V34_DIR = AI_DIR / "experimental_phase_v3_4"
V33_DIR = AI_DIR / "experimental_phase_v3_3"
V32_DIR = AI_DIR / "experimental_phase_v3_2"
V2_DIR = AI_DIR / "experimental_voice_pipeline"
OUT_DIR = V361_DIR / "outputs"
OUT_DIR.mkdir(parents=True, exist_ok=True)

for p in (str(AI_DIR), str(V2_DIR), str(V32_DIR), str(V33_DIR), str(V34_DIR / "scripts")):
    if p not in sys.path:
        sys.path.insert(0, p)

import audio_analyzer
import dataset_protocol as dp
import fast_features_v3_4 as ff34
import resampling_ablation as ra
import run_phase_v3_2_evaluation as v32
import vocal_feature_extractor as vfe
import voice_engine_v3_5_live as ve35

CLASSES_5 = ["ANG", "FEA", "HAP", "NEU", "SAD"]
CLASSES_6 = ["ANG", "DIS", "FEA", "HAP", "NEU", "SAD"]
ACTORS_EVAL = ["Actor_21", "Actor_22", "Actor_23", "Actor_24"]


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def to_wav_bytes(samples: np.ndarray, sr: int) -> bytes:
    buf = io.BytesIO()
    with wave.open(buf, "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(int(sr))
        pcm = np.clip(np.asarray(samples, dtype=np.float64), -1.0, 1.0)
        wf.writeframes((pcm * 32767.0).astype("<i2").tobytes())
    return buf.getvalue()


def resample_16k_raw(samples: np.ndarray, sr: int) -> np.ndarray:
    """Standard 16 kHz polyphase resample + DC removal ONLY (no high-pass, no gain match)."""
    y = np.asarray(samples, dtype=np.float64)
    y = np.nan_to_num(y, nan=0.0, posinf=1.0, neginf=-1.0)
    y = y - float(np.mean(y))
    if int(sr) != 16000:
        g = math.gcd(16000, int(sr))
        y = resample_poly(y, 16000 // g, int(sr) // g).astype(np.float64)
    return np.clip(y, -1.0, 1.0)


def apply_hp_only(y_16k: np.ndarray) -> np.ndarray:
    """Applies the exact 65 Hz 2nd-order Butterworth high-pass filter from voice_engine_v3_5_live."""
    if len(y_16k) >= 256:
        y = sosfilt(ve35._HP_SOS_16K, y_16k).astype(np.float64)
        return np.clip(y, -1.0, 1.0)
    return y_16k


def apply_gain_match_only(y_16k: np.ndarray) -> np.ndarray:
    """Applies the exact gain matching function from voice_engine_v3_5_live (target_active_rms=0.038)."""
    return ve35._gain_match_to_studio(y_16k, target_active_rms=0.038)


def active_rms(y: np.ndarray) -> float:
    if len(y) == 0:
        return 0.0
    a = np.abs(y)
    thr = max(1e-4, float(np.percentile(a, 62)))
    act = y[a >= thr]
    return float(np.sqrt(np.mean(act * act))) if len(act) > 0 else float(np.sqrt(np.mean(y * y)))


def run_section_1_leakage_audit() -> Dict[str, Any]:
    """Forensic verification of M3 checkpoints, scalers, PCA, temperature, and speaker splits."""
    p_v33 = V33_DIR / "checkpoints" / "v3_3_int8_6l_pruned.joblib"
    p_v34 = V34_DIR / "artifacts" / "m3_head_6l.joblib"
    p_rir = V35_DIR / "cache" / "rir_models_v3_5.joblib"
    p_onnx = V35_DIR / "artifacts" / "m3_w2v_6l_int8.onnx"
    p_pt = V34_DIR / "artifacts" / "m3_w2v_6l_int8_state.pt"

    ck33 = joblib.load(p_v33)
    ck34 = joblib.load(p_v34)
    rir = joblib.load(p_rir)

    rz33 = np.load(V33_DIR / "cache" / "ravdess_v3_3_198_and_int8.npz", allow_pickle=False)
    X198_all = rz33["X_198"]
    Xw6_all = rz33["X_w2v_6L_int8"]
    y_all = rz33["y"]
    spk_all = rz33["speakers"]

    tr_spks = {f"RAV_{i:02d}" for i in range(1, 17)}
    val_spks = {f"RAV_{i:02d}" for i in range(17, 21)}
    ev_spks = {f"RAV_{i:02d}" for i in range(21, 25)}

    m_tr = np.isin(spk_all, sorted(tr_spks))
    m_val = np.isin(spk_all, sorted(val_spks))
    m_ev = np.isin(spk_all, sorted(ev_spks))

    # Extract serialized StandardScaler means & n_samples_seen_ from m3_head_6l.joblib
    vc34 = ck34["model"]
    pros_pipe = vc34.named_estimators_["pros_198_svm"]
    w2v_pipe = vc34.named_estimators_["w2v_160_lr"]
    joint_pipe = vc34.named_estimators_["joint_svm"]

    sc_p = pros_pipe.named_steps["sel"].transformers_[0][1].named_steps["sc"]
    pca_p = pros_pipe.named_steps["sel"].transformers_[0][1].named_steps["pca"]
    sc_w = w2v_pipe.named_steps["sel"].transformers_[0][1].named_steps["sc"]
    pca_w = w2v_pipe.named_steps["sel"].transformers_[0][1].named_steps["pca"]

    # Compare serialized scaler means against Actors 01-16, Actors 01-20, and Actors 01-24
    mean_p_01_16 = np.mean(X198_all[m_tr], axis=0)
    mean_p_01_20 = np.mean(X198_all[m_tr | m_val], axis=0)
    mean_p_01_24 = np.mean(X198_all, axis=0)

    mean_w_01_16 = np.mean(Xw6_all[m_tr], axis=0)
    mean_w_01_20 = np.mean(Xw6_all[m_tr | m_val], axis=0)
    mean_w_01_24 = np.mean(Xw6_all, axis=0)

    # Verify serialized temperature matches Actors 17-20 validation recomputation
    X_full = np.hstack([X198_all, Xw6_all])
    p_val_recomp = vc34.predict_proba(X_full[m_val])
    t_val_recomp = float(v32.fit_temperature_scaler(p_val_recomp, y_all[m_val], CLASSES_5))
    t_serialized = float(ck34["temperature"])

    # Also verify GroupKFold-24 exact fold speaker splits from run_phase_v3_3_experiments
    from sklearn.model_selection import GroupKFold

    gkf = GroupKFold(n_splits=6)
    gkf_folds = []
    for fidx, (tr_i, te_i) in enumerate(gkf.split(X_full, y_all, groups=spk_all)):
        s_tr_f = sorted(set(spk_all[tr_i].tolist()))
        s_te_f = sorted(set(spk_all[te_i].tolist()))
        overlap = sorted(set(s_tr_f) & set(s_te_f))
        gkf_folds.append({
            "fold": fidx,
            "n_train": int(len(tr_i)),
            "n_test": int(len(te_i)),
            "test_speakers": s_te_f,
            "actors_21_24_in_train": sorted(set(s_tr_f) & ev_spks),
            "actors_21_24_in_test": sorted(set(s_te_f) & ev_spks),
            "train_test_speaker_overlap": overlap,
        })

    # Per-speaker inventory across all 24 RAVDESS actors
    rav_all = dp.load_ravdess_clean_records()
    speaker_rows = []
    for aid in range(1, 25):
        sid = f"RAV_{aid:02d}"
        sub_6c = [r for r in rav_all if r["speaker_id"] == sid]
        sub_5c = [r for r in sub_6c if r["label_5c"] is not None]
        sub_dis = [r for r in sub_6c if r["label_6c"] == "DIS"]
        if aid <= 16:
            role_fixed = "v2_train (M3 head + scalers + PCA fit)"
            in_m3_head = True
            in_temp_cal = False
            in_rir_gate = False
        elif aid <= 20:
            role_fixed = "v2_dev (M3 temperature + RIR gate fit)"
            in_m3_head = False
            in_temp_cal = True
            in_rir_gate = True
        else:
            role_fixed = "v2_quarantined_eval (V1 exposed; GKF-24 & V3.3-V3.5 eval)"
            in_m3_head = False
            in_temp_cal = False
            in_rir_gate = False
        speaker_rows.append({
            "speaker_id": sid,
            "gender": "female" if aid % 2 == 0 else "male",
            "clips_5c": len(sub_5c),
            "clips_dis": len(sub_dis),
            "clips_6c": len(sub_6c),
            "fixed_split_role": role_fixed,
            "in_m3_head_weights": in_m3_head,
            "in_m3_scaler_pca": in_m3_head,
            "in_m3_temp_calibration": in_temp_cal,
            "in_rir_gate_threshold": in_rir_gate,
            "in_gkf24_arch_selection": True,
            "v1_exposure": sub_6c[0]["v1_exposure_status"] if sub_6c else "UNKNOWN",
        })

    return {
        "artifacts": {
            "v3_3_int8_6l_pruned_sha256": sha256_file(p_v33),
            "m3_head_6l_sha256": sha256_file(p_v34),
            "m3_w2v_6l_int8_state_sha256": sha256_file(p_pt),
            "m3_w2v_6l_int8_onnx_sha256": sha256_file(p_onnx),
            "v33_and_v34_head_classes": list(ck34["classes"]),
            "v33_temp": float(ck33["temperature"]),
            "v34_temp": t_serialized,
            "recomputed_val_actors17_20_temp": round(t_val_recomp, 10),
            "temp_abs_diff": float(abs(t_serialized - t_val_recomp)),
        },
        "serialized_weight_forensics": {
            "pros_198_scaler_n_samples_seen": int(sc_p.n_samples_seen_),
            "pros_198_pca_n_samples": int(pca_p.n_samples_),
            "w2v_1536_scaler_n_samples_seen": int(sc_w.n_samples_seen_),
            "w2v_1536_pca_n_samples": int(pca_w.n_samples_),
            "expected_actors_01_16_n": int(np.sum(m_tr)),
            "expected_actors_17_20_n": int(np.sum(m_val)),
            "expected_actors_21_24_n": int(np.sum(m_ev)),
            "pros_mean_max_abs_diff_vs_01_16": float(np.max(np.abs(sc_p.mean_ - mean_p_01_16))),
            "pros_mean_max_abs_diff_vs_01_20": float(np.max(np.abs(sc_p.mean_ - mean_p_01_20))),
            "pros_mean_max_abs_diff_vs_01_24": float(np.max(np.abs(sc_p.mean_ - mean_p_01_24))),
            "w2v_mean_max_abs_diff_vs_01_16": float(np.max(np.abs(sc_w.mean_ - mean_w_01_16))),
            "w2v_mean_max_abs_diff_vs_01_20": float(np.max(np.abs(sc_w.mean_ - mean_w_01_20))),
            "w2v_mean_max_abs_diff_vs_01_24": float(np.max(np.abs(sc_w.mean_ - mean_w_01_24))),
            "rir_m3_clean_n_samples_seen": int(
                rir["m3_clean"].named_estimators_["pros_198_svm"].named_steps["sel"].transformers_[0][1].named_steps["sc"].n_samples_seen_
            ),
            "rir_m3_rir_n_samples_seen": int(
                rir["m3_rir"].named_estimators_["pros_198_svm"].named_steps["sel"].transformers_[0][1].named_steps["sc"].n_samples_seen_
            ),
            "rir_gate_thresh_val_only": float(rir["gate_thresh"]),
        },
        "gkf24_folds": gkf_folds,
        "speaker_table": speaker_rows,
    }


def collect_exact_eval_clips() -> Tuple[List[Dict[str, Any]], List[Dict[str, Any]]]:
    """
    Collects the exact 40 5-class clips (4 actors x 5 emotions x 2 clips) and
    the exact 8 DIS clips (4 actors x 1 emotion x 2 clips) from Actors 21-24.
    """
    clips_40: List[Dict[str, Any]] = []
    clips_8_dis: List[Dict[str, Any]] = []
    base = AI_DIR / "data" / "ravdess" / "audio_speech"

    for actor in ACTORS_EVAL:
        for code, gt in [("01", "NEU"), ("03", "HAP"), ("04", "SAD"), ("05", "ANG"), ("06", "FEA")]:
            for p in sorted((base / actor).glob(f"03-01-{code}-*.wav"))[:2]:
                clips_40.append({
                    "actor": actor,
                    "speaker_id": f"RAV_{actor.split('_')[1]}",
                    "code": code,
                    "gt": gt,
                    "filename": p.name,
                    "path": str(p),
                })
        for p in sorted((base / actor).glob("03-01-07-*.wav"))[:2]:
            clips_8_dis.append({
                "actor": actor,
                "speaker_id": f"RAV_{actor.split('_')[1]}",
                "code": "07",
                "gt": "DIS",
                "filename": p.name,
                "path": str(p),
            })

    assert len(clips_40) == 40, f"Expected 40 clips, got {len(clips_40)}"
    assert len(clips_8_dis) == 8, f"Expected 8 DIS clips, got {len(clips_8_dis)}"
    return clips_40, clips_8_dis


def eval_m3_single(
    y_16k: np.ndarray,
    sess: ort.InferenceSession,
    m3_head: Dict[str, Any],
) -> Tuple[Optional[str], Optional[np.ndarray], Optional[np.ndarray], Optional[np.ndarray]]:
    """
    Runs M3 (198-dim prosody via fast_features_v3_4 + 6-layer Wav2Vec2 ONNX INT8 +
    temperature-calibrated m3_head_6l) on a prepared 16 kHz float64 waveform.
    Returns (pred_label, cal_probs_5, feat_198, w2v_emb_1536). Returns None pred if rejected.
    """
    f198_res = ff34.extract_features_198_fused(y_16k, 16000)
    if f198_res is None:
        return None, None, None, None
    f198 = f198_res[0].astype(np.float64)
    h6 = sess.run(["last_hidden_state"], {"input_values": y_16k.astype(np.float32)[None, :]})[0][0]
    w_emb = np.concatenate([h6.mean(axis=0), h6.std(axis=0)]).astype(np.float64)
    x_cat = np.concatenate([f198, w_emb])[None, :]
    raw_p = m3_head["model"].predict_proba(x_cat)[0]
    cal_p = v32.apply_temperature(raw_p[None, :], float(m3_head["temperature"]))[0]
    pred = CLASSES_5[int(np.argmax(cal_p))]
    return pred, cal_p, f198, w_emb


def compute_5c_metrics(
    y_true: List[str],
    y_pred: List[str],
    extra_cols: Optional[List[str]] = None,
) -> Dict[str, Any]:
    """
    Computes exact 5-class Accuracy, Macro-F1, UAR, per-class Precision & Recall,
    confusion matrix, and rejected clip count over the exact fixed denominator N=len(y_true).
    """
    n = len(y_true)
    rejected_count = sum(1 for p in y_pred if p in ("REJECTED", "INSUFFICIENT", "NO_SPEECH"))
    dis_leak_count = sum(1 for p in y_pred if p == "DIS")

    correct = sum(1 for yt, yp in zip(y_true, y_pred) if yt == yp)
    acc = correct / float(n)

    # Per-class precision & recall strictly for the 5 target classes over all N clips
    per_class = {}
    recalls = []
    f1s = []
    for c in CLASSES_5:
        tp = sum(1 for yt, yp in zip(y_true, y_pred) if yt == c and yp == c)
        fp = sum(1 for yt, yp in zip(y_true, y_pred) if yt != c and yp == c)
        fn = sum(1 for yt, yp in zip(y_true, y_pred) if yt == c and yp != c)
        prec = tp / float(tp + fp) if (tp + fp) > 0 else 0.0
        rec = tp / float(tp + fn) if (tp + fn) > 0 else 0.0
        f1 = (2.0 * prec * rec / (prec + rec)) if (prec + rec) > 0 else 0.0
        per_class[c] = {
            "precision": round(prec, 4),
            "recall": round(rec, 4),
            "f1": round(f1, 4),
            "support": int(tp + fn),
            "predicted_count": int(tp + fp),
        }
        recalls.append(rec)
        f1s.append(f1)

    macro_f1 = float(np.mean(f1s))
    uar = float(np.mean(recalls))

    col_labels = list(CLASSES_5) + (extra_cols or [])
    cm_mat = []
    for r_lbl in CLASSES_5:
        row = [sum(1 for yt, yp in zip(y_true, y_pred) if yt == r_lbl and yp == c_lbl) for c_lbl in col_labels]
        cm_mat.append(row)

    return {
        "n_total": n,
        "correct_count": int(correct),
        "rejected_count": int(rejected_count),
        "out_of_set_dis_count": int(dis_leak_count),
        "accuracy": round(acc, 4),
        "macro_f1": round(macro_f1, 4),
        "uar": round(uar, 4),
        "per_class": per_class,
        "cm_rows": CLASSES_5,
        "cm_cols": col_labels,
        "confusion_matrix": cm_mat,
    }


def run_ablation_for_scale(
    clips_40: List[Dict[str, Any]],
    scale_factor: float,
    sess: ort.InferenceSession,
    m3_head: Dict[str, Any],
) -> Dict[str, Any]:
    """
    Runs all 5 paired arms (A, B, C, D, E) on the exact same 40 clips at a given input scale.
    Also captures per-clip features & embeddings for Arms A..D for the Section 4 Audio Processing Audit.
    """
    y_true = [c["gt"] for c in clips_40]
    preds: Dict[str, List[str]] = {k: [] for k in ("A_orig", "B_gain", "C_hp", "D_gain_hp", "E_new_engine")}
    arm_feats: Dict[str, List[Optional[np.ndarray]]] = {k: [] for k in ("A_orig", "B_gain", "C_hp", "D_gain_hp")}
    arm_embs: Dict[str, List[Optional[np.ndarray]]] = {k: [] for k in ("A_orig", "B_gain", "C_hp", "D_gain_hp")}
    arm_rms: Dict[str, List[float]] = {k: [] for k in ("A_orig", "B_gain", "C_hp", "D_gain_hp")}
    per_clip_rows = []

    for c in clips_40:
        s, sr, _ = audio_analyzer._decode_audio_bytes(Path(c["path"]).read_bytes())
        s_scaled = np.clip(s * scale_factor, -1.0, 1.0)
        y_a = resample_16k_raw(s_scaled, sr)
        y_b = apply_gain_match_only(y_a)
        y_c = apply_hp_only(y_a)
        y_d = apply_gain_match_only(y_c)

        clip_rec: Dict[str, Any] = {
            "filename": c["filename"],
            "actor": c["actor"],
            "gt": c["gt"],
        }

        for arm_key, y_arm in (("A_orig", y_a), ("B_gain", y_b), ("C_hp", y_c), ("D_gain_hp", y_d)):
            arm_rms[arm_key].append(active_rms(y_arm))
            pred, probs, f198, w_emb = eval_m3_single(y_arm, sess, m3_head)
            lbl = pred if pred is not None else "REJECTED"
            preds[arm_key].append(lbl)
            arm_feats[arm_key].append(f198)
            arm_embs[arm_key].append(w_emb)
            clip_rec[arm_key] = {
                "pred": lbl,
                "conf": round(float(np.max(probs)), 4) if probs is not None else 0.0,
                "active_rms": round(active_rms(y_arm), 5),
            }

        # Arm E: Exact untouched voice_engine_v3_5_live.analyze_vocal_v3_5_live on WAV encoded from s_scaled
        wav_e = to_wav_bytes(s_scaled, sr)
        res_e = ve35.analyze_vocal_v3_5_live(wav_e, audio_analyzer._decode_audio_bytes)
        pred_e = str(res_e.get("acoustic_profile", "INSUFFICIENT"))
        if not res_e.get("is_reliable", False):
            pred_e = "REJECTED"
        preds["E_new_engine"].append(pred_e)
        clip_rec["E_new_engine"] = {
            "pred": pred_e,
            "status": res_e.get("status"),
            "conf": float(res_e.get("confidence", 0.0)),
            "probs": res_e.get("probabilities", {}),
            "active_model": res_e.get("model_evaluation", {}).get("active_speech_model"),
        }
        per_clip_rows.append(clip_rec)

    metrics_by_arm = {
        "A_orig": compute_5c_metrics(y_true, preds["A_orig"], extra_cols=["REJECTED"]),
        "B_gain": compute_5c_metrics(y_true, preds["B_gain"], extra_cols=["REJECTED"]),
        "C_hp": compute_5c_metrics(y_true, preds["C_hp"], extra_cols=["REJECTED"]),
        "D_gain_hp": compute_5c_metrics(y_true, preds["D_gain_hp"], extra_cols=["REJECTED"]),
        "E_new_engine": compute_5c_metrics(y_true, preds["E_new_engine"], extra_cols=["DIS", "REJECTED"]),
    }

    # Pairwise clip flip audit vs Arm A
    flips_vs_a = {}
    for arm_key in ("B_gain", "C_hp", "D_gain_hp", "E_new_engine"):
        a_right_x_wrong = []
        a_wrong_x_right = []
        both_right = 0
        both_wrong = 0
        for row in per_clip_rows:
            gt = row["gt"]
            pa = row["A_orig"]["pred"]
            px = row[arm_key]["pred"]
            ra_ok = (pa == gt)
            rx_ok = (px == gt)
            if ra_ok and rx_ok:
                both_right += 1
            elif (not ra_ok) and (not rx_ok):
                both_wrong += 1
            elif ra_ok and not rx_ok:
                a_right_x_wrong.append({"file": row["filename"], "gt": gt, "A": pa, arm_key: px})
            else:
                a_wrong_x_right.append({"file": row["filename"], "gt": gt, "A": pa, arm_key: px})
        flips_vs_a[arm_key] = {
            "both_right": both_right,
            "both_wrong": both_wrong,
            "degraded_count": len(a_right_x_wrong),
            "improved_count": len(a_wrong_x_right),
            "net_delta_clips": len(a_wrong_x_right) - len(a_right_x_wrong),
            "degraded_clips": a_right_x_wrong,
            "improved_clips": a_wrong_x_right,
        }

    return {
        "scale_factor": scale_factor,
        "attenuation_db": round(20.0 * math.log10(scale_factor), 2),
        "metrics_by_arm": metrics_by_arm,
        "flips_vs_A": flips_vs_a,
        "per_clip_rows": per_clip_rows,
        "_internal_feats": arm_feats,
        "_internal_embs": arm_embs,
        "_internal_rms": arm_rms,
    }


def run_section_3_dis_audit(
    clips_8_dis: List[Dict[str, Any]],
    clips_40_5c: List[Dict[str, Any]],
    sess: ort.InferenceSession,
    m3_head: Dict[str, Any],
) -> Dict[str, Any]:
    """Full mechanistic evaluation of the 8 DIS clips + supplementary check on all 32 Actors 21-24 DIS clips."""
    rav6 = joblib.load(AI_DIR / "models" / "carevora_vocal_ravdess_model.joblib")
    ve35._ensure_models_loaded()

    def _trace_dis_clips(clip_list: List[Dict[str, Any]], scale_factor: float) -> Dict[str, Any]:
        rows = []
        for c in clip_list:
            s, sr, _ = audio_analyzer._decode_audio_bytes(Path(c["path"]).read_bytes())
            s_sc = np.clip(s * scale_factor, -1.0, 1.0)
            y_orig = resample_16k_raw(s_sc, sr)

            # 1. Pure M3 (original 16k audio)
            m3_pred, m3_probs, _, _ = eval_m3_single(y_orig, sess, m3_head)
            m3_pmap = {k: round(float(v), 4) for k, v in zip(CLASSES_5, m3_probs)} if m3_probs is not None else {}

            # 2. Legacy 6-class RAVDESS model (supports DIS)
            f177_res = vfe.extract_features_from_waveform(y_orig, 16000)
            if f177_res is not None:
                rp = rav6["model"].predict_proba(f177_res[0].reshape(1, -1))[0]
                r_cls = [str(x) for x in rav6["classes"]]
                rav_pmap = {k: round(float(v), 4) for k, v in zip(r_cls, rp)}
                rav_pred = r_cls[int(np.argmax(rp))]
            else:
                rav_pmap = {}
                rav_pred = "REJECTED"

            # 3. Exact trace of voice_engine_v3_5_live internal DIS gating signals
            y_hp = ve35._preprocess_16k_clean(s_sc, sr)
            y_trim, summ, gate_ok, gate_reason = ve35._adaptive_vad_and_trim(y_hp)
            y_gm = ve35._gain_match_to_studio(y_trim, target_active_rms=0.038)
            f198_e = ve35.extract_198_features(y_gm)
            pros_prior, is_laugh = ve35._prosody_6c_prior(summ, f198_e if f198_e is not None else np.zeros(198))
            res_e = ve35.analyze_vocal_v3_5_live(to_wav_bytes(s_sc, sr), audio_analyzer._decode_audio_bytes)

            # Compute M3 probs inside new engine's preprocessed path to see m3_top
            h6_e = sess.run(["last_hidden_state"], {"input_values": y_gm.astype(np.float32)[None, :]})[0][0]
            x_e = np.concatenate([f198_e, h6_e.mean(0), h6_e.std(0)])[None, :]
            p5_e = ve35._temp_scale_probs(m3_head["model"].predict_proba(x_e)[0], float(m3_head["temperature"]))
            m3_top_in_ve = float(np.max(p5_e))
            m3_pred_in_ve = CLASSES_5[int(np.argmax(p5_e))]

            rows.append({
                "filename": c["filename"],
                "actor": c["actor"],
                "m3_orig_pred": m3_pred or "REJECTED",
                "m3_orig_probs": m3_pmap,
                "ravdess_6c_pred": rav_pred,
                "ravdess_6c_dis_prob": rav_pmap.get("DIS", 0.0),
                "new_engine_pred": res_e.get("acoustic_profile"),
                "new_engine_status": res_e.get("status"),
                "new_engine_probs": res_e.get("probabilities", {}),
                "ve_internal_m3_pred": m3_pred_in_ve,
                "ve_internal_m3_top_prob": round(m3_top_in_ve, 4),
                "ve_m3_entropy_high_triggered": bool(m3_top_in_ve < 0.54),
                "ve_prosody_dis_prior": round(float(pros_prior["DIS"]), 4),
                "ve_dis_hesitation_triggered": bool(pros_prior["DIS"] >= 0.21),
                "ve_gate_ok": bool(gate_ok),
            })

        return {
            "n_clips": len(rows),
            "scale_factor": scale_factor,
            "m3_orig_pred_counts": dict(Counter(r["m3_orig_pred"] for r in rows)),
            "ravdess_6c_pred_counts": dict(Counter(r["ravdess_6c_pred"] for r in rows)),
            "new_engine_pred_counts": dict(Counter(r["new_engine_pred"] for r in rows)),
            "m3_maps_dis_to_ang_count": sum(1 for r in rows if r["m3_orig_pred"] == "ANG"),
            "new_engine_maps_dis_to_ang_count": sum(1 for r in rows if r["new_engine_pred"] == "ANG"),
            "new_engine_correct_dis_count": sum(1 for r in rows if r["new_engine_pred"] == "DIS"),
            "ravdess_6c_correct_dis_count": sum(1 for r in rows if r["ravdess_6c_pred"] == "DIS"),
            "rows": rows,
        }

    # Check false-positive DIS rate of legacy 6-class RAVDESS on the 40 non-DIS clips (at 1.0x)
    rav6_fp_dis_on_40 = []
    for c in clips_40_5c:
        s, sr, _ = audio_analyzer._decode_audio_bytes(Path(c["path"]).read_bytes())
        y_orig = resample_16k_raw(s, sr)
        f177_res = vfe.extract_features_from_waveform(y_orig, 16000)
        if f177_res is not None:
            rp = rav6["model"].predict_proba(f177_res[0].reshape(1, -1))[0]
            r_cls = [str(x) for x in rav6["classes"]]
            pred_r = r_cls[int(np.argmax(rp))]
            if pred_r == "DIS":
                rav6_fp_dis_on_40.append({"file": c["filename"], "gt": c["gt"], "rav_dis_prob": round(float(rp[r_cls.index("DIS")]), 4)})

    # Supplementary all 32 Actors 21-24 DIS clips
    all_32_dis = [
        {"actor": f"Actor_{r['speaker_id'].split('_')[1]}", "filename": r["filename"], "path": r["full_path"]}
        for r in dp.load_ravdess_clean_records()
        if r["speaker_id"] in {"RAV_21", "RAV_22", "RAV_23", "RAV_24"} and r["label_6c"] == "DIS"
    ]

    return {
        "m3_supported_classes": list(m3_head["classes"]),
        "m3_supports_dis": "DIS" in m3_head["classes"],
        "ravdess_code_07_true_label": "Disgust (RAVDESS modality code 07; mapped to 'Confused' in CAREVORA UI)",
        "primary_8_clips_orig_1x": _trace_dis_clips(clips_8_dis, 1.0),
        "primary_8_clips_quiet_008x": _trace_dis_clips(clips_8_dis, 0.08),
        "supplementary_32_clips_orig_1x_summary": {
            k: v for k, v in _trace_dis_clips(all_32_dis, 1.0).items() if k != "rows"
        },
        "legacy_ravdess_6c_false_dis_on_40_non_dis_clips": {
            "count": len(rav6_fp_dis_on_40),
            "rate": round(len(rav6_fp_dis_on_40) / 40.0, 4),
            "by_true_class": dict(Counter(x["gt"] for x in rav6_fp_dis_on_40)),
        },
    }


def run_section_4_audio_processing_audit(
    clips_40: List[Dict[str, Any]],
    abl_1x: Dict[str, Any],
    abl_008x: Dict[str, Any],
    m3_head: Dict[str, Any],
) -> Dict[str, Any]:
    """
    Quantifies exact acoustic, prosodic, and embedding distribution shifts introduced by
    gain matching (`target_active_rms=0.038`) and 65 Hz high-pass filtering relative to:
      1. M3's training set (`Actors 01-16`, n=704) amplitude & scaler distributions.
      2. Original audio (`Arm A`) per-feature pitch, energy, spectral tilt, and Wav2Vec2 drift.
    """
    # 1. Measure M3 training distribution (Actors 01-16) active RMS per class!
    rav_tr = [
        r for r in dp.load_ravdess_clean_records()
        if r["label_5c"] is not None and r["speaker_id"] in {f"RAV_{i:02d}" for i in range(1, 17)}
    ]
    tr_rms_by_class: Dict[str, List[float]] = {c: [] for c in CLASSES_5}
    for r in rav_tr:
        s, sr, _ = audio_analyzer._decode_audio_bytes(Path(r["full_path"]).read_bytes())
        y16 = resample_16k_raw(s, sr)
        tr_rms_by_class[r["label_5c"]].append(active_rms(y16))

    train_rms_summary = {
        c: {
            "n": len(vals),
            "mean": round(float(np.mean(vals)), 5),
            "median": round(float(np.median(vals)), 5),
            "p10": round(float(np.percentile(vals, 10)), 5),
            "p90": round(float(np.percentile(vals, 90)), 5),
        }
        for c, vals in tr_rms_by_class.items()
    }

    # 2. Extract training StandardScaler stats from m3_head_6l.joblib
    vc = m3_head["model"]
    sc_p = vc.named_estimators_["pros_198_svm"].named_steps["sel"].transformers_[0][1].named_steps["sc"]
    sc_w = vc.named_estimators_["w2v_160_lr"].named_steps["sel"].transformers_[0][1].named_steps["sc"]
    p_mean, p_scale = sc_p.mean_, np.maximum(sc_p.scale_, 1e-8)
    w_mean, w_scale = sc_w.mean_, np.maximum(sc_w.scale_, 1e-8)

    # Named feature indices inside 198-dim vector (see vocal_feature_extractor.py + fast_features_v3_4.py)
    key_feat_indices = {
        "f0_mean_hz": 152,
        "f0_median_hz": 153,
        "f0_iqr_semitones": 154,
        "f0_cv": 156,
        "f0_jitter": 157,
        "f0_slope_hz_per_sec": 158,
        "harmonicity_mean": 159,
        "spectral_centroid_mean_hz": 161,
        "spectral_flatness_mean": 165,
        "high_freq_ratio_mean": 167,
        "rms_log10_mean": 170,
        "crest_factor": 173,
        "pause_ratio_v33": 177,
        "low_high_ratio_db": 186,
        "spectral_tilt_slope": 187,
        "subband_100_300_ratio": 188,
        "raw_act_rms_log10_v33": 195,
    }

    def _summarize_scale_shift(abl: Dict[str, Any]) -> Dict[str, Any]:
        feats = abl["_internal_feats"]
        embs = abl["_internal_embs"]
        rmss = abl["_internal_rms"]

        # Valid indices where Arm A succeeded
        valid_a = [i for i in range(40) if feats["A_orig"][i] is not None and embs["A_orig"][i] is not None]
        arm_drift = {}
        for arm_k in ("A_orig", "B_gain", "C_hp", "D_gain_hp"):
            v_idx = [i for i in range(40) if feats[arm_k][i] is not None and embs[arm_k][i] is not None]
            if not v_idx:
                arm_drift[arm_k] = {"valid_n": 0}
                continue
            F = np.vstack([feats[arm_k][i] for i in v_idx])
            W = np.vstack([embs[arm_k][i] for i in v_idx])
            # Mean absolute Z-score distance from M3 training StandardScaler distribution
            z_p_train = float(np.mean(np.abs((F - p_mean) / p_scale)))
            z_w_train = float(np.mean(np.abs((W - w_mean) / w_scale)))
            # RMS by class
            cls_rms = {}
            for c in CLASSES_5:
                cr = [rmss[arm_k][i] for i in range(40) if clips_40[i]["gt"] == c]
                cls_rms[c] = round(float(np.mean(cr)), 5)

            # Direct shift vs Arm A on shared valid clips
            shared = [i for i in v_idx if i in valid_a]
            if shared and arm_k != "A_orig":
                Fa = np.vstack([feats["A_orig"][i] for i in shared])
                Fx = np.vstack([feats[arm_k][i] for i in shared])
                Wa = np.vstack([embs["A_orig"][i] for i in shared])
                Wx = np.vstack([embs[arm_k][i] for i in shared])
                w_cos = [
                    float(np.dot(Wa[j], Wx[j]) / max(np.linalg.norm(Wa[j]) * np.linalg.norm(Wx[j]), 1e-12))
                    for j in range(len(shared))
                ]
                w_l2 = [float(np.linalg.norm(Wx[j] - Wa[j])) for j in range(len(shared))]
                f_delta = {}
                for fn, fidx in key_feat_indices.items():
                    f_delta[fn] = {
                        "mean_signed_delta": round(float(np.mean(Fx[:, fidx] - Fa[:, fidx])), 5),
                        "mean_abs_delta": round(float(np.mean(np.abs(Fx[:, fidx] - Fa[:, fidx]))), 5),
                        "mean_abs_z_shift": round(float(np.mean(np.abs(Fx[:, fidx] - Fa[:, fidx]) / p_scale[fidx])), 4),
                    }
            else:
                w_cos = [1.0]
                w_l2 = [0.0]
                f_delta = {}

            arm_drift[arm_k] = {
                "valid_n": len(v_idx),
                "mean_active_rms_by_class": cls_rms,
                "pros198_mean_abs_z_from_train": round(z_p_train, 4),
                "w2v1536_mean_abs_z_from_train": round(z_w_train, 4),
                "w2v_cosine_sim_vs_arm_A": round(float(np.mean(w_cos)), 5),
                "w2v_l2_dist_vs_arm_A": round(float(np.mean(w_l2)), 4),
                "key_feature_shifts_vs_arm_A": f_delta,
            }
        return arm_drift

    # Also measure soft-limiter clipping rate & exact gain range applied by gain matching at 1.0x and 0.08x
    gm_stats = {}
    for label, sf in (("orig_1x", 1.0), ("quiet_008x", 0.08)):
        gains = []
        tanh_clipped_clips = 0
        for c in clips_40:
            s, sr, _ = audio_analyzer._decode_audio_bytes(Path(c["path"]).read_bytes())
            y16 = resample_16k_raw(s * sf, sr)
            arms = active_rms(y16)
            g = float(np.clip(0.038 / max(arms, 1e-5), 0.25, 65.0))
            gains.append(g)
            if float(np.max(np.abs(y16 * g))) > 0.85:
                tanh_clipped_clips += 1
        gm_stats[label] = {
            "min_gain": round(float(np.min(gains)), 3),
            "median_gain": round(float(np.median(gains)), 3),
            "max_gain": round(float(np.max(gains)), 3),
            "clips_hitting_tanh_limiter_gt_085": int(tanh_clipped_clips),
        }

    return {
        "m3_training_actors_01_16_active_rms_by_class": train_rms_summary,
        "gain_matching_dynamics": gm_stats,
        "shifts_at_orig_1x": _summarize_scale_shift(abl_1x),
        "shifts_at_quiet_008x": _summarize_scale_shift(abl_008x),
    }


def main():
    t0 = time.perf_counter()
    print("[V3.6.1 1/4] Auditing M3 training leakage & serialized scaler/temperature forensics...", flush=True)
    sec1 = run_section_1_leakage_audit()

    print("[V3.6.1 2/4] Loading M3 ONNX INT8 + head and running 40-clip controlled paired ablation...", flush=True)
    so = ort.SessionOptions()
    so.intra_op_num_threads = 4
    so.inter_op_num_threads = 1
    so.graph_optimization_level = ort.GraphOptimizationLevel.ORT_ENABLE_ALL
    sess = ort.InferenceSession(str(V35_DIR / "artifacts" / "m3_w2v_6l_int8.onnx"), sess_options=so, providers=["CPUExecutionProvider"])
    m3_head = joblib.load(V34_DIR / "artifacts" / "m3_head_6l.joblib")

    clips_40, clips_8_dis = collect_exact_eval_clips()
    abl_1x = run_ablation_for_scale(clips_40, 1.0, sess, m3_head)
    abl_008x = run_ablation_for_scale(clips_40, 0.08, sess, m3_head)

    # Also check full Actors 21-24 5-class set (n=176) at 1.0x for Arms A..D as supplementary context
    rav_ev176 = [
        {
            "actor": f"Actor_{r['speaker_id'].split('_')[1]}",
            "speaker_id": r["speaker_id"],
            "gt": r["label_5c"],
            "filename": r["filename"],
            "path": r["full_path"],
        }
        for r in dp.load_ravdess_clean_records()
        if r["label_5c"] is not None and r["speaker_id"] in {"RAV_21", "RAV_22", "RAV_23", "RAV_24"}
    ]
    full176_preds: Dict[str, List[str]] = {k: [] for k in ("A_orig", "B_gain", "C_hp", "D_gain_hp")}
    y176 = [r["gt"] for r in rav_ev176]
    for r in rav_ev176:
        s, sr, _ = audio_analyzer._decode_audio_bytes(Path(r["path"]).read_bytes())
        ya = resample_16k_raw(s, sr)
        yb = apply_gain_match_only(ya)
        yc = apply_hp_only(ya)
        yd = apply_gain_match_only(yc)
        for ak, yy in (("A_orig", ya), ("B_gain", yb), ("C_hp", yc), ("D_gain_hp", yd)):
            pr, _, _, _ = eval_m3_single(yy, sess, m3_head)
            full176_preds[ak].append(pr if pr is not None else "REJECTED")
    full176_summary = {
        ak: {
            "n_total": 176,
            "accuracy": compute_5c_metrics(y176, full176_preds[ak], ["REJECTED"])["accuracy"],
            "macro_f1": compute_5c_metrics(y176, full176_preds[ak], ["REJECTED"])["macro_f1"],
            "uar": compute_5c_metrics(y176, full176_preds[ak], ["REJECTED"])["uar"],
            "rejected_count": compute_5c_metrics(y176, full176_preds[ak], ["REJECTED"])["rejected_count"],
        }
        for ak in ("A_orig", "B_gain", "C_hp", "D_gain_hp")
    }

    print("[V3.6.1 3/4] Running separate 8-clip DIS/Confused audit...", flush=True)
    sec3 = run_section_3_dis_audit(clips_8_dis, clips_40, sess, m3_head)

    print("[V3.6.1 4/4] Running Section 4 audio processing & distribution-shift audit...", flush=True)
    sec4 = run_section_4_audio_processing_audit(clips_40, abl_1x, abl_008x, m3_head)

    # Strip large numpy arrays before saving JSON
    def _clean_abl(d: Dict[str, Any]) -> Dict[str, Any]:
        return {k: v for k, v in d.items() if not k.startswith("_internal_")}

    out_payload = {
        "audit_id": "CAREVORA_PHASE_V3_6_1_EVALUATION_INTEGRITY_AND_ABLATION",
        "elapsed_sec": round(time.perf_counter() - t0, 2),
        "clip_manifests": {
            "clips_40_5c": [{"filename": c["filename"], "actor": c["actor"], "gt": c["gt"]} for c in clips_40],
            "clips_8_dis": [{"filename": c["filename"], "actor": c["actor"], "gt": c["gt"]} for c in clips_8_dis],
        },
        "section_1_leakage_audit": sec1,
        "section_2_paired_ablation_orig_1x_n40": _clean_abl(abl_1x),
        "section_2_paired_ablation_quiet_008x_n40": _clean_abl(abl_008x),
        "section_2_supplementary_full_actors21_24_1x_n176": full176_summary,
        "section_3_dis_audit": sec3,
        "section_4_audio_processing_audit": sec4,
    }
    out_path = OUT_DIR / "phase_v3_6_1_audit_results.json"
    out_path.write_text(json.dumps(out_payload, indent=2), encoding="utf-8")
    print(f"\nSaved {out_path} ({out_path.stat().st_size} bytes) in {out_payload['elapsed_sec']}s", flush=True)

    # Print crisp console digest
    print("\n=== SECTION 1: M3 WEIGHT FORENSICS ===", flush=True)
    wf = sec1["serialized_weight_forensics"]
    print(f"pros_198 scaler n={wf['pros_198_scaler_n_samples_seen']} (expected 01-16={wf['expected_actors_01_16_n']}), max|diff| vs 01-16={wf['pros_mean_max_abs_diff_vs_01_16']:.2e}, vs 01-24={wf['pros_mean_max_abs_diff_vs_01_24']:.4f}")
    print(f"w2v_1536 scaler n={wf['w2v_1536_scaler_n_samples_seen']}, max|diff| vs 01-16={wf['w2v_mean_max_abs_diff_vs_01_16']:.2e}, vs 01-24={wf['w2v_mean_max_abs_diff_vs_01_24']:.4f}")
    print(f"temp serialized={sec1['artifacts']['v34_temp']} vs recomputed_17_20={sec1['artifacts']['recomputed_val_actors17_20_temp']} (diff={sec1['artifacts']['temp_abs_diff']:.2e})")

    for title, abl in [("ORIG 1.0x (n=40)", abl_1x), ("QUIET 0.08x / -21.9 dB (n=40)", abl_008x)]:
        print(f"\n=== SECTION 2: {title} ===", flush=True)
        for ak, m in abl["metrics_by_arm"].items():
            print(f"  {ak:13s}: Acc={m['accuracy']*100:5.2f}% ({m['correct_count']}/40) | MF1={m['macro_f1']*100:5.2f}% | UAR={m['uar']*100:5.2f}% | Rej={m['rejected_count']} | DIS_leak={m['out_of_set_dis_count']}")

    print("\n=== SUPPLEMENTARY FULL ACTORS 21-24 1.0x (n=176) ===", flush=True)
    for ak, m in full176_summary.items():
        print(f"  {ak:13s}: Acc={m['accuracy']*100:5.2f}% | MF1={m['macro_f1']*100:5.2f}% | UAR={m['uar']*100:5.2f}% | Rej={m['rejected_count']}")

    print("\n=== SECTION 3: 8 DIS CLIPS ===", flush=True)
    for tag in ("primary_8_clips_orig_1x", "primary_8_clips_quiet_008x"):
        d = sec3[tag]
        print(f"  {tag}: M3_orig={d['m3_orig_pred_counts']} | NewEngine={d['new_engine_pred_counts']} | RAV6C={d['ravdess_6c_pred_counts']}")
    print("  RAV6C false DIS on 40 non-DIS clips:", sec3["legacy_ravdess_6c_false_dis_on_40_non_dis_clips"])

    print("\n=== SECTION 4: TRAIN RMS BY CLASS (Actors 01-16) ===", flush=True)
    for c, v in sec4["m3_training_actors_01_16_active_rms_by_class"].items():
        print(f"  {c}: mean={v['mean']:.5f}, median={v['median']:.5f}, p10={v['p10']:.5f}, p90={v['p90']:.5f}")
    print("  W2V z-drift from train (1.0x):", {k: v["w2v1536_mean_abs_z_from_train"] for k, v in sec4["shifts_at_orig_1x"].items()})
    print("  W2V z-drift from train (0.08x):", {k: v["w2v1536_mean_abs_z_from_train"] for k, v in sec4["shifts_at_quiet_008x"].items()})


if __name__ == "__main__":
    main()
