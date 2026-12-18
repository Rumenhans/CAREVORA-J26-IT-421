"""
CAREVORA Phase V3.7 — Speaker-Clustered Evaluation Metrics, Calibration & Sufficiency Guard
===========================================================================================
Reports:
  - Accuracy, Macro-F1, UAR
  - Per-class Precision, Recall, F1, Support
  - Confusion Matrix (including ABSTAIN_UNCERTAIN column when confidence gating is active)
  - Calibration metrics (10-bin ECE, MCE, Brier score, NLL) with val-only Temperature Scaling
  - Speaker-Clustered Bootstrap 95% Confidence Intervals
  - Rejection / Uncertainty Rate (model abstention + human UNCERTAIN/MIXED prevalence)
  - Hard `INSUFFICIENT_DATA` guard refusing misleading accuracy when sample/speaker counts fail.
"""

from __future__ import annotations

from typing import Any, Dict, List, Optional, Sequence, Tuple

import numpy as np
from scipy.optimize import minimize_scalar

CLASSES_5 = ["ANG", "FEA", "HAP", "NEU", "SAD"]


def apply_temperature(probs: np.ndarray, temperature: float) -> np.ndarray:
    t = max(float(temperature), 0.10)
    lp = np.log(np.clip(np.asarray(probs, dtype=np.float64), 1e-7, 1.0)) / t
    lp -= np.max(lp, axis=1, keepdims=True)
    ep = np.exp(lp)
    return ep / np.maximum(np.sum(ep, axis=1, keepdims=True), 1e-12)


def fit_temperature_scaler_val_only(
    val_probs: np.ndarray,
    val_labels: Sequence[str],
    classes: Sequence[str] = CLASSES_5,
) -> float:
    """Fits 1-parameter temperature scalar strictly on validation predictions via NLL."""
    c2i = {c: i for i, c in enumerate(classes)}
    y_idx = np.asarray([c2i[y] for y in val_labels], dtype=np.int64)
    p = np.clip(np.asarray(val_probs, dtype=np.float64), 1e-7, 1.0)

    def _nll(t: float) -> float:
        cal = apply_temperature(p, t)
        return float(-np.mean(np.log(np.clip(cal[np.arange(len(y_idx)), y_idx], 1e-7, 1.0))))

    res = minimize_scalar(_nll, bounds=(0.25, 5.0), method="bounded")
    return round(float(res.x), 6)


def compute_calibration_metrics(
    y_true: Sequence[str],
    probs: np.ndarray,
    classes: Sequence[str] = CLASSES_5,
    n_bins: int = 10,
) -> Dict[str, Any]:
    c2i = {c: i for i, c in enumerate(classes)}
    yt = np.asarray([c2i[y] for y in y_true], dtype=np.int64)
    p = np.clip(np.asarray(probs, dtype=np.float64), 1e-7, 1.0)
    p = p / np.maximum(np.sum(p, axis=1, keepdims=True), 1e-12)
    confs = np.max(p, axis=1)
    preds = np.argmax(p, axis=1)
    accs = (preds == yt).astype(np.float64)

    onehot = np.zeros_like(p)
    onehot[np.arange(len(yt)), yt] = 1.0
    brier = float(np.mean(np.sum((p - onehot) ** 2, axis=1)))
    nll = float(-np.mean(np.log(np.clip(p[np.arange(len(yt)), yt], 1e-7, 1.0))))

    edges = np.linspace(0.0, 1.0, n_bins + 1)
    ece = 0.0
    mce = 0.0
    n = max(len(yt), 1)
    for b in range(n_bins):
        lo, hi = edges[b], edges[b + 1]
        m = (confs >= lo) & (confs <= hi if b == n_bins - 1 else confs < hi)
        cnt = int(np.sum(m))
        if cnt == 0:
            continue
        gap = abs(float(np.mean(accs[m])) - float(np.mean(confs[m])))
        ece += (cnt / float(n)) * gap
        mce = max(mce, gap)

    return {
        "ece_10bin": round(float(ece), 4),
        "mce_10bin": round(float(mce), 4),
        "brier_multiclass": round(float(brier), 4),
        "nll_logloss": round(float(nll), 4),
        "mean_confidence": round(float(np.mean(confs)), 4),
    }


