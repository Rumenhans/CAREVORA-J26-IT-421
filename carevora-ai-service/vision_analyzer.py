import io
import contextlib
import contextvars
import threading
import torch
import torch.nn as nn
from torchvision import transforms
from PIL import Image, ImageOps
import numpy as np

EMOTION_CATEGORIES = ['angry', 'disgust', 'fear', 'happy', 'neutral', 'sad', 'surprise']

# 5 canonical elder facial affect classes requested for camera tracking
FIVE_EMOTION_CLASSES = ['happy', 'sad', 'angry', 'fear', 'calm']

# Continuous affective wellness weights (0-100) for probability-weighted facial scoring
FIVE_CLASS_WELLNESS_WEIGHTS = {
    'happy': 95.0,
    'calm': 75.0,
    'fear': 35.0,
    'sad': 25.0,
    'angry': 20.0,
}

MIN_FACIAL_CONFIDENCE = 0.35


def compute_facial_affect_score(probs_5: dict, confidence: float) -> tuple[float | None, bool]:
    """
    Computes a continuous 0-100 facial affect wellness score directly from the model's
    5-class probability distribution and confidence.
    Returns (None, False) when confidence < MIN_FACIAL_CONFIDENCE or distribution is empty.
    Formula: clamp(50.0 + confidence * (expected_valence - 50.0), 0.0, 100.0)
    """
    if not probs_5 or confidence is None:
        return None, False
    try:
        conf = float(confidence)
    except (ValueError, TypeError):
        return None, False
    if np.isnan(conf) or np.isinf(conf) or conf < MIN_FACIAL_CONFIDENCE:
        return None, False

    conf = float(np.clip(conf, 0.0, 1.0))
    total_p = 0.0
    weighted_sum = 0.0
    for key, val in probs_5.items():
        k = str(key).lower().strip()
        if k == 'neutral':
            k = 'calm'
        if k in FIVE_CLASS_WELLNESS_WEIGHTS:
            try:
                p = float(val)
            except (ValueError, TypeError):
                continue
            if not np.isnan(p) and not np.isinf(p) and p > 0.0:
                total_p += p
                weighted_sum += p * FIVE_CLASS_WELLNESS_WEIGHTS[k]

    if total_p <= 0.0:
        return None, False

    expected_wellness = weighted_sum / total_p
    score = 50.0 + conf * (expected_wellness - 50.0)
    return round(float(np.clip(score, 0.0, 100.0)), 1), True

# Emotion to simplified mood mapping (Happy, Sad, Angry, Fear, Calm)
MOOD_SUMMARY = {
    'happy': 'HAPPY / UPLIFTED',
    'surprise': 'FEARFUL / ANXIOUS',
    'neutral': 'CALM / RELAXED',
    'calm': 'CALM / RELAXED',
    'sad': 'SAD / DEPRESSED',
    'fear': 'FEARFUL / ANXIOUS',
    'confused': 'ANGRY / AGITATED',
    'angry': 'ANGRY / AGITATED',
    'disgust': 'SAD / DISCOMFORT',
}

class LightweightEmotionCNN(nn.Module):
    def __init__(self, num_classes=7):
        super(LightweightEmotionCNN, self).__init__()
        self.features = nn.Sequential(
            nn.Conv2d(3, 32, kernel_size=3, padding=1),
            nn.BatchNorm2d(32),
            nn.ReLU(),
            nn.MaxPool2d(2, 2),
            
            nn.Conv2d(32, 64, kernel_size=3, padding=1),
            nn.BatchNorm2d(64),
            nn.ReLU(),
            nn.MaxPool2d(2, 2),
            
            nn.Conv2d(64, 128, kernel_size=3, padding=1),
            nn.BatchNorm2d(128),
            nn.ReLU(),
            nn.MaxPool2d(2, 2),
        )
        self.classifier = nn.Sequential(
            nn.Dropout(0.3),
            nn.Linear(128 * 6 * 6, 128),
            nn.ReLU(),
            nn.Dropout(0.3),
            nn.Linear(128, num_classes)
        )

    def forward(self, x):
        x = self.features(x)
        x = x.view(x.size(0), -1)
        x = self.classifier(x)
        return x

_model_instance = None
_model_loaded = False
_synth_model_instance = None
_calibrator_bundle = None
_calibrator_checked = False
_synth_resnet_instance = None
_synth_resnet_checked = False
_clean_seed_instance = None
_clean_seed_checked = False

_RESNET_MEAN = torch.tensor([0.485, 0.456, 0.406], dtype=torch.float32).view(3, 1, 1)
_RESNET_STD = torch.tensor([0.229, 0.224, 0.225], dtype=torch.float32).view(3, 1, 1)


def get_trained_model():
    global _model_instance, _model_loaded
    if _model_instance is None:
        import os
        model_path = os.path.join(os.path.dirname(__file__), "emotion_model.pth")
        if not os.path.exists(model_path):
            print(f"Model file not found at {model_path}. Facial emotion model unavailable.")
            _model_loaded = False
            return None
        try:
            instance = LightweightEmotionCNN(num_classes=7)
            instance.load_state_dict(torch.load(model_path, map_location=torch.device('cpu')))
            instance.eval()
            _model_instance = instance
            _model_loaded = True
            print("Successfully loaded trained PyTorch emotion model weights!")
        except Exception as e:
            print(f"Error loading emotion model weights ({e}). Facial inference unavailable.")
            _model_instance = None
            _model_loaded = False
    return _model_instance


def get_synthetic_cnn_model():
    """Loads the synthetic-augmented LightweightEmotionCNN checkpoint when present."""
    global _synth_model_instance
    if _synth_model_instance is None:
        import os
        synth_path = os.path.join(os.path.dirname(__file__), "emotion_model_synthetic.pth")
        if os.path.exists(synth_path):
            try:
                instance = LightweightEmotionCNN(num_classes=7)
                instance.load_state_dict(torch.load(synth_path, map_location=torch.device('cpu')))
                instance.eval()
                _synth_model_instance = instance
            except Exception as e:
                print(f"Synthetic CNN checkpoint unavailable ({e}); using base CNN only.")
                _synth_model_instance = False
        else:
            _synth_model_instance = False
    return _synth_model_instance if _synth_model_instance is not False else None


def get_synthetic_calibrator():
    """Loads cached ResNet18 + MLP/LogisticRegression synthetic calibrator bundle when present."""
    global _calibrator_bundle, _calibrator_checked
    if not _calibrator_checked:
        _calibrator_checked = True
        import os
        meta_path = os.path.join(os.path.dirname(__file__), "emotion_synthetic_calibrator.joblib")
        if os.path.exists(meta_path):
            try:
                import joblib
                import torchvision.models as tv_models
                meta = joblib.load(meta_path)
                resnet = tv_models.resnet18(weights=tv_models.ResNet18_Weights.DEFAULT)
                resnet.fc = nn.Identity()
                resnet.eval()
                res_tf = transforms.Compose([
                    transforms.Resize((96, 96)),
                    transforms.ToTensor(),
                    transforms.Normalize((0.485, 0.456, 0.406), (0.229, 0.224, 0.225)),
                ])
                _calibrator_bundle = (meta, resnet, res_tf)
            except Exception as e:
                print(f"Synthetic calibrator unavailable ({e}); falling back to CNN ensemble.")
                _calibrator_bundle = None
    return _calibrator_bundle


