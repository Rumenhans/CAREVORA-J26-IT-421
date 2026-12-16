import io
import json
import os
import random
import statistics
import sys
import time
import zipfile
from collections import Counter, defaultdict
from pathlib import Path

os.environ.setdefault("OPENBLAS_NUM_THREADS", "1")
os.environ.setdefault("OMP_NUM_THREADS", "1")
os.environ.pop("CAREVORA_FACE_DETECTOR", None)
os.environ.pop("CAREVORA_ENABLE_YUNET_DETECTOR", None)

import cv2
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np
from PIL import Image, ImageDraw, ImageEnhance, ImageOps

AI_DIR = Path(__file__).resolve().parents[1]
REPO_ROOT = AI_DIR.parent
if str(AI_DIR) not in sys.path:
    sys.path.insert(0, str(AI_DIR))

import vision_analyzer
from experimental_temporal_smoothing import (
    SessionScopedTemporalSmoother,
    TemporalSmootherConfig,
    analyze_frame_with_temporal_smoothing,
)


def encode_jpeg(img: Image.Image, quality: int = 88) -> bytes:
    buf = io.BytesIO()
    img.convert("RGB").save(buf, format="JPEG", quality=quality)
    return buf.getvalue()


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


def compose_indoor_frame(
    portrait: Image.Image,
    rng: random.Random,
    brightness_scale: float = 1.0,
    tilt_deg: float = 0.0,
    with_glasses: bool = False,
) -> Image.Image:
    canvas_w, canvas_h = 480, 360
    arr_bg = np.full((canvas_h, canvas_w, 3), (216, 210, 200), dtype=np.int16)
    noise = np.asarray(
        [[rng.randint(-4, 4) for _ in range(canvas_w)] for _ in range(canvas_h)],
        dtype=np.int16,
    )
    canvas = Image.fromarray(np.clip(arr_bg + noise[:, :, None], 0, 255).astype(np.uint8))

    face_h = int(canvas_h * 0.62)
    aspect = portrait.width / max(1, portrait.height)
    face_w = max(80, min(canvas_w - 60, int(face_h * aspect)))
    resized = portrait.resize((face_w, face_h), Image.Resampling.BILINEAR)

    if with_glasses:
        draw = ImageDraw.Draw(resized, "RGBA")
        lx1, ly1, lx2, ly2 = int(face_w * 0.16), int(face_h * 0.28), int(face_w * 0.44), int(face_h * 0.44)
        rx1, ry1, rx2, ry2 = int(face_w * 0.56), int(face_h * 0.28), int(face_w * 0.84), int(face_h * 0.44)
        frame_color = (28, 28, 34, 235)
        tint_color = (225, 240, 255, 62)
        draw.rectangle([lx1, ly1, lx2, ly2], fill=tint_color, outline=frame_color, width=3)
        draw.rectangle([rx1, ry1, rx2, ry2], fill=tint_color, outline=frame_color, width=3)
        draw.line([(lx2, int((ly1 + ly2) / 2)), (rx1, int((ry1 + ry2) / 2))], fill=frame_color, width=3)

    px = (canvas_w - face_w) // 2 + rng.randint(-8, 8)
    py = (canvas_h - face_h) // 2 + rng.randint(-6, 6)
    canvas.paste(resized, (max(0, px), max(0, py)))

    if abs(tilt_deg) > 0.1:
        canvas = canvas.rotate(tilt_deg, resample=Image.Resampling.BILINEAR, fillcolor=(205, 198, 188))
    if abs(brightness_scale - 1.0) > 0.01:
        canvas = ImageEnhance.Brightness(canvas).enhance(brightness_scale)
    return canvas


def build_blank_wall_jpeg(rng: random.Random) -> bytes:
    arr = np.full((360, 480, 3), rng.randint(165, 200), dtype=np.int16)
    arr += np.array([rng.randint(-3, 3) for _ in range(360 * 480 * 3)], dtype=np.int16).reshape(360, 480, 3)
    return encode_jpeg(Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8)))


