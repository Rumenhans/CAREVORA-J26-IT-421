"""
CAREVORA Workstream #6: Retrospective Leakage-Controlled Evaluation Runner
========================================================================
Evaluates existing pretrained FER models on `fer2013_independent_v1` (`val` and `locked_test`)
without retraining, modifying, calibrating, or selecting any model weights.

Research classification: RETROSPECTIVE LEAKAGE-CONTROLLED EVALUATION
(Historical checkpoints in the repository were originally selected using the un-deduplicated
FER-2013 test split; therefore, locked_test results must NOT be claimed as unbiased.)
"""

import os
os.environ.setdefault("OPENBLAS_NUM_THREADS", "1")
os.environ.setdefault("OMP_NUM_THREADS", "1")

import csv
import sys
import json
import time
import hashlib
from datetime import datetime, timezone

import numpy as np
import torch
torch.set_num_threads(4)
from PIL import Image, ImageOps
from sklearn.metrics import (
    accuracy_score,
    precision_recall_fscore_support,
    confusion_matrix,
)

DATASET_DIR = os.path.dirname(os.path.abspath(__file__))
AI_DIR = os.path.abspath(os.path.join(DATASET_DIR, "..", ".."))
REPO_DIR = os.path.abspath(os.path.join(AI_DIR, ".."))
sys.path.insert(0, AI_DIR)

import vision_analyzer

MANIFEST_7 = os.path.join(DATASET_DIR, "manifests", "fer2013_7class_manifest.csv")
MANIFEST_5 = os.path.join(DATASET_DIR, "manifests", "fer2013_5class_manifest.csv")
PROTOCOL_JSON = os.path.join(DATASET_DIR, "eval_protocol_config.json")
RESULTS_OUT = os.path.join(REPO_DIR, "fer2013_independent_v1_evaluation_results.json")

EMOTIONS7 = ["angry", "disgust", "fear", "happy", "neutral", "sad", "surprise"]
FIVE_LABELS = ["happy", "sad", "angry", "fear", "calm"]
MIN_CONF_THRESH = float(vision_analyzer.MIN_FACIAL_CONFIDENCE)


def load_manifest_images(manifest_path: str, split_name: str, label_col: str, labels: list[str]):
    imgs, ys, cids = [], [], []
    lbl_to_idx = {l: i for i, l in enumerate(labels)}
    with open(manifest_path, "r", encoding="utf-8") as f:
        reader = csv.DictReader(f)
        for row in reader:
            if row["split"] != split_name:
                continue
            lbl = row[label_col]
            if lbl not in lbl_to_idx:
                continue
            img_path = os.path.join(DATASET_DIR, row["relative_path"])
            with Image.open(img_path) as im:
                imgs.append(im.convert("RGB"))
            ys.append(lbl_to_idx[lbl])
            cids.append(row["cluster_id"])
    return imgs, np.asarray(ys, dtype=np.int64), cids


def batched_probs_cnn(model, imgs, batch_size=256, tta=True):
    out = []
    for i in range(0, len(imgs), batch_size):
        chunk = imgs[i:i + batch_size]
        x1 = torch.stack([vision_analyzer.transform(im) for im in chunk], dim=0)
        with torch.no_grad():
            p = torch.softmax(model(x1), dim=1)
            if tta:
                x2 = torch.stack([vision_analyzer.transform(ImageOps.mirror(im)) for im in chunk], dim=0)
                p = 0.5 * p + 0.5 * torch.softmax(model(x2), dim=1)
        out.append(p.numpy())
    return np.vstack(out)


def batched_probs_5(model, imgs, tf_fn, batch_size=128, tta=True):
    out = []
    for i in range(0, len(imgs), batch_size):
        chunk = imgs[i:i + batch_size]
        x1 = torch.stack([tf_fn(im) for im in chunk], dim=0)
        with torch.no_grad():
            p = torch.softmax(model(x1), dim=1)
            if tta:
                x2 = torch.stack([tf_fn(ImageOps.mirror(im)) for im in chunk], dim=0)
                p = 0.5 * p + 0.5 * torch.softmax(model(x2), dim=1)
        out.append(p.numpy())
    return np.vstack(out)