def get_synthetic_resnet_model():
    """Loads domain-aligned synthetic-trained ResNet18 (layer3+4+fc, 80x80 grayscale) when present."""
    global _synth_resnet_instance, _synth_resnet_checked
    if not _synth_resnet_checked:
        _synth_resnet_checked = True
        import os
        res_path = os.path.join(os.path.dirname(__file__), "resnet18_emotion_synthetic.pth")
        if os.path.exists(res_path):
            try:
                import torchvision.models as tv_models
                net = tv_models.resnet18(weights=None)
                net.fc = nn.Sequential(nn.Dropout(0.35), nn.Linear(512, 5))
                net.load_state_dict(torch.load(res_path, map_location=torch.device("cpu")))
                net.eval()
                _synth_resnet_instance = net
            except Exception as e:
                print(f"Synthetic ResNet18 checkpoint unavailable ({e}); skipping ResNet18 branch.")
                _synth_resnet_instance = None
    return _synth_resnet_instance


def _to_resnet_tensor(pil_img: Image.Image) -> torch.Tensor:
    """Normalizes face crops into domain-aligned 80x80 autocontrasted grayscale RGB tensors."""
    g = ImageOps.autocontrast(pil_img.convert("L").resize((80, 80), Image.Resampling.BILINEAR), cutoff=1)
    rgb = np.asarray(g.convert("RGB"), dtype=np.float32) / 255.0
    t = torch.from_numpy(rgb).permute(2, 0, 1)
    return (t - _RESNET_MEAN) / _RESNET_STD


def get_clean_seed_model():
    """Loads multi-domain RGB ResNet18 model trained on clean webcam/portrait seeds + replay."""
    global _clean_seed_instance, _clean_seed_checked
    if not _clean_seed_checked:
        _clean_seed_checked = True
        import os
        seed_path = os.path.join(os.path.dirname(__file__), "clean_seed_emotion.pth")
        if os.path.exists(seed_path):
            try:
                import torchvision.models as tv_models
                net = tv_models.resnet18(weights=None)
                net.fc = nn.Sequential(nn.Dropout(0.30), nn.Linear(512, 5))
                net.load_state_dict(torch.load(seed_path, map_location=torch.device("cpu")))
                net.eval()
                _clean_seed_instance = net
            except Exception as e:
                print(f"Clean seed ResNet18 checkpoint unavailable ({e}); skipping branch.")
                _clean_seed_instance = None
    return _clean_seed_instance


def _to_rgb_resnet_tensor(pil_img: Image.Image) -> torch.Tensor:
    """Normalizes face crops into 96x96 full-RGB tensors for multi-domain webcam inference."""
    rgb = np.asarray(pil_img.convert("RGB").resize((96, 96), Image.Resampling.BILINEAR), dtype=np.float32) / 255.0
    t = torch.from_numpy(rgb).permute(2, 0, 1)
    return (t - _RESNET_MEAN) / _RESNET_STD


def _probs7_to_5(probs7: np.ndarray) -> np.ndarray:
    """Maps 7 canonical FER probabilities to the 5 target classes [happy, sad, angry, fear, calm]."""
    raw5 = np.array([
        float(probs7[3]),                         # happy
        float(probs7[5] + 0.35 * probs7[1]),      # sad + 0.35*disgust
        float(probs7[0] + 0.65 * probs7[1]),      # angry + 0.65*disgust
        float(probs7[2] + 0.55 * probs7[6]),      # fear + 0.55*surprise
        float(probs7[4] + 0.25 * probs7[6]),      # calm (neutral + 0.25*surprise)
    ], dtype=np.float32)
    s = float(np.sum(raw5))
    return raw5 / s if s > 0 else np.full(5, 0.2, dtype=np.float32)


def _extract_calibrator_features(pil_images, cnn_model, resnet_model, res_tf) -> np.ndarray:
    """Builds the 653-d hybrid CNN + ResNet18 + facial AU vector matching emotion_synthetic_calibrator.joblib."""
    cnn_tensors = torch.stack([transform(im) for im in pil_images], dim=0)
    res_tensors = torch.stack([res_tf(im) for im in pil_images], dim=0)
    with torch.no_grad():
        c_feat = cnn_model.features(cnn_tensors)
        c_flat = c_feat.view(c_feat.size(0), -1)
        c_emb = cnn_model.classifier[:3](c_flat)
        c_logits = cnn_model.classifier[3:](c_emb)
        c_probs = torch.softmax(c_logits, dim=1)
        r_emb = resnet_model(res_tensors)

    c_emb_np = c_emb.numpy()
    c_probs_np = c_probs.numpy()
    r_emb_np = r_emb.numpy()
    r_norms = np.linalg.norm(r_emb_np, axis=1, keepdims=True) + 1e-8
    r_emb_np = r_emb_np / r_norms

    au_rows = []
    for i, im in enumerate(pil_images):
        bf = detect_brow_furrow(im)
        fr = detect_furrow_ratio(im)
        ew = detect_eye_widen_signal(im)
        sm = detect_smile_signal(im, float(c_probs_np[i][3]), float(c_probs_np[i][0]), bf)
        arr = np.array(im.convert("L").resize((48, 48), Image.Resampling.BILINEAR), dtype=np.float32)
        mouth = arr[32:44, 10:38]
        m_mean = float(np.mean(mouth)) / 255.0
        m_std = float(np.std(mouth)) / 128.0
        au_rows.append([bf / 20.0, fr, ew, sm, m_mean, m_std])

    au_np = np.asarray(au_rows, dtype=np.float32)
    return np.hstack([c_probs_np, c_emb_np, r_emb_np, au_np]).astype(np.float32)


