"""
CAREVORA Workstream #1: Controlled Face Detection & 5-Point Alignment Experiment Suite
=====================================================================================
Evaluates 8 detector configurations (Haar Baseline, Haar+CLAHE, Haar+Gamma,
Haar+Gamma+CLAHE, YuNet, YuNet+Gamma+CLAHE, BlazeFace, BlazeFace+Gamma+CLAHE)
plus 5-point affine eye alignment across identical lighting, tilt, eyeglasses,
and negative non-face safety conditions.

Does NOT modify any existing models, datasets, camera code, or prior reports.
"""

import os
os.environ.setdefault("OPENBLAS_NUM_THREADS", "1")
os.environ.setdefault("OMP_NUM_THREADS", "1")

import io
import sys
import glob
import json
import time
import random
import zipfile
from datetime import datetime, timezone

import numpy as np
import torch
torch.set_num_threads(4)
from PIL import Image, ImageDraw, ImageOps

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

EXP_DIR = os.path.dirname(os.path.abspath(__file__))
AI_DIR = os.path.abspath(os.path.join(EXP_DIR, ".."))
REPO_DIR = os.path.abspath(os.path.join(AI_DIR, ".."))

os.environ.setdefault("KERAS_HOME", os.path.join(AI_DIR, "behaviour_analyzer", ".keras_cache"))

if AI_DIR not in sys.path:
    sys.path.insert(0, AI_DIR)

import vision_analyzer
from experimental_face_detection.detectors import (
    detect_haar_baseline,
    detect_yunet,
    detect_blazeface,
)
from experimental_face_detection.alignment import align_face_5point

RGB_ZIP = r"C:\Users\HP\Downloads\archive.zip"
CLEAN_DIR = r"C:\Users\HP\Downloads\clean_faces"

RESULTS_JSON = os.path.join(REPO_DIR, "face_detection_experiment_results.json")
CHART_PNG = os.path.join(REPO_DIR, "face_detection_comparison.png")

FIVE_LABELS = ["happy", "sad", "angry", "fear", "calm"]
# Ground-truth normalized box [x, y, w, h] for 130x130 face pasted at (95, 45) inside 320x240 scene
GT_NORM_BOX = [95.0 / 320.0, 45.0 / 240.0, 130.0 / 320.0, 130.0 / 240.0]


def compute_iou(box_a: list[float], box_b: list[float]) -> float:
    ax0, ay0, aw, ah = box_a
    bx0, by0, bw, bh = box_b
    ax1, ay1 = ax0 + aw, ay0 + ah
    bx1, by1 = bx0 + bw, by0 + bh

    ix0, iy0 = max(ax0, bx0), max(ay0, by0)
    ix1, iy1 = min(ax1, bx1), min(ay1, by1)
    iw, ih = max(0.0, ix1 - ix0), max(0.0, iy1 - iy0)
    inter = iw * ih
    union = aw * ah + bw * bh - inter
    return float(inter / union) if union > 1e-8 else 0.0


def load_positive_faces_n200():
    rng = random.Random(123)
    rgb_src = {"happy": 0, "sad": 1, "angry": 2, "neutral": 4}
    imgs, ys = [], []
    with zipfile.ZipFile(RGB_ZIP, "r") as z2:
        for emo, idx in rgb_src.items():
            ns = sorted([n for n in z2.namelist() if n.startswith(f"processed_data/{emo}/") and n.endswith(".jpg") and "_aug" not in n])
            rng.shuffle(ns)
            taken = 0
            for n in ns[-1500:]:
                im = Image.open(io.BytesIO(z2.read(n))).convert("RGB")
                a = np.asarray(im, dtype=np.float32)
                if float(np.mean(np.abs(a[:, :, 0] - a[:, :, 1]))) > 3.5:
                    imgs.append(im)
                    ys.append(idx)
                    taken += 1
                if taken >= 50:
                    break
    return imgs, ys


