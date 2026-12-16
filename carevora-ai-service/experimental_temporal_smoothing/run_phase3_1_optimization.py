import csv
import io
import json
import math
import os
import random
import statistics
import sys
import time
from collections import Counter, defaultdict
from pathlib import Path

os.environ.setdefault("OPENBLAS_NUM_THREADS", "1")
os.environ.setdefault("OMP_NUM_THREADS", "1")
os.environ.pop("CAREVORA_FACE_DETECTOR", None)
os.environ.pop("CAREVORA_ENABLE_YUNET_DETECTOR", None)

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np
from PIL import Image, ImageDraw, ImageEnhance, ImageFilter

AI_DIR = Path(__file__).resolve().parents[1]
REPO_ROOT = AI_DIR.parent
DATASET_DIR = AI_DIR / "evaluation_datasets" / "fer2013_independent_v1"
MANIFEST_CSV = DATASET_DIR / "manifests" / "fer2013_5class_manifest.csv"

if str(AI_DIR) not in sys.path:
    sys.path.insert(0, str(AI_DIR))

import vision_analyzer
from vision_analyzer import FIVE_EMOTION_CLASSES
from experimental_temporal_smoothing import (
    SessionScopedTemporalSmoother,
    TemporalSmootherConfig,
    analyze_frame_with_temporal_smoothing,
)

ALPHAS = [0.35, 0.50, 0.60, 0.70, 0.80]
MARGINS = [0.00, 0.03, 0.05, 0.08, 0.10]
CONDITIONS = [
    ("normal_indoor", lambda rng, i: (1.0 + rng.uniform(-0.04, 0.04), rng.uniform(-2.0, 2.0), False, False)),
    ("dim_lighting", lambda rng, i: (0.45 + rng.uniform(-0.03, 0.03), rng.uniform(-3.0, 3.0), False, False)),
    ("low_light_bedside", lambda rng, i: (0.22 + rng.uniform(-0.02, 0.02), rng.uniform(-3.0, 3.0), False, False)),
    ("head_tilt", lambda rng, i: (0.95, (14.0 if i % 2 == 0 else -16.0) + rng.uniform(-2.0, 2.0), False, False)),
    ("eyeglasses_occlusion", lambda rng, i: (0.88 + rng.uniform(-0.04, 0.04), rng.uniform(-3.0, 3.0), True, False)),
]


def encode_jpeg(img: Image.Image, quality: int = 88) -> bytes:
    buf = io.BytesIO()
    img.convert("RGB").save(buf, format="JPEG", quality=quality)
    return buf.getvalue()


def wilson_ci_pct(successes: int, total: int, z: float = 1.96) -> tuple[float, float, float]:
    if total <= 0:
        return 0.0, 0.0, 0.0
    p = successes / float(total)
    denom = 1.0 + (z * z) / total
    center = (p + (z * z) / (2.0 * total)) / denom
    half = (z * math.sqrt((p * (1.0 - p) + (z * z) / (4.0 * total)) / total)) / denom
    lo = max(0.0, center - half) * 100.0
    hi = min(1.0, center + half) * 100.0
    return round(p * 100.0, 2), round(lo, 2), round(hi, 2)


def mean_ci(values: list[float], z: float = 1.96) -> dict:
    n = len(values)
    if n == 0:
        return {"mean": None, "ci_low": None, "ci_high": None, "std": None, "n": 0}
    m = statistics.mean(values)
    if n == 1:
        return {"mean": round(m, 4), "ci_low": round(m, 4), "ci_high": round(m, 4), "std": 0.0, "n": 1}
    sd = statistics.stdev(values)
    half = z * (sd / math.sqrt(n))
    return {
        "mean": round(m, 4),
        "ci_low": round(m - half, 4),
        "ci_high": round(m + half, 4),
        "std": round(sd, 4),
        "n": n,
    }


def percentile(values: list[float], pct: float) -> float:
    if not values:
        return 0.0
    arr = sorted(values)
    k = (len(arr) - 1) * (pct / 100.0)
    f = int(k)
    c = min(f + 1, len(arr) - 1)
    if f == c:
        return float(arr[f])
    return float(arr[f] + (arr[c] - arr[f]) * (k - f))


def load_split_subject_records(split_name: str, per_class_limit: int, rng: random.Random) -> dict[str, list[dict]]:
    """
    Load cluster-distinct ground-truth images from `fer2013_independent_v1` manifest.
    Never mixes train/val/locked_test.
    """
    by_class: dict[str, list[dict]] = defaultdict(list)
    seen_clusters: set[str] = set()
    rows_by_cls: dict[str, list[dict]] = defaultdict(list)
    with MANIFEST_CSV.open("r", encoding="utf-8") as f:
        reader = csv.DictReader(f)
        for row in reader:
            if row["split"] == split_name and row["label_5"] in FIVE_EMOTION_CLASSES:
                rows_by_cls[row["label_5"]].append(row)

    with vision_analyzer.use_face_detector_override("yunet"):
        for cls in FIVE_EMOTION_CLASSES:
            cls_rows = rows_by_cls[cls]
            rng.shuffle(cls_rows)
            for row in cls_rows:
                cid = row["cluster_id"]
                if cid in seen_clusters:
                    continue
                img_path = DATASET_DIR / row["relative_path"]
                if not img_path.is_file():
                    continue
                # Ensure chosen ground-truth portrait is face-detectable under normal lighting
                probe_bytes = compose_realistic_frame(img_path, rng, 1.0, 0.0, False, False)
                with Image.open(io.BytesIO(probe_bytes)) as pim:
                    fcrop, _, _ = vision_analyzer.detect_and_crop_face(pim.convert("RGB"))
                if fcrop is None:
                    continue
                seen_clusters.add(cid)
                by_class[cls].append({
                    "cluster_id": cid,
                    "label_5": cls,
                    "path": img_path,
                })
                if len(by_class[cls]) >= per_class_limit:
                    break
    return dict(by_class)


