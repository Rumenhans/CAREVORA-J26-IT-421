"""
CAREVORA Phase V3.2 — Controlled Model Evaluation, Calibration & CPU Benchmark
==============================================================================
Strictly isolated research experiment comparing:
  1. Production Legacy Voice Pipeline (`legacy`)
  2. Phase V3.1 Combined Pipeline (`v3_1_p2`, Sinhala quarantined -> RAVDESS 6C)
  3. Exp 4: Frozen Wav2Vec2-base-superb-er 1536-dim Linear/Calibrated Probe (5C)
  4. Exp 5: Wav2Vec2 (PCA-96) + CAREVORA Prosody/MFCC 177-dim (PCA-64) Fusion (5C)

Does NOT modify any production code, pilot config, or trained model weights.
"""

import ctypes
import ctypes.wintypes as wt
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
from typing import Any, Dict, List, Optional, Tuple

os.environ["OPENBLAS_NUM_THREADS"] = "1"
os.environ["MKL_NUM_THREADS"] = "1"
os.environ["OMP_NUM_THREADS"] = "1"
os.environ["HF_HUB_OFFLINE"] = "1"

import joblib
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np
from scipy.optimize import minimize_scalar
from sklearn.calibration import CalibratedClassifierCV
from sklearn.compose import ColumnTransformer
from sklearn.decomposition import PCA
from sklearn.ensemble import VotingClassifier
from sklearn.isotonic import IsotonicRegression
from sklearn.linear_model import LogisticRegression
from sklearn.metrics import (
    accuracy_score,
    balanced_accuracy_score,
    classification_report,
    confusion_matrix,
    f1_score,
    log_loss,
    precision_score,
    recall_score,
)
from sklearn.model_selection import GroupKFold
from sklearn.pipeline import Pipeline
from sklearn.preprocessing import StandardScaler
from sklearn.svm import SVC

CURRENT_DIR = Path(__file__).resolve().parent
AI_DIR = CURRENT_DIR.parent
REPO_ROOT = AI_DIR.parent
V2_DIR = AI_DIR / "experimental_voice_pipeline"
OUT_DIR = CURRENT_DIR / "outputs"
OUT_DIR.mkdir(parents=True, exist_ok=True)

for p in (str(AI_DIR), str(V2_DIR)):
    if p not in sys.path:
        sys.path.insert(0, p)

import audio_analyzer
import vocal_feature_extractor as vfe
import dataset_protocol as dp
import resampling_ablation as ra

CLASSES_5 = ["ANG", "FEA", "HAP", "NEU", "SAD"]
CLASSES_6 = ["ANG", "DIS", "FEA", "HAP", "NEU", "SAD"]

PROTECTED_ARTIFACTS = [
    AI_DIR / "audio_analyzer.py",
    AI_DIR / "main.py",
    AI_DIR / "pilot_voice_config.json",
    AI_DIR / "models" / "carevora_vocal_model.joblib",
    AI_DIR / "models" / "carevora_vocal_ravdess_model.joblib",
    AI_DIR / "models" / "carevora_vocal_sinhala_model.joblib",
    AI_DIR / "models" / "carevora_high_risk_model.joblib",
    AI_DIR / "models" / "carevora_trajectory_model.joblib",
    AI_DIR / "models" / "carevora_cognitive_model.joblib",
    AI_DIR / "models" / "face_detection_yunet_2023mar.onnx",
    AI_DIR / "clean_seed_emotion.pth",
    AI_DIR / "emotion_model.pth",
    AI_DIR / "emotion_model_checkpoint.pth",
    AI_DIR / "emotion_model_synthetic.pth",
    AI_DIR / "emotion_synthetic_calibrator.joblib",
    AI_DIR / "resnet18_emotion_synthetic.pth",
]