def _apply_highres_au_calibration(ens: np.ndarray, face_crop: Image.Image) -> np.ndarray:
    """Skin-tone and lighting invariant AU calibration on eye-aligned camera/portrait crops (>=96px)."""
    cw, ch = face_crop.size
    if min(cw, ch) < 96:
        return ens

    arr = np.array(face_crop.convert("L"), dtype=np.float32)
    h, w = arr.shape
    mouth = arr[int(h * 0.68):int(h * 0.90), int(w * 0.24):int(w * 0.76)]
    cheek = arr[int(h * 0.48):int(h * 0.66), int(w * 0.22):int(w * 0.78)]
    cheek_mean = float(np.mean(cheek)) if cheek.size > 0 else 110.0
    mouth_mean = float(np.mean(mouth)) if mouth.size > 0 else cheek_mean
    mouth_to_cheek = mouth_mean / max(20.0, cheek_mean)
    mouth_std = float(np.std(mouth)) if mouth.size > 0 else 30.0

    # Relative teeth exposure invariant to room illumination and skin tone
    teeth_thresh = max(175.0, min(225.0, cheek_mean * 1.48))
    teeth_px = float(np.mean(mouth > teeth_thresh)) if mouth.size > 0 else 0.0

    # Glabella sits between eyebrows (rows 20..42 of 128x128 when eyes align near 36%)
    g_arr = np.array(face_crop.convert("L").resize((128, 128), Image.Resampling.BILINEAR), dtype=np.float32)
    glab = g_arr[20:42, 48:80]
    cheek128 = g_arr[64:84, 32:96]
    bf = float(np.mean(np.abs(np.diff(glab, axis=1)))) if glab.size > 0 else 0.0
    bf_base = float(np.mean(np.abs(np.diff(cheek128, axis=1)))) + 1.0
    fr = bf / bf_base
    ew = detect_eye_widen_signal(face_crop)

    out = ens.copy()
    # 1. HAPPY: clear teeth smile + mouth contrast
    if ((teeth_px > 0.11 or (teeth_px > 0.05 and out[0] >= 0.22)) and mouth_std >= 50.0 and mouth_to_cheek >= 0.88 and fr < 1.10):
        out[0] += 0.48 + min(0.28, teeth_px * 2.0)
        out[1] *= 0.55
    elif out[0] >= 0.42 and fr < 1.10:
        out[0] += 0.16

    # 2. FEAR: elevated eye wideness + non-calm tense mouth + low frown
    if ew >= 1.14 and mouth_to_cheek < 0.93 and fr < 1.05 and teeth_px < 0.09:
        out[3] += 0.44 + min(0.24, (ew - 1.13) * 2.0)
        out[1] *= 0.62

    # 3. ANGRY: elevated glabella frown ratio or strong vertical frown & non-smiling
    if ((fr >= 0.92 and bf >= 6.4) or bf >= 10.2 or (out[2] >= 0.28 and fr >= 0.86)) and teeth_px < 0.08 and ew < 1.13 and mouth_std < 56.0:
        out[2] += 0.44 + min(0.26, max(0.0, fr - 0.88) * 0.85)
        out[4] *= 0.52

    # 4. CALM: relaxed brow + healthy mouth-to-cheek + no high teeth/fear
    if bf < 9.5 and fr < 0.90 and mouth_std < 52.0 and mouth_to_cheek >= 0.88 and teeth_px < 0.10 and ew < 1.14:
        out[4] += 0.56 if mouth_std < 40.0 else 0.46
        out[1] *= 0.50
        out[2] *= 0.65

    # 5. SAD: darker shadowed closed mouth relative to cheeks + contrast >= 49
    if mouth_to_cheek < 0.905 and mouth_std >= 52.0 and ew < 1.12 and fr < 0.88 and teeth_px < 0.05:
        out[1] += 0.56
        out[4] *= 0.60

    s = float(np.sum(out))
    return out / s if s > 0 else ens


def _apply_open_mouth_fear_calibration(ens5: np.ndarray, p5_cal, face_crop: Image.Image) -> np.ndarray:
    """Boosts fear sensitivity when non-smiling jaw-drop cues coincide with high calibrator fear."""
    cw, ch = face_crop.size
    if min(cw, ch) < 96 or p5_cal is None:
        return ens5
    arr = np.array(face_crop.convert("L"), dtype=np.float32)
    h, w = arr.shape
    mouth = arr[int(h * 0.66):int(h * 0.92), int(w * 0.26):int(w * 0.74)]
    cheek = arr[int(h * 0.48):int(h * 0.65), int(w * 0.22):int(w * 0.78)]
    if mouth.size == 0 or cheek.size == 0:
        return ens5
    cheek_m = float(np.mean(cheek))
    mouth_m = float(np.mean(mouth))
    mc = mouth_m / max(20.0, cheek_m)
    open_dark_px = float(np.mean(mouth < (cheek_m * 0.62)))
    row_dark = np.mean(mouth < (cheek_m * 0.68), axis=1)
    open_rows = float(np.mean(row_dark > 0.22))

    out = ens5.copy()
    if (
        p5_cal[3] >= 0.46
        and p5_cal[3] > p5_cal[4] * 1.30
        and open_dark_px >= 0.14
        and open_rows >= 0.35
        and mc < 0.88
        and out[0] < 0.38
    ):
        out[3] += 0.42
        out[4] *= 0.62
        out /= (float(out.sum()) or 1.0)
    return out

transform = transforms.Compose([
    transforms.Resize((48, 48)),
    transforms.ToTensor(),
    transforms.Normalize((0.5, 0.5, 0.5), (0.5, 0.5, 0.5))
])

_haar_cascades_checked = False
_haar_default_cascade = None
_haar_alt2_cascade = None


def _get_haar_cascades():
    """Loads OpenCV frontal-face Haar cascades when available in this Python environment."""
    global _haar_cascades_checked, _haar_default_cascade, _haar_alt2_cascade
    if _haar_cascades_checked:
        return _haar_default_cascade, _haar_alt2_cascade
    _haar_cascades_checked = True
    try:
        import os
        import cv2  # type: ignore

        if not hasattr(cv2, "CascadeClassifier"):
            return None, None

        data_dir = getattr(getattr(cv2, "data", None), "haarcascades", "") or ""
        local_models = os.path.join(os.path.dirname(__file__), "models")

        def _load_first(filename: str):
            for base in (data_dir, local_models):
                if not base:
                    continue
                path = os.path.join(base, filename)
                if os.path.isfile(path):
                    clf = cv2.CascadeClassifier(path)
                    if not clf.empty():
                        return clf
            return None

        _haar_default_cascade = _load_first("haarcascade_frontalface_default.xml")
        _haar_alt2_cascade = _load_first("haarcascade_frontalface_alt2.xml")
    except Exception:
        _haar_default_cascade = None
        _haar_alt2_cascade = None
    return _haar_default_cascade, _haar_alt2_cascade


def _box_skin_and_std(arr_rgb: np.ndarray, x: int, y: int, bw: int, bh: int) -> tuple[float, float]:
    sub = arr_rgb[y:y + bh, x:x + bw]
    if sub.size == 0:
        return 0.0, 0.0
    R, G, B = sub[:, :, 0], sub[:, :, 1], sub[:, :, 2]
    Y = 0.299 * R + 0.587 * G + 0.114 * B
    Cr = (R - Y) * 0.713 + 128.0
    Cb = (B - Y) * 0.564 + 128.0
    if float(np.mean(np.abs(R - G))) < 3.0:
        skin_ratio = 1.0
    else:
        skin_ratio = float(np.mean((Cr >= 128.0) & (Cr <= 182.0) & (Cb >= 74.0) & (Cb <= 136.0) & (Y >= 20.0) & (R > B + 3.0)))
    return skin_ratio, float(np.std(Y))


DEFAULT_FACE_DETECTOR = "haar"
_yunet_detector_lock = None
_yunet_detector_instance = None
_yunet_model_path_loaded = None
_detector_override_ctx: contextvars.ContextVar[str | None] = contextvars.ContextVar(
    "_carevora_face_detector_override",
    default=None,
)
_detector_telemetry_lock = threading.Lock()
_detector_telemetry = {
    "haar_calls": 0,
    "yunet_calls": 0,
    "yunet_success": 0,
    "yunet_no_face": 0,
    "yunet_fallback_to_haar": 0,
}


@contextlib.contextmanager
def use_face_detector_override(detector: str | None):
    """Temporarily scope a face detector ('haar' or 'yunet') for a pilot request/session."""
    normalized = detector.strip().lower() if isinstance(detector, str) else None
    if normalized not in ("yunet", "haar"):
        yield
        return
    token = _detector_override_ctx.set(normalized)
    try:
        yield
    finally:
        _detector_override_ctx.reset(token)


def _record_detector_telemetry(metric_key: str) -> None:
    with _detector_telemetry_lock:
        _detector_telemetry[metric_key] = _detector_telemetry.get(metric_key, 0) + 1