def batched_probs_calibrator(cal_bundle, base_cnn, imgs, batch_size=128, tta=True):
    meta, resnet, res_tf = cal_bundle
    out = []
    for i in range(0, len(imgs), batch_size):
        chunk = imgs[i:i + batch_size]
        f1 = vision_analyzer._extract_calibrator_features(chunk, base_cnn, resnet, res_tf)
        x1 = meta["scaler"].transform(f1)
        p1 = 0.65 * meta["mlp"].predict_proba(x1) + 0.35 * meta["lr"].predict_proba(x1)
        if tta:
            f2 = vision_analyzer._extract_calibrator_features(
                [ImageOps.mirror(im) for im in chunk], base_cnn, resnet, res_tf
            )
            x2 = meta["scaler"].transform(f2)
            p2 = 0.65 * meta["mlp"].predict_proba(x2) + 0.35 * meta["lr"].predict_proba(x2)
            out.append(0.5 * (p1 + p2))
        else:
            out.append(p1)
    return np.vstack(out)


def compute_ece(confs: np.ndarray, correct: np.ndarray, n_bins: int = 10) -> float:
    bins = np.linspace(0.0, 1.0, n_bins + 1)
    ece = 0.0
    n = len(confs)
    for b0, b1 in zip(bins[:-1], bins[1:]):
        if b1 == 1.0:
            mask = (confs >= b0) & (confs <= b1)
        else:
            mask = (confs >= b0) & (confs < b1)
        cnt = int(np.sum(mask))
        if cnt == 0:
            continue
        ece += (cnt / n) * abs(float(np.mean(correct[mask])) - float(np.mean(confs[mask])))
    return round(float(ece), 4)


def compute_confidence_distribution(probs: np.ndarray, y_pred: np.ndarray, y_true: np.ndarray) -> dict:
    confs = probs.max(axis=1)
    correct = (y_pred == y_true)
    bin_edges = [0.0, 0.20, 0.35, 0.50, 0.70, 0.85, 1.0001]
    bin_labels = ["0.00-0.20", "0.20-0.35", "0.35-0.50", "0.50-0.70", "0.70-0.85", "0.85-1.00"]
    hist = {}
    n = len(confs)
    for lbl, b0, b1 in zip(bin_labels, bin_edges[:-1], bin_edges[1:]):
        cnt = int(np.sum((confs >= b0) & (confs < b1)))
        hist[lbl] = {"count": cnt, "percent": round(cnt / n * 100.0, 2) if n else 0.0}

    acc_mask = confs >= MIN_CONF_THRESH
    accepted_cnt = int(np.sum(acc_mask))
    rejected_cnt = int(n - accepted_cnt)

    return {
        "mean": round(float(np.mean(confs)), 4),
        "std": round(float(np.std(confs)), 4),
        "min": round(float(np.min(confs)), 4),
        "p10": round(float(np.percentile(confs, 10)), 4),
        "p25": round(float(np.percentile(confs, 25)), 4),
        "median_p50": round(float(np.percentile(confs, 50)), 4),
        "p75": round(float(np.percentile(confs, 75)), 4),
        "p90": round(float(np.percentile(confs, 90)), 4),
        "p95": round(float(np.percentile(confs, 95)), 4),
        "max": round(float(np.max(confs)), 4),
        "mean_confidence_correct": round(float(np.mean(confs[correct])), 4) if np.any(correct) else None,
        "mean_confidence_incorrect": round(float(np.mean(confs[~correct])), 4) if np.any(~correct) else None,
        "ece_10_bins": compute_ece(confs, correct, n_bins=10),
        "low_confidence_threshold": MIN_CONF_THRESH,
        "low_confidence_rejected_count": rejected_cnt,
        "low_confidence_rejection_rate_percent": round(rejected_cnt / n * 100.0, 2) if n else 0.0,
        "accepted_count": accepted_cnt,
        "accuracy_on_accepted_predictions_percent": round(float(np.mean(correct[acc_mask]) * 100.0), 2) if accepted_cnt > 0 else None,
        "histogram": hist,
    }


