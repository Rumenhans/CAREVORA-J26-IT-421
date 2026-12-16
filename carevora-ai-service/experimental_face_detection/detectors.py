"""
Experimental Face Detector Wrappers (Production Pipeline Untouched)
==================================================================
Supports:
  1. Baseline Haar Cascade (calls read-only `vision_analyzer.detect_and_crop_face`)
  2. Haar + CLAHE / Adaptive Gamma / Combined
  3. OpenCV YuNet (`cv2.FaceDetectorYN` with 5 facial landmarks)
  4. MediaPipe BlazeFace (`mp.tasks.vision.FaceDetector` with keypoints)
"""

import os
import sys
import cv2
import numpy as np
from PIL import Image

EXP_DIR = os.path.dirname(os.path.abspath(__file__))
AI_DIR = os.path.abspath(os.path.join(EXP_DIR, ".."))
MODELS_DIR = os.path.join(EXP_DIR, "models")
YUNET_ONNX = os.path.join(MODELS_DIR, "face_detection_yunet_2023mar.onnx")
BLAZEFACE_TFLITE = os.path.join(MODELS_DIR, "blaze_face_short_range.tflite")

# Avoid sandbox PermissionError on ~/.keras during mediapipe import
os.environ.setdefault("KERAS_HOME", os.path.join(AI_DIR, "behaviour_analyzer", ".keras_cache"))

if AI_DIR not in sys.path:
    sys.path.insert(0, AI_DIR)

import vision_analyzer
from .enhancements import apply_clahe_lab, apply_adaptive_gamma, apply_gamma_then_clahe

_yunet_instance = None
_blazeface_instance = None


def _get_yunet(score_threshold: float = 0.60, nms_threshold: float = 0.30):
    global _yunet_instance
    if _yunet_instance is None:
        _yunet_instance = cv2.FaceDetectorYN.create(
            YUNET_ONNX,
            "",
            (320, 240),
            score_threshold,
            nms_threshold,
            5000,
        )
    return _yunet_instance


def _get_blazeface(min_confidence: float = 0.55):
    global _blazeface_instance
    if _blazeface_instance is None:
        import mediapipe as mp
        from mediapipe.tasks import python as mp_python
        from mediapipe.tasks.python import vision as mp_vision

        opts = mp_vision.FaceDetectorOptions(
            base_options=mp_python.BaseOptions(model_asset_path=BLAZEFACE_TFLITE),
            min_detection_confidence=min_confidence,
        )
        _blazeface_instance = mp_vision.FaceDetector.create_from_options(opts)
    return _blazeface_instance


def _pre_guard(rgb: np.ndarray) -> tuple[bool, str | None]:
    """Preserves blank/uniform-frame safety rejection before neural detection."""
    gray = 0.299 * rgb[:, :, 0] + 0.587 * rgb[:, :, 1] + 0.114 * rgb[:, :, 2]
    if float(np.std(gray)) < 8.0:
        return False, "Frame blank or too little contrast."
    if float(np.mean(gray)) > 250.0:
        return False, "Frame severely overexposed."
    return True, None


def _crop_verified_box(pil_img: Image.Image, bx: float, by: float, bw: float, bh: float) -> tuple[Image.Image | None, list[float] | None]:
    w, h = pil_img.size
    if bw < 20 or bh < 20:
        return None, None
    side = max(48.0, max(bw, bh) * 1.08)
    cx = bx + bw * 0.5
    cy = by + bh * 0.5
    l = int(max(0, min(cx - side * 0.5, w - side)))
    t = int(max(0, min(cy - side * 0.5, h - side)))
    r = int(min(w, l + side))
    b = int(min(h, t + side))
    crop = pil_img.crop((l, t, r, b))

    # Reject completely featureless crops (wall/uniform patch)
    cg = np.asarray(crop.convert("L").resize((64, 64), Image.Resampling.BILINEAR), dtype=np.float32)
    if float(np.std(cg)) < 10.0:
        return None, None
    gx = cg[:, 2:] - cg[:, :-2]
    gy = cg[2:, :] - cg[:-2, :]
    if float(np.mean(np.abs(gx)) + np.mean(np.abs(gy))) < 4.5:
        return None, None

    norm_box = [round(l / w, 4), round(t / h, 4), round((r - l) / w, 4), round((b - t) / h, 4)]
    return crop, norm_box


def detect_haar_baseline(pil_img: Image.Image, preprocess: str = "none") -> dict:
    """Runs production `vision_analyzer.detect_and_crop_face` optionally preceded by enhancement."""
    img = pil_img.convert("RGB")
    if preprocess == "clahe":
        img = apply_clahe_lab(img)
    elif preprocess == "gamma":
        img = apply_adaptive_gamma(img)
    elif preprocess == "gamma_clahe":
        img = apply_gamma_then_clahe(img)

    crop, box, err = vision_analyzer.detect_and_crop_face(img)
    return {
        "detected": crop is not None,
        "crop": crop,
        "norm_box": box,
        "landmarks_px": None,
        "score": None,
        "error": err,
    }