def build_balanced_subject_pool() -> dict[str, list[tuple[str, Image.Image, float]]]:
    """
    Collect real portraits across the 5 canonical classes ('happy', 'sad', 'angry', 'fear', 'calm')
    verified by a quick normal-lighting baseline forward pass so we can construct realistic
    multi-class steady streams and genuine class transition pairs.
    """
    rng = random.Random(20261216)
    candidates: list[tuple[str, Image.Image]] = []

    landing = REPO_ROOT / "assets" / "images" / "landing"
    if landing.is_dir():
        for p in sorted(landing.glob("*.jpg")):
            try:
                with Image.open(p) as im:
                    candidates.append((f"landing/{p.name}", ImageOps.exif_transpose(im).convert("RGB")))
            except Exception:
                pass

    clean_dir = Path(r"C:\Users\HP\Downloads\clean_faces")
    if clean_dir.is_dir():
        files = sorted([p for p in clean_dir.rglob("*") if p.suffix.lower() in (".jpg", ".jpeg", ".png")])
        rng.shuffle(files)
        for p in files[:25]:
            try:
                with Image.open(p) as im:
                    rgb = im.convert("RGB")
                    if min(rgb.size) >= 120:
                        candidates.append((f"clean_faces/{p.name}", rgb))
            except Exception:
                pass

    archive_path = Path(r"C:\Users\HP\Downloads\archive.zip")
    if archive_path.is_file():
        folder_map = {
            "happy": "happy",
            "sad": "sad",
            "angry": "angry",
            "fear": "fear",
            "neutral": "calm",
        }
        with zipfile.ZipFile(archive_path, "r") as zf:
            by_folder = defaultdict(list)
            for m in zf.namelist():
                parts = m.split("/")
                if len(parts) == 3 and parts[0] == "processed_data" and parts[1] in folder_map and m.lower().endswith(".jpg"):
                    by_folder[parts[1]].append(m)
            for k in sorted(by_folder.keys()):
                rng.shuffle(by_folder[k])
                for m in by_folder[k][:10]:
                    try:
                        with Image.open(io.BytesIO(zf.read(m))) as im:
                            candidates.append((f"archive/{Path(m).name}", im.convert("RGB")))
                    except Exception:
                        pass

    by_class: dict[str, list[tuple[str, Image.Image, float]]] = defaultdict(list)
    with vision_analyzer.use_face_detector_override("yunet"):
        for name, img in candidates:
            frame = compose_indoor_frame(img, rng, brightness_scale=1.0, tilt_deg=0.0, with_glasses=False)
            res = vision_analyzer.analyze_facial_affect(image_bytes=encode_jpeg(frame))
            if res.get("status") == "success":
                emo = res.get("dominant_emotion")
                conf = float(res.get("confidence") or 0.0)
                if emo in ("happy", "sad", "angry", "fear", "calm") and len(by_class[emo]) < 4:
                    by_class[emo].append((name, img, conf))
            if all(len(by_class[c]) >= 2 for c in ("happy", "sad", "angry", "fear", "calm")) and sum(len(v) for v in by_class.values()) >= 16:
                break

    for c in by_class:
        by_class[c].sort(key=lambda item: item[2], reverse=True)
    return dict(by_class)


def capture_live_webcam_frames(limit: int = 40) -> tuple[list[bytes], str]:
    frames: list[bytes] = []
    cap = cv2.VideoCapture(0, cv2.CAP_DSHOW)
    if not cap.isOpened():
        cap.release()
        return frames, "unavailable"
    for _ in range(5):
        cap.read()
    for _ in range(limit):
        ok, bgr = cap.read()
        if ok and bgr is not None:
            ok_j, buf = cv2.imencode(".jpg", bgr, [int(cv2.IMWRITE_JPEG_QUALITY), 88])
            if ok_j:
                frames.append(bytes(buf))
        time.sleep(0.04)
    cap.release()
    return frames, f"live_hardware_{len(frames)}_frames"


def run_raw_inference_trace(frame_bytes_list: list[bytes]) -> list[tuple[dict, float]]:
    """Run unchanged YuNet + 5-model inference ONCE per frame so all temporal configs replay identical probabilities."""
    trace = []
    with vision_analyzer.use_face_detector_override("yunet"):
        for jb in frame_bytes_list:
            t0 = time.perf_counter()
            res = vision_analyzer.analyze_facial_affect(image_bytes=jb)
            dt_ms = (time.perf_counter() - t0) * 1000.0
            trace.append((res, dt_ms))
    return trace