def compute_metrics(probs: np.ndarray, y_true: np.ndarray, labels: list[str]) -> dict:
    y_pred = probs.argmax(axis=1)
    acc = float(accuracy_score(y_true, y_pred) * 100.0)
    prec, rec, f1, supp = precision_recall_fscore_support(
        y_true, y_pred, labels=list(range(len(labels))), zero_division=0
    )
    macro_p, macro_r, macro_f1, _ = precision_recall_fscore_support(
        y_true, y_pred, average="macro", zero_division=0
    )
    w_p, w_r, w_f1, _ = precision_recall_fscore_support(
        y_true, y_pred, average="weighted", zero_division=0
    )
    cm = confusion_matrix(y_true, y_pred, labels=list(range(len(labels))))

    per_class = {}
    for idx, lbl in enumerate(labels):
        per_class[lbl] = {
            "support": int(supp[idx]),
            "accuracy_recall_percent": round(float(rec[idx] * 100.0), 2),
            "precision_percent": round(float(prec[idx] * 100.0), 2),
            "recall_percent": round(float(rec[idx] * 100.0), 2),
            "f1_percent": round(float(f1[idx] * 100.0), 2),
        }

    return {
        "total_samples": int(len(y_true)),
        "correct_predictions": int(np.sum(y_pred == y_true)),
        "overall_accuracy_percent": round(acc, 2),
        "macro_precision_percent": round(float(macro_p * 100.0), 2),
        "macro_recall_percent": round(float(macro_r * 100.0), 2),
        "macro_f1_percent": round(float(macro_f1 * 100.0), 2),
        "weighted_precision_percent": round(float(w_p * 100.0), 2),
        "weighted_recall_percent": round(float(w_r * 100.0), 2),
        "weighted_f1_percent": round(float(w_f1 * 100.0), 2),
        "per_class": per_class,
        "confusion_matrix": {
            "labels": labels,
            "matrix": cm.tolist(),
        },
        "confidence_distribution": compute_confidence_distribution(probs, y_pred, y_true),
    }


def evaluate_7class_split(split_name: str, base_cnn, synth_cnn):
    print(f"[7-Class] Loading {split_name} split...", flush=True)
    imgs, ys, _ = load_manifest_images(MANIFEST_7, split_name, "label_7", EMOTIONS7)
    out = {}

    if base_cnn is not None:
        p_single = batched_probs_cnn(base_cnn, imgs, tta=False)
        p_tta = batched_probs_cnn(base_cnn, imgs, tta=True)
        out["LightweightEmotionCNN (emotion_model.pth) [single-crop]"] = compute_metrics(p_single, ys, EMOTIONS7)
        out["LightweightEmotionCNN (emotion_model.pth) [TTA]"] = compute_metrics(p_tta, ys, EMOTIONS7)
    if synth_cnn is not None:
        p_s_single = batched_probs_cnn(synth_cnn, imgs, tta=False)
        p_s_tta = batched_probs_cnn(synth_cnn, imgs, tta=True)
        out["Synthetic CNN (emotion_model_synthetic.pth) [single-crop]"] = compute_metrics(p_s_single, ys, EMOTIONS7)
        out["Synthetic CNN (emotion_model_synthetic.pth) [TTA]"] = compute_metrics(p_s_tta, ys, EMOTIONS7)

    out["incompatible_5class_models"] = {
        "models": [
            "ResNet18 (resnet18_emotion_synthetic.pth)",
            "Clean Seed ResNet (clean_seed_emotion.pth)",
            "Calibrator (emotion_synthetic_calibrator.joblib)",
            "Active 5-Model Ensemble (ens5)",
        ],
        "reason": "Native 5-class architectures (happy, sad, angry, fear, calm) have no disgust or surprise output heads and cannot be evaluated on the 7-class benchmark without inventing ungrounded inverse label mappings.",
    }
    for k, v in out.items():
        if isinstance(v, dict) and "overall_accuracy_percent" in v:
            print(
                f"  [{split_name}] {k:58s}: Acc={v['overall_accuracy_percent']:5.2f}% | "
                f"mP={v['macro_precision_percent']:5.2f}% mR={v['macro_recall_percent']:5.2f}% "
                f"mF1={v['macro_f1_percent']:5.2f}% wF1={v['weighted_f1_percent']:5.2f}% | "
                f"rej<0.35={v['confidence_distribution']['low_confidence_rejection_rate_percent']:5.2f}%",
                flush=True,
            )
    return out