def detect_yunet(pil_img: Image.Image, preprocess: str = "none", score_threshold: float = 0.60) -> dict:
    """Runs OpenCV FaceDetectorYN (YuNet) returning bounding box and 5 facial landmarks."""
    img = pil_img.convert("RGB")
    if preprocess == "clahe":
        img = apply_clahe_lab(img)
    elif preprocess == "gamma":
        img = apply_adaptive_gamma(img)
    elif preprocess == "gamma_clahe":
        img = apply_gamma_then_clahe(img)

    rgb = np.asarray(img, dtype=np.uint8)
    ok, err = _pre_guard(rgb)
    if not ok:
        return {"detected": False, "crop": None, "norm_box": None, "landmarks_px": None, "score": 0.0, "error": err}

    h, w = rgb.shape[:2]
    bgr = cv2.cvtColor(rgb, cv2.COLOR_RGB2BGR)
    det = _get_yunet(score_threshold=score_threshold)
    det.setInputSize((w, h))
    _, faces = det.detect(bgr)

    if faces is None or len(faces) == 0:
        return {"detected": False, "crop": None, "norm_box": None, "landmarks_px": None, "score": 0.0, "error": "No face detected by YuNet."}

    # Select highest confidence face weighted by area
    best = max(faces, key=lambda f: float(f[14]) * max(1.0, float(f[2] * f[3])))
    bx, by, bw, bh = float(best[0]), float(best[1]), float(best[2]), float(best[3])
    score = float(best[14])

    crop, norm_box = _crop_verified_box(img, bx, by, bw, bh)
    if crop is None:
        return {"detected": False, "crop": None, "norm_box": None, "landmarks_px": None, "score": score, "error": "Rejected low-detail YuNet box."}

    # YuNet 5 landmarks: right_eye(4,5), left_eye(6,7), nose(8,9), right_mouth(10,11), left_mouth(12,13)
    landmarks_px = {
        "right_eye": (float(best[4]), float(best[5])),
        "left_eye": (float(best[6]), float(best[7])),
        "nose_tip": (float(best[8]), float(best[9])),
        "right_mouth": (float(best[10]), float(best[11])),
        "left_mouth": (float(best[12]), float(best[13])),
    }
    return {
        "detected": True,
        "crop": crop,
        "norm_box": norm_box,
        "raw_box": [round(bx / w, 4), round(by / h, 4), round(bw / w, 4), round(bh / h, 4)],
        "landmarks_px": landmarks_px,
        "score": round(score, 4),
        "error": None,
    }


def detect_blazeface(pil_img: Image.Image, preprocess: str = "none", min_confidence: float = 0.55) -> dict:
    """Runs MediaPipe Tasks BlazeFace returning bounding box and 5 facial keypoints."""
    import mediapipe as mp

    img = pil_img.convert("RGB")
    if preprocess == "clahe":
        img = apply_clahe_lab(img)
    elif preprocess == "gamma":
        img = apply_adaptive_gamma(img)
    elif preprocess == "gamma_clahe":
        img = apply_gamma_then_clahe(img)

    rgb = np.asarray(img, dtype=np.uint8)
    ok, err = _pre_guard(rgb)
    if not ok:
        return {"detected": False, "crop": None, "norm_box": None, "landmarks_px": None, "score": 0.0, "error": err}

    h, w = rgb.shape[:2]
    mp_img = mp.Image(image_format=mp.ImageFormat.SRGB, data=rgb)
    detector = _get_blazeface(min_confidence=min_confidence)
    res = detector.detect(mp_img)

    if not res.detections:
        return {"detected": False, "crop": None, "norm_box": None, "landmarks_px": None, "score": 0.0, "error": "No face detected by BlazeFace."}

    best = max(
        res.detections,
        key=lambda d: (d.categories[0].score if d.categories else 0.0) * max(1, d.bounding_box.width * d.bounding_box.height),
    )
    bb = best.bounding_box
    bx, by, bw, bh = float(bb.origin_x), float(bb.origin_y), float(bb.width), float(bb.height)
    score = float(best.categories[0].score) if best.categories else 0.0

    crop, norm_box = _crop_verified_box(img, bx, by, bw, bh)
    if crop is None:
        return {"detected": False, "crop": None, "norm_box": None, "landmarks_px": None, "score": score, "error": "Rejected low-detail BlazeFace box."}

    # BlazeFace 6 keypoints: 0=right_eye, 1=left_eye, 2=nose_tip, 3=mouth_center, 4=right_ear, 5=left_ear
    kps = best.keypoints or []
    landmarks_px = None
    if len(kps) >= 4:
        landmarks_px = {
            "right_eye": (float(kps[0].x * w), float(kps[0].y * h)),
            "left_eye": (float(kps[1].x * w), float(kps[1].y * h)),
            "nose_tip": (float(kps[2].x * w), float(kps[2].y * h)),
            "mouth_center": (float(kps[3].x * w), float(kps[3].y * h)),
        }
        if len(kps) >= 6:
            landmarks_px["right_ear"] = (float(kps[4].x * w), float(kps[4].y * h))
            landmarks_px["left_ear"] = (float(kps[5].x * w), float(kps[5].y * h))

    return {
        "detected": True,
        "crop": crop,
        "norm_box": norm_box,
        "raw_box": [round(bx / w, 4), round(by / h, 4), round(bw / w, 4), round(bh / h, 4)],
        "landmarks_px": landmarks_px,
        "score": round(score, 4),
        "error": None,
    }