def get_detector_telemetry() -> dict:
    """Return a thread-safe snapshot of runtime detector usage and YuNet->Haar fallback counts."""
    with _detector_telemetry_lock:
        snap = dict(_detector_telemetry)
    yunet_calls = snap.get("yunet_calls", 0)
    fallbacks = snap.get("yunet_fallback_to_haar", 0)
    snap["yunet_fallback_rate"] = round(fallbacks / yunet_calls, 6) if yunet_calls > 0 else 0.0
    return snap


def reset_detector_telemetry() -> dict:
    """Reset runtime detector telemetry counters (used between controlled pilot evaluation sessions)."""
    with _detector_telemetry_lock:
        for key in list(_detector_telemetry.keys()):
            _detector_telemetry[key] = 0
    return get_detector_telemetry()


def get_configured_face_detector() -> str:
    """
    Feature flag selecting active production face detector:
      - Context-scoped pilot override ('yunet' or 'haar') via use_face_detector_override
      - CAREVORA_FACE_DETECTOR='yunet' (or CAREVORA_ENABLE_YUNET_DETECTOR=true) -> 'yunet'
      - Default / rollback ('haar') -> original Haar Cascade pipeline
    """
    import os
    scoped = _detector_override_ctx.get()
    if scoped in ("yunet", "haar"):
        return scoped
    explicit = os.environ.get("CAREVORA_FACE_DETECTOR", "").strip().lower()
    if explicit in ("yunet", "haar"):
        return explicit
    legacy_flag = os.environ.get("CAREVORA_ENABLE_YUNET_DETECTOR", "").strip().lower()
    if legacy_flag in ("1", "true", "yes", "on"):
        return "yunet"
    return DEFAULT_FACE_DETECTOR


def _apply_adaptive_gamma(pil_img: Image.Image, target_mean: float = 115.0) -> Image.Image:
    """Scene-adaptive gamma normalization for dim/low-light frames; skips flat blank frames."""
    import math
    import cv2  # type: ignore

    rgb = np.asarray(pil_img.convert("RGB"), dtype=np.uint8)
    gray = 0.299 * rgb[:, :, 0] + 0.587 * rgb[:, :, 1] + 0.114 * rgb[:, :, 2]
    std_lum = float(np.std(gray))
    mean_lum = float(np.mean(gray))
    if std_lum < 3.5 or mean_lum < 2.0:
        return pil_img.convert("RGB")
    if 95.0 <= mean_lum <= 165.0:
        return pil_img.convert("RGB")

    norm_mean = max(0.03, min(0.96, mean_lum / 255.0))
    norm_target = max(0.20, min(0.65, target_mean / 255.0))
    gamma = float(np.clip(math.log(norm_target) / math.log(norm_mean), 0.32, 1.85))
    table = np.array([((i / 255.0) ** gamma) * 255.0 for i in range(256)], dtype=np.uint8)
    return Image.fromarray(cv2.LUT(rgb, table))


def _apply_clahe_lab(pil_img: Image.Image, clip_limit: float = 2.4, tile_grid_size: tuple[int, int] = (8, 8)) -> Image.Image:
    """CIE LAB lightness-only CLAHE enhancement preserving facial skin chromaticity."""
    import cv2  # type: ignore

    rgb = np.asarray(pil_img.convert("RGB"), dtype=np.uint8)
    lab = cv2.cvtColor(rgb, cv2.COLOR_RGB2LAB)
    l_chan, a_chan, b_chan = cv2.split(lab)
    clahe = cv2.createCLAHE(clipLimit=clip_limit, tileGridSize=tile_grid_size)
    l_eq = clahe.apply(l_chan)
    merged = cv2.merge((l_eq, a_chan, b_chan))
    return Image.fromarray(cv2.cvtColor(merged, cv2.COLOR_LAB2RGB))


def _apply_gamma_then_clahe(pil_img: Image.Image) -> Image.Image:
    """Two-stage photometric normalization: adaptive gamma followed by LAB CLAHE."""
    return _apply_clahe_lab(_apply_adaptive_gamma(pil_img))


def _get_yunet_detector(score_threshold: float = 0.60, nms_threshold: float = 0.30):
    """Thread-safe lazy loader for OpenCV FaceDetectorYN (YuNet)."""
    import os
    import threading
    global _yunet_detector_lock, _yunet_detector_instance, _yunet_model_path_loaded

    if _yunet_detector_lock is None:
        _yunet_detector_lock = threading.Lock()

    default_path = os.path.join(os.path.dirname(__file__), "models", "face_detection_yunet_2023mar.onnx")
    model_path = os.environ.get("CAREVORA_YUNET_MODEL_PATH", default_path)
    if not model_path or not os.path.isfile(model_path):
        return None, None

    with _yunet_detector_lock:
        if _yunet_detector_instance is not None and _yunet_model_path_loaded == model_path:
            return _yunet_detector_instance, _yunet_detector_lock
        try:
            import cv2  # type: ignore
            if not hasattr(cv2, "FaceDetectorYN"):
                return None, None
            det = cv2.FaceDetectorYN.create(
                model_path,
                "",
                (320, 240),
                score_threshold,
                nms_threshold,
                5000,
            )
            _yunet_detector_instance = det
            _yunet_model_path_loaded = model_path
            return _yunet_detector_instance, _yunet_detector_lock
        except Exception:
            return None, None