def evaluate_5class_split(split_name: str, base_cnn, synth_cnn, res_model, clean_model, cal_bundle):
    print(f"[5-Class] Loading {split_name} split...", flush=True)
    imgs, ys, _ = load_manifest_images(MANIFEST_5, split_name, "label_5", FIVE_LABELS)
    t0 = time.time()

    p5_base = np.vstack([vision_analyzer._probs7_to_5(r) for r in batched_probs_cnn(base_cnn, imgs, tta=True)])
    p5_synth = np.vstack([vision_analyzer._probs7_to_5(r) for r in batched_probs_cnn(synth_cnn, imgs, tta=True)])
    p5_res = batched_probs_5(res_model, imgs, vision_analyzer._to_resnet_tensor, tta=True)
    p5_clean = batched_probs_5(clean_model, imgs, vision_analyzer._to_rgb_resnet_tensor, tta=True)
    p5_cal = batched_probs_calibrator(cal_bundle, base_cnn, imgs, tta=True)

    ens5_raw = 0.10 * p5_base + 0.20 * p5_synth + 0.10 * p5_cal + 0.30 * p5_res + 0.30 * p5_clean
    ens5_active = ens5_raw * np.array([1.0, 1.0, 1.05, 1.08, 0.95], dtype=np.float32)
    ens5_active = ens5_active / np.clip(ens5_active.sum(axis=1, keepdims=True), 1e-8, None)

    model_map = {
        "LightweightEmotionCNN (emotion_model.pth, 7->5 TTA)": p5_base,
        "Synthetic CNN (emotion_model_synthetic.pth, 7->5 TTA)": p5_synth,
        "Calibrator (emotion_synthetic_calibrator.joblib, TTA)": p5_cal,
        "ResNet18 (resnet18_emotion_synthetic.pth, TTA)": p5_res,
        "Clean Seed ResNet (clean_seed_emotion.pth, TTA)": p5_clean,
        "Active 5-Model Ensemble (raw weighted blend, no mult.)": ens5_raw,
        "Active 5-Model Ensemble (vision_analyzer.py active)": ens5_active,
    }

    out = {}
    for k, probs in model_map.items():
        m = compute_metrics(probs, ys, FIVE_LABELS)
        out[k] = m
        cd = m["confidence_distribution"]
        print(
            f"  [{split_name}] {k:56s}: Acc={m['overall_accuracy_percent']:5.2f}% | "
            f"mP={m['macro_precision_percent']:5.2f}% mR={m['macro_recall_percent']:5.2f}% "
            f"mF1={m['macro_f1_percent']:5.2f}% wF1={m['weighted_f1_percent']:5.2f}% | "
            f"meanConf={cd['mean']:.3f} rej<0.35={cd['low_confidence_rejection_rate_percent']:5.2f}%",
            flush=True,
        )
    print(f"  Completed 5-class {split_name} in {time.time()-t0:.1f}s", flush=True)
    return out