def evaluate_steady_sequences(
    sequences: list[dict],
    cfg: TemporalSmootherConfig,
) -> dict:
    smoother = SessionScopedTemporalSmoother(cfg)
    total_transitions = 0
    total_flips = 0
    mode_agreements = []
    confs = []
    cond_stats = defaultdict(lambda: {"frames": 0, "transitions": 0, "flips": 0, "mode_agreements": [], "confs": []})
    class_stats = defaultdict(lambda: {"frames": 0, "transitions": 0, "flips": 0, "confs": []})
    filter_times_us = []
    low_conf_count = 0
    total_valid_frames = 0

    for seq in sequences:
        sid = seq["seq_id"]
        cond = seq["condition"]
        outputs = []
        for raw_res, _ in seq["trace"]:
            t0 = time.perf_counter()
            out = smoother.update(raw_res, resident_id=seq["resident_id"], session_id=sid)
            filter_times_us.append((time.perf_counter() - t0) * 1e6)
            outputs.append(out)

        valid = [o for o in outputs if o.get("status") == "success" and o.get("dominant_emotion")]
        total_valid_frames += len(valid)
        cond_stats[cond]["frames"] += len(valid)
        for o in valid:
            conf = float(o.get("confidence") or 0.0)
            confs.append(conf)
            cond_stats[cond]["confs"].append(conf)
            if not o.get("is_reliable", True):
                low_conf_count += 1
            cls_label = o["dominant_emotion"]
            class_stats[cls_label]["frames"] += 1
            class_stats[cls_label]["confs"].append(conf)

        if valid:
            emos = [o["dominant_emotion"] for o in valid]
            top_c = Counter(emos).most_common(1)[0][1]
            agree = top_c / float(len(valid))
            mode_agreements.append(agree)
            cond_stats[cond]["mode_agreements"].append(agree)

        for a, b in zip(valid[:-1], valid[1:]):
            total_transitions += 1
            cond_stats[cond]["transitions"] += 1
            class_stats[a["dominant_emotion"]]["transitions"] += 1
            if a["dominant_emotion"] != b["dominant_emotion"]:
                total_flips += 1
                cond_stats[cond]["flips"] += 1
                class_stats[a["dominant_emotion"]]["flips"] += 1

    per_condition = {}
    for cond, st in cond_stats.items():
        tr = st["transitions"]
        per_condition[cond] = {
            "valid_frames": st["frames"],
            "transitions": tr,
            "flips": st["flips"],
            "flip_rate_pct": round((st["flips"] / tr) * 100.0, 2) if tr else 0.0,
            "mean_mode_agreement_pct": round(statistics.mean(st["mode_agreements"]) * 100.0, 2) if st["mode_agreements"] else None,
            "mean_confidence": round(statistics.mean(st["confs"]), 4) if st["confs"] else None,
        }

    per_class = {}
    for cls_name in ("happy", "sad", "angry", "fear", "calm"):
        st = class_stats[cls_name]
        tr = st["transitions"]
        per_class[cls_name] = {
            "frames": st["frames"],
            "transitions": tr,
            "flips_out": st["flips"],
            "flip_rate_pct": round((st["flips"] / tr) * 100.0, 2) if tr else None,
            "mean_confidence": round(statistics.mean(st["confs"]), 4) if st["confs"] else None,
        }

    return {
        "valid_frames": total_valid_frames,
        "transitions": total_transitions,
        "flips": total_flips,
        "flip_rate_pct": round((total_flips / total_transitions) * 100.0, 2) if total_transitions else 0.0,
        "mean_mode_agreement_pct": round(statistics.mean(mode_agreements) * 100.0, 2) if mode_agreements else None,
        "mean_confidence": round(statistics.mean(confs), 4) if confs else None,
        "std_confidence": round(statistics.pstdev(confs), 4) if len(confs) > 1 else 0.0,
        "low_confidence_frames": low_conf_count,
        "mean_filter_overhead_us": round(statistics.mean(filter_times_us), 2) if filter_times_us else 0.0,
        "p95_filter_overhead_us": round(percentile(filter_times_us, 95.0), 2) if filter_times_us else 0.0,
        "per_condition": per_condition,
        "per_class_stability": per_class,
    }