def speaker_clustered_bootstrap_ci(
    y_true: Sequence[str],
    y_pred: Sequence[str],
    speakers: Sequence[str],
    classes: Sequence[str] = CLASSES_5,
    n_boot: int = 2000,
    seed: int = 42,
) -> Dict[str, Any]:
    """
    Computes 95% confidence intervals resampling whole speakers with replacement
    (the independent sampling unit), preventing artificially narrow clip-level CIs.
    """
    rng = np.random.default_rng(seed)
    c2i = {c: i for i, c in enumerate(classes)}
    k_cls = len(classes)
    yt = np.asarray([c2i[y] for y in y_true], dtype=np.int64)
    yp = np.asarray([c2i.get(y, -1) for y in y_pred], dtype=np.int64)
    sp = np.asarray(speakers)
    uniq = sorted(set(sp.tolist()))
    k_spk = len(uniq)
    if k_spk < 2:
        return {"status": "INSUFFICIENT_SPEAKERS_FOR_CI", "n_speakers": k_spk}

    blocks = []
    for s in uniq:
        m = sp == s
        yts, yps = yt[m], yp[m]
        tp = np.asarray([int(np.sum((yts == c) & (yps == c))) for c in range(k_cls)], dtype=np.int64)
        fp = np.asarray([int(np.sum((yts != c) & (yps == c))) for c in range(k_cls)], dtype=np.int64)
        fn = np.asarray([int(np.sum((yts == c) & (yps != c))) for c in range(k_cls)], dtype=np.int64)
        blocks.append((int(np.sum(yts == yps)), len(yts), tp, fp, fn))

    accs = np.zeros(n_boot, dtype=np.float64)
    mf1s = np.zeros(n_boot, dtype=np.float64)
    uars = np.zeros(n_boot, dtype=np.float64)
    draws = rng.integers(0, k_spk, size=(n_boot, k_spk))
    for b in range(n_boot):
        corr_t = 0
        n_t = 0
        tp_t = np.zeros(k_cls, dtype=np.int64)
        fp_t = np.zeros(k_cls, dtype=np.int64)
        fn_t = np.zeros(k_cls, dtype=np.int64)
        for idx in draws[b]:
            cs, ns, tps, fps, fns = blocks[int(idx)]
            corr_t += cs
            n_t += ns
            tp_t += tps
            fp_t += fps
            fn_t += fns
        accs[b] = corr_t / float(max(n_t, 1))
        f1_sum = 0.0
        rec_sum = 0.0
        for ci in range(k_cls):
            den_f1 = 2 * int(tp_t[ci]) + int(fp_t[ci]) + int(fn_t[ci])
            f1_sum += (2.0 * tp_t[ci] / den_f1) if den_f1 > 0 else 0.0
            den_r = int(tp_t[ci]) + int(fn_t[ci])
            rec_sum += (tp_t[ci] / den_r) if den_r > 0 else 0.0
        mf1s[b] = f1_sum / float(k_cls)
        uars[b] = rec_sum / float(k_cls)

    return {
        "n_speakers": k_spk,
        "n_boot": n_boot,
        "accuracy_ci95": [round(float(np.percentile(accs, 2.5)), 4), round(float(np.percentile(accs, 97.5)), 4)],
        "macro_f1_ci95": [round(float(np.percentile(mf1s, 2.5)), 4), round(float(np.percentile(mf1s, 97.5)), 4)],
        "uar_ci95": [round(float(np.percentile(uars, 2.5)), 4), round(float(np.percentile(uars, 97.5)), 4)],
    }


def evaluate_predictions_v3_7(
    y_true: Sequence[str],
    probs: np.ndarray,
    speakers: Sequence[str],
    *,
    classes: Sequence[str] = CLASSES_5,
    abstain_confidence_threshold: float = 0.0,
    human_uncertain_clip_count: int = 0,
    min_eval_speakers: int = 5,
    min_clips_per_class: int = 15,
    n_boot: int = 2000,
    seed: int = 42,
) -> Dict[str, Any]:
    """
    Full V3.7 evaluation report with mandatory `INSUFFICIENT_DATA` gate.
    """
    n_total = len(y_true)
    n_spk = len(set(speakers))
    class_supports = {c: sum(1 for y in y_true if y == c) for c in classes}

    insufficiency_reasons: List[str] = []
    if n_spk < min_eval_speakers:
        insufficiency_reasons.append(f"n_speakers={n_spk} < required {min_eval_speakers}")
    for c in classes:
        if class_supports[c] < min_clips_per_class:
            insufficiency_reasons.append(f"class_{c}_support={class_supports[c]} < required {min_clips_per_class}")

    if insufficiency_reasons:
        return {
            "status": "INSUFFICIENT_DATA",
            "n_submitted_core_5c": n_total,
            "n_human_uncertain_or_mixed": int(human_uncertain_clip_count),
            "n_independent_speakers": n_spk,
            "class_supports": class_supports,
            "reasons": insufficiency_reasons,
            "note": "Refusing to report misleading accuracy below minimum speaker/class thresholds.",
        }

    p = np.asarray(probs, dtype=np.float64)
    confs = np.max(p, axis=1)
    raw_pred_idx = np.argmax(p, axis=1)
    y_pred: List[str] = []
    abstained = 0
    for idx, cf in zip(raw_pred_idx, confs):
        if cf < abstain_confidence_threshold:
            y_pred.append("ABSTAIN_UNCERTAIN")
            abstained += 1
        else:
            y_pred.append(classes[int(idx)])

    correct = sum(1 for yt, yp in zip(y_true, y_pred) if yt == yp)
    acc_all = correct / float(n_total)

    per_class = {}
    recalls = []
    f1s = []
    for c in classes:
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

    cm_cols = list(classes) + (["ABSTAIN_UNCERTAIN"] if abstain_confidence_threshold > 0.0 else [])
    cm = [
        [sum(1 for yt, yp in zip(y_true, y_pred) if yt == r_c and yp == c_c) for c_c in cm_cols]
        for r_c in classes
    ]

    cal = compute_calibration_metrics(y_true, p, classes=classes)
    ci = speaker_clustered_bootstrap_ci(y_true, y_pred, speakers, classes=classes, n_boot=n_boot, seed=seed)

    total_corpus_with_unc = n_total + int(human_uncertain_clip_count)
    return {
        "status": "EVALUATED",
        "n_submitted_core_5c": n_total,
        "n_independent_speakers": n_spk,
        "n_human_uncertain_or_mixed": int(human_uncertain_clip_count),
        "human_uncertainty_rate": round(human_uncertain_clip_count / float(max(total_corpus_with_unc, 1)), 4),
        "model_abstain_rejection_count": int(abstained),
        "model_abstain_rejection_rate": round(abstained / float(n_total), 4),
        "accuracy": round(acc_all, 4),
        "macro_f1": round(float(np.mean(f1s)), 4),
        "uar": round(float(np.mean(recalls)), 4),
        "per_class": per_class,
        "confusion_matrix": {"rows": list(classes), "cols": cm_cols, "matrix": cm},
        "calibration": cal,
        "speaker_clustered_ci95": ci,
    }