def main():
    t_all = time.time()
    print("Loading existing pretrained CAREVORA FER models (read-only)...", flush=True)
    base_cnn = vision_analyzer.get_trained_model()
    synth_cnn = vision_analyzer.get_synthetic_cnn_model()
    res_model = vision_analyzer.get_synthetic_resnet_model()
    clean_model = vision_analyzer.get_clean_seed_model()
    cal_bundle = vision_analyzer.get_synthetic_calibrator()

    model_availability = {
        "LightweightEmotionCNN (emotion_model.pth)": base_cnn is not None,
        "Synthetic CNN (emotion_model_synthetic.pth)": synth_cnn is not None,
        "Calibrator (emotion_synthetic_calibrator.joblib)": cal_bundle is not None,
        "ResNet18 (resnet18_emotion_synthetic.pth)": res_model is not None,
        "Clean Seed ResNet (clean_seed_emotion.pth)": clean_model is not None,
    }
    print("Model availability:", model_availability, flush=True)
    if not all(model_availability.values()):
        raise RuntimeError(f"Missing required model artifact(s): {model_availability}")

    res_7_val = evaluate_7class_split("val", base_cnn, synth_cnn)
    res_7_test = evaluate_7class_split("locked_test", base_cnn, synth_cnn)

    res_5_val = evaluate_5class_split("val", base_cnn, synth_cnn, res_model, clean_model, cal_bundle)
    res_5_test = evaluate_5class_split("locked_test", base_cnn, synth_cnn, res_model, clean_model, cal_bundle)

    with open(PROTOCOL_JSON, "r", encoding="utf-8") as f:
        proto = json.load(f)

    payload = {
        "metadata": {
            "protocol_name": proto["protocol_name"],
            "protocol_version": proto["version"],
            "evaluated_at_utc": datetime.now(timezone.utc).isoformat(),
            "evaluation_classification": "RETROSPECTIVE_LEAKAGE_CONTROLLED_EVALUATION",
            "unbiased_locked_test_claim": False,
            "reason_not_unbiased": (
                "Although fer2013_independent_v1 eliminates cross-split exact/near duplicates (694 clusters) "
                "and conflicting-label clusters (142 clusters) between train and val/locked_test, historical "
                "checkpoint selection for emotion_model_synthetic.pth (line 271), resnet18_emotion_synthetic.pth "
                "(line 223), and clean_seed_emotion.pth (lines 254-262) originally used the un-deduplicated "
                "FER-2013 test split during epoch selection. Results must be interpreted strictly as "
                "retrospective leakage-controlled benchmarks of existing pretrained checkpoints."
            ),
            "models_retrained_or_modified": False,
            "locked_test_used_for_tuning_or_selection": False,
            "runtime_notes": {
                "python": sys.version.split()[0],
                "torch": torch.__version__,
                "image_resolution": "48x48 lossless PNG from fer2013_independent_v1",
                "tta_applied": "Original + horizontal mirror average",
                "open_mouth_fear_calibration_note": "_apply_open_mouth_fear_calibration is inactive on 48x48 images (requires min(cw, ch) >= 96).",
                "highres_au_calibration_note": "_apply_highres_au_calibration is skipped because clean_seed_emotion.pth is loaded (and also requires min >= 96).",
            },
            "model_availability": model_availability,
            "duration_seconds": round(time.time() - t_all, 2),
        },
        "seven_class_benchmark": {
            "label_space": EMOTIONS7,
            "random_chance_percent": round(100.0 / 7.0, 2),
            "val_n3166": res_7_val,
            "locked_test_n3166": res_7_test,
        },
        "five_class_benchmark": {
            "label_space": FIVE_LABELS,
            "random_chance_percent": 20.0,
            "seven_to_five_projection": proto["label_mappings"]["seven_to_five_prob_projection"],
            "val_n2862": res_5_val,
            "locked_test_n2862": res_5_test,
        },
    }

    with open(RESULTS_OUT, "w", encoding="utf-8") as f:
        json.dump(payload, f, indent=2)
    print(f"\nSaved independent evaluation results JSON to: {RESULTS_OUT} ({time.time()-t_all:.1f}s)", flush=True)


if __name__ == "__main__":
    main()