def compose_realistic_frame(
    src_path: Path,
    rng: random.Random,
    brightness_scale: float = 1.0,
    tilt_deg: float = 0.0,
    with_glasses: bool = False,
    noise_spike: bool = False,
) -> bytes:
    """Render a 480x360 ResolutionPreset.medium camera frame containing the independent face."""
    with Image.open(src_path) as im:
        portrait = im.convert("RGB")

    canvas_w, canvas_h = 480, 360
    arr_bg = np.full((canvas_h, canvas_w, 3), (214, 208, 198), dtype=np.int16)
    noise = np.asarray(
        [[rng.randint(-4, 4) for _ in range(canvas_w)] for _ in range(canvas_h)],
        dtype=np.int16,
    )
    canvas = Image.fromarray(np.clip(arr_bg + noise[:, :, None], 0, 255).astype(np.uint8))

    face_sz = int(canvas_h * 0.62)
    face_img = portrait.resize((face_sz, face_sz), Image.Resampling.BILINEAR)

    if noise_spike:
        # Simulate severe temporary sensor/motion blur + oblique flicker corruption
        face_img = face_img.filter(ImageFilter.GaussianBlur(radius=3.8))
        face_img = ImageEnhance.Brightness(face_img).enhance(rng.choice([0.16, 1.55]))
        face_img = face_img.rotate(rng.choice([-24.0, 24.0]), resample=Image.Resampling.BILINEAR, fillcolor=(180, 175, 165))
    elif with_glasses:
        draw = ImageDraw.Draw(face_img, "RGBA")
        lx1, ly1, lx2, ly2 = int(face_sz * 0.16), int(face_sz * 0.28), int(face_sz * 0.44), int(face_sz * 0.44)
        rx1, ry1, rx2, ry2 = int(face_sz * 0.56), int(face_sz * 0.28), int(face_sz * 0.84), int(face_sz * 0.44)
        frame_color = (26, 26, 32, 235)
        tint_color = (225, 240, 255, 65)
        draw.rectangle([lx1, ly1, lx2, ly2], fill=tint_color, outline=frame_color, width=3)
        draw.rectangle([rx1, ry1, rx2, ry2], fill=tint_color, outline=frame_color, width=3)
        draw.line([(lx2, int((ly1 + ly2) / 2)), (rx1, int((ry1 + ry2) / 2))], fill=frame_color, width=3)

    px = (canvas_w - face_sz) // 2 + rng.randint(-8, 8)
    py = (canvas_h - face_sz) // 2 + rng.randint(-6, 6)
    canvas.paste(face_img, (max(0, px), max(0, py)))

    if abs(tilt_deg) > 0.1 and not noise_spike:
        canvas = canvas.rotate(tilt_deg, resample=Image.Resampling.BILINEAR, fillcolor=(205, 198, 188))
    if abs(brightness_scale - 1.0) > 0.01 and not noise_spike:
        canvas = ImageEnhance.Brightness(canvas).enhance(brightness_scale)

    return encode_jpeg(canvas, quality=88)


def blank_wall_jpeg(rng: random.Random) -> bytes:
    arr = np.full((360, 480, 3), rng.randint(165, 200), dtype=np.int16)
    arr += np.array([rng.randint(-3, 3) for _ in range(360 * 480 * 3)], dtype=np.int16).reshape(360, 480, 3)
    return encode_jpeg(Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8)))


def trace_streams(frame_bytes: list[bytes]) -> list[tuple[dict, float]]:
    out = []
    with vision_analyzer.use_face_detector_override("yunet"):
        for idx, jb in enumerate(frame_bytes):
            t0 = time.perf_counter()
            res = vision_analyzer.analyze_facial_affect(image_bytes=jb)
            dt_ms = (time.perf_counter() - t0) * 1000.0
            out.append((res, dt_ms))
    return out