def evaluate_transitions(
    transition_streams: list[dict],
    cfg: TemporalSmootherConfig,
) -> dict:
    smoother = SessionScopedTemporalSmoother(cfg)
    delays = []
    false_persist_counts = []
    phase_b_total = 0
    phase_b_target_matches = 0
    phase_b_outdated_a_frames = 0
    completed_switches = 0

    for item in transition_streams:
        emo_a = item["phase_a_label"]
        emo_b = item["phase_b_label"]
        n_a = item["phase_a_len"]
        trace = item["trace"]

        preds = []
        for raw_res, _ in trace:
            out = smoother.update(raw_res, resident_id=item["resident_id"], session_id=item["seq_id"])
            preds.append(out.get("dominant_emotion"))

        phase_b_preds = preds[n_a:]
        phase_b_total += len(phase_b_preds)

        # Transition delay: index of first frame in Phase B matching emo_b
        delay = None
        for idx, p in enumerate(phase_b_preds):
            if p == emo_b:
                delay = idx
                break
        if delay is not None:
            completed_switches += 1
            delays.append(delay)
        else:
            # Never switched within the Phase B window
            delays.append(len(phase_b_preds))

        # False persistence of outdated Phase A emotion during Phase B
        outdated_a = sum(1 for p in phase_b_preds if p == emo_a)
        phase_b_outdated_a_frames += outdated_a
        false_persist_counts.append(outdated_a)
        phase_b_target_matches += sum(1 for p in phase_b_preds if p == emo_b)

    return {
        "transition_streams": len(transition_streams),
        "completed_switches": completed_switches,
        "switch_completion_rate_pct": round((completed_switches / len(transition_streams)) * 100.0, 2) if transition_streams else 0.0,
        "mean_transition_delay_frames": round(statistics.mean(delays), 2) if delays else None,
        "median_transition_delay_frames": round(statistics.median(delays), 2) if delays else None,
        "max_transition_delay_frames": int(max(delays)) if delays else None,
        "mean_false_persistence_frames": round(statistics.mean(false_persist_counts), 2) if false_persist_counts else 0.0,
        "false_persistence_rate_pct": round((phase_b_outdated_a_frames / phase_b_total) * 100.0, 2) if phase_b_total else 0.0,
        "post_transition_target_accuracy_pct": round((phase_b_target_matches / phase_b_total) * 100.0, 2) if phase_b_total else 0.0,
    }


def evaluate_no_face_recovery(
    no_face_streams: list[dict],
    cfg: TemporalSmootherConfig,
) -> dict:
    smoother = SessionScopedTemporalSmoother(cfg)
    immediate_target_matches = 0
    stale_phase_a_carryover = 0
    total_events = len(no_face_streams)

    for item in no_face_streams:
        emo_a = item["pre_label"]
        emo_b = item["post_label"]
        post_idx = item["post_start_idx"]
        preds = []
        for raw_res, _ in item["trace"]:
            out = smoother.update(raw_res, resident_id=item["resident_id"], session_id=item["seq_id"])
            preds.append(out.get("dominant_emotion"))

        first_post = preds[post_idx]
        if first_post == emo_b:
            immediate_target_matches += 1
        elif first_post == emo_a:
            stale_phase_a_carryover += 1

    return {
        "occlusion_events": total_events,
        "reset_on_no_face_enabled": cfg.reset_on_no_face,
        "immediate_recovery_match_count": immediate_target_matches,
        "immediate_recovery_rate_pct": round((immediate_target_matches / total_events) * 100.0, 2) if total_events else 0.0,
        "stale_carryover_after_no_face_count": stale_phase_a_carryover,
        "stale_carryover_rate_pct": round((stale_phase_a_carryover / total_events) * 100.0, 2) if total_events else 0.0,
        "reset_events_recorded": smoother.get_reset_count(),
    }


def evaluate_end_to_end_latency_and_isolation(
    interleaved_frames: list[dict],
    configs: dict[str, TemporalSmootherConfig],
) -> dict:
    """Measure live end-to-end call latency (YuNet + 5-model ensemble + temporal smoother) and session isolation."""
    latency_summary = {}
    isolation_leaks = {}

    for name, cfg in configs.items():
        smoother = SessionScopedTemporalSmoother(cfg)
        latencies_ms = []
        outputs_by_stream = defaultdict(list)

        for item in interleaved_frames:
            t0 = time.perf_counter()
            out = analyze_frame_with_temporal_smoothing(
                item["jpeg_bytes"],
                smoother,
                resident_id=item["resident_id"],
                session_id=item["session_id"],
                detector_override="yunet",
            )
            dt_ms = (time.perf_counter() - t0) * 1000.0
            latencies_ms.append(dt_ms)
            outputs_by_stream[(item["resident_id"], item["session_id"])].append(out.get("dominant_emotion"))

        # Check interleaved state isolation against single-stream isolated runs
        leaks = 0
        for (res_id, sess_id), interleaved_labels in outputs_by_stream.items():
            isolated_smoother = SessionScopedTemporalSmoother(cfg)
            solo_labels = []
            for item in interleaved_frames:
                if (item["resident_id"], item["session_id"]) == (res_id, sess_id):
                    solo_out = analyze_frame_with_temporal_smoothing(
                        item["jpeg_bytes"],
                        isolated_smoother,
                        resident_id=res_id,
                        session_id=sess_id,
                        detector_override="yunet",
                    )
                    solo_labels.append(solo_out.get("dominant_emotion"))
            for a, b in zip(interleaved_labels, solo_labels):
                if a != b:
                    leaks += 1

        latency_summary[name] = {
            "frames": len(latencies_ms),
            "mean_ms": round(statistics.mean(latencies_ms), 2) if latencies_ms else 0.0,
            "p95_ms": round(percentile(latencies_ms, 95.0), 2) if latencies_ms else 0.0,
        }
        isolation_leaks[name] = leaks

    return {
        "end_to_end_latency": latency_summary,
        "interleaved_cross_resident_leaks": isolation_leaks,
    }