def load_fullhead_portraits():
    items = []
    for p in sorted(glob.glob(os.path.join(REPO_DIR, "assets", "images", "landing", "senior_*face.jpg"))):
        items.append((os.path.basename(p), ImageOps.exif_transpose(Image.open(p)).convert("RGB")))
    for cls in sorted(os.listdir(CLEAN_DIR)):
        d = os.path.join(CLEAN_DIR, cls)
        if os.path.isdir(d):
            for p in sorted(glob.glob(os.path.join(d, "*.jpg"))):
                items.append((f"{cls}/{os.path.basename(p)}", ImageOps.exif_transpose(Image.open(p)).convert("RGB")))
    return items


def build_scene(face96: Image.Image, cond: str) -> Image.Image:
    bg = Image.new("RGB", (320, 240), (205, 200, 192))
    face = face96.resize((130, 130), Image.Resampling.BILINEAR)
    if cond == "head_tilt_15deg":
        face = face.rotate(15.0, resample=Image.Resampling.BILINEAR, fillcolor=(205, 200, 192))
    elif cond == "head_tilt_25deg":
        face = face.rotate(25.0, resample=Image.Resampling.BILINEAR, fillcolor=(205, 200, 192))
    elif cond == "eyeglasses":
        d = ImageDraw.Draw(face)
        d.rectangle([18, 36, 56, 56], outline=(30, 28, 25), width=4)
        d.rectangle([72, 36, 110, 56], outline=(30, 28, 25), width=4)
        d.line([56, 44, 72, 44], fill=(30, 28, 25), width=3)
        d.rectangle([24, 40, 40, 48], fill=(235, 242, 250))
    bg.paste(face, (95, 45))

    if cond == "dim_lighting":
        arr = np.clip(np.asarray(bg, dtype=np.float32) * 0.45, 0, 255).astype(np.uint8)
        bg = Image.fromarray(arr)
    elif cond == "low_lighting":
        arr = np.clip(np.asarray(bg, dtype=np.float32) * 0.22, 0, 255).astype(np.uint8)
        bg = Image.fromarray(arr)
    elif cond == "overexposed_glare":
        arr = np.clip(np.asarray(bg, dtype=np.float32) * 1.35 + 45.0, 0, 255).astype(np.uint8)
        bg = Image.fromarray(arr)
    return bg