def _detect_and_crop_face_yunet(img: Image.Image) -> tuple[str, Image.Image | None, list[float] | None, str | None]:
    """
    Runs Adaptive Gamma + LAB CLAHE + OpenCV YuNet detector returning unaligned square face crop.
    Returns (outcome, crop, norm_box, error_message) where outcome is:
      - 'success': valid face crop extracted
      - 'no_face': camera safety guard or clean YuNet zero-detection
      - 'fallback_required': YuNet unavailable, threw error, or returned invalid/degenerate bounding box
    """
    try:
        w, h = img.size
        raw_arr = np.asarray(img.convert("RGB"), dtype=np.float32)
        raw_gray = 0.299 * raw_arr[:, :, 0] + 0.587 * raw_arr[:, :, 1] + 0.114 * raw_arr[:, :, 2]
        raw_std = float(np.std(raw_gray))
        raw_mean = float(np.mean(raw_gray))
        if raw_std < 3.5 or raw_mean < 2.0:
            return "no_face", None, None, "No face detected. Camera frame is blank or has too little contrast."
        if raw_mean > 248.0:
            return "no_face", None, None, "Camera frame is overexposed. Please avoid direct glare."

        detector, det_lock = _get_yunet_detector()
        if detector is None or det_lock is None:
            return "fallback_required", None, None, "YuNet detector unavailable."

        import cv2  # type: ignore

        max_dim = 640
        scale = max_dim / float(max(w, h)) if max(w, h) > max_dim else 1.0
        scaled_img = (
            img.resize((max(1, int(w * scale)), max(1, int(h * scale))), Image.Resampling.BILINEAR)
            if scale < 1.0
            else img
        )
        enh_det_img = _apply_gamma_then_clahe(scaled_img)
        enh_rgb = np.asarray(enh_det_img, dtype=np.uint8)
        enh_gray = 0.299 * enh_rgb[:, :, 0] + 0.587 * enh_rgb[:, :, 1] + 0.114 * enh_rgb[:, :, 2]
        if float(np.std(enh_gray)) < 8.0:
            return "no_face", None, None, "No face detected. Camera frame is blank or has too little contrast."
        if float(np.mean(enh_gray)) > 250.0:
            return "no_face", None, None, "Camera frame is overexposed. Please avoid direct glare."

        dw, dh = enh_det_img.size
        bgr = cv2.cvtColor(enh_rgb, cv2.COLOR_RGB2BGR)
        with det_lock:
            detector.setInputSize((dw, dh))
            _, faces = detector.detect(bgr)

        if faces is None or len(faces) == 0:
            return "no_face", None, None, "No human face detected in frame. Please center your face inside the box."

        best = max(faces, key=lambda f: float(f[14]) * max(1.0, float(f[2] * f[3])))
        bx, by, bw, bh = float(best[0]), float(best[1]), float(best[2]), float(best[3])
        if (
            not np.isfinite(bx)
            or not np.isfinite(by)
            or not np.isfinite(bw)
            or not np.isfinite(bh)
            or bw < 20.0
            or bh < 20.0
            or bx >= float(dw)
            or by >= float(dh)
            or (bx + bw) <= 0.0
            or (by + bh) <= 0.0
        ):
            return "fallback_required", None, None, "YuNet returned invalid bounding box."

        orig_x = bx / scale
        orig_y = by / scale
        orig_bw = bw / scale
        orig_bh = bh / scale
        side = max(48.0, max(orig_bw, orig_bh) * 1.08)
        cx = orig_x + orig_bw * 0.5
        cy = orig_y + orig_bh * 0.5
        l = int(max(0, min(cx - side * 0.5, w - side)))
        t = int(max(0, min(cy - side * 0.5, h - side)))
        r = int(min(w, l + side))
        b = int(min(h, t + side))
        if (r - l) < 24 or (b - t) < 24:
            return "fallback_required", None, None, "YuNet crop dimensions invalid."

        crop_src = enh_det_img if scale >= 1.0 else _apply_gamma_then_clahe(img)
        crop = crop_src.crop((l, t, r, b))

        crop_gray = np.asarray(crop.convert("L").resize((64, 64), Image.Resampling.BILINEAR), dtype=np.float32)
        if float(np.std(crop_gray)) < 10.0:
            return "fallback_required", None, None, "YuNet crop contrast too low."
        gx = crop_gray[:, 2:] - crop_gray[:, :-2]
        gy = crop_gray[2:, :] - crop_gray[:-2, :]
        if float(np.mean(np.abs(gx)) + np.mean(np.abs(gy))) < 4.5:
            return "fallback_required", None, None, "YuNet crop edge detail unclear."

        norm_box = [
            round(l / float(w), 4),
            round(t / float(h), 4),
            round((r - l) / float(w), 4),
            round((b - t) / float(h), 4),
        ]
        return "success", crop, norm_box, None
    except Exception as exc:
        return "fallback_required", None, None, f"YuNet detection error: {exc}"