def main() -> None:
    rng = random.Random(20261216)
    print("Building class-balanced subject pool using unchanged YuNet + 5-model ensemble...")
    pool = build_balanced_subject_pool()
    for emo, items in sorted(pool.items()):
        print(f"  Class {emo}: {len(items)} subjects (top conf={items[0][2]:.3f})")

    available_classes = [c for c in ("happy", "sad", "angry", "fear", "calm") if pool.get(c)]
    flat_subjects = [(c, name, img) for c in available_classes for name, img, _ in pool[c]]

    # 1. Track A: Steady Perturbed Sequences across conditions + classes (300 frames + live webcam)
    cond_specs = [
        ("normal_indoor", lambda i: (1.0 + rng.uniform(-0.04, 0.04), rng.uniform(-2.0, 2.0), False)),
        ("dim_lighting", lambda i: (0.45 + rng.uniform(-0.03, 0.03), rng.uniform(-3.0, 3.0), False)),
        ("low_light_bedside", lambda i: (0.22 + rng.uniform(-0.02, 0.02), rng.uniform(-3.0, 3.0), False)),
        ("head_tilt", lambda i: (0.95, (14.0 if i % 2 == 0 else -16.0) + rng.uniform(-2.0, 2.0), False)),
        ("eyeglasses_occlusion", lambda i: (0.88 + rng.uniform(-0.04, 0.04), rng.uniform(-3.0, 3.0), True)),
    ]

    steady_sequences = []
    total_steady_frames = 0
    for cond_name, fn in cond_specs:
        for s_idx in range(6):
            cls_name, subj_name, subj_img = flat_subjects[(s_idx + len(steady_sequences)) % len(flat_subjects)]
            frame_bytes = []
            for _ in range(10):
                b, tilt, gl = fn(s_idx)
                frame_bytes.append(encode_jpeg(compose_indoor_frame(subj_img, rng, b, tilt, gl)))
            total_steady_frames += len(frame_bytes)
            steady_sequences.append({
                "seq_id": f"steady_{cond_name}_{s_idx}",
                "resident_id": f"pilot_steady_{s_idx % 3}",
                "condition": cond_name,
                "source_class": cls_name,
                "trace": run_raw_inference_trace(frame_bytes),
            })

    webcam_bytes, webcam_status = capture_live_webcam_frames(40)
    if webcam_bytes:
        total_steady_frames += len(webcam_bytes)
        steady_sequences.append({
            "seq_id": "steady_live_webcam_0",
            "resident_id": "pilot_webcam_0",
            "condition": "live_hardware_webcam",
            "source_class": "live_ram",
            "trace": run_raw_inference_trace(webcam_bytes),
        })
    print(f"Captured & traced {total_steady_frames} steady frames (webcam={webcam_status}).")

    # 2. Track B: Controlled Genuine Emotion Transitions (10 streams x 20 frames = 200 frames)
    desired_pairs = [
        ("happy", "sad"),
        ("sad", "happy"),
        ("calm", "angry"),
        ("angry", "calm"),
        ("calm", "fear"),
        ("fear", "happy"),
        ("sad", "calm"),
        ("angry", "sad"),
        ("happy", "calm"),
        ("calm", "sad"),
    ]
    transition_streams = []
    for idx, (emo_a, emo_b) in enumerate(desired_pairs):
        if emo_a not in pool or emo_b not in pool:
            continue
        _, img_a, _ = pool[emo_a][idx % len(pool[emo_a])]
        _, img_b, _ = pool[emo_b][idx % len(pool[emo_b])]
        frames_a = [
            encode_jpeg(compose_indoor_frame(img_a, rng, 0.90 + rng.uniform(-0.05, 0.05), rng.uniform(-4.0, 4.0), False))
            for _ in range(10)
        ]
        frames_b = [
            encode_jpeg(compose_indoor_frame(img_b, rng, 0.90 + rng.uniform(-0.05, 0.05), rng.uniform(-4.0, 4.0), False))
            for _ in range(10)
        ]
        trace_ab = run_raw_inference_trace(frames_a + frames_b)
        raw_a_dom = Counter([r[0]["dominant_emotion"] for r in trace_ab[:10] if r[0].get("status") == "success"]).most_common(1)[0][0]
        raw_b_dom = Counter([r[0]["dominant_emotion"] for r in trace_ab[10:] if r[0].get("status") == "success"]).most_common(1)[0][0]
        if raw_a_dom != raw_b_dom:
            transition_streams.append({
                "seq_id": f"trans_{idx}_{raw_a_dom}_to_{raw_b_dom}",
                "resident_id": f"pilot_trans_{idx}",
                "phase_a_label": raw_a_dom,
                "phase_b_label": raw_b_dom,
                "phase_a_len": 10,
                "trace": trace_ab,
            })
    print(f"Captured & traced {len(transition_streams) * 20} transition frames across {len(transition_streams)} verified class shifts.")

    # 3. Track C: no_face Occlusion & Recovery Streams (10 streams x 8 frames = 80 frames)
    no_face_streams = []
    for idx in range(10):
        c_list = list(pool.keys())
        c_a = c_list[idx % len(c_list)]
        c_b = c_list[(idx + 1) % len(c_list)]
        _, img_a, _ = pool[c_a][0]
        _, img_b, _ = pool[c_b][0]
        pre = [encode_jpeg(compose_indoor_frame(img_a, rng, 1.0, 0.0, False)) for _ in range(3)]
        gap = [build_blank_wall_jpeg(rng) for _ in range(2)]
        post = [encode_jpeg(compose_indoor_frame(img_b, rng, 1.0, 0.0, False)) for _ in range(3)]
        tr = run_raw_inference_trace(pre + gap + post)
        pre_dom = Counter([r[0]["dominant_emotion"] for r in tr[:3] if r[0].get("status") == "success"]).most_common(1)[0][0]
        post_dom = Counter([r[0]["dominant_emotion"] for r in tr[5:] if r[0].get("status") == "success"]).most_common(1)[0][0]
        if pre_dom != post_dom:
            no_face_streams.append({
                "seq_id": f"nf_{idx}",
                "resident_id": f"pilot_nf_{idx}",
                "pre_label": pre_dom,
                "post_label": post_dom,
                "post_start_idx": 5,
                "trace": tr,
            })
    print(f"Captured & traced {len(no_face_streams) * 8} no_face recovery frames across {len(no_face_streams)} occlusion shifts.")

    # Primary comparison configurations
    main_configs = {
        "raw": TemporalSmootherConfig(mode="raw"),
        "ema": TemporalSmootherConfig(
            mode="ema", alpha=0.35, confidence_aware=True, reset_on_no_face=True
        ),
        "ema_hysteresis": TemporalSmootherConfig(
            mode="ema_hysteresis", alpha=0.35, hysteresis_margin=0.08, confidence_aware=True, reset_on_no_face=True
        ),
    }

    steady_results = {k: evaluate_steady_sequences(steady_sequences, cfg) for k, cfg in main_configs.items()}
    transition_results = {k: evaluate_transitions(transition_streams, cfg) for k, cfg in main_configs.items()}
    no_face_results = {
        k: evaluate_no_face_recovery(no_face_streams, cfg) for k, cfg in main_configs.items()
    }
    no_face_results["ema_hysteresis_no_reset_ablation"] = evaluate_no_face_recovery(
        no_face_streams,
        TemporalSmootherConfig(
            mode="ema_hysteresis", alpha=0.25, hysteresis_margin=0.10, confidence_aware=True, reset_on_no_face=False
        ),
    )

    # 4. Track D: Live Interleaved End-to-End Latency & Resident/Session State Isolation (36 frames per mode)
    interleaved_frames = []
    c_keys = list(pool.keys())
    img_r1 = pool[c_keys[0]][0][1]
    img_r2 = pool[c_keys[1]][0][1]
    img_r3 = pool[c_keys[min(2, len(c_keys) - 1)]][0][1]
    for step in range(12):
        interleaved_frames.append({
            "resident_id": "resident_alpha",
            "session_id": "sess_morning",
            "jpeg_bytes": encode_jpeg(compose_indoor_frame(img_r1, rng, 0.45, 0.0, False)),
        })
        interleaved_frames.append({
            "resident_id": "resident_beta",
            "session_id": "sess_morning",
            "jpeg_bytes": encode_jpeg(compose_indoor_frame(img_r2, rng, 0.90, 14.0, False)),
        })
        interleaved_frames.append({
            "resident_id": "resident_alpha",
            "session_id": "sess_evening",
            "jpeg_bytes": encode_jpeg(compose_indoor_frame(img_r3, rng, 0.25, 0.0, True)),
        })

    print("Measuring end-to-end API wrapper latency and verifying resident/session isolation...")
    e2e_and_iso = evaluate_end_to_end_latency_and_isolation(interleaved_frames, main_configs)

    # 5. Stability vs Responsiveness Tradeoff Sweep (alpha x hysteresis_margin)
    sweep_rows = []
    for alpha_val in (0.20, 0.35, 0.50, 0.70):
        for margin_val in (0.00, 0.05, 0.08, 0.12, 0.18):
            m_mode = "ema" if margin_val == 0.0 else "ema_hysteresis"
            scfg = TemporalSmootherConfig(
                mode=m_mode, alpha=alpha_val, hysteresis_margin=margin_val, confidence_aware=True, reset_on_no_face=True
            )
            sr = evaluate_steady_sequences(steady_sequences, scfg)
            tr = evaluate_transitions(transition_streams, scfg)
            sweep_rows.append({
                "mode": m_mode,
                "alpha": alpha_val,
                "hysteresis_margin": margin_val,
                "steady_flip_rate_pct": sr["flip_rate_pct"],
                "mean_transition_delay_frames": tr["mean_transition_delay_frames"],
                "false_persistence_rate_pct": tr["false_persistence_rate_pct"],
                "post_transition_accuracy_pct": tr["post_transition_target_accuracy_pct"],
            })

    total_unique_frames_evaluated = (
        total_steady_frames
        + len(transition_streams) * 20
        + len(no_face_streams) * 8
        + len(interleaved_frames)
    )

    output = {
        "experiment_timestamp_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "global_default_detector": vision_analyzer.get_configured_face_detector(),
        "webcam_status": webcam_status,
        "total_unique_frames_evaluated": total_unique_frames_evaluated,
        "configs": {
            "raw": {"mode": "raw"},
            "ema": {"mode": "ema", "alpha": 0.35, "confidence_aware": True, "reset_on_no_face": True},
            "ema_hysteresis": {
                "mode": "ema_hysteresis",
                "alpha": 0.35,
                "hysteresis_margin": 0.08,
                "confidence_aware": True,
                "reset_on_no_face": True,
            },
        },
        "steady_stability": steady_results,
        "emotion_transitions": transition_results,
        "no_face_recovery": no_face_results,
        "end_to_end_latency_and_isolation": e2e_and_iso,
        "stability_responsiveness_sweep": sweep_rows,
    }

    res_path = REPO_ROOT / "temporal_smoothing_results.json"
    res_path.write_text(json.dumps(output, indent=2), encoding="utf-8")
    print(f"Saved results JSON to {res_path} (total_unique_frames={total_unique_frames_evaluated})")

    # Build 3-panel comparison chart: temporal_smoothing_comparison.png
    fig, axes = plt.subplots(1, 3, figsize=(16.5, 5.2), dpi=160)
    fig.patch.set_facecolor("#F8FAFC")

    # Panel 1: Steady Frame-to-Frame Flip Rate (%) Across Conditions
    conds = ["normal_indoor", "dim_lighting", "low_light_bedside", "head_tilt", "eyeglasses_occlusion"]
    cond_labels = ["Normal\nIndoor", "Dim\n(0.45x)", "Low-Light\n(0.22x)", "Head Tilt\n(14-16 deg)", "Eyeglasses"]
    x1 = np.arange(len(conds))
    w1 = 0.26
    r_vals = [steady_results["raw"]["per_condition"][c]["flip_rate_pct"] for c in conds]
    e_vals = [steady_results["ema"]["per_condition"][c]["flip_rate_pct"] for c in conds]
    h_vals = [steady_results["ema_hysteresis"]["per_condition"][c]["flip_rate_pct"] for c in conds]

    ax1 = axes[0]
    b_r = ax1.bar(x1 - w1, r_vals, w1, label="Raw Frame-by-Frame", color="#94A3B8")
    b_e = ax1.bar(x1, e_vals, w1, label="EMA (alpha=0.35)", color="#3B82F6")
    b_h = ax1.bar(x1 + w1, h_vals, w1, label="EMA + Hysteresis (0.08)", color="#10B981")
    ax1.set_title("Steady Flip Rate (%) [Lower = Smoother]", fontsize=10.5, fontweight="bold")
    ax1.set_xticks(x1)
    ax1.set_xticklabels(cond_labels, fontsize=8.5)
    ax1.set_ylim(0, max(max(r_vals + e_vals + h_vals, default=10.0) + 6.0, 22.0))
    ax1.grid(axis="y", linestyle="--", alpha=0.4)
    ax1.legend(loc="upper right", fontsize=8)
    for bar in list(b_r) + list(b_e) + list(b_h):
        hv = bar.get_height()
        if hv > 0:
            ax1.annotate(f"{hv:.1f}", xy=(bar.get_x() + bar.get_width() / 2, hv),
                         xytext=(0, 2), textcoords="offset points", ha="center", va="bottom", fontsize=7)

    # Panel 2: Transition Delay vs False Persistence vs Post-Transition Accuracy
    ax2 = axes[1]
    t_cats = ["Transition Delay\n(frames)", "False Persistence\n(% Phase B)", "Target Match\n(% Phase B)"]
    raw_t = [
        transition_results["raw"]["mean_transition_delay_frames"],
        transition_results["raw"]["false_persistence_rate_pct"],
        transition_results["raw"]["post_transition_target_accuracy_pct"],
    ]
    ema_t = [
        transition_results["ema"]["mean_transition_delay_frames"],
        transition_results["ema"]["false_persistence_rate_pct"],
        transition_results["ema"]["post_transition_target_accuracy_pct"],
    ]
    hyst_t = [
        transition_results["ema_hysteresis"]["mean_transition_delay_frames"],
        transition_results["ema_hysteresis"]["false_persistence_rate_pct"],
        transition_results["ema_hysteresis"]["post_transition_target_accuracy_pct"],
    ]
    x2 = np.arange(len(t_cats))
    b2_r = ax2.bar(x2 - w1, raw_t, w1, label="Raw", color="#94A3B8")
    b2_e = ax2.bar(x2, ema_t, w1, label="EMA", color="#3B82F6")
    b2_h = ax2.bar(x2 + w1, hyst_t, w1, label="EMA + Hysteresis", color="#10B981")
    ax2.set_title("Responsiveness & False Persistence Tradeoff", fontsize=10.5, fontweight="bold")
    ax2.set_xticks(x2)
    ax2.set_xticklabels(t_cats, fontsize=8.5)
    ax2.set_ylim(0, 115)
    ax2.grid(axis="y", linestyle="--", alpha=0.4)
    ax2.legend(loc="upper left", fontsize=8)
    for bar in list(b2_r) + list(b2_e) + list(b2_h):
        hv = bar.get_height()
        ax2.annotate(f"{hv:.1f}", xy=(bar.get_x() + bar.get_width() / 2, hv),
                     xytext=(0, 2), textcoords="offset points", ha="center", va="bottom", fontsize=7)

    # Panel 3: Stability vs Transition Delay Pareto Curve + no_face Reset
    ax3 = axes[2]
    margins_plot = [0.00, 0.08, 0.18]
    colors_p = {0.00: "#3B82F6", 0.08: "#10B981", 0.18: "#F59E0B"}
    for m_val in margins_plot:
        pts = [r for r in sweep_rows if abs(r["hysteresis_margin"] - m_val) < 1e-6]
        pts.sort(key=lambda r: r["mean_transition_delay_frames"])
        ax3.plot(
            [p["mean_transition_delay_frames"] for p in pts],
            [p["steady_flip_rate_pct"] for p in pts],
            marker="o",
            linewidth=2.0,
            color=colors_p[m_val],
            label=f"margin={m_val:.2f} (alpha 0.70..0.20)",
        )
    ax3.scatter(
        [transition_results["raw"]["mean_transition_delay_frames"]],
        [steady_results["raw"]["flip_rate_pct"]],
        color="#EF4444",
        s=90,
        zorder=5,
        label="Raw Baseline",
    )
    ax3.set_title("Stability vs. Delay Tradeoff Frontier", fontsize=10.5, fontweight="bold")
    ax3.set_xlabel("Mean Emotion Transition Delay (frames)", fontsize=9)
    ax3.set_ylabel("Overall Steady Flip Rate (%)", fontsize=9)
    ax3.grid(True, linestyle="--", alpha=0.4)
    ax3.legend(loc="upper right", fontsize=8)

    nf_rec = no_face_results["ema_hysteresis"]["immediate_recovery_rate_pct"]
    nf_no = no_face_results["ema_hysteresis_no_reset_ablation"]["stale_carryover_rate_pct"]
    fig.suptitle(
        f"CAREVORA Phase 3 Temporal Stability ({total_unique_frames_evaluated} frames) | Post-no_face Recovery: {nf_rec:.0f}% vs {nf_no:.0f}% stale carryover without reset",
        fontsize=12,
        fontweight="bold",
        y=0.99,
    )
    plt.tight_layout(rect=[0, 0, 1, 0.94])
    chart_path = REPO_ROOT / "temporal_smoothing_comparison.png"
    fig.savefig(chart_path, dpi=160)
    plt.close(fig)
    print(f"Saved comparison chart to {chart_path}")


if __name__ == "__main__":
    main()