def build_negative_suite():
    """100 non-face safety scenes: 25 blank walls, 25 skin patches, 25 indoor textures/noise, 25 dark/glare empty."""
    rng = np.random.default_rng(42)
    negatives = []

    # 1. 25 blank walls (solid + smooth illumination gradients matching empty room)
    for i in range(25):
        base_v = 60 + i * 7
        gx = np.linspace(max(10, base_v - 18), min(245, base_v + 18), 320, dtype=np.float32)[None, :]
        wall = np.repeat(gx, 240, axis=0)
        rgb = np.stack([
            np.clip(wall + rng.normal(0, 3.0, (240, 320)), 0, 255),
            np.clip(wall - 6 + rng.normal(0, 3.0, (240, 320)), 0, 255),
            np.clip(wall - 16 + rng.normal(0, 3.0, (240, 320)), 0, 255),
        ], axis=2).astype(np.uint8)
        negatives.append(("blank_walls", Image.fromarray(rgb)))

    # 2. 25 skin-toned non-face blocks (hands/cushions against walls matching test_09 pattern)
    for i in range(25):
        bg_v = 185 + (i % 5) * 8
        rgb = np.full((240, 320, 3), [bg_v, bg_v - 8, bg_v - 18], dtype=np.float32) + rng.normal(0, 4.0, (240, 320, 3))
        x0, y0 = 60 + (i * 5) % 80, 50 + (i * 7) % 60
        skin_tone = [165 + (i % 4) * 12, 120 + (i % 4) * 9, 95 + (i % 4) * 7]
        rgb[y0:y0 + 100, x0:x0 + 115] = skin_tone
        negatives.append(("skin_nonface_patches", Image.fromarray(np.clip(rgb, 0, 255).astype(np.uint8))))

    # 3. 25 textured non-face indoor scenes (stripes, checkerboards, edge textures, random noise)
    yy, xx = np.mgrid[:240, :320]
    for i in range(25):
        if i < 10:
            pat = 128 + 60 * np.sin(xx / (6.0 + i)) * np.cos(yy / (7.0 + i))
            rgb = np.stack([pat, pat * 0.95, pat * 0.90], axis=2)
        elif i < 18:
            sq = 16 + (i - 10) * 4
            chk = (((xx // sq) + (yy // sq)) % 2) * 150 + 50
            rgb = np.stack([chk, chk * 0.9, chk * 0.85], axis=2)
        else:
            rgb = rng.integers(30, 220, size=(240, 320, 3))
        negatives.append(("nonface_textures_noise", Image.fromarray(np.clip(rgb, 0, 255).astype(np.uint8))))

    # 4. 25 extreme dark or washed-out empty frames
    for i in range(25):
        if i < 13:
            rgb = rng.normal(12 + i, 4.0, (240, 320, 3))
        else:
            rgb = rng.normal(242 + (i % 6), 3.0, (240, 320, 3))
        negatives.append(("dark_glare_empty", Image.fromarray(np.clip(rgb, 0, 255).astype(np.uint8))))

    return negatives


def predict_emotion_unchanged(crop_rgb: Image.Image) -> tuple[str, float]:
    """Runs the UNMODIFIED live ensemble weights & calibration from vision_analyzer on a pre-cropped face."""
    base_cnn = vision_analyzer.get_trained_model()
    synth_cnn = vision_analyzer.get_synthetic_cnn_model()
    res_model = vision_analyzer.get_synthetic_resnet_model()
    clean_model = vision_analyzer.get_clean_seed_model()
    cal_bundle = vision_analyzer.get_synthetic_calibrator()

    c_flip = ImageOps.mirror(crop_rgb)
    batch_tensor = torch.stack([vision_analyzer.transform(crop_rgb), vision_analyzer.transform(c_flip)], dim=0)
    with torch.no_grad():
        pb7 = torch.softmax(base_cnn(batch_tensor), dim=1).mean(dim=0).numpy()
        ps7 = torch.softmax(synth_cnn(batch_tensor), dim=1).mean(dim=0).numpy()
    p5_base = vision_analyzer._probs7_to_5(pb7)
    p5_synth = vision_analyzer._probs7_to_5(ps7)

    meta, resnet, res_tf = cal_bundle
    feats = vision_analyzer._extract_calibrator_features([crop_rgb, c_flip], base_cnn, resnet, res_tf)
    xs = meta["scaler"].transform(feats)
    p5_cal = (0.65 * meta["mlp"].predict_proba(xs) + 0.35 * meta["lr"].predict_proba(xs)).mean(axis=0)

    res_batch = torch.stack([vision_analyzer._to_resnet_tensor(crop_rgb), vision_analyzer._to_resnet_tensor(c_flip)], dim=0)
    clean_batch = torch.stack([vision_analyzer._to_rgb_resnet_tensor(crop_rgb), vision_analyzer._to_rgb_resnet_tensor(c_flip)], dim=0)
    with torch.no_grad():
        p5_res = torch.softmax(res_model(res_batch), dim=1).mean(dim=0).numpy()
        p5_clean = torch.softmax(clean_model(clean_batch), dim=1).mean(dim=0).numpy()

    ens5 = 0.10 * p5_base + 0.20 * p5_synth + 0.10 * p5_cal + 0.30 * p5_res + 0.30 * p5_clean
    ens5 = ens5 * np.array([1.0, 1.0, 1.05, 1.08, 0.95], dtype=np.float32)
    ens5 = ens5 / (float(np.sum(ens5)) or 1.0)
    ens5 = vision_analyzer._apply_open_mouth_fear_calibration(ens5, p5_cal, crop_rgb)
    return FIVE_LABELS[int(np.argmax(ens5))], float(np.max(ens5))


def main():
    t0 = time.time()
    print("[1/4] Loading N=200 RGB faces, N=18 full-head portraits, and N=100 negative safety frames...", flush=True)
    pos_faces, pos_ys = load_positive_faces_n200()
    full_portraits = load_fullhead_portraits()
    negatives = build_negative_suite()

    # Pre-warm all detectors before timing latency so cold model compilation is excluded
    dummy = build_scene(pos_faces[0], "normal_lighting")
    for fn in (
        lambda im: detect_haar_baseline(im, "none"),
        lambda im: detect_yunet(im, "none"),
        lambda im: detect_blazeface(im, "none"),
    ):
        fn(dummy)

    candidates = [
        ("haar_baseline", "Haar Baseline (Production Ref.)", lambda im: detect_haar_baseline(im, "none")),
        ("haar_clahe", "Haar + LAB CLAHE", lambda im: detect_haar_baseline(im, "clahe")),
        ("haar_gamma", "Haar + Adaptive Gamma", lambda im: detect_haar_baseline(im, "gamma")),
        ("haar_gamma_clahe", "Haar + Gamma + CLAHE", lambda im: detect_haar_baseline(im, "gamma_clahe")),
        ("yunet_raw", "OpenCV YuNet (Raw)", lambda im: detect_yunet(im, "none")),
        ("yunet_gamma_clahe", "OpenCV YuNet + Gamma + CLAHE", lambda im: detect_yunet(im, "gamma_clahe")),
        ("blazeface_raw", "MediaPipe BlazeFace (Raw)", lambda im: detect_blazeface(im, "none")),
        ("blazeface_gamma_clahe", "MediaPipe BlazeFace + Gamma + CLAHE", lambda im: detect_blazeface(im, "gamma_clahe")),
    ]

    # 1. Negative Safety Evaluation (N = 100)
    print("\n[2/4] Evaluating Negative Non-Face Safety Suite (N=100, incl. 25 Blank Walls)...", flush=True)
    neg_results = {}
    for cid, label, fn in candidates:
        fp_by_cat = {"blank_walls": 0, "skin_nonface_patches": 0, "nonface_textures_noise": 0, "dark_glare_empty": 0}
        cat_totals = {"blank_walls": 0, "skin_nonface_patches": 0, "nonface_textures_noise": 0, "dark_glare_empty": 0}
        lats = []
        for cat, im in negatives:
            cat_totals[cat] += 1
            t_s = time.perf_counter()
            res = fn(im)
            lats.append((time.perf_counter() - t_s) * 1000.0)
            if res["detected"]:
                fp_by_cat[cat] += 1
        total_fp = sum(fp_by_cat.values())
        neg_results[cid] = {
            "label": label,
            "total_negatives": len(negatives),
            "total_false_positives": total_fp,
            "overall_fpr_percent": round(total_fp / len(negatives) * 100.0, 2),
            "blank_wall_fp_count": fp_by_cat["blank_walls"],
            "blank_wall_fpr_percent": round(fp_by_cat["blank_walls"] / cat_totals["blank_walls"] * 100.0, 2),
            "category_false_positives": fp_by_cat,
            "mean_latency_ms": round(float(np.mean(lats)), 2),
        }
        print(
            f"  [neg] {label:36s}: totalFP={total_fp:2d}/100 ({neg_results[cid]['overall_fpr_percent']:5.1f}%) | "
            f"blankWallFP={fp_by_cat['blank_walls']}/25 ({neg_results[cid]['blank_wall_fpr_percent']:4.1f}%) | "
            f"lat={neg_results[cid]['mean_latency_ms']:5.1f}ms",
            flush=True,
        )

    # 2. Environmental Stress Evaluation (N = 200 x 7 conditions)
    conditions = [
        "normal_lighting",
        "dim_lighting",
        "low_lighting",
        "overexposed_glare",
        "head_tilt_15deg",
        "head_tilt_25deg",
        "eyeglasses",
    ]
    print("\n[3/4] Evaluating Positive Environmental Conditions (N=200 faces x 7 conditions)...", flush=True)
    env_scenes = {cond: [build_scene(im, cond) for im in pos_faces] for cond in conditions}

    cond_results = {cid: {} for cid, _, _ in candidates}
    for cond in conditions:
        scenes = env_scenes[cond]
        for cid, label, fn in candidates:
            tp = 0
            ious = []
            lats = []
            for sc in scenes:
                t_s = time.perf_counter()
                res = fn(sc)
                lats.append((time.perf_counter() - t_s) * 1000.0)
                if res["detected"]:
                    tp += 1
                    if res["norm_box"] is not None:
                        ious.append(compute_iou(res["norm_box"], GT_NORM_BOX))
            fn_cnt = len(scenes) - tp
            fp_cnt = neg_results[cid]["total_false_positives"]
            precision = (tp / (tp + fp_cnt) * 100.0) if (tp + fp_cnt) > 0 else 0.0
            recall = tp / len(scenes) * 100.0
            f1 = (2 * precision * recall / (precision + recall)) if (precision + recall) > 0 else 0.0
            cond_results[cid][cond] = {
                "positive_samples": len(scenes),
                "true_positives": tp,
                "false_negatives": fn_cnt,
                "detection_rate_recall_percent": round(recall, 2),
                "precision_vs_neg_suite_percent": round(precision, 2),
                "f1_vs_neg_suite_percent": round(f1, 2),
                "mean_iou": round(float(np.mean(ious)), 4) if ious else None,
                "iou_ge_050_rate_percent": round(float(np.mean(np.array(ious) >= 0.50) * 100.0), 2) if ious else 0.0,
                "mean_latency_ms": round(float(np.mean(lats)), 2),
                "p95_latency_ms": round(float(np.percentile(lats, 95)), 2),
            }
        print(f"  Condition '{cond}' complete.", flush=True)

    # Print compact matrix
    for cid, label, _ in candidates:
        row = " | ".join(f"{c[:6]}={cond_results[cid][c]['detection_rate_recall_percent']:5.1f}%" for c in conditions)
        print(f"  {label:36s}: {row}", flush=True)

    # 3. Full-head Portrait Evaluation (N = 18: 5 senior + 13 clean_faces)
    print("\n[3B/4] Evaluating Full-Head Portraits (N=18: 5 senior_* + 13 clean_faces)...", flush=True)
    fullhead_results = {cid: {} for cid, _, _ in candidates}
    for cond in ["normal_lighting", "dim_lighting", "low_lighting", "head_tilt_15deg", "head_tilt_25deg", "eyeglasses"]:
        for cid, label, fn in candidates:
            hits = 0
            for _, pim in full_portraits:
                w0, h0 = pim.size
                scale = 480.0 / max(w0, h0) if max(w0, h0) > 480 else 1.0
                im_r = pim.resize((max(64, int(w0 * scale)), max(64, int(h0 * scale))), Image.Resampling.BILINEAR)
                if cond == "head_tilt_15deg":
                    im_r = im_r.rotate(15.0, resample=Image.Resampling.BILINEAR, fillcolor=(180, 175, 170))
                elif cond == "head_tilt_25deg":
                    im_r = im_r.rotate(25.0, resample=Image.Resampling.BILINEAR, fillcolor=(180, 175, 170))
                elif cond == "dim_lighting":
                    im_r = Image.fromarray(np.clip(np.asarray(im_r, dtype=np.float32) * 0.45, 0, 255).astype(np.uint8))
                elif cond == "low_lighting":
                    im_r = Image.fromarray(np.clip(np.asarray(im_r, dtype=np.float32) * 0.22, 0, 255).astype(np.uint8))
                elif cond == "eyeglasses":
                    im_c = im_r.copy()
                    pw, ph = im_c.size
                    d = ImageDraw.Draw(im_c)
                    d.rectangle([int(pw * 0.25), int(ph * 0.30), int(pw * 0.47), int(ph * 0.42)], outline=(25, 25, 25), width=4)
                    d.rectangle([int(pw * 0.53), int(ph * 0.30), int(pw * 0.75), int(ph * 0.42)], outline=(25, 25, 25), width=4)
                    d.line([int(pw * 0.47), int(ph * 0.35), int(pw * 0.53), int(ph * 0.35)], fill=(25, 25, 25), width=3)
                    im_r = im_c
                if fn(im_r)["detected"]:
                    hits += 1
            fullhead_results[cid][cond] = round(hits / len(full_portraits) * 100.0, 2)

    # 4. Five-Point Facial Landmark Alignment Downstream Impact (Unchanged Live Ensemble!)
    print("\n[4/4] Evaluating 5-Point Facial Landmark Alignment on Unchanged Emotion Ensemble...", flush=True)
    # Preload models once
    vision_analyzer.get_trained_model()
    vision_analyzer.get_synthetic_cnn_model()
    vision_analyzer.get_synthetic_resnet_model()
    vision_analyzer.get_clean_seed_model()
    vision_analyzer.get_synthetic_calibrator()

    align_conditions = ["normal_lighting", "head_tilt_15deg", "head_tilt_25deg", "low_lighting"]
    align_results = {}
    for cond in align_conditions:
        scenes = env_scenes[cond]
        pipelines = [
            ("haar_baseline_unaligned", "Haar (Unaligned)", lambda sc: detect_haar_baseline(sc, "none"), False),
            ("yunet_unaligned", "YuNet + Gamma+CLAHE (Unaligned Crop)", lambda sc: detect_yunet(sc, "gamma_clahe"), False),
            ("yunet_5pt_aligned", "YuNet + Gamma+CLAHE (5-Pt Aligned)", lambda sc: detect_yunet(sc, "gamma_clahe"), True),
            ("blazeface_unaligned", "BlazeFace + Gamma+CLAHE (Unaligned Crop)", lambda sc: detect_blazeface(sc, "gamma_clahe"), False),
            ("blazeface_5pt_aligned", "BlazeFace + Gamma+CLAHE (5-Pt Aligned)", lambda sc: detect_blazeface(sc, "gamma_clahe"), True),
        ]
        align_results[cond] = {}
        for pid, plabel, det_fn, do_align in pipelines:
            det_cnt = 0
            ok_cnt = 0
            angles = []
            for sc, yt in zip(scenes, pos_ys):
                res = det_fn(sc)
                if not res["detected"] or res["crop"] is None:
                    continue
                det_cnt += 1
                crop_in = res["crop"]
                if do_align and res["landmarks_px"]:
                    crop_in, ang = align_face_5point(sc, res["landmarks_px"], output_size=160)
                    angles.append(abs(ang))
                pred_lbl, _ = predict_emotion_unchanged(crop_in)
                if pred_lbl == FIVE_LABELS[yt]:
                    ok_cnt += 1
            align_results[cond][pid] = {
                "label": plabel,
                "detected_count": det_cnt,
                "detection_rate_percent": round(det_cnt / len(scenes) * 100.0, 2),
                "conditional_emotion_accuracy_percent": round(ok_cnt / det_cnt * 100.0, 2) if det_cnt else None,
                "end_to_end_emotion_accuracy_percent": round(ok_cnt / len(scenes) * 100.0, 2),
                "mean_abs_roll_angle_corrected_deg": round(float(np.mean(angles)), 2) if angles else 0.0,
            }
            print(
                f"  [align:{cond:16s}] {plabel:40s}: det={align_results[cond][pid]['detection_rate_percent']:5.1f}% | "
                f"condEmo={align_results[cond][pid]['conditional_emotion_accuracy_percent']} | "
                f"e2eEmo={align_results[cond][pid]['end_to_end_emotion_accuracy_percent']:5.1f}%",
                flush=True,
            )

    # Save JSON
    payload = {
        "metadata": {
            "generated_at_utc": datetime.now(timezone.utc).isoformat(),
            "workstream": "Workstream #1 — Robust Facial Detection & 5-Point Alignment",
            "evaluation_only_zero_prod_changes": True,
            "emotion_models_retrained": False,
            "positive_scene_samples_per_condition": len(pos_faces),
            "fullhead_portrait_samples": len(full_portraits),
            "negative_safety_samples": len(negatives),
            "ground_truth_norm_box": GT_NORM_BOX,
            "duration_seconds": round(time.time() - t0, 2),
        },
        "negative_safety_suite": neg_results,
        "environmental_conditions_n200": cond_results,
        "fullhead_portraits_n18": fullhead_results,
        "five_point_alignment_impact": align_results,
    }
    with open(RESULTS_JSON, "w", encoding="utf-8") as f:
        json.dump(payload, f, indent=2)
    print(f"\nSaved JSON to: {RESULTS_JSON}", flush=True)

    # Generate comparison chart PNG
    generate_chart(candidates, cond_results, neg_results, align_results)


def generate_chart(candidates, cond_results, neg_results, align_results):
    fig, axes = plt.subplots(2, 2, figsize=(16, 11), dpi=180)
    short_names = {
        "haar_baseline": "Haar\n(Prod)",
        "haar_clahe": "Haar+\nCLAHE",
        "haar_gamma": "Haar+\nGamma",
        "haar_gamma_clahe": "Haar+\nG+CLAHE",
        "yunet_raw": "YuNet\n(Raw)",
        "yunet_gamma_clahe": "YuNet+\nG+CLAHE",
        "blazeface_raw": "BlazeFace\n(Raw)",
        "blazeface_gamma_clahe": "BlazeFace+\nG+CLAHE",
    }
    cids = [c[0] for c in candidates]
    x_labels = [short_names[c] for c in cids]

    # Panel A: Detection Rate across key audit stress conditions
    ax = axes[0, 0]
    plot_conds = [
        ("normal_lighting", "Normal", "#2563eb"),
        ("dim_lighting", "Dim (0.45x)", "#0891b2"),
        ("low_lighting", "Low-Light (0.22x)", "#7c3aed"),
        ("head_tilt_15deg", "15° Tilt", "#ea580c"),
        ("eyeglasses", "Eyeglasses", "#dc2626"),
    ]
    x = np.arange(len(cids))
    w = 0.16
    for idx, (ckey, clbl, col) in enumerate(plot_conds):
        vals = [cond_results[c][ckey]["detection_rate_recall_percent"] for c in cids]
        ax.bar(x + (idx - 2) * w, vals, width=w, label=clbl, color=col, alpha=0.9)
    ax.set_xticks(x)
    ax.set_xticklabels(x_labels, fontsize=8.5)
    ax.set_ylim(0, 108)
    ax.set_ylabel("Detection Rate / Recall (%)")
    ax.set_title("A. Face Detection Rate Under Stress Conditions (N = 200)", fontweight="bold")
    ax.grid(axis="y", alpha=0.25)
    ax.legend(fontsize=8, ncol=3, loc="upper left")

    # Panel B: False Positive Safety vs Normal-Light F1
    ax = axes[0, 1]
    bw_fpr = [neg_results[c]["blank_wall_fpr_percent"] for c in cids]
    all_fpr = [neg_results[c]["overall_fpr_percent"] for c in cids]
    low_f1 = [cond_results[c]["low_lighting"]["f1_vs_neg_suite_percent"] for c in cids]
    ax.bar(x - 0.25, bw_fpr, width=0.25, label="Blank-Wall FPR (%, target 0%)", color="#16a34a")
    ax.bar(x, all_fpr, width=0.25, label="All-Negatives FPR (%)", color="#f59e0b")
    ax.bar(x + 0.25, low_f1, width=0.25, label="Low-Light F1 (%)", color="#4f46e5")
    for xi, (bf, af, lf) in enumerate(zip(bw_fpr, all_fpr, low_f1)):
        ax.text(xi - 0.25, bf + 1.5, f"{bf:.0f}%", ha="center", fontsize=7.5)
        ax.text(xi, af + 1.5, f"{af:.0f}%", ha="center", fontsize=7.5)
        ax.text(xi + 0.25, lf + 1.5, f"{lf:.0f}%", ha="center", fontsize=7.5)
    ax.set_xticks(x)
    ax.set_xticklabels(x_labels, fontsize=8.5)
    ax.set_ylim(0, 108)
    ax.set_ylabel("Percentage (%)")
    ax.set_title("B. Safety (Blank-Wall & Non-Face FPR) vs. Low-Light F1", fontweight="bold")
    ax.grid(axis="y", alpha=0.25)
    ax.legend(fontsize=8.5, loc="upper left")

    # Panel C: Mean Localization IoU (Normal) & Latency
    ax = axes[1, 0]
    ious = [cond_results[c]["normal_lighting"]["mean_iou"] or 0.0 for c in cids]
    lats = [cond_results[c]["normal_lighting"]["mean_latency_ms"] for c in cids]
    bars = ax.bar(x - 0.18, [v * 100 for v in ious], width=0.36, label="Mean IoU x 100 (Normal)", color="#0284c7")
    ax2 = ax.twinx()
    bars2 = ax2.bar(x + 0.18, lats, width=0.36, label="Mean Latency (ms)", color="#64748b", alpha=0.8)
    ax.set_xticks(x)
    ax.set_xticklabels(x_labels, fontsize=8.5)
    ax.set_ylim(0, 105)
    ax2.set_ylim(0, max(lats) * 1.35 + 5)
    ax.set_ylabel("Mean IoU (%)")
    ax2.set_ylabel("Latency (ms / frame)")
    ax.set_title("C. Localization IoU vs. Per-Frame Inference Latency", fontweight="bold")
    ax.grid(axis="y", alpha=0.25)
    lines1, labels1 = ax.get_legend_handles_labels()
    lines2, labels2 = ax2.get_legend_handles_labels()
    ax.legend(lines1 + lines2, labels1 + labels2, fontsize=8.5, loc="upper right")

    # Panel D: End-to-End Unchanged Emotion Accuracy with 5-Point Alignment
    ax = axes[1, 1]
    aconds = ["normal_lighting", "head_tilt_15deg", "head_tilt_25deg", "low_lighting"]
    albls = ["Normal", "15° Tilt", "25° Tilt", "Low-Light"]
    apipes = [
        ("haar_baseline_unaligned", "Haar (Unaligned)", "#94a3b8"),
        ("yunet_unaligned", "YuNet+G+C (Unaligned)", "#38bdf8"),
        ("yunet_5pt_aligned", "YuNet+G+C (5-Pt Aligned)", "#1d4ed8"),
        ("blazeface_unaligned", "BlazeFace+G+C (Unaligned)", "#fb923c"),
        ("blazeface_5pt_aligned", "BlazeFace+G+C (5-Pt Aligned)", "#c2410c"),
    ]
    ax_x = np.arange(len(aconds))
    aw = 0.15
    for idx, (pk, pl, col) in enumerate(apipes):
        vals = [align_results[ac][pk]["end_to_end_emotion_accuracy_percent"] for ac in aconds]
        ax.bar(ax_x + (idx - 2) * aw, vals, width=aw, label=pl, color=col)
    ax.set_xticks(ax_x)
    ax.set_xticklabels(albls, fontsize=9.5)
    ax.set_ylim(0, 82)
    ax.set_ylabel("End-to-End Unchanged FER Accuracy (%)")
    ax.set_title("D. 5-Point Alignment Impact on Unchanged Emotion Model", fontweight="bold")
    ax.grid(axis="y", alpha=0.25)
    ax.legend(fontsize=7.8, loc="upper right")

    fig.suptitle(
        "CAREVORA Phase 2: Experimental Face Detection, Photometric Enhancement & 5-Point Alignment Comparison",
        fontsize=13.5,
        fontweight="bold",
        y=0.98,
    )
    plt.tight_layout(rect=[0, 0.01, 1, 0.95])
    fig.savefig(CHART_PNG, dpi=180)
    plt.close(fig)
    print(f"Saved comparison chart to: {CHART_PNG}", flush=True)


if __name__ == "__main__":
    main()