def build_split_benchmark(split_name: str, seed: int) -> dict:
    """Construct independent ground-truth steady, noise-spike, transition, and prolonged occlusion suites."""
    rng = random.Random(seed)
    pool = load_split_subject_records(split_name, per_class_limit=10, rng=rng)
    print(f"  [{split_name}] Pre-screened subjects: { {k: len(v) for k, v in pool.items()} }", flush=True)

    # 1. Steady 25 streams (5 classes x 5 conditions x 8 frames = 200 frames)
    steady_streams = []
    for c_idx, (cond_name, cond_fn) in enumerate(CONDITIONS):
        for cls_idx, cls_name in enumerate(FIVE_EMOTION_CLASSES):
            subj = pool[cls_name][c_idx % len(pool[cls_name])]
            jb_list = []
            for _ in range(8):
                b, tilt, gl, _ = cond_fn(rng, c_idx + cls_idx)
                jb_list.append(compose_realistic_frame(subj["path"], rng, b, tilt, gl, False))
            steady_streams.append({
                "seq_id": f"{split_name}_steady_{cond_name}_{cls_name}",
                "resident_id": f"{split_name}_res_{cls_idx}",
                "condition": cond_name,
                "gt_label": cls_name,
                "cluster_id": subj["cluster_id"],
                "trace": trace_streams(jb_list),
            })
    print(f"  [{split_name}] Traced {len(steady_streams)*8} steady frames.", flush=True)

    # 2. Temporary prediction noise 10 streams (70 frames; 2 spike frames at idx 3, 4 while GT stays constant)
    noise_streams = []
    for n_idx in range(10):
        cls_name = FIVE_EMOTION_CLASSES[n_idx % len(FIVE_EMOTION_CLASSES)]
        subj = pool[cls_name][(3 + n_idx) % len(pool[cls_name])]
        jb_list = []
        for f_idx in range(7):
            is_spike = f_idx in (3, 4)
            jb_list.append(
                compose_realistic_frame(subj["path"], rng, 0.90 + rng.uniform(-0.04, 0.04), rng.uniform(-3.0, 3.0), False, is_spike)
            )
        noise_streams.append({
            "seq_id": f"{split_name}_noise_{n_idx}",
            "resident_id": f"{split_name}_noise_res_{n_idx % 5}",
            "gt_label": cls_name,
            "spike_indices": [3, 4],
            "trace": trace_streams(jb_list),
        })
    print(f"  [{split_name}] Traced {len(noise_streams)*7} noise-spike frames.", flush=True)

    # 3. Genuine emotion transitions 10 streams (7 GT A -> 7 GT B = 140 frames, covering all 5 classes)
    pairs = [
        ("happy", "sad"),
        ("sad", "happy"),
        ("calm", "angry"),
        ("angry", "calm"),
        ("calm", "fear"),
        ("fear", "happy"),
        ("sad", "calm"),
        ("angry", "sad"),
        ("happy", "calm"),
        ("fear", "angry"),
    ]
    transition_streams = []
    for p_idx, (gt_a, gt_b) in enumerate(pairs):
        subj_a = pool[gt_a][(5 + p_idx) % len(pool[gt_a])]
        subj_b = pool[gt_b][(6 + p_idx) % len(pool[gt_b])]
        frames_a = [
            compose_realistic_frame(subj_a["path"], rng, 0.92 + rng.uniform(-0.04, 0.04), rng.uniform(-3.0, 3.0), False, False)
            for _ in range(7)
        ]
        frames_b = [
            compose_realistic_frame(subj_b["path"], rng, 0.92 + rng.uniform(-0.04, 0.04), rng.uniform(-3.0, 3.0), False, False)
            for _ in range(7)
        ]
        tr = trace_streams(frames_a + frames_b)
        transition_streams.append({
            "seq_id": f"{split_name}_trans_{p_idx}_{gt_a}_to_{gt_b}",
            "resident_id": f"{split_name}_trans_res_{p_idx}",
            "gt_a": gt_a,
            "gt_b": gt_b,
            "phase_a_len": 7,
            "trace": tr,
        })
    print(f"  [{split_name}] Traced {len(transition_streams)*14} transition frames.", flush=True)

    # 4. Prolonged occlusion / no_face recovery 10 streams (2 A -> 5 no_face blank walls -> 2 B = 90 frames)
    occlusion_streams = []
    for o_idx, (gt_a, gt_b) in enumerate(pairs):
        subj_a = pool[gt_a][(7 + o_idx) % len(pool[gt_a])]
        subj_b = pool[gt_b][(8 + o_idx) % len(pool[gt_b])]
        pre = [compose_realistic_frame(subj_a["path"], rng, 1.0, 0.0, False, False) for _ in range(2)]
        gap = [blank_wall_jpeg(rng) for _ in range(5)]
        post = [compose_realistic_frame(subj_b["path"], rng, 1.0, 0.0, False, False) for _ in range(2)]
        tr = trace_streams(pre + gap + post)
        raw_post0_dom = tr[7][0].get("dominant_emotion")
        pre_counts = Counter([x[0].get("dominant_emotion") for x in tr[:2] if x[0].get("status") == "success"])
        raw_pre_dom = pre_counts.most_common(1)[0][0] if pre_counts else None
        if raw_pre_dom is None or raw_post0_dom is None:
            continue
        occlusion_streams.append({
            "seq_id": f"{split_name}_occ_{o_idx}",
            "resident_id": f"{split_name}_occ_res_{o_idx}",
            "gt_a": gt_a,
            "gt_b": gt_b,
            "raw_pre_dom": raw_pre_dom,
            "raw_post0_dom": raw_post0_dom,
            "post_start_idx": 7,
            "trace": tr,
        })
    print(f"  [{split_name}] Traced {len(occlusion_streams)*9} occlusion recovery frames.", flush=True)

    return {
        "split": split_name,
        "steady_streams": steady_streams,
        "noise_streams": noise_streams,
        "transition_streams": transition_streams,
        "occlusion_streams": occlusion_streams,
        "pool": pool,
    }


def compute_classification_and_calibration(y_true: list[str], y_pred: list[str], probs_list: list[dict[str, float]]) -> dict:
    """Compute ground-truth Accuracy, Macro/Weighted F1, per-class P/R/F1, ECE (10 bins), and multi-class Brier."""
    n = len(y_true)
    if n == 0:
        return {}
    correct = sum(1 for t, p in zip(y_true, y_pred) if t == p)
    acc_pct, acc_lo, acc_hi = wilson_ci_pct(correct, n)

    per_class = {}
    macro_f1s = []
    weighted_sum = 0.0
    for cls in FIVE_EMOTION_CLASSES:
        tp = sum(1 for t, p in zip(y_true, y_pred) if t == cls and p == cls)
        fp = sum(1 for t, p in zip(y_true, y_pred) if t != cls and p == cls)
        fn = sum(1 for t, p in zip(y_true, y_pred) if t == cls and p != cls)
        sup = tp + fn
        prec = tp / float(tp + fp) if (tp + fp) > 0 else 0.0
        rec = tp / float(sup) if sup > 0 else 0.0
        f1 = (2.0 * prec * rec / (prec + rec)) if (prec + rec) > 0 else 0.0
        macro_f1s.append(f1)
        weighted_sum += f1 * sup
        per_class[cls] = {
            "support": sup,
            "predicted_count": tp + fp,
            "precision": round(prec, 4),
            "recall": round(rec, 4),
            "f1": round(f1, 4),
        }

    # Confidence Calibration: 10-bin ECE & Multi-class Brier Score
    bins = [[] for _ in range(10)]
    brier_sum = 0.0
    for t, p, pmap in zip(y_true, y_pred, probs_list):
        conf = max(0.0, min(1.0, float(pmap.get(p, 0.0))))
        is_hit = 1.0 if t == p else 0.0
        b_idx = min(9, int(conf * 10.0))
        bins[b_idx].append((conf, is_hit))
        for cls in FIVE_EMOTION_CLASSES:
            target_ind = 1.0 if t == cls else 0.0
            prob_c = float(pmap.get(cls, 0.0))
            brier_sum += (prob_c - target_ind) ** 2

    ece = 0.0
    for b in bins:
        if b:
            avg_c = sum(x[0] for x in b) / float(len(b))
            avg_a = sum(x[1] for x in b) / float(len(b))
            ece += (len(b) / float(n)) * abs(avg_a - avg_c)
    brier = brier_sum / float(n)

    # Bootstrap 95% CI on Macro F1 and ECE (deterministic resamples)
    rng_b = random.Random(20261216)
    mf1_boot = []
    ece_boot = []
    indices = list(range(n))
    for _ in range(300):
        samp = [rng_b.choice(indices) for _ in indices]
        s_t = [y_true[i] for i in samp]
        s_p = [y_pred[i] for i in samp]
        s_pm = [probs_list[i] for i in samp]
        f1s = []
        for cls in FIVE_EMOTION_CLASSES:
            tp = sum(1 for t, p in zip(s_t, s_p) if t == cls and p == cls)
            fp = sum(1 for t, p in zip(s_t, s_p) if t != cls and p == cls)
            fn = sum(1 for t, p in zip(s_t, s_p) if t == cls and p != cls)
            pr = tp / float(tp + fp) if (tp + fp) > 0 else 0.0
            rc = tp / float(tp + fn) if (tp + fn) > 0 else 0.0
            f1s.append((2.0 * pr * rc / (pr + rc)) if (pr + rc) > 0 else 0.0)
        mf1_boot.append(sum(f1s) / float(len(FIVE_EMOTION_CLASSES)))

        sbins = [[] for _ in range(10)]
        for t, p, pmap in zip(s_t, s_p, s_pm):
            c = max(0.0, min(1.0, float(pmap.get(p, 0.0))))
            sbins[min(9, int(c * 10.0))].append((c, 1.0 if t == p else 0.0))
        sece = sum((len(b) / float(n)) * abs((sum(x[1] for x in b) / len(b)) - (sum(x[0] for x in b) / len(b))) for b in sbins if b)
        ece_boot.append(sece)

    mf1_val = sum(macro_f1s) / float(len(FIVE_EMOTION_CLASSES))
    return {
        "n": n,
        "accuracy_pct": acc_pct,
        "accuracy_ci95_pct": [acc_lo, acc_hi],
        "macro_f1": round(mf1_val, 4),
        "macro_f1_ci95": [round(percentile(mf1_boot, 2.5), 4), round(percentile(mf1_boot, 97.5), 4)],
        "weighted_f1": round(weighted_sum / float(n), 4),
        "ece": round(ece, 4),
        "ece_ci95": [round(percentile(ece_boot, 2.5), 4), round(percentile(ece_boot, 97.5), 4)],
        "brier_score": round(brier, 4),
        "per_class": per_class,
    }