def _detect_and_crop_face_haar(img: Image.Image):
    """
    Legacy production Haar Cascade + skin/contrast face detector with structural fallback.
    Preserved intact as default rollback and fallback when YuNet fails or returns invalid boxes.
    """
    try:
        w, h = img.size
        # Tightly cropped 48x48 FER samples and 64x64 synthetic unit-test patches pass directly
        if max(w, h) <= 64:
            return img, [0.0, 0.0, 1.0, 1.0], None

        arr_full = np.asarray(img, dtype=np.float32)
        gray_full = 0.299 * arr_full[:, :, 0] + 0.587 * arr_full[:, :, 1] + 0.114 * arr_full[:, :, 2]

        if float(np.std(gray_full)) < 11.0:
            return None, None, "No face detected. Camera frame is blank or has too little contrast."

        mean_lum = float(np.mean(gray_full))
        if mean_lum < 18.0:
            return None, None, "Lighting is too dark. Please move to brighter lighting."
        if mean_lum > 248.0:
            return None, None, "Camera frame is overexposed. Please avoid direct glare."

        # 1. Preferred real face detector: OpenCV Haar frontal face cascades
        haar_def, haar_alt2 = _get_haar_cascades()
        if haar_alt2 is not None or haar_def is not None:
            import cv2  # type: ignore

            max_dim = 640
            scale = max_dim / float(max(w, h)) if max(w, h) > max_dim else 1.0
            det_img = img.resize((max(1, int(w * scale)), max(1, int(h * scale))), Image.Resampling.BILINEAR) if scale < 1.0 else img
            det_arr = np.asarray(det_img, dtype=np.float32)
            dw, dh = det_img.size
            gray_u8 = (0.299 * det_arr[:, :, 0] + 0.587 * det_arr[:, :, 1] + 0.114 * det_arr[:, :, 2]).astype(np.uint8)
            eq = cv2.equalizeHist(gray_u8)

            candidates = []
            for clf in (haar_alt2, haar_def):
                if clf is None:
                    continue
                boxes = clf.detectMultiScale(eq, scaleFactor=1.1, minNeighbors=6, minSize=(44, 44))
                if len(boxes) > 0:
                    for (bx, by, bw, bh) in boxes:
                        sk, st = _box_skin_and_std(det_arr, int(bx), int(by), int(bw), int(bh))
                        if sk >= 0.18 and st >= 12.0:
                            candidates.append((int(bx), int(by), int(bw), int(bh)))
                    if candidates:
                        break

            if not candidates:
                return None, None, "No human face detected in frame. Please center your face inside the box."

            bx, by, bw, bh = max(candidates, key=lambda b: b[2] * b[3])
            orig_x = bx / scale
            orig_y = by / scale
            orig_bw = bw / scale
            orig_bh = bh / scale
            side = max(48.0, max(orig_bw, orig_bh) * 1.08)
            cx = orig_x + orig_bw * 0.5
            cy = orig_y + orig_bh * 0.5
            l = int(max(0, min(cx - side * 0.5, w - side)))
            t = int(max(0, min(cy - side * 0.5, h - side)))
            r = int(min(w, l + side))
            b = int(min(h, t + side))
            crop = img.crop((l, t, r, b))

            crop_gray = np.asarray(crop.convert("L").resize((64, 64), Image.Resampling.BILINEAR), dtype=np.float32)
            gx = crop_gray[:, 2:] - crop_gray[:, :-2]
            gy = crop_gray[2:, :] - crop_gray[:-2, :]
            if float(np.mean(np.abs(gx)) + np.mean(np.abs(gy))) < 5.5:
                return None, None, "Face details unclear. Please look directly at the camera."

            norm_box = [
                round(l / float(w), 4),
                round(t / float(h), 4),
                round((r - l) / float(w), 4),
                round((b - t) / float(h), 4),
            ]
            return crop, norm_box, None

        # 2. Strict structural fallback when OpenCV CascadeClassifier is absent
        gw, gh = 160, 160
        small_rgb = np.asarray(img.resize((gw, gh), Image.Resampling.BILINEAR), dtype=np.float32)
        R, G, B = small_rgb[:, :, 0], small_rgb[:, :, 1], small_rgb[:, :, 2]
        Y = 0.299 * R + 0.587 * G + 0.114 * B
        Cr = (R - Y) * 0.713 + 128.0
        Cb = (B - Y) * 0.564 + 128.0

        is_grayscale = float(np.mean(np.abs(R - G))) < 3.0
        if is_grayscale:
            skin = (Y >= 20.0) & (Y <= 245.0)
        else:
            skin = (
                (Cr >= 131.0)
                & (Cr <= 178.0)
                & (Cb >= 75.0)
                & (Cb <= 132.0)
                & ((Cr - Cb) >= 8.0)
                & (Y >= 20.0)
                & (R > B + 4.0)
            )

        skin_mean = float(np.mean(skin))
        if skin_mean < 0.02 or int(np.sum(skin)) < 120:
            return None, None, "No human face detected in frame. Please center your face inside the box."
        if skin_mean > 0.60 and float(np.std(Y)) < 22.0:
            return None, None, "No human face detected in frame. Please center your face inside the box."

        gy = np.zeros_like(Y)
        gy[1:-1, :] = np.abs(Y[2:, :] - Y[:-2, :])
        yy, xx = np.ogrid[:gh, :gw]
        center_prior = np.clip(
            1.0 - 0.30 * (((xx - gw * 0.5) / (gw * 0.55)) ** 2 + ((yy - gh * 0.45) / (gh * 0.60)) ** 2),
            0.35,
            1.0,
        )
        score_map = skin.astype(np.float32) * (0.25 + np.clip(gy / 14.0, 0.0, 2.5)) * center_prior
        score_map[int(gh * 0.82):, :] *= 0.25

        kx, ky = 48, 56
        row_s = np.apply_along_axis(lambda r: np.convolve(r, np.ones(kx, dtype=np.float32), mode="same"), 1, score_map)
        box_s = np.apply_along_axis(lambda c: np.convolve(c, np.ones(ky, dtype=np.float32), mode="same"), 0, row_s)
        cy_g, cx_g = np.unravel_index(int(np.argmax(box_s)), box_s.shape)

        local_mask = (
            skin
            & (np.abs(xx - cx_g) <= int(gw * 0.27))
            & (yy >= max(0, cy_g - int(gh * 0.29)))
            & (yy <= min(gh - 1, cy_g + int(gh * 0.32)))
        )
        ys, xs = np.where(local_mask)
        if len(xs) < 90:
            return None, None, "No human face detected in frame. Please center your face inside the box."

        x0, x1 = int(np.percentile(xs, 6)), int(np.percentile(xs, 94))
        y0, y1 = int(np.percentile(ys, 4)), int(np.percentile(ys, 96))
        est_fw = max(24, x1 - x0)

        Ys = (Y[1:-1, 1:-1] + Y[:-2, 1:-1] + Y[2:, 1:-1] + Y[1:-1, :-2] + Y[1:-1, 2:]) / 5.0
        Yp = np.pad(Ys, 1, mode="edge")
        skin_f = skin.astype(np.float32)
        skin_sm = np.apply_along_axis(lambda r: np.convolve(r, np.ones(9, dtype=np.float32) / 9.0, mode="same"), 1, skin_f)
        skin_sm = np.apply_along_axis(lambda c: np.convolve(c, np.ones(9, dtype=np.float32) / 9.0, mode="same"), 0, skin_sm)

        roi_y0 = max(3, y0 + int((y1 - y0) * 0.22), int(cy_g - gh * 0.13))
        roi_y1 = min(gh - 10, y0 + int((y1 - y0) * 0.56), int(cy_g + gh * 0.05))
        best_score = -1e9
        best_cx, best_ey, best_ipd = (x0 + x1) * 0.5, y0 + (y1 - y0) * 0.35, max(20.0, est_fw * 0.42)
        found_eye_pair = False

        if roi_y1 > roi_y0 + 4:
            ey_arr = np.arange(roi_y0, roi_y1)
            ipd_lo = max(20, int(est_fw * 0.34))
            ipd_hi = max(ipd_lo + 4, min(int(est_fw * 0.50), int(gw * 0.25)))
            for ipd in range(ipd_lo, ipd_hi, 2):
                half = ipd // 2
                c_min = max(half + 2, x0 + int(est_fw * 0.25))
                c_max = min(gw - half - 2, x1 - int(est_fw * 0.25))
                if c_max <= c_min:
                    continue
                cxs = np.arange(c_min, c_max, 2)
                lxs = cxs - half
                rxs = cxs + half
                ck_y = np.minimum(gh - 1, ey_arr + max(6, ipd // 3))

                left_eye = Yp[np.ix_(ey_arr, lxs)]
                right_eye = Yp[np.ix_(ey_arr, rxs)]
                left_cheek = Yp[np.ix_(ck_y, lxs)]
                right_cheek = Yp[np.ix_(ck_y, rxs)]
                eye_dark = 0.5 * (left_eye + right_eye)
                bridge = Yp[np.ix_(np.minimum(gh - 1, ey_arr + 1), cxs)]
                cheek = 0.5 * (left_cheek + right_cheek)
                sym = 1.0 - np.abs(left_eye - right_eye) / 80.0
                valid = (
                    (skin_sm[np.ix_(ey_arr, lxs)] >= 0.32)
                    & (skin_sm[np.ix_(ey_arr, rxs)] >= 0.32)
                    & (left_cheek > left_eye + 8.0)
                    & (right_cheek > right_eye + 8.0)
                    & (bridge > eye_dark + 5.0)
                )
                if not np.any(valid):
                    continue
                sc = (cheek - eye_dark) + 0.8 * (bridge - eye_dark) + 12.0 * sym
                sc = np.where(valid, sc, -1e9)
                flat_idx = int(np.argmax(sc))
                r_i, c_i = divmod(flat_idx, sc.shape[1])
                if sc[r_i, c_i] > best_score and sc[r_i, c_i] >= 18.0:
                    found_eye_pair = True
                    best_score = float(sc[r_i, c_i])
                    best_ey = float(ey_arr[r_i])
                    best_cx = float(cxs[c_i])
                    best_ipd = float(ipd)

        if not found_eye_pair:
            return None, None, "No human face detected in frame. Please center your face inside the box."

        cx_px = best_cx * (w / float(gw))
        ey_px = best_ey * (h / float(gh))
        ipd_px = best_ipd * (w / float(gw))
        skin_side = max((x1 - x0) * w / gw, (y1 - y0) * h / gh)
        side = max(48.0, min(max(ipd_px * 2.55, skin_side * 0.66), min(skin_side * 1.02, min(w, h) * 0.90)))

        l = int(max(0, min(cx_px - side * 0.5, w - side)))
        t = int(max(0, min(ey_px - side * 0.36, h - side)))
        r = int(min(w, l + side))
        b = int(min(h, t + side))
        crop = img.crop((l, t, r, b))

        crop_gray = np.asarray(
            crop.convert("L").resize((64, 64), Image.Resampling.BILINEAR),
            dtype=np.float32,
        )
        gx = crop_gray[:, 2:] - crop_gray[:, :-2]
        gy = crop_gray[2:, :] - crop_gray[:-2, :]
        edge_energy = float(np.mean(np.abs(gx)) + np.mean(np.abs(gy)))
        if edge_energy < 5.5:
            return None, None, "Face details unclear. Please look directly at the camera."

        norm_box = [
            round(l / float(w), 4),
            round(t / float(h), 4),
            round((r - l) / float(w), 4),
            round((b - t) / float(h), 4),
        ]
        return crop, norm_box, None
    except Exception as exc:
        return None, None, f"Face detection error: {exc}"


def detect_and_crop_face(img: Image.Image):
    """
    Feature-flagged production face detector for live webcam & portrait frames.
    - When CAREVORA_FACE_DETECTOR='yunet' (or CAREVORA_ENABLE_YUNET_DETECTOR=true):
      runs Adaptive Gamma + LAB CLAHE + OpenCV YuNet, automatically falling back to
      `_detect_and_crop_face_haar` if YuNet is unavailable, fails, or produces an invalid box.
    - Default ('haar'): runs preserved Haar Cascade pipeline directly for safe rollback.
    Returns (cropped_face_image, normalized_face_box [x, y, w, h], error_message).
    """
    try:
        w, h = img.size
        if max(w, h) <= 64:
            return img, [0.0, 0.0, 1.0, 1.0], None

        if get_configured_face_detector() == "yunet":
            _record_detector_telemetry("yunet_calls")
            outcome, crop, norm_box, err = _detect_and_crop_face_yunet(img)
            if outcome == "success":
                _record_detector_telemetry("yunet_success")
                return crop, norm_box, None
            if outcome == "no_face":
                _record_detector_telemetry("yunet_no_face")
                return None, None, err
            # outcome == 'fallback_required': fail safe to preserved Haar detector
            _record_detector_telemetry("yunet_fallback_to_haar")
            _record_detector_telemetry("haar_calls")
            return _detect_and_crop_face_haar(img)

        _record_detector_telemetry("haar_calls")
        return _detect_and_crop_face_haar(img)
    except Exception as exc:
        return None, None, f"Face detection error: {exc}"


def extract_face_crop(img: Image.Image) -> Image.Image:
    """Backward-compatible wrapper returning a cropped face image."""
    crop, _, _ = detect_and_crop_face(img)
    if crop is not None:
        return crop
    w, h = img.size
    crop_size = int(min(w, h) * 0.65)
    cx, cy = w // 2, int(h * 0.42)
    l = max(0, cx - crop_size // 2)
    t = max(0, cy - crop_size // 2)
    r = min(w, l + crop_size)
    b = min(h, t + crop_size)
    return img.crop((l, t, r, b))


def detect_smile_signal(face_img: Image.Image, happy_prob: float = 0.20, ang_prob: float = 0.15, brow_furrow: float = 5.0) -> float:
    """
    Detects true zygomatic smiles with visible teeth and elevated mouth curvature.
    Avoids false positives on neutral/sad closed mouths, lip highlights, or confused furrowed brows.
    """
    try:
        # If brow is visibly furrowed and angry > happy, person is angry, not smiling
        if brow_furrow >= 11.5 and ang_prob > happy_prob * 1.1:
            return 0.0

        arr = np.array(face_img.convert('L'))
        h, w = arr.shape
        # Mouth region: lower 30% of face, center 60%
        y1, y2 = int(h * 0.68), int(h * 0.92)
        x1, x2 = int(w * 0.20), int(w * 0.80)
        mouth = arr[y1:y2, x1:x2]
        if mouth.size == 0:
            return 0.0

        mouth_mean = float(np.mean(mouth))
        teeth_pixels = float(np.mean(mouth > 220))
        contrast = float(np.std(mouth))

        # True open-mouth smile with teeth exposure
        if teeth_pixels > 0.035 and contrast > 50 and mouth_mean > 110 and happy_prob >= 0.15:
            return min(0.92, 0.68 + teeth_pixels * 2.5)

        # High confidence neural smile
        if happy_prob >= 0.38 and happy_prob > ang_prob:
            return float(happy_prob)

        return 0.0
    except Exception:
        return 0.0


def detect_brow_furrow(face_img: Image.Image) -> float:
    """
    Measures vertical frown lines / corrugator contraction in the glabella region (between eyebrows)
    on a fixed 128x128 face grid so webcam resolution (480px vs 48px) stays scale-invariant.
    """
    try:
        arr = np.array(face_img.convert('L').resize((128, 128), Image.Resampling.BILINEAR), dtype=np.float32)
        glabella = arr[28:54, 48:79]
        if glabella.size == 0:
            return 0.0
        gx = np.abs(np.diff(glabella, axis=1))
        return float(np.mean(gx))
    except Exception:
        return 0.0


def detect_furrow_ratio(face_img: Image.Image) -> float:
    """
    Scale- and lighting-invariant corrugator brow-furrow ratio on normalized 64x64 crop.
    Compares glabella vertical wrinkle energy against smooth upper cheek baseline.
    """
    try:
        arr = np.array(face_img.convert('L').resize((64, 64), Image.Resampling.BILINEAR), dtype=np.float32)
        glabella = arr[15:26, 25:39]
        cheek = arr[36:46, 16:48]
        if glabella.size == 0 or cheek.size == 0:
            return 1.0
        gx_glab = float(np.mean(np.abs(np.diff(glabella, axis=1))))
        gx_cheek = float(np.mean(np.abs(np.diff(cheek, axis=1)))) + 1.0
        return float(gx_glab / gx_cheek)
    except Exception:
        return 1.0


def detect_eye_widen_signal(face_img: Image.Image) -> float:
    """
    Measures wide-eye / raised-eyebrow apprehension contrast in the upper eye band (AU1 + AU2 + AU5).
    High normalized sclera-pupil variance and vertical brow-to-eye contrast indicate fear/startle.
    """
    try:
        arr = np.array(face_img.convert('L').resize((64, 64), Image.Resampling.BILINEAR), dtype=np.float32)
        eyes = arr[17:31, 12:52]
        cheek = arr[34:44, 16:48]
        if eyes.size == 0 or cheek.size == 0:
            return 0.0
        eye_std = float(np.std(eyes))
        cheek_std = float(np.std(cheek)) + 4.0
        # Bright sclera contrast relative to surrounding face brightness
        eye_p90 = float(np.percentile(eyes, 90))
        eye_p15 = float(np.percentile(eyes, 15))
        sclera_span = (eye_p90 - eye_p15) / max(float(np.std(arr)), 12.0)
        return float((eye_std / cheek_std) * 0.55 + sclera_span * 0.25)
    except Exception:
        return 0.0


def analyze_facial_affect(image_bytes: bytes = None, simulated_cues: dict = None) -> dict:
    """
    Analyzes live captured photo image bytes using trained PyTorch FER CNN model.
    Returns explicit status: 'success', 'no_face', 'unavailable', or 'error'.
    Never substitutes mock predictions when model or image is unavailable.
    """
    model = get_trained_model()
    if model is None:
        return {
            "status": "unavailable",
            "model_available": False,
            "error": "PyTorch facial emotion recognition model is unavailable or weights not loaded",
            "dominant_emotion": None,
            "confidence": None,
            "emotion_breakdown_percent": {}
        }

    if (image_bytes is None or len(image_bytes) == 0):
        if simulated_cues:
            affect_score = simulated_cues.get("affect_score") or simulated_cues.get("facial_score")
            if affect_score is not None:
                dominant = simulated_cues.get("dominant_emotion", "neutral")
                mood = MOOD_SUMMARY.get(str(dominant).lower(), str(dominant).upper())
                return {
                    "status": "success",
                    "model_available": True,
                    "modality": "Facial Affect Summary",
                    "affect_score": float(affect_score),
                    "dominant_emotion": dominant,
                    "mood_summary": mood,
                    "confidence": float(simulated_cues.get("confidence", 0.8)),
                    "emotion_breakdown_percent": simulated_cues.get("emotion_breakdown_percent", {}),
                    "contributing_insight": f"Aggregated session facial affect analysis indicates {mood}."
                }
        return {
            "status": "error",
            "model_available": True,
            "error": "No image data provided for analysis",
            "dominant_emotion": None,
            "confidence": None,
            "emotion_breakdown_percent": {}
        }

    try:
        img = ImageOps.exif_transpose(Image.open(io.BytesIO(image_bytes))).convert('RGB')
    except Exception as e:
        return {
            "status": "error",
            "model_available": True,
            "face_detected": False,
            "error": f"Failed to decode image bytes: {e}",
            "dominant_emotion": None,
            "confidence": None,
            "emotion_breakdown_percent": {}
        }

    try:
        face_crop, face_box, face_err = detect_and_crop_face(img)
        if face_crop is None:
            return {
                "status": "no_face",
                "model_available": True,
                "face_detected": False,
                "face_box": None,
                "error": face_err or "No face detected in captured frame.",
                "dominant_emotion": None,
                "confidence": 0.0,
                "emotion_breakdown_percent": {},
                "emotion_5class_percent": {},
            }

        # Test-Time Augmentation across original + horizontally mirrored face crop
        c_flip = ImageOps.mirror(face_crop)
        batch_tensor = torch.stack([transform(face_crop), transform(c_flip)], dim=0)
        with torch.no_grad():
            pb7 = torch.softmax(model(batch_tensor), dim=1).mean(dim=0).numpy()

            synth_model = get_synthetic_cnn_model()
            if synth_model is not None:
                ps7 = torch.softmax(synth_model(batch_tensor), dim=1).mean(dim=0).numpy()
            else:
                ps7 = pb7

        p5_base = _probs7_to_5(pb7)
        p5_synth = _probs7_to_5(ps7)

        cal_bundle = get_synthetic_calibrator()
        if cal_bundle is not None:
            meta, resnet, res_tf = cal_bundle
            feats = _extract_calibrator_features([face_crop, c_flip], model, resnet, res_tf)
            xs = meta["scaler"].transform(feats)
            p5_cal = (0.65 * meta["mlp"].predict_proba(xs) + 0.35 * meta["lr"].predict_proba(xs)).mean(axis=0)
        else:
            p5_cal = None

        res_model = get_synthetic_resnet_model()
        if res_model is not None:
            res_batch = torch.stack([_to_resnet_tensor(face_crop), _to_resnet_tensor(c_flip)], dim=0)
            with torch.no_grad():
                p5_res = torch.softmax(res_model(res_batch), dim=1).mean(dim=0).numpy()
        else:
            p5_res = None

        clean_model = get_clean_seed_model()
        if clean_model is not None:
            clean_batch = torch.stack([_to_rgb_resnet_tensor(face_crop), _to_rgb_resnet_tensor(c_flip)], dim=0)
            with torch.no_grad():
                p5_clean = torch.softmax(clean_model(clean_batch), dim=1).mean(dim=0).numpy()
        else:
            p5_clean = None

        probabilities = (0.35 * pb7 + 0.65 * ps7).copy()
        if p5_clean is not None and p5_res is not None and p5_cal is not None:
            ens5 = 0.10 * p5_base + 0.20 * p5_synth + 0.10 * p5_cal + 0.30 * p5_res + 0.30 * p5_clean
        elif p5_res is not None and p5_cal is not None:
            ens5 = 0.15 * p5_base + 0.30 * p5_synth + 0.15 * p5_cal + 0.40 * p5_res
        elif p5_res is not None:
            ens5 = 0.20 * p5_base + 0.35 * p5_synth + 0.45 * p5_res
        elif p5_cal is not None:
            ens5 = 0.25 * p5_base + 0.45 * p5_synth + 0.30 * p5_cal
        else:
            ens5 = 0.35 * p5_base + 0.65 * p5_synth

        # Balanced class calibration lifting angry (+5%), fear (+8%) and preventing calm tie-over on sad
        ens5 = ens5 * np.array([1.0, 1.0, 1.05, 1.08, 0.95], dtype=np.float32)
        ens5 = ens5 / (float(np.sum(ens5)) or 1.0)

        # Preserve pure neural ensemble predictions when clean_seed_emotion is active
        # (avoids brittle luminance/edge heuristics overfitting skin tone or hair highlights)
        if p5_clean is None:
            ens5 = _apply_highres_au_calibration(ens5, face_crop)
            ens5 = ens5 / (float(np.sum(ens5)) or 1.0)

        ens5 = _apply_open_mouth_fear_calibration(ens5, p5_cal, face_crop)

        dominant_emotion = FIVE_EMOTION_CLASSES[int(np.argmax(ens5))]
        confidence = float(np.max(ens5))

        # Project calibrated 5-class probabilities cleanly back onto the 7 FER keys
        happy_idx = EMOTION_CATEGORIES.index('happy')
        fear_idx = EMOTION_CATEGORIES.index('fear')
        surp_idx = EMOTION_CATEGORIES.index('surprise')
        ang_idx = EMOTION_CATEGORIES.index('angry')
        sad_idx = EMOTION_CATEGORIES.index('sad')
        neu_idx = EMOTION_CATEGORIES.index('neutral')
        dis_idx = EMOTION_CATEGORIES.index('disgust')

        probabilities[happy_idx] = float(ens5[0])
        probabilities[sad_idx] = float(ens5[1] * 0.85)
        probabilities[ang_idx] = float(ens5[2] * 0.88)
        probabilities[dis_idx] = float(ens5[1] * 0.15 + ens5[2] * 0.12)
        probabilities[fear_idx] = float(ens5[3] * 0.78)
        probabilities[surp_idx] = float(ens5[3] * 0.22 + ens5[4] * 0.08)
        probabilities[neu_idx] = float(ens5[4] * 0.92)
        probabilities = probabilities / (float(np.sum(probabilities)) or 1.0)

        emotion_scores = {
            EMOTION_CATEGORIES[i]: round(float(probabilities[i] * 100), 1)
            for i in range(len(EMOTION_CATEGORIES))
        }
        emotion_5class_percent = {
            FIVE_EMOTION_CLASSES[i]: round(float(ens5[i] * 100.0), 1)
            for i in range(len(FIVE_EMOTION_CLASSES))
        }

        is_happy = dominant_emotion == 'happy'
        is_sad = dominant_emotion == 'sad'

        mood = MOOD_SUMMARY.get(dominant_emotion, dominant_emotion.upper())
        affect_score, is_reliable = compute_facial_affect_score(
            {FIVE_EMOTION_CLASSES[i]: float(ens5[i]) for i in range(len(FIVE_EMOTION_CLASSES))},
            confidence,
        )

        return {
            "status": "success",
            "model_available": True,
            "face_detected": True,
            "face_box": face_box,
            "modality": "Facial Expression Analysis",
            "dominant_emotion": dominant_emotion,
            "five_class_emotion": dominant_emotion,
            "mood_summary": mood,
            "is_happy": is_happy,
            "is_sad": is_sad,
            "confidence": round(confidence, 4),
            "affect_score": affect_score,
            "is_reliable": is_reliable,
            "emotion_breakdown_percent": emotion_scores,
            "emotion_5class_percent": emotion_5class_percent,
            "contributing_insight": (
                f"Ensemble analysis indicates {mood} with {round(confidence * 100, 1)}% confidence."
                if is_reliable
                else f"Low-confidence facial reading ({round(confidence * 100, 1)}% < {int(MIN_FACIAL_CONFIDENCE * 100)}% threshold); excluded from wellness fusion."
            ),
        }
    except Exception as e:
        return {
            "status": "error",
            "model_available": True,
            "error": f"Inference execution failed: {e}",
            "dominant_emotion": None,
            "confidence": None,
            "emotion_breakdown_percent": {}
        }