def sha256_file(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest().upper()


def get_win_mem_mb() -> Dict[str, float]:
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


def _find_w2v_snapshot() -> Path:
    hub_root = Path(os.environ.get("USERPROFILE", "")) / ".cache" / "huggingface" / "hub" / "models--superb--wav2vec2-base-superb-er" / "snapshots"
    if not hub_root.is_dir():
        raise FileNotFoundError(f"Wav2Vec2 local cache missing: {hub_root}")
    for child in sorted(hub_root.iterdir()):
        if (child / "config.json").is_file() and (
            (child / "pytorch_model.bin").is_file() or (child / "model.safetensors").is_file()
        ):
            return child
    return sorted(hub_root.iterdir())[0]


def _wav_bytes_16k(samples: np.ndarray, sr: int = 16000) -> bytes:
    pcm = np.clip(samples * 32767.0, -32768, 32767).astype("<i2")
    buf = io.BytesIO()
    with wave.open(buf, "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(sr)
        wf.writeframes(pcm.tobytes())
    return buf.getvalue()


def _fir_63tap_16k(samples: np.ndarray, sr: int) -> np.ndarray:
    """Matches Phase V3.1 Web AudioWorklet 63-tap Hamming sinc LPF response."""
    if sr == 16000:
        return samples.astype(np.float64)
    return ra.worklet_fir_downsample(samples, sr, 16000, num_taps=63)


def compute_calibration_details(y_true: np.ndarray, probs: np.ndarray, classes: List[str], n_bins: int = 10) -> Dict[str, Any]:
    if len(y_true) == 0:
        return {}
    c2i = {c: i for i, c in enumerate(classes)}
    y_idx = np.asarray([c2i[str(y)] for y in y_true], dtype=np.int64)
    n = len(y_true)
    probs = np.clip(np.asarray(probs, dtype=np.float64), 1e-7, 1.0)
    probs = probs / np.sum(probs, axis=1, keepdims=True)
    pred_idx = np.argmax(probs, axis=1)
    confs = probs[np.arange(n), pred_idx]
    correct = (pred_idx == y_idx).astype(np.float64)

    one_hot = np.zeros_like(probs)
    one_hot[np.arange(n), y_idx] = 1.0
    brier = float(np.mean(np.sum((probs - one_hot) ** 2, axis=1)))
    nll = float(log_loss(y_idx, probs, labels=list(range(len(classes)))))

    bins = np.linspace(0.0, 1.0, n_bins + 1)
    ece = 0.0
    mce = 0.0
    bin_stats = []
    for b in range(n_bins):
        lo, hi = float(bins[b]), float(bins[b + 1])
        m = (confs >= lo) & (confs <= hi if b == n_bins - 1 else confs < hi)
        cnt = int(np.sum(m))
        if cnt > 0:
            acc_b = float(np.mean(correct[m]))
            conf_b = float(np.mean(confs[m]))
            gap_b = abs(acc_b - conf_b)
            ece += (cnt / float(n)) * gap_b
            mce = max(mce, gap_b)
            bin_stats.append({
                "bin": f"{lo:.1f}-{hi:.1f}",
                "count": cnt,
                "mean_conf": round(conf_b, 4),
                "accuracy": round(acc_b, 4),
                "gap": round(gap_b, 4),
            })
        else:
            bin_stats.append({
                "bin": f"{lo:.1f}-{hi:.1f}",
                "count": 0,
                "mean_conf": None,
                "accuracy": None,
                "gap": None,
            })

    return {
        "ece_10bin": round(float(ece), 4),
        "mce_10bin": round(float(mce), 4),
        "brier_multiclass": round(float(brier), 4),
        "nll_logloss": round(float(nll), 4),
        "mean_confidence": round(float(np.mean(confs)), 4),
        "actual_accuracy": round(float(np.mean(correct)), 4),
        "overconfidence_gap": round(float(np.mean(confs) - np.mean(correct)), 4),
        "bins": bin_stats,
    }


def coverage_vs_accuracy_sweep(
    y_true: np.ndarray,
    probs: np.ndarray,
    classes: List[str],
    thresholds: List[float],
    gate_mask: Optional[np.ndarray] = None,
) -> List[Dict[str, Any]]:
    n = len(y_true)
    if gate_mask is None:
        gate_mask = np.ones(n, dtype=bool)
    pred_idx = np.argmax(probs, axis=1)
    y_pred = np.asarray([classes[i] for i in pred_idx])
    confs = probs[np.arange(n), pred_idx]
    out = []
    for th in thresholds:
        keep = gate_mask & (confs >= float(th))
        cnt = int(np.sum(keep))
        cov = cnt / float(max(n, 1))
        if cnt > 0:
            acc = float(accuracy_score(y_true[keep], y_pred[keep]))
            mf1 = float(f1_score(y_true[keep], y_pred[keep], labels=classes, average="macro", zero_division=0))
        else:
            acc = 0.0
            mf1 = 0.0
        out.append({
            "threshold": float(th),
            "accepted": cnt,
            "rejected": int(n - cnt),
            "coverage": round(cov, 4),
            "rejection_rate": round(1.0 - cov, 4),
            "accepted_accuracy": round(acc, 4),
            "accepted_macro_f1": round(mf1, 4),
        })
    return out


def speaker_bootstrap_ci(y_true: np.ndarray, y_pred: np.ndarray, speakers: np.ndarray, n_boot: int = 1000, seed: int = 42) -> Dict[str, Any]:
    uniq = sorted(set(speakers.tolist()))
    classes = sorted(set(y_true.tolist()))
    per_spk = {}
    spk_c, spk_n, spk_tp, spk_fp, spk_fn = [], [], [], [], []
    for s in uniq:
        m = speakers == s
        yt_s, yp_s = y_true[m], y_pred[m]
        per_spk[s] = {
            "samples": int(len(yt_s)),
            "accuracy": round(float(np.mean(yt_s == yp_s)), 4),
            "macro_f1": round(float(f1_score(yt_s, yp_s, labels=classes, average="macro", zero_division=0)), 4),
        }
        spk_c.append(int(np.sum(yt_s == yp_s)))
        spk_n.append(int(len(yt_s)))
        tp = np.asarray([int(np.sum((yt_s == c) & (yp_s == c))) for c in classes], dtype=np.int64)
        fp = np.asarray([int(np.sum((yt_s != c) & (yp_s == c))) for c in classes], dtype=np.int64)
        fn = np.asarray([int(np.sum((yt_s == c) & (yp_s != c))) for c in classes], dtype=np.int64)
        spk_tp.append(tp)
        spk_fp.append(fp)
        spk_fn.append(fn)

    if len(uniq) < 2:
        return {"per_speaker": per_spk}
    rng = np.random.default_rng(seed)
    draws = rng.integers(0, len(uniq), size=(n_boot, len(uniq)))
    c_arr, n_arr = np.asarray(spk_c, dtype=np.float64), np.asarray(spk_n, dtype=np.float64)
    accs = np.sum(c_arr[draws], axis=1) / np.maximum(np.sum(n_arr[draws], axis=1), 1.0)
    TP = np.sum(np.vstack(spk_tp)[draws], axis=1)
    FP = np.sum(np.vstack(spk_fp)[draws], axis=1)
    FN = np.sum(np.vstack(spk_fn)[draws], axis=1)
    denom = 2 * TP + FP + FN
    f1s = np.mean(np.where(denom > 0, (2.0 * TP) / np.maximum(denom, 1), 0.0), axis=1)
    spk_acc_vals = [v["accuracy"] for v in per_spk.values()]
    return {
        "speaker_count": len(uniq),
        "speaker_mean_accuracy": round(float(np.mean(spk_acc_vals)), 4),
        "speaker_std_accuracy": round(float(np.std(spk_acc_vals)), 4),
        "ci95_accuracy": [round(float(np.percentile(accs, 2.5)), 4), round(float(np.percentile(accs, 97.5)), 4)],
        "ci95_macro_f1": [round(float(np.percentile(f1s, 2.5)), 4), round(float(np.percentile(f1s, 97.5)), 4)],
        "per_speaker": per_spk,
    }


def evaluate_full_bundle(
    y_true: np.ndarray,
    probs: np.ndarray,
    classes: List[str],
    speakers: Optional[np.ndarray] = None,
    accepted_mask: Optional[np.ndarray] = None,
    thresholds: Optional[List[float]] = None,
) -> Dict[str, Any]:
    n = len(y_true)
    if accepted_mask is None:
        accepted_mask = np.ones(n, dtype=bool)
    pred_idx = np.argmax(probs, axis=1)
    y_pred = np.asarray([classes[i] for i in pred_idx])

    y_pred_all = np.where(accepted_mask, y_pred, "__REJECTED__")
    all_acc = float(accuracy_score(y_true, y_pred_all))
    all_mf1 = float(f1_score(y_true, y_pred_all, labels=classes, average="macro", zero_division=0))
    all_uar = float(recall_score(y_true, y_pred_all, labels=classes, average="macro", zero_division=0))

    n_acc = int(np.sum(accepted_mask))
    if n_acc > 0:
        yt_a, yp_a, pr_a = y_true[accepted_mask], y_pred[accepted_mask], probs[accepted_mask]
        acc_acc = float(accuracy_score(yt_a, yp_a))
        acc_uar = float(balanced_accuracy_score(yt_a, yp_a))
        acc_mf1 = float(f1_score(yt_a, yp_a, labels=classes, average="macro", zero_division=0))
        acc_wf1 = float(f1_score(yt_a, yp_a, labels=classes, average="weighted", zero_division=0))
        cm = confusion_matrix(yt_a, yp_a, labels=classes).tolist()
        rep = classification_report(yt_a, yp_a, labels=classes, output_dict=True, zero_division=0)
        per_class = {
            c: {
                "support": int(rep.get(c, {}).get("support", 0)),
                "precision": round(float(rep.get(c, {}).get("precision", 0.0)), 4),
                "recall": round(float(rep.get(c, {}).get("recall", 0.0)), 4),
                "f1": round(float(rep.get(c, {}).get("f1-score", 0.0)), 4),
            }
            for c in classes
        }
        cal = compute_calibration_details(yt_a, pr_a, classes, n_bins=10)
        spk_info = speaker_bootstrap_ci(yt_a, yp_a, speakers[accepted_mask]) if speakers is not None else {}
    else:
        acc_acc = acc_uar = acc_mf1 = acc_wf1 = 0.0
        cm, per_class, cal, spk_info = [], {}, {}, {}

    sweep = coverage_vs_accuracy_sweep(y_true, probs, classes, thresholds or [0.0, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8], gate_mask=accepted_mask)
    return {
        "total_submitted": int(n),
        "accepted_samples": n_acc,
        "rejection_rate": round(1.0 - (n_acc / float(max(n, 1))), 4),
        "all_submitted": {
            "accuracy": round(all_acc, 4),
            "macro_f1": round(all_mf1, 4),
            "uar": round(all_uar, 4),
        },
        "accepted_only": {
            "accuracy": round(acc_acc, 4),
            "uar": round(acc_uar, 4),
            "macro_f1": round(acc_mf1, 4),
            "weighted_f1": round(acc_wf1, 4),
            "per_class": per_class,
            "confusion_matrix": cm,
            "calibration": cal,
            "speaker_metrics": spk_info,
        },
        "coverage_vs_accuracy": sweep,
    }


def fit_temperature_scaler(probs_val: np.ndarray, y_val: np.ndarray, classes: List[str]) -> float:
    c2i = {c: i for i, c in enumerate(classes)}
    y_idx = np.asarray([c2i[str(y)] for y in y_val], dtype=np.int64)
    logits = np.log(np.clip(probs_val, 1e-7, 1.0))

    def _nll(temp: float) -> float:
        scaled = logits / max(float(temp), 1e-4)
        scaled = scaled - np.max(scaled, axis=1, keepdims=True)
        e = np.exp(scaled)
        p = e / np.sum(e, axis=1, keepdims=True)
        return float(log_loss(y_idx, p, labels=list(range(len(classes)))))

    res = minimize_scalar(_nll, bounds=(0.25, 6.0), method="bounded")
    return float(res.x)


def apply_temperature(probs: np.ndarray, temp: float) -> np.ndarray:
    logits = np.log(np.clip(probs, 1e-7, 1.0)) / max(float(temp), 1e-4)
    logits = logits - np.max(logits, axis=1, keepdims=True)
    e = np.exp(logits)
    return e / np.sum(e, axis=1, keepdims=True)


def fit_apply_calibrator(method: str, probs_val: np.ndarray, y_val: np.ndarray, probs_eval: np.ndarray, classes: List[str]) -> Tuple[np.ndarray, Dict[str, Any]]:
    if method == "uncalibrated":
        return probs_eval.copy(), {"method": "uncalibrated"}
    if method == "temperature_scaling":
        temp = fit_temperature_scaler(probs_val, y_val, classes)
        return apply_temperature(probs_eval, temp), {"method": "temperature_scaling", "temperature": round(temp, 4)}
    if method == "sigmoid_platt_ovr":
        lp_val = np.log(np.clip(probs_val, 1e-7, 1.0))
        lp_ev = np.log(np.clip(probs_eval, 1e-7, 1.0))
        out = np.zeros_like(probs_eval, dtype=np.float64)
        for ci, cls in enumerate(classes):
            yb = (y_val == cls).astype(np.int64)
            lr = LogisticRegression(C=1.0, max_iter=1000, random_state=42)
            lr.fit(lp_val[:, ci : ci + 1], yb)
            out[:, ci] = lr.predict_proba(lp_ev[:, ci : ci + 1])[:, 1]
        out = np.clip(out, 1e-7, 1.0)
        return out / np.sum(out, axis=1, keepdims=True), {"method": "sigmoid_platt_ovr"}
    if method == "isotonic_ovr":
        out = np.zeros_like(probs_eval, dtype=np.float64)
        for ci, cls in enumerate(classes):
            yb = (y_val == cls).astype(np.float64)
            iso = IsotonicRegression(out_of_bounds="clip")
            iso.fit(probs_val[:, ci], yb)
            out[:, ci] = np.clip(iso.predict(probs_eval[:, ci]), 1e-6, 1.0)
        return out / np.sum(out, axis=1, keepdims=True), {"method": "isotonic_ovr"}
    raise ValueError(f"Unknown calibrator: {method}")


def build_exp4_probe():
    return Pipeline([
        ("sc", StandardScaler()),
        ("pca", PCA(n_components=128, random_state=42)),
        ("clf", CalibratedClassifierCV(LogisticRegression(C=0.25, max_iter=2000, class_weight="balanced", random_state=42), cv=3, method="sigmoid", ensemble=False)),
    ])


def build_exp5_fusion():
    pros_branch = Pipeline([
        ("sel", ColumnTransformer([("p", Pipeline([("sc", StandardScaler()), ("pca", PCA(n_components=64, random_state=42))]), list(range(177)))])),
        ("clf", CalibratedClassifierCV(SVC(C=3.0, kernel="rbf", class_weight="balanced", random_state=42), cv=3, method="sigmoid", ensemble=False)),
    ])
    w2v_branch = Pipeline([
        ("sel", ColumnTransformer([("w", Pipeline([("sc", StandardScaler()), ("pca", PCA(n_components=96, random_state=42))]), list(range(177, 177 + 1536)))])),
        ("clf", CalibratedClassifierCV(LogisticRegression(C=0.25, max_iter=2000, class_weight="balanced", random_state=42), cv=3, method="sigmoid", ensemble=False)),
    ])
    joint_branch = Pipeline([
        ("sel", ColumnTransformer([
            ("p", Pipeline([("sc", StandardScaler()), ("pca", PCA(n_components=48, random_state=42))]), list(range(177))),
            ("w", Pipeline([("sc", StandardScaler()), ("pca", PCA(n_components=80, random_state=42))]), list(range(177, 177 + 1536))),
        ])),
        ("clf", CalibratedClassifierCV(SVC(C=2.5, kernel="rbf", class_weight="balanced", random_state=42), cv=3, method="sigmoid", ensemble=False)),
    ])
    return VotingClassifier(
        [("prosody_svm", pros_branch), ("w2v_lr", w2v_branch), ("joint_svm", joint_branch)],
        voting="soft",
        weights=[1.0, 1.3, 1.5],
    )


def evaluate_prod_and_v31_on_actors21_24(rav_all: List[Dict[str, Any]]) -> Dict[str, Any]:
    """
    Runs end-to-end audio pipeline evaluation for Legacy and V3.1 (quarantined RAVDESS 6C)
    plus raw 5C vs 6C (`DIS`) compatibility analysis on Actors 21-24.
    """
    ev6 = [r for r in rav_all if r["speaker_id"] in {"RAV_21", "RAV_22", "RAV_23", "RAV_24"}]
    ev5 = [r for r in ev6 if r["label_5c"] is not None]

    def _run_pipeline_on_items(items: List[Dict[str, Any]], pipe_name: str, q_sin: bool, use_fir: bool, target_space: str) -> Dict[str, Any]:
        ys, preds, prob_rows, spks, acc_mask = [], [], [], [], []
        dis_count = 0
        gate_rej = 0
        lowconf_rej = 0
        cls_list = CLASSES_6 if target_space == "6c" else CLASSES_5
        for it in items:
            raw = Path(it["full_path"]).read_bytes()
            if use_fir:
                s, sr, _ = audio_analyzer._decode_audio_bytes(raw)
                w16 = _fir_63tap_16k(s, sr)
                raw_in = _wav_bytes_16k(w16, 16000)
            else:
                raw_in = raw
            with audio_analyzer.use_voice_pipeline_override(pipeline=pipe_name, quarantine_sinhala=q_sin):
                res = audio_analyzer.analyze_vocal_affect(audio_bytes=raw_in)
            y_lbl = it["label_6c"] if target_space == "6c" else it["label_5c"]
            ys.append(y_lbl)
            spks.append(it["speaker_id"])

            p_map = res.get("probabilities") or {}
            ap = str(res.get("acoustic_profile", "INSUFFICIENT"))
            rel = bool(res.get("is_reliable", False))
            if ap == "DIS":
                dis_count += 1
            if not rel:
                if res.get("status") == "low_confidence":
                    lowconf_rej += 1
                else:
                    gate_rej += 1

            # Handle 5C benchmark mismatch when 6C model predicts DIS
            if target_space == "5c" and ap == "DIS":
                valid = False
                row = [float(p_map.get(c, 0.0)) for c in CLASSES_5]
                s_row = sum(row)
                row = [x / s_row for x in row] if s_row > 1e-9 else [0.2] * 5
                pred_lbl = CLASSES_5[int(np.argmax(row))]
            else:
                valid = rel and (ap in cls_list)
                row = [float(p_map.get(c, 0.0)) for c in cls_list]
                s_row = sum(row)
                row = [x / s_row for x in row] if s_row > 1e-9 else [1.0 / len(cls_list)] * len(cls_list)
                pred_lbl = ap if ap in cls_list else cls_list[int(np.argmax(row))]

            acc_mask.append(valid)
            preds.append(pred_lbl)
            prob_rows.append(row)

        ys_a = np.asarray(ys)
        probs_a = np.asarray(prob_rows, dtype=np.float64)
        mask_a = np.asarray(acc_mask, dtype=bool)
        spks_a = np.asarray(spks)
        bundle = evaluate_full_bundle(ys_a, probs_a, cls_list, speakers=spks_a, accepted_mask=mask_a)
        bundle["gate_rejected_count"] = gate_rej
        bundle["low_confidence_rejected_count"] = lowconf_rej
        bundle["dis_top1_predictions_count"] = dis_count
        # Also return arrays for confusion matrix / plotting
        return bundle, ys_a, probs_a, mask_a

    audio_analyzer.reset_voice_telemetry()
    leg_5c, leg_y5, leg_p5, leg_m5 = _run_pipeline_on_items(ev5, "legacy", False, False, "5c")
    v31_q_5c, v31_y5, v31_p5, v31_m5 = _run_pipeline_on_items(ev5, "v3_1_p2", True, True, "5c")
    v31_q_6c, v31_y6, v31_p6, v31_m6 = _run_pipeline_on_items(ev6, "v3_1_p2", True, True, "6c")
    v31_u_5c, _, _, _ = _run_pipeline_on_items(ev5, "v3_1_p2", False, True, "5c")

    # Explicit 5C-renormalized DIS-drop analysis for V3.1 RAVDESS 6C (n=176)
    v31_renorm = evaluate_full_bundle(v31_y5, v31_p5, CLASSES_5, speakers=np.asarray([r["speaker_id"] for r in ev5]), accepted_mask=np.ones(len(ev5), dtype=bool))

    return {
        "legacy_prod_5c_n176": leg_5c,
        "v3_1_combined_quarantined_5c_n176": v31_q_5c,
        "v3_1_combined_quarantined_5c_renorm_diagnostic_n176": v31_renorm,
        "v3_1_combined_quarantined_6c_native_n208": v31_q_6c,
        "v3_1_combined_unquarantined_sinhala_5c_n176": v31_u_5c,
        "_arrays": {
            "leg_y5": leg_y5, "leg_p5": leg_p5, "leg_m5": leg_m5,
            "v31_y5": v31_y5, "v31_p5": v31_p5, "v31_m5": v31_m5,
        },
    }


def cpu_worker_mode(model_key: str) -> None:
    """Isolated fresh-process CPU latency & RSS memory measurement for one model."""
    w2v_snap = _find_w2v_snapshot()
    rav_clips = [
        p for p in sorted((AI_DIR / "data" / "ravdess" / "audio_speech" / "Actor_21").glob("*.wav"))
        if p.stem.split("-")[2] in {"01", "02", "03", "04", "05", "06"}
    ][:25]
    raw_list = [p.read_bytes() for p in rav_clips]
    mem_start = get_win_mem_mb()

    t_load0 = time.perf_counter()
    fe_obj = w2v_obj = head_obj = None
    if model_key == "Prod_Legacy":
        audio_analyzer._load_sinhala_hybrid_model()
        audio_analyzer._load_ravdess_model()
    elif model_key == "V3_1_Pilot_Quarantined":
        audio_analyzer._load_ravdess_model()
    elif model_key in ("Exp4_Wav2Vec2_Probe", "Exp5_Wav2Vec2_Plus_Prosody"):
        import torch
        from transformers import AutoFeatureExtractor, AutoModelForAudioClassification
        torch.set_num_threads(4)
        fe_obj = AutoFeatureExtractor.from_pretrained(str(w2v_snap), local_files_only=True)
        w2v_obj = AutoModelForAudioClassification.from_pretrained(str(w2v_snap), local_files_only=True, output_hidden_states=True)
        w2v_obj.eval()
        ckpt_name = "exp4_w2v_probe_5c_actors01_16.joblib" if model_key == "Exp4_Wav2Vec2_Probe" else "exp5_w2v_prosody_fusion_5c_actors01_16.joblib"
        head_obj = joblib.load(V2_DIR / "checkpoints" / ckpt_name)["model"]
    load_ms = (time.perf_counter() - t_load0) * 1000.0
    mem_after_load = get_win_mem_mb()

    def _run_once(raw_b: bytes) -> Tuple[float, float, float]:
        t0 = time.perf_counter()
        if model_key == "Prod_Legacy":
            with audio_analyzer.use_voice_pipeline_override(pipeline="legacy", quarantine_sinhala=False):
                _ = audio_analyzer.analyze_vocal_affect(audio_bytes=raw_b)
            t1 = time.perf_counter()
            return (t1 - t0) * 1000.0, 0.0, (t1 - t0) * 1000.0
        if model_key == "V3_1_Pilot_Quarantined":
            with audio_analyzer.use_voice_pipeline_override(pipeline="v3_1_p2", quarantine_sinhala=True):
                _ = audio_analyzer.analyze_vocal_affect(audio_bytes=raw_b)
            t1 = time.perf_counter()
            return (t1 - t0) * 1000.0, 0.0, (t1 - t0) * 1000.0
        import torch
        s, sr, _ = audio_analyzer._decode_audio_bytes(raw_b)
        w16 = ra.polyphase_reference_downsample(s, sr, 16000) if sr != 16000 else s.astype(np.float64)
        inps = fe_obj(w16.astype(np.float32), sampling_rate=16000, return_tensors="pt")
        with torch.no_grad():
            out = w2v_obj(**inps)
            hs = out.hidden_states[-1][0]
            w_emb = torch.cat([hs.mean(dim=0), hs.std(dim=0, unbiased=False)], dim=0).cpu().numpy().astype(np.float32)
        if model_key == "Exp4_Wav2Vec2_Probe":
            t_fe = time.perf_counter()
            _ = head_obj.predict_proba(w_emb.reshape(1, -1))
            t_end = time.perf_counter()
            return (t_fe - t0) * 1000.0, (t_end - t_fe) * 1000.0, (t_end - t0) * 1000.0
        f177, _ = vfe.extract_features_from_waveform(w16, 16000)
        x_cat = np.hstack([f177.astype(np.float32), w_emb]).reshape(1, -1)
        t_fe = time.perf_counter()
        _ = head_obj.predict_proba(x_cat)
        t_end = time.perf_counter()
        return (t_fe - t0) * 1000.0, (t_end - t_fe) * 1000.0, (t_end - t0) * 1000.0

    # Warmup (3 runs)
    for b in raw_list[:3]:
        _run_once(b)

    fe_ms, clf_ms, tot_ms = [], [], []
    for b in raw_list:
        a, b_t, c = _run_once(b)
        fe_ms.append(a)
        clf_ms.append(b_t)
        tot_ms.append(c)
    mem_after_infer = get_win_mem_mb()

    out = {
        "model": model_key,
        "load_time_ms": round(load_ms, 2),
        "timed_clips": len(tot_ms),
        "mean_e2e_ms": round(float(np.mean(tot_ms)), 2),
        "median_e2e_ms": round(float(np.median(tot_ms)), 2),
        "p95_e2e_ms": round(float(np.percentile(tot_ms, 95)), 2),
        "min_e2e_ms": round(float(np.min(tot_ms)), 2),
        "max_e2e_ms": round(float(np.max(tot_ms)), 2),
        "mean_feature_extract_ms": round(float(np.mean(fe_ms)), 2),
        "mean_classifier_head_ms": round(float(np.mean(clf_ms)), 2),
        "rss_before_load_mb": mem_start["rss_mb"],
        "rss_after_load_mb": mem_after_load["rss_mb"],
        "rss_after_infer_mb": mem_after_infer["rss_mb"],
        "peak_rss_mb": mem_after_infer["peak_rss_mb"],
        "rss_delta_load_mb": round(mem_after_load["rss_mb"] - mem_start["rss_mb"], 2),
    }
    print("CPU_WORKER_JSON:" + json.dumps(out))


def generate_plots(plot_data: Dict[str, Any]) -> None:
    # 1. Side-by-side Confusion Matrices
    fig, axes = plt.subplots(1, 4, figsize=(19, 4.7), dpi=160)
    panels = [
        ("1. Production Legacy (20.5% Rej.)", plot_data["leg_cm"], CLASSES_5),
        ("2. V3.1 Pilot Quarantined (RAVDESS 6C, 5C Eval)", plot_data["v31_cm"], CLASSES_5),
        ("3. Exp 4: Wav2Vec2 Probe (24-Spk GKF, TempCal)", plot_data["exp4_cm"], CLASSES_5),
        ("4. Exp 5: Wav2Vec2+Prosody (24-Spk GKF, TempCal)", plot_data["exp5_cm"], CLASSES_5),
    ]
    for ax, (title, cm_raw, cls) in zip(axes, panels):
        cm = np.asarray(cm_raw, dtype=np.float64)
        row_sums = np.maximum(cm.sum(axis=1, keepdims=True), 1.0)
        cm_norm = cm / row_sums
        im = ax.imshow(cm_norm, cmap="Blues", vmin=0.0, vmax=1.0)
        ax.set_xticks(range(len(cls)))
        ax.set_yticks(range(len(cls)))
        ax.set_xticklabels(cls, fontsize=8.5)
        ax.set_yticklabels(cls, fontsize=8.5)
        ax.set_xlabel("Predicted", fontsize=8.5)
        ax.set_ylabel("True", fontsize=8.5)
        ax.set_title(title, fontsize=9.3, fontweight="bold")
        for i in range(len(cls)):
            for j in range(len(cls)):
                val = int(cm[i, j])
                pct = cm_norm[i, j] * 100.0
                color = "white" if cm_norm[i, j] > 0.55 else "#1F2937"
                ax.text(j, i, f"{val}\n({pct:.0f}%)", ha="center", va="center", fontsize=7.2, color=color)
    fig.suptitle("CAREVORA Phase V3.2 — Emotion Confusion Matrices (5-Class Standardized View)", fontsize=12, fontweight="bold", y=0.99)
    plt.tight_layout(rect=[0, 0.01, 1, 0.93])
    fig.savefig(OUT_DIR / "phase_v3_2_confusion_matrices.png", dpi=160)
    plt.close(fig)

    # 2. Reliability Diagrams (Uncalibrated vs Temperature-Scaled)
    fig, axes = plt.subplots(1, 2, figsize=(13.5, 5.2), dpi=160)
    ax0, ax1 = axes
    for label, cal_dict, col, ls in [
        ("Prod Legacy (Uncalibrated, n=140 acc.)", plot_data["leg_cal"], "#C0392B", "--"),
        ("V3.1 Quarantined RAVDESS 6C (Uncal.)", plot_data["v31_cal"], "#E67E22", ":"),
        ("Exp 4 Wav2Vec2 GKF (Uncalibrated)", plot_data["exp4_uncal"], "#2E86C1", "-."),
        ("Exp 5 Wav2Vec2+Prosody GKF (Uncal.)", plot_data["exp5_uncal"], "#16A085", "--"),
        ("Exp 5 Wav2Vec2+Prosody GKF (Temp-Scaled)", plot_data["exp5_temp"], "#1E8449", "-"),
    ]:
        bins = cal_dict.get("bins", [])
        xs = [b["mean_conf"] for b in bins if b["count"] >= 3]
        ys = [b["accuracy"] for b in bins if b["count"] >= 3]
        ece = cal_dict.get("ece_10bin", 0.0)
        ax0.plot(xs, ys, marker="o", linewidth=1.8, linestyle=ls, color=col, label=f"{label} [ECE={ece:.3f}]")
    ax0.plot([0, 1], [0, 1], "k--", alpha=0.5, label="Perfect Calibration")
    ax0.set_xlim(0.15, 1.0)
    ax0.set_ylim(0.0, 1.0)
    ax0.set_xlabel("Mean Predicted Confidence", fontsize=9.5)
    ax0.set_ylabel("Observed Empirical Accuracy", fontsize=9.5)
    ax0.set_title("Reliability Diagram (10-Bin, Non-Trivial Bins >=3)", fontsize=10.5, fontweight="bold")
    ax0.grid(alpha=0.3)
    ax0.legend(fontsize=7.6, loc="upper left")

    # Right panel: Coverage vs Accuracy curve across confidence rejection thresholds
    for label, sweep, col, ls in [
        ("V3.1 Pilot Quarantined (Actors 21-24)", plot_data["v31_cov"], "#E67E22", ":"),
        ("Exp 4 Wav2Vec2 GKF (Temp-Scaled)", plot_data["exp4_cov"], "#2E86C1", "--"),
        ("Exp 5 Wav2Vec2+Prosody GKF (Uncalibrated)", plot_data["exp5_uncal_cov"], "#16A085", "-."),
        ("Exp 5 Wav2Vec2+Prosody GKF (Temp-Scaled)", plot_data["exp5_temp_cov"], "#1E8449", "-"),
    ]:
        pts = [p for p in sweep if p["accepted"] >= 10]
        covs = [p["coverage"] * 100.0 for p in pts]
        accs = [p["accepted_accuracy"] * 100.0 for p in pts]
        ax1.plot(covs, accs, marker="s", linewidth=2.0, linestyle=ls, color=col, label=label)
    ax1.set_xlim(105, 5)
    ax1.set_ylim(40, 92)
    ax1.set_xlabel("Sample Coverage Accepted (%)  [Left = 100% Coverage -> Right = Stricter Gate]", fontsize=9)
    ax1.set_ylabel("Accepted-Sample Accuracy (%)", fontsize=9.5)
    ax1.set_title("Coverage vs. Accuracy (Confidence Thresholding 0.0 -> 0.8)", fontsize=10.5, fontweight="bold")
    ax1.grid(alpha=0.3)
    ax1.legend(fontsize=8, loc="upper left")

    fig.suptitle("CAREVORA Phase V3.2 — Probability Calibration & Selective-Prediction Trade-off", fontsize=12, fontweight="bold", y=0.99)
    plt.tight_layout(rect=[0, 0.01, 1, 0.93])
    fig.savefig(OUT_DIR / "phase_v3_2_reliability_and_coverage.png", dpi=160)
    plt.close(fig)


def main():
    if len(sys.argv) >= 3 and sys.argv[1] == "--worker-cpu-bench":
        cpu_worker_mode(sys.argv[2])
        return

    hashes_before = {str(p.relative_to(REPO_ROOT)).replace("\\", "/"): sha256_file(p) for p in PROTECTED_ARTIFACTS}
    assert audio_analyzer.DEFAULT_VOICE_PIPELINE == "legacy", "Global default must remain legacy"
    pilot_cfg = json.loads((AI_DIR / "pilot_voice_config.json").read_text(encoding="utf-8"))
    assert pilot_cfg.get("pilot_enabled") is False, "pilot_enabled must stay false"

    print("[1/5] Loading speaker-disjoint corpora & cached feature bundles...", flush=True)
    rav_all = dp.load_ravdess_clean_records()
    rav_5c = [r for r in rav_all if r["label_5c"] is not None]
    crema_all = dp.load_cached_cremad_sample()
    crema_5c = [r for r in crema_all if r["label_5c"] is not None]

    rz = np.load(V2_DIR / "cache" / "ravdess_5c_v2_features_and_w2v.npz", allow_pickle=False)
    cz = np.load(V2_DIR / "cache" / "crema_n10_v2_features_and_w2v.npz", allow_pickle=False)
    X177, Xw2v, y, spks, splits = rz["X_177"], rz["X_w2v"], rz["y"], rz["speakers"], rz["splits"]
    X_concat = np.hstack([X177, Xw2v])
    X_crema_concat = np.hstack([cz["X_177"], cz["X_w2v"]])

    print("[2/5] Evaluating Legacy & V3.1 end-to-end pipelines on Actors 21-24 (5C n=176 & 6C n=208)...", flush=True)
    prod_v31_res = evaluate_prod_and_v31_on_actors21_24(rav_all)

    print("[3/5] Running 6-Fold Speaker-Independent GroupKFold (all 24 RAVDESS speakers, n=1056) with Nested Calibration...", flush=True)
    gkf_outer = GroupKFold(n_splits=6)
    cal_methods = ["uncalibrated", "temperature_scaling", "sigmoid_platt_ovr", "isotonic_ovr"]
    thresholds = [0.0, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8]

    gkf_results: Dict[str, Any] = {}
    gkf_arrays: Dict[str, Any] = {}
    for exp_key, builder, X_use in [
        ("Exp4_Wav2Vec2_Probe", build_exp4_probe, Xw2v),
        ("Exp5_Wav2Vec2_Plus_Prosody", build_exp5_fusion, X_concat),
    ]:
        oof_raw = np.zeros((len(y), len(CLASSES_5)), dtype=np.float64)
        oof_cal = {m: np.zeros((len(y), len(CLASSES_5)), dtype=np.float64) for m in cal_methods if m != "uncalibrated"}
        fold_temps = []
        fold_summaries = []

        for fold_idx, (tr_idx, te_idx) in enumerate(gkf_outer.split(X_use, y, groups=spks)):
            tr_spks = set(spks[tr_idx].tolist())
            te_spks = sorted(set(spks[te_idx].tolist()))
            assert len(tr_spks & set(te_spks)) == 0, "Speaker overlap detected!"

            # Nested 4-fold speaker OOF inside the 20 training speakers for leak-free calibration fitting
            inner_gkf = GroupKFold(n_splits=4)
            inner_oof = np.zeros((len(tr_idx), len(CLASSES_5)), dtype=np.float64)
            for itr, iva in inner_gkf.split(X_use[tr_idx], y[tr_idx], groups=spks[tr_idx]):
                im = builder()
                im.fit(X_use[tr_idx][itr], y[tr_idx][itr])
                inner_oof[iva] = im.predict_proba(X_use[tr_idx][iva])

            # Fit base model on all 20 train speakers, evaluate once on outer test fold
            outer_mdl = builder()
            outer_mdl.fit(X_use[tr_idx], y[tr_idx])
            raw_te_probs = outer_mdl.predict_proba(X_use[te_idx])
            oof_raw[te_idx] = raw_te_probs

            fold_cal_info = {}
            for cm in cal_methods:
                if cm == "uncalibrated":
                    continue
                cal_probs, meta = fit_apply_calibrator(cm, inner_oof, y[tr_idx], raw_te_probs, CLASSES_5)
                oof_cal[cm][te_idx] = cal_probs
                if cm == "temperature_scaling":
                    fold_temps.append(meta["temperature"])
                    fold_cal_info["temperature"] = meta["temperature"]

            te_preds_raw = np.asarray([CLASSES_5[i] for i in np.argmax(raw_te_probs, axis=1)])
            te_preds_cal = np.asarray([CLASSES_5[i] for i in np.argmax(oof_cal["temperature_scaling"][te_idx], axis=1)])
            fold_summaries.append({
                "fold": fold_idx,
                "test_speakers": te_spks,
                "samples": int(len(te_idx)),
                "uncalibrated_acc": round(float(accuracy_score(y[te_idx], te_preds_raw)), 4),
                "uncalibrated_ece": compute_calibration_details(y[te_idx], raw_te_probs, CLASSES_5)["ece_10bin"],
                "temp_scaled_acc": round(float(accuracy_score(y[te_idx], te_preds_cal)), 4),
                "temp_scaled_ece": compute_calibration_details(y[te_idx], oof_cal["temperature_scaling"][te_idx], CLASSES_5)["ece_10bin"],
                "fitted_temperature": fold_cal_info.get("temperature"),
            })

        exp_cal_bundles = {
            "uncalibrated": evaluate_full_bundle(y, oof_raw, CLASSES_5, speakers=spks, thresholds=thresholds),
        }
        for cm, arr in oof_cal.items():
            exp_cal_bundles[cm] = evaluate_full_bundle(y, arr, CLASSES_5, speakers=spks, thresholds=thresholds)

        gkf_results[exp_key] = {
            "fold_count": 6,
            "total_clips": int(len(y)),
            "unique_speakers": 24,
            "mean_fitted_temperature": round(float(np.mean(fold_temps)), 4),
            "std_fitted_temperature": round(float(np.std(fold_temps)), 4),
            "per_fold": fold_summaries,
            "calibration_comparison": exp_cal_bundles,
        }
        gkf_arrays[exp_key] = {
            "oof_raw": oof_raw,
            "oof_temp": oof_cal["temperature_scaling"],
        }
        print(
            f"  [GroupKFold-24Spk] {exp_key}: Acc={exp_cal_bundles['uncalibrated']['accepted_only']['accuracy']*100:.2f}%, "
            f"MF1={exp_cal_bundles['uncalibrated']['accepted_only']['macro_f1']*100:.2f}%, "
            f"ECE raw={exp_cal_bundles['uncalibrated']['accepted_only']['calibration']['ece_10bin']:.4f} -> "
            f"TempScaled={exp_cal_bundles['temperature_scaling']['accepted_only']['calibration']['ece_10bin']:.4f} "
            f"(mean T={np.mean(fold_temps):.3f})",
            flush=True,
        )

    print("[4/5] Evaluating Fixed Disjoint Split (Train 01-16 -> ValCal 17-20 -> Eval 21-24) & Exploratory CREMA-D n=8...", flush=True)
    m_tr = splits == "v2_train"
    m_val = splits == "v2_dev"
    m_ev = splits == "v2_quarantined_eval"
    fixed_split_results: Dict[str, Any] = {}
    for exp_key, ckpt_name, X_use, X_c in [
        ("Exp4_Wav2Vec2_Probe", "exp4_w2v_probe_5c_actors01_16.joblib", Xw2v, cz["X_w2v"]),
        ("Exp5_Wav2Vec2_Plus_Prosody", "exp5_w2v_prosody_fusion_5c_actors01_16.joblib", X_concat, X_crema_concat),
    ]:
        mdl = joblib.load(V2_DIR / "checkpoints" / ckpt_name)["model"]
        p_val = mdl.predict_proba(X_use[m_val])
        p_ev = mdl.predict_proba(X_use[m_ev])
        p_crema = mdl.predict_proba(X_c)

        fixed_cal = {"uncalibrated": evaluate_full_bundle(y[m_ev], p_ev, CLASSES_5, speakers=spks[m_ev], thresholds=thresholds)}
        for cm in ("temperature_scaling", "sigmoid_platt_ovr", "isotonic_ovr"):
            p_ev_cal, meta = fit_apply_calibrator(cm, p_val, y[m_val], p_ev, CLASSES_5)
            b = evaluate_full_bundle(y[m_ev], p_ev_cal, CLASSES_5, speakers=spks[m_ev], thresholds=thresholds)
            b["calibrator_meta"] = meta
            fixed_cal[cm] = b

        # Apply val-fitted Temp to exploratory CREMA-D n=8
        t_val = fit_temperature_scaler(p_val, y[m_val], CLASSES_5)
        p_crema_cal = apply_temperature(p_crema, t_val)
        fixed_split_results[exp_key] = {
            "actors_21_24_calibration_comparison": fixed_cal,
            "crema_d_exploratory_n8": {
                "samples": int(len(cz["y"])),
                "speakers": sorted(set(cz["speakers"].tolist())),
                "uncalibrated_accuracy": round(float(accuracy_score(cz["y"], [CLASSES_5[i] for i in np.argmax(p_crema, axis=1)])), 4),
                "temp_scaled_accuracy": round(float(accuracy_score(cz["y"], [CLASSES_5[i] for i in np.argmax(p_crema_cal, axis=1)])), 4),
                "uncalibrated_ece": compute_calibration_details(cz["y"], p_crema, CLASSES_5)["ece_10bin"],
                "temp_scaled_ece": compute_calibration_details(cz["y"], p_crema_cal, CLASSES_5)["ece_10bin"],
                "note": "Underpowered exploratory external check (n=2 speakers, 8 5C clips).",
            },
        }

    print("[5/5] Measuring isolated-process CPU latency & RSS memory + generating charts...", flush=True)
    cpu_bench = []
    for mk in ("Prod_Legacy", "V3_1_Pilot_Quarantined", "Exp4_Wav2Vec2_Probe", "Exp5_Wav2Vec2_Plus_Prosody"):
        sub = subprocess.run(
            [sys.executable, str(Path(__file__).resolve()), "--worker-cpu-bench", mk],
            capture_output=True,
            text=True,
            check=True,
        )
        for line in sub.stdout.splitlines():
            if line.startswith("CPU_WORKER_JSON:"):
                parsed = json.loads(line.split("CPU_WORKER_JSON:", 1)[1])
                cpu_bench.append(parsed)
                print(
                    f"  [CPU] {mk}: load={parsed['load_time_ms']}ms, "
                    f"median={parsed['median_e2e_ms']}ms, p95={parsed['p95_e2e_ms']}ms, "
                    f"peak_rss={parsed['peak_rss_mb']}MB",
                    flush=True,
                )

    plot_payload = {
        "leg_cm": prod_v31_res["legacy_prod_5c_n176"]["accepted_only"]["confusion_matrix"],
        "v31_cm": prod_v31_res["v3_1_combined_quarantined_5c_n176"]["accepted_only"]["confusion_matrix"],
        "exp4_cm": gkf_results["Exp4_Wav2Vec2_Probe"]["calibration_comparison"]["temperature_scaling"]["accepted_only"]["confusion_matrix"],
        "exp5_cm": gkf_results["Exp5_Wav2Vec2_Plus_Prosody"]["calibration_comparison"]["temperature_scaling"]["accepted_only"]["confusion_matrix"],
        "leg_cal": prod_v31_res["legacy_prod_5c_n176"]["accepted_only"]["calibration"],
        "v31_cal": prod_v31_res["v3_1_combined_quarantined_5c_n176"]["accepted_only"]["calibration"],
        "exp4_uncal": gkf_results["Exp4_Wav2Vec2_Probe"]["calibration_comparison"]["uncalibrated"]["accepted_only"]["calibration"],
        "exp5_uncal": gkf_results["Exp5_Wav2Vec2_Plus_Prosody"]["calibration_comparison"]["uncalibrated"]["accepted_only"]["calibration"],
        "exp5_temp": gkf_results["Exp5_Wav2Vec2_Plus_Prosody"]["calibration_comparison"]["temperature_scaling"]["accepted_only"]["calibration"],
        "v31_cov": prod_v31_res["v3_1_combined_quarantined_5c_n176"]["coverage_vs_accuracy"],
        "exp4_cov": gkf_results["Exp4_Wav2Vec2_Probe"]["calibration_comparison"]["temperature_scaling"]["coverage_vs_accuracy"],
        "exp5_uncal_cov": gkf_results["Exp5_Wav2Vec2_Plus_Prosody"]["calibration_comparison"]["uncalibrated"]["coverage_vs_accuracy"],
        "exp5_temp_cov": gkf_results["Exp5_Wav2Vec2_Plus_Prosody"]["calibration_comparison"]["temperature_scaling"]["coverage_vs_accuracy"],
    }
    generate_plots(plot_payload)

    hashes_after = {str(p.relative_to(REPO_ROOT)).replace("\\", "/"): sha256_file(p) for p in PROTECTED_ARTIFACTS}
    all_unchanged = all(hashes_before[k] == hashes_after[k] for k in hashes_before)

    dataset_audit = {
        "ravdess_total_speech_files": len(rav_all),
        "ravdess_5c_clips": len(rav_5c),
        "ravdess_6c_clips": len(rav_all),
        "ravdess_speakers": 24,
        "ravdess_5c_class_distribution": dict(sorted(Counter(r["label_5c"] for r in rav_5c).items())),
        "ravdess_6c_class_distribution": dict(sorted(Counter(r["label_6c"] for r in rav_all).items())),
        "crema_d_cached_sample": {
            "total_clips": len(crema_all),
            "clips_5c": len(crema_5c),
            "speakers": sorted({r["speaker_id"] for r in crema_all}),
            "provenance": "Real human acted (underpowered external cache, NOT full CREMA-D)",
        },
        "sinhala_single_speaker_jithara": {"clips": 499, "speakers": 1, "provenance": "Single human speaker (excluded from cross-speaker claims)"},
        "sinhala_edge_tts_multispeaker": {"clips": 540, "tts_voices": 2, "provenance": "Synthetic Microsoft Edge Neural TTS + DSP gain/tremor (NOT genuine human speech)"},
        "vocal_30pca": {"samples": 36000, "provenance": "Synthetic Gaussian PCA centroid vectors (0 waveforms)"},
        "real_sinhala_elderly_human_clips": 0,
    }

    prod_v31_clean = {k: v for k, v in prod_v31_res.items() if k != "_arrays"}
    final_json = {
        "metadata": {
            "phase": "CAREVORA Phase V3.2 Model Evaluation & Calibration",
            "seed": 42,
            "default_voice_pipeline": audio_analyzer.DEFAULT_VOICE_PIPELINE,
            "pilot_enabled": pilot_cfg.get("pilot_enabled"),
            "protected_artifacts_sha256_unchanged": all_unchanged,
            "protected_sha256_hashes": hashes_after,
            "hardware_software_environment": {
                "os": platform.platform(),
                "processor": platform.processor(),
                "logical_cpu_cores": os.cpu_count(),
                "python_version": sys.version.split()[0],
                "torch_version": __import__("torch").__version__,
                "transformers_version": __import__("transformers").__version__,
                "sklearn_version": __import__("sklearn").__version__,
                "scipy_version": __import__("scipy").__version__,
                "cuda_available": False,
            },
        },
        "dataset_integrity_audit": dataset_audit,
        "legacy_and_v3_1_baselines_actors_21_24": prod_v31_clean,
        "groupkfold_24speaker_nested_calibration": gkf_results,
        "fixed_disjoint_split_and_crema": fixed_split_results,
        "cpu_performance_benchmark": cpu_bench,
    }

    out_json_exp = CURRENT_DIR / "phase_v3_2_metrics.json"
    out_json_root = REPO_ROOT / "phase_v3_2_metrics.json"
    txt = json.dumps(final_json, indent=2)
    out_json_exp.write_text(txt, encoding="utf-8")
    out_json_root.write_text(txt, encoding="utf-8")
    print(f"DONE! Protected SHA-256 unchanged = {all_unchanged}", flush=True)
    print(f"Saved metrics -> {out_json_exp} & {out_json_root}", flush=True)


if __name__ == "__main__":
    main()