def evaluate_config_on_suite(suite: dict, cfg: TemporalSmootherConfig) -> dict:
    smoother = SessionScopedTemporalSmoother(cfg)
    filter_us = []

    # 1. Steady ground-truth evaluation
    steady_tr = 0
    steady_flips = 0
    y_true_st, y_pred_st, probs_st = [], [], []
    cond_stats = defaultdict(lambda: {"n": 0, "correct": 0, "tr": 0, "flips": 0, "confs": []})
    cls_flip_stats = defaultdict(lambda: {"n": 0, "tr": 0, "flips": 0})
    confs_all = []

    for seq in suite["steady_streams"]:
        gt = seq["gt_label"]
        cond = seq["condition"]
        valid_preds = []
        for raw_res, _ in seq["trace"]:
            t0 = time.perf_counter()
            out = smoother.update(raw_res, resident_id=seq["resident_id"], session_id=seq["seq_id"])
            filter_us.append((time.perf_counter() - t0) * 1e6)
            if out.get("status") == "success" and out.get("dominant_emotion"):
                dom = out["dominant_emotion"]
                pmap = {c: float((out.get("emotion_5class_percent") or {}).get(c, 0.0)) / 100.0 for c in FIVE_EMOTION_CLASSES}
                s_tot = sum(pmap.values()) or 1.0
                pmap = {c: pmap[c] / s_tot for c in FIVE_EMOTION_CLASSES}
                conf = float(out.get("confidence") or 0.0)
                confs_all.append(conf)
                y_true_st.append(gt)
                y_pred_st.append(dom)
                probs_st.append(pmap)
                valid_preds.append(dom)
                cond_stats[cond]["n"] += 1
                cond_stats[cond]["correct"] += (1 if dom == gt else 0)
                cond_stats[cond]["confs"].append(conf)
                cls_flip_stats[gt]["n"] += 1
        for a, b in zip(valid_preds[:-1], valid_preds[1:]):
            steady_tr += 1
            cond_stats[cond]["tr"] += 1
            cls_flip_stats[gt]["tr"] += 1
            if a != b:
                steady_flips += 1
                cond_stats[cond]["flips"] += 1
                cls_flip_stats[gt]["flips"] += 1

    flip_val, flip_lo, flip_hi = wilson_ci_pct(steady_flips, steady_tr)
    gt_metrics = compute_classification_and_calibration(y_true_st, y_pred_st, probs_st)
    per_condition = {}
    for cond, st in cond_stats.items():
        fv, flo, fhi = wilson_ci_pct(st["flips"], st["tr"])
        av, alo, ahi = wilson_ci_pct(st["correct"], st["n"])
        per_condition[cond] = {
            "n": st["n"],
            "transitions": st["tr"],
            "flip_rate_pct": fv,
            "flip_rate_ci95_pct": [flo, fhi],
            "accuracy_pct": av,
            "accuracy_ci95_pct": [alo, ahi],
            "mean_confidence": round(statistics.mean(st["confs"]), 4) if st["confs"] else None,
        }
    for cls in FIVE_EMOTION_CLASSES:
        if cls in gt_metrics["per_class"]:
            cs = cls_flip_stats[cls]
            fv, flo, fhi = wilson_ci_pct(cs["flips"], cs["tr"])
            gt_metrics["per_class"][cls]["steady_transitions"] = cs["tr"]
            gt_metrics["per_class"][cls]["steady_flip_rate_pct"] = fv
            gt_metrics["per_class"][cls]["steady_flip_ci95_pct"] = [flo, fhi]

    # 2. Temporary prediction noise rejection
    noise_smoother = SessionScopedTemporalSmoother(cfg)
    noise_tr, noise_flips = 0, 0
    noise_gt_hits, noise_gt_n = 0, 0
    spike_stable_count, spike_total = 0, 0
    for item in suite["noise_streams"]:
        gt = item["gt_label"]
        preds = []
        for idx, (raw_res, _) in enumerate(item["trace"]):
            out = noise_smoother.update(raw_res, resident_id=item["resident_id"], session_id=item["seq_id"])
            if out.get("status") == "success" and out.get("dominant_emotion"):
                dom = out["dominant_emotion"]
                preds.append(dom)
                noise_gt_n += 1
                if dom == gt:
                    noise_gt_hits += 1
                if idx in item["spike_indices"] and len(preds) >= 2:
                    spike_total += 1
                    # Preserved steady anchor label from pre-spike frame 2
                    if dom == preds[min(2, len(preds) - 2)]:
                        spike_stable_count += 1
        for a, b in zip(preds[:-1], preds[1:]):
            noise_tr += 1
            if a != b:
                noise_flips += 1
    nf_v, nf_lo, nf_hi = wilson_ci_pct(noise_flips, noise_tr)
    na_v, na_lo, na_hi = wilson_ci_pct(noise_gt_hits, noise_gt_n)
    sr_v, sr_lo, sr_hi = wilson_ci_pct(spike_stable_count, spike_total)

    # 3. Genuine transitions evaluated cleanly against BOTH GT B AND raw baseline's detected Phase B capability
    trans_smoother = SessionScopedTemporalSmoother(cfg)
    delays = []
    phase_b_total, outdated_a_frames, target_gt_b_frames = 0, 0, 0
    completed_switches = 0
    for item in suite["transition_streams"]:
        n_a = item["phase_a_len"]
        preds = []
        for raw_res, _ in item["trace"]:
            out = trans_smoother.update(raw_res, resident_id=item["resident_id"], session_id=item["seq_id"])
            preds.append(out.get("dominant_emotion"))

        phase_a_preds = [p for p in preds[:n_a] if p]
        phase_b_preds = [p for p in preds[n_a:] if p]
        pre_dom = Counter(phase_a_preds).most_common(1)[0][0] if phase_a_preds else item["gt_a"]
        raw_b_preds = [r[0].get("dominant_emotion") for r in item["trace"][n_a:] if r[0].get("status") == "success"]
        raw_b_target = Counter(raw_b_preds).most_common(1)[0][0] if raw_b_preds else item["gt_b"]

        delay = None
        for idx, p in enumerate(phase_b_preds):
            if p == raw_b_target and raw_b_target != pre_dom:
                delay = idx
                break
        if raw_b_target == pre_dom:
            # Skip streams where raw baseline never separated Phase A and B (tracked separately in gt accuracy)
            pass
        else:
            if delay is not None:
                completed_switches += 1
                delays.append(delay)
            else:
                delays.append(len(phase_b_preds))
            phase_b_total += len(phase_b_preds)
            outdated_a_frames += sum(1 for p in phase_b_preds if p == pre_dom)
        target_gt_b_frames += sum(1 for p in phase_b_preds if p == item["gt_b"])

    fp_v, fp_lo, fp_hi = wilson_ci_pct(outdated_a_frames, phase_b_total)
    gtb_v, gtb_lo, gtb_hi = wilson_ci_pct(target_gt_b_frames, sum(len(it["trace"]) - it["phase_a_len"] for it in suite["transition_streams"]))
    delay_stats = mean_ci([float(d) for d in delays])

    # 4. Prolonged occlusion & no_face recovery
    occ_smoother = SessionScopedTemporalSmoother(cfg)
    occ_rec_hits, occ_stale, occ_total = 0, 0, len(suite["occlusion_streams"])
    for item in suite["occlusion_streams"]:
        preds = []
        for raw_res, _ in item["trace"]:
            out = occ_smoother.update(raw_res, resident_id=item["resident_id"], session_id=item["seq_id"])
            preds.append(out.get("dominant_emotion"))
        first_post = preds[item["post_start_idx"]]
        if first_post == item["raw_post0_dom"]:
            occ_rec_hits += 1
        elif first_post == item["raw_pre_dom"] and item["raw_post0_dom"] != item["raw_pre_dom"]:
            occ_stale += 1
    distinct_occ = sum(1 for it in suite["occlusion_streams"] if it["raw_post0_dom"] != it["raw_pre_dom"])
    or_v, or_lo, or_hi = wilson_ci_pct(occ_rec_hits, occ_total)
    os_v, os_lo, os_hi = wilson_ci_pct(occ_stale, max(1, distinct_occ))

    return {
        "config": {
            "mode": cfg.mode,
            "alpha": cfg.alpha,
            "hysteresis_margin": cfg.hysteresis_margin,
            "confidence_aware": cfg.confidence_aware,
            "reset_on_no_face": cfg.reset_on_no_face,
        },
        "steady": {
            "n_transitions": steady_tr,
            "flips": steady_flips,
            "flip_rate_pct": flip_val,
            "flip_rate_ci95_pct": [flip_lo, flip_hi],
            "confidence_stats": mean_ci(confs_all),
            "gt_classification": gt_metrics,
            "per_condition": per_condition,
        },
        "temporary_noise": {
            "n_transitions": noise_tr,
            "flip_rate_pct": nf_v,
            "flip_rate_ci95_pct": [nf_lo, nf_hi],
            "gt_accuracy_pct": na_v,
            "gt_accuracy_ci95_pct": [na_lo, na_hi],
            "spike_anchor_preservation_pct": sr_v,
            "spike_anchor_ci95_pct": [sr_lo, sr_hi],
            "n_spike_frames": spike_total,
        },
        "transitions": {
            "comparable_shifts": len(delays),
            "completed_switches": completed_switches,
            "delay_frames": delay_stats,
            "false_persistence_pct": fp_v,
            "false_persistence_ci95_pct": [fp_lo, fp_hi],
            "n_phase_b_frames": phase_b_total,
            "gt_target_accuracy_pct": gtb_v,
            "gt_target_accuracy_ci95_pct": [gtb_lo, gtb_hi],
        },
        "prolonged_occlusion": {
            "events": occ_total,
            "distinct_pre_post_events": distinct_occ,
            "immediate_recovery_pct": or_v,
            "immediate_recovery_ci95_pct": [or_lo, or_hi],
            "stale_carryover_pct": os_v,
            "stale_carryover_ci95_pct": [os_lo, os_hi],
        },
        "filter_overhead_us": {
            "mean": round(statistics.mean(filter_us), 2) if filter_us else 0.0,
            "p95": round(percentile(filter_us, 95.0), 2) if filter_us else 0.0,
        },
    }


def evaluate_live_e2e_and_isolation(pool: dict[str, list[dict]], configs: dict[str, TemporalSmootherConfig]) -> dict:
    rng = random.Random(20261216)
    interleaved = []
    classes = list(FIVE_EMOTION_CLASSES)
    for step in range(8):
        for s_idx, (res_id, sess_id, cond_scale) in enumerate([
            ("locked_res_A", "morning", 0.45),
            ("locked_res_B", "morning", 0.92),
            ("locked_res_A", "evening", 0.25),
        ]):
            subj = pool[classes[(step // 4 + s_idx) % len(classes)]][s_idx]
            interleaved.append({
                "resident_id": res_id,
                "session_id": sess_id,
                "jpeg": compose_realistic_frame(subj["path"], rng, cond_scale, 0.0, s_idx == 2, False),
            })

    latencies = {}
    leaks = {}
    for label, cfg in configs.items():
        sm = SessionScopedTemporalSmoother(cfg)
        lats = []
        inter_labels = defaultdict(list)
        for item in interleaved:
            t0 = time.perf_counter()
            out = analyze_frame_with_temporal_smoothing(
                item["jpeg"], sm, resident_id=item["resident_id"], session_id=item["session_id"], detector_override="yunet"
            )
            lats.append((time.perf_counter() - t0) * 1000.0)
            inter_labels[(item["resident_id"], item["session_id"])].append(out.get("dominant_emotion"))

        leak_count = 0
        for key, seq_labels in inter_labels.items():
            solo_sm = SessionScopedTemporalSmoother(cfg)
            solo_labels = []
            for item in interleaved:
                if (item["resident_id"], item["session_id"]) == key:
                    solo_out = analyze_frame_with_temporal_smoothing(
                        item["jpeg"], solo_sm, resident_id=key[0], session_id=key[1], detector_override="yunet"
                    )
                    solo_labels.append(solo_out.get("dominant_emotion"))
            leak_count += sum(1 for a, b in zip(seq_labels, solo_labels) if a != b)

        latencies[label] = {
            "n": len(lats),
            "mean_ms": round(statistics.mean(lats), 2),
            "p95_ms": round(percentile(lats, 95.0), 2),
        }
        leaks[label] = leak_count

    return {"end_to_end_latency": latencies, "interleaved_leaks": leaks}


def main() -> None:
    print("Stage 1: Building & tracing independent FER-2013 `val` ground-truth benchmark...")
    val_suite = build_split_benchmark("val", seed=20261216)
    print("Stage 2: Building & tracing strictly locked FER-2013 `locked_test` benchmark...")
    locked_suite = build_split_benchmark("locked_test", seed=20261217)

    # Wide 5x5 Parameter Sweep strictly on `val`
    print("Running 5x5 parameter grid + confidence-aware ablation on `val` (zero locked_test tuning)...")
    val_raw = evaluate_config_on_suite(val_suite, TemporalSmootherConfig(mode="raw"))
    sweep_grid = []
    for alpha in ALPHAS:
        for margin in MARGINS:
            mode = "ema" if margin == 0.0 else "ema_hysteresis"
            cfg = TemporalSmootherConfig(
                mode=mode, alpha=alpha, hysteresis_margin=margin, confidence_aware=True, reset_on_no_face=True
            )
            res = evaluate_config_on_suite(val_suite, cfg)
            # Composite Utility ONLY for ranking balanced trade-off on val (NOT flip rate alone!):
            # Penalizes GT accuracy drop, ECE degradation, false persistence, transition lag, and remaining jitter.
            acc_delta = res["steady"]["gt_classification"]["accuracy_pct"] - val_raw["steady"]["gt_classification"]["accuracy_pct"]
            delay_mean = res["transitions"]["delay_frames"]["mean"] or 0.0
            false_pers = res["transitions"]["false_persistence_pct"]
            flip_r = res["steady"]["flip_rate_pct"]
            spike_keep = res["temporary_noise"]["spike_anchor_preservation_pct"]
            balanced_score = round(
                (val_raw["steady"]["flip_rate_pct"] - flip_r) * 0.8
                + acc_delta * 2.5
                + (spike_keep * 0.15)
                - (delay_mean * 3.0)
                - (false_pers * 0.35),
                2,
            )
            sweep_grid.append({
                "mode": mode,
                "alpha": alpha,
                "hysteresis_margin": margin,
                "balanced_utility_score": balanced_score,
                "steady_flip_rate_pct": flip_r,
                "steady_accuracy_pct": res["steady"]["gt_classification"]["accuracy_pct"],
                "steady_macro_f1": res["steady"]["gt_classification"]["macro_f1"],
                "ece": res["steady"]["gt_classification"]["ece"],
                "noise_spike_preservation_pct": spike_keep,
                "noise_gt_accuracy_pct": res["temporary_noise"]["gt_accuracy_pct"],
                "transition_delay_frames": delay_mean,
                "false_persistence_pct": false_pers,
                "post_transition_gt_accuracy_pct": res["transitions"]["gt_target_accuracy_pct"],
            })

    # Select best balanced candidate purely from `val`
    best_val_row = max(sweep_grid, key=lambda r: r["balanced_utility_score"])
    print(
        f"Top `val` balanced candidate: alpha={best_val_row['alpha']}, margin={best_val_row['hysteresis_margin']} "
        f"(score={best_val_row['balanced_utility_score']}, flip={best_val_row['steady_flip_rate_pct']}%, "
        f"delay={best_val_row['transition_delay_frames']}, false_pers={best_val_row['false_persistence_pct']}%)"
    )

    # Confidence-aware filtering ablation on `val`
    val_conf_ablation = {}
    for ca_flag in (True, False):
        for tag, (a_v, m_v) in [("balanced_val", (best_val_row["alpha"], best_val_row["hysteresis_margin"])), ("ema_0.50", (0.50, 0.00))]:
            m_str = "ema" if m_v == 0.0 else "ema_hysteresis"
            k = f"{tag}_conf_aware_{str(ca_flag).lower()}"
            val_conf_ablation[k] = evaluate_config_on_suite(
                val_suite,
                TemporalSmootherConfig(mode=m_str, alpha=a_v, hysteresis_margin=m_v, confidence_aware=ca_flag, reset_on_no_face=True),
            )

    # Frozen Independent Evaluation on `locked_test` (never used during sweep!)
    print("Evaluating frozen candidates on independent `locked_test` split...")
    locked_candidates = {
        "raw": TemporalSmootherConfig(mode="raw"),
        "phase3_ema_0.35": TemporalSmootherConfig(mode="ema", alpha=0.35, confidence_aware=True, reset_on_no_face=True),
        "phase3_hyst_0.35_0.08": TemporalSmootherConfig(
            mode="ema_hysteresis", alpha=0.35, hysteresis_margin=0.08, confidence_aware=True, reset_on_no_face=True
        ),
        "optimized_val_candidate": TemporalSmootherConfig(
            mode="ema" if best_val_row["hysteresis_margin"] == 0.0 else "ema_hysteresis",
            alpha=best_val_row["alpha"],
            hysteresis_margin=best_val_row["hysteresis_margin"],
            confidence_aware=True,
            reset_on_no_face=True,
        ),
        "optimized_no_conf_aware_ablation": TemporalSmootherConfig(
            mode="ema" if best_val_row["hysteresis_margin"] == 0.0 else "ema_hysteresis",
            alpha=best_val_row["alpha"],
            hysteresis_margin=best_val_row["hysteresis_margin"],
            confidence_aware=False,
            reset_on_no_face=True,
        ),
        "no_reset_safety_ablation": TemporalSmootherConfig(
            mode="ema" if best_val_row["hysteresis_margin"] == 0.0 else "ema_hysteresis",
            alpha=best_val_row["alpha"],
            hysteresis_margin=best_val_row["hysteresis_margin"],
            confidence_aware=True,
            reset_on_no_face=False,
        ),
    }

    locked_results = {k: evaluate_config_on_suite(locked_suite, cfg) for k, cfg in locked_candidates.items()}

    print("Measuring live end-to-end API latency & cross-resident isolation on `locked_test`...")
    live_e2e = evaluate_live_e2e_and_isolation(
        locked_suite["pool"],
        {
            "raw": locked_candidates["raw"],
            "phase3_ema_0.35": locked_candidates["phase3_ema_0.35"],
            "optimized_val_candidate": locked_candidates["optimized_val_candidate"],
        },
    )

    val_interleaved_count = 24
    total_frames = (
        sum(len(s["trace"]) for s in val_suite["steady_streams"] + val_suite["noise_streams"] + val_suite["transition_streams"] + val_suite["occlusion_streams"])
        + sum(len(s["trace"]) for s in locked_suite["steady_streams"] + locked_suite["noise_streams"] + locked_suite["transition_streams"] + locked_suite["occlusion_streams"])
        + val_interleaved_count
    )

    payload = {
        "experiment_timestamp_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "dataset_protocol": "CAREVORA_FER2013_INDEPENDENT_V1",
        "global_default_detector": vision_analyzer.get_configured_face_detector(),
        "total_unique_frames_evaluated": total_frames,
        "val_split_frame_counts": {
            "steady": sum(len(s["trace"]) for s in val_suite["steady_streams"]),
            "temporary_noise": sum(len(s["trace"]) for s in val_suite["noise_streams"]),
            "transitions": sum(len(s["trace"]) for s in val_suite["transition_streams"]),
            "prolonged_occlusion": sum(len(s["trace"]) for s in val_suite["occlusion_streams"]),
        },
        "locked_test_frame_counts": {
            "steady": sum(len(s["trace"]) for s in locked_suite["steady_streams"]),
            "temporary_noise": sum(len(s["trace"]) for s in locked_suite["noise_streams"]),
            "transitions": sum(len(s["trace"]) for s in locked_suite["transition_streams"]),
            "prolonged_occlusion": sum(len(s["trace"]) for s in locked_suite["occlusion_streams"]),
            "interleaved_e2e_isolation": val_interleaved_count,
        },
        "val_raw_baseline": val_raw,
        "val_parameter_sweep_5x5": sweep_grid,
        "selected_val_candidate": best_val_row,
        "val_confidence_aware_ablation": val_conf_ablation,
        "locked_test_validation": locked_results,
        "locked_test_e2e_latency_and_isolation": live_e2e,
    }

    res_path = REPO_ROOT / "phase3_1_parameter_results.json"
    res_path.write_text(json.dumps(payload, indent=2), encoding="utf-8")
    print(f"Saved JSON to {res_path} (total_frames={total_frames})")

    # Generate 4-panel chart: phase3_1_parameter_comparison.png
    fig, axes = plt.subplots(2, 2, figsize=(15.5, 10.5), dpi=160)
    fig.patch.set_facecolor("#F8FAFC")

    # Panel A: Heatmap of `val` Balanced Utility Score (alpha x margin)
    ax_hm = axes[0, 0]
    mat_util = np.zeros((len(ALPHAS), len(MARGINS)))
    mat_flip = np.zeros((len(ALPHAS), len(MARGINS)))
    mat_delay = np.zeros((len(ALPHAS), len(MARGINS)))
    for r in sweep_grid:
        i = ALPHAS.index(r["alpha"])
        j = MARGINS.index(r["hysteresis_margin"])
        mat_util[i, j] = r["balanced_utility_score"]
        mat_flip[i, j] = r["steady_flip_rate_pct"]
        mat_delay[i, j] = r["transition_delay_frames"]
    im = ax_hm.imshow(mat_util, cmap="YlGnBu", aspect="auto")
    ax_hm.set_xticks(np.arange(len(MARGINS)))
    ax_hm.set_xticklabels([f"m={m:.2f}" for m in MARGINS], fontsize=9)
    ax_hm.set_yticks(np.arange(len(ALPHAS)))
    ax_hm.set_yticklabels([f"alpha={a:.2f}" for a in ALPHAS], fontsize=9)
    ax_hm.set_title("Val Sweep: Balanced Utility (Flip / Delay / False Pers.)", fontsize=10.5, fontweight="bold")
    for i in range(len(ALPHAS)):
        for j in range(len(MARGINS)):
            ax_hm.text(
                j, i, f"U:{mat_util[i,j]:.1f}\nF:{mat_flip[i,j]:.1f}% D:{mat_delay[i,j]:.1f}",
                ha="center", va="center", fontsize=7.2,
                color="white" if mat_util[i, j] > np.median(mat_util) else "#0F172A",
            )

    # Panel B: Val Frontier (Steady Flip Rate vs False Persistence %)
    ax_fr = axes[0, 1]
    for m_val, col in zip(MARGINS, ["#64748B", "#0EA5E9", "#10B981", "#F59E0B", "#EF4444"]):
        pts = sorted([r for r in sweep_grid if abs(r["hysteresis_margin"] - m_val) < 1e-6], key=lambda x: x["false_persistence_pct"])
        ax_fr.plot(
            [p["false_persistence_pct"] for p in pts],
            [p["steady_flip_rate_pct"] for p in pts],
            marker="o", linewidth=1.8, color=col, label=f"margin={m_val:.2f}",
        )
    ax_fr.scatter([val_raw["transitions"]["false_persistence_pct"]], [val_raw["steady"]["flip_rate_pct"]],
                  color="black", s=95, marker="X", zorder=6, label="Raw Baseline")
    ax_fr.scatter([best_val_row["false_persistence_pct"]], [best_val_row["steady_flip_rate_pct"]],
                  color="#7C3AED", s=140, marker="*", zorder=7, label=f"Selected (a={best_val_row['alpha']}, m={best_val_row['hysteresis_margin']})")
    ax_fr.set_title("Val Pareto Frontier: False Persistence vs. Flip Rate", fontsize=10.5, fontweight="bold")
    ax_fr.set_xlabel("False Persistence of Outdated Emotion (%)", fontsize=9)
    ax_fr.set_ylabel("Steady Flip Rate (%)", fontsize=9)
    ax_fr.grid(True, linestyle="--", alpha=0.4)
    ax_fr.legend(loc="upper right", fontsize=8)

    # Panel C: Locked-Test Comparison (Stability vs Ground-Truth Macro F1 & Accuracy)
    ax_lt = axes[1, 0]
    lt_keys = ["raw", "phase3_ema_0.35", "phase3_hyst_0.35_0.08", "optimized_val_candidate"]
    lt_labels = ["Raw\nBaseline", "EMA\n(0.35, 0.00)", "Phase 3\n(0.35, 0.08)", f"Val Selected\n({best_val_row['alpha']:.2f}, {best_val_row['hysteresis_margin']:.2f})"]
    x_lt = np.arange(len(lt_keys))
    w = 0.25
    lt_flip = [locked_results[k]["steady"]["flip_rate_pct"] for k in lt_keys]
    lt_acc = [locked_results[k]["steady"]["gt_classification"]["accuracy_pct"] for k in lt_keys]
    lt_fp = [locked_results[k]["transitions"]["false_persistence_pct"] for k in lt_keys]
    b1 = ax_lt.bar(x_lt - w, lt_flip, w, label="Steady Flip Rate (%)", color="#EF4444")
    b2 = ax_lt.bar(x_lt, lt_fp, w, label="False Persistence (%)", color="#F59E0B")
    b3 = ax_lt.bar(x_lt + w, lt_acc, w, label="Ground-Truth Accuracy (%)", color="#2563EB")
    ax_lt.set_title("Independent `locked_test`: Stability vs. GT Accuracy", fontsize=10.5, fontweight="bold")
    ax_lt.set_xticks(x_lt)
    ax_lt.set_xticklabels(lt_labels, fontsize=8.5)
    ax_lt.set_ylim(0, 75)
    ax_lt.grid(axis="y", linestyle="--", alpha=0.4)
    ax_lt.legend(loc="upper right", fontsize=8)
    for bar in list(b1) + list(b2) + list(b3):
        hv = bar.get_height()
        ax_lt.annotate(f"{hv:.1f}", xy=(bar.get_x() + bar.get_width() / 2, hv),
                       xytext=(0, 2), textcoords="offset points", ha="center", va="bottom", fontsize=7.5)

    # Panel D: Locked-Test Per-Class Ground-Truth F1 (Raw vs Val Selected)
    ax_pc = axes[1, 1]
    xc = np.arange(len(FIVE_EMOTION_CLASSES))
    wpc = 0.34
    raw_f1 = [locked_results["raw"]["steady"]["gt_classification"]["per_class"][c]["f1"] * 100.0 for c in FIVE_EMOTION_CLASSES]
    sel_f1 = [locked_results["optimized_val_candidate"]["steady"]["gt_classification"]["per_class"][c]["f1"] * 100.0 for c in FIVE_EMOTION_CLASSES]
    bp1 = ax_pc.bar(xc - wpc / 2, raw_f1, wpc, label="Raw Baseline F1 (%)", color="#94A3B8")
    bp2 = ax_pc.bar(xc + wpc / 2, sel_f1, wpc, label="Val Selected F1 (%)", color="#10B981")
    ax_pc.set_title("Locked-Test Per-Class F1 Score (5 Ground-Truth Classes)", fontsize=10.5, fontweight="bold")
    ax_pc.set_xticks(xc)
    ax_pc.set_xticklabels([c.capitalize() for c in FIVE_EMOTION_CLASSES], fontsize=9)
    ax_pc.set_ylim(0, 100)
    ax_pc.grid(axis="y", linestyle="--", alpha=0.4)
    ax_pc.legend(loc="upper right", fontsize=8.5)
    for bar in list(bp1) + list(bp2):
        hv = bar.get_height()
        ax_pc.annotate(f"{hv:.1f}", xy=(bar.get_x() + bar.get_width() / 2, hv),
                       xytext=(0, 2), textcoords="offset points", ha="center", va="bottom", fontsize=7.5)

    fig.suptitle(
        f"CAREVORA Phase 3.1 Parameter Optimization & Independent Validation ({total_frames} frames: val + locked_test)",
        fontsize=12.5, fontweight="bold", y=0.99,
    )
    plt.tight_layout(rect=[0, 0, 1, 0.96])
    chart_path = REPO_ROOT / "phase3_1_parameter_comparison.png"
    fig.savefig(chart_path, dpi=160)
    plt.close(fig)
    print(f"Saved comparison chart to {chart_path}")


if __name__ == "__main__":
    main()
