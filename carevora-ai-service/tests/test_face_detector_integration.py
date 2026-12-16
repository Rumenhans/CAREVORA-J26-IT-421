import io
import os
import sys
import unittest
from unittest import mock

import numpy as np
from PIL import Image, ImageDraw, ImageOps
from fastapi.testclient import TestClient

CURRENT_DIR = os.path.dirname(os.path.abspath(__file__))
AI_DIR = os.path.dirname(CURRENT_DIR)
REPO_DIR = os.path.dirname(AI_DIR)
if AI_DIR not in sys.path:
    sys.path.insert(0, AI_DIR)

import vision_analyzer
from main import app


def _to_jpeg_bytes(img: Image.Image) -> bytes:
    buf = io.BytesIO()
    img.convert("RGB").save(buf, format="JPEG", quality=90)
    return buf.getvalue()


def _load_senior_happy() -> Image.Image:
    p = os.path.join(REPO_DIR, "assets", "images", "landing", "senior_happy_face.jpg")
    return ImageOps.exif_transpose(Image.open(p)).convert("RGB")


class TestProductionFaceDetectorIntegration(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.client = TestClient(app)

    def tearDown(self):
        os.environ.pop("CAREVORA_FACE_DETECTOR", None)
        os.environ.pop("CAREVORA_ENABLE_YUNET_DETECTOR", None)
        os.environ.pop("CAREVORA_YUNET_MODEL_PATH", None)

    def test_01_feature_flag_defaults_to_haar_for_safe_rollback(self):
        os.environ.pop("CAREVORA_FACE_DETECTOR", None)
        os.environ.pop("CAREVORA_ENABLE_YUNET_DETECTOR", None)
        self.assertEqual(vision_analyzer.get_configured_face_detector(), "haar")

        os.environ["CAREVORA_ENABLE_YUNET_DETECTOR"] = "true"
        self.assertEqual(vision_analyzer.get_configured_face_detector(), "yunet")

        os.environ["CAREVORA_FACE_DETECTOR"] = "haar"
        self.assertEqual(vision_analyzer.get_configured_face_detector(), "haar")

        os.environ["CAREVORA_FACE_DETECTOR"] = "yunet"
        self.assertEqual(vision_analyzer.get_configured_face_detector(), "yunet")

    def test_02_yunet_detects_normal_lowlight_tilt_and_eyeglasses(self):
        os.environ["CAREVORA_FACE_DETECTOR"] = "yunet"
        base = _load_senior_happy().resize((480, 480), Image.Resampling.BILINEAR)

        # Normal lighting
        crop, box, err = vision_analyzer.detect_and_crop_face(base)
        self.assertIsNotNone(crop, msg=f"Normal detection failed: {err}")
        self.assertIsNone(err)
        self.assertEqual(len(box), 4)

        # Low-light (0.22x brightness)
        low_arr = np.clip(np.asarray(base, dtype=np.float32) * 0.22, 0, 255).astype(np.uint8)
        low_crop, low_box, low_err = vision_analyzer.detect_and_crop_face(Image.fromarray(low_arr))
        self.assertIsNotNone(low_crop, msg=f"Low-light detection failed: {low_err}")
        self.assertIsNotNone(low_box)

        # 15-degree head tilt
        tilted = base.rotate(15.0, resample=Image.Resampling.BILINEAR, fillcolor=(180, 175, 170))
        tilt_crop, tilt_box, tilt_err = vision_analyzer.detect_and_crop_face(tilted)
        self.assertIsNotNone(tilt_crop, msg=f"15-deg tilt detection failed: {tilt_err}")
        self.assertIsNotNone(tilt_box)

        # Simulated eyeglasses frame
        glasses = base.copy()
        d = ImageDraw.Draw(glasses)
        d.rectangle([120, 145, 220, 200], outline=(25, 25, 25), width=5)
        d.rectangle([260, 145, 360, 200], outline=(25, 25, 25), width=5)
        d.line([220, 170, 260, 170], fill=(25, 25, 25), width=4)
        gl_crop, gl_box, gl_err = vision_analyzer.detect_and_crop_face(glasses)
        self.assertIsNotNone(gl_crop, msg=f"Eyeglasses detection failed: {gl_err}")
        self.assertIsNotNone(gl_box)

    def test_03_haar_fallback_on_missing_model_and_exception_and_invalid_box(self):
        os.environ["CAREVORA_FACE_DETECTOR"] = "yunet"
        base = _load_senior_happy()

        # 1. Missing ONNX model triggers Haar fallback cleanly
        os.environ["CAREVORA_YUNET_MODEL_PATH"] = os.path.join(AI_DIR, "models", "nonexistent_yunet.onnx")
        with mock.patch.object(vision_analyzer, "_detect_and_crop_face_haar", wraps=vision_analyzer._detect_and_crop_face_haar) as spy_haar:
            crop, box, err = vision_analyzer.detect_and_crop_face(base)
            self.assertGreaterEqual(spy_haar.call_count, 1)
            self.assertIsNotNone(crop)
            self.assertIsNone(err)
        os.environ.pop("CAREVORA_YUNET_MODEL_PATH", None)

        # 2. YuNet runtime inference error triggers Haar fallback cleanly
        fake_det = mock.MagicMock()
        fake_det.detect.side_effect = RuntimeError("Simulated YuNet ONNX error")
        import threading
        with mock.patch.object(vision_analyzer, "_get_yunet_detector", return_value=(fake_det, threading.Lock())):
            with mock.patch.object(vision_analyzer, "_detect_and_crop_face_haar", wraps=vision_analyzer._detect_and_crop_face_haar) as spy_haar:
                crop, box, err = vision_analyzer.detect_and_crop_face(base)
                self.assertGreaterEqual(spy_haar.call_count, 1)
                self.assertIsNotNone(crop)
                self.assertIsNone(err)

        # 3. YuNet returning invalid/degenerate box triggers Haar fallback cleanly
        invalid_face = np.zeros((1, 15), dtype=np.float32)
        invalid_face[0, :4] = [10.0, 10.0, 4.0, -5.0]  # invalid width & negative height
        invalid_face[0, 14] = 0.99
        bad_det = mock.MagicMock()
        bad_det.detect.return_value = (1, invalid_face)
        with mock.patch.object(vision_analyzer, "_get_yunet_detector", return_value=(bad_det, threading.Lock())):
            with mock.patch.object(vision_analyzer, "_detect_and_crop_face_haar", wraps=vision_analyzer._detect_and_crop_face_haar) as spy_haar:
                crop, box, err = vision_analyzer.detect_and_crop_face(base)
                self.assertGreaterEqual(spy_haar.call_count, 1)
                self.assertIsNotNone(crop)
                self.assertIsNone(err)

    def test_04_invalid_or_missing_crops_never_produce_emotion_predictions(self):
        os.environ["CAREVORA_FACE_DETECTOR"] = "yunet"
        rng = np.random.default_rng(7)

        # Blank wall + skin cushion patch (matching test_09)
        grad_x = np.linspace(195, 228, 320, dtype=np.float32)[None, :]
        wall = np.repeat(grad_x, 240, axis=0)
        rgb = np.stack([
            np.clip(wall + rng.normal(0, 5.0, (240, 320)), 0, 255),
            np.clip(wall - 10 + rng.normal(0, 5.0, (240, 320)), 0, 255),
            np.clip(wall - 28 + rng.normal(0, 5.0, (240, 320)), 0, 255),
        ], axis=2).astype(np.uint8)
        rgb[70:190, 90:220] = [170, 125, 98]

        negatives = [
            ("blank_gradient_skin", Image.fromarray(rgb)),
            ("pure_blank_wall", Image.new("RGB", (320, 240), (210, 208, 200))),
            ("pitch_black", Image.new("RGB", (320, 240), (1, 1, 1))),
            ("glare_whiteout", Image.new("RGB", (320, 240), (254, 254, 254))),
        ]
        for name, im in negatives:
            res = vision_analyzer.analyze_facial_affect(image_bytes=_to_jpeg_bytes(im))
            self.assertEqual(res["status"], "no_face", msg=f"False positive on {name}")
            self.assertFalse(res["face_detected"])
            self.assertIsNone(res["dominant_emotion"])
            self.assertEqual(res["confidence"], 0.0)

    def test_05_end_to_end_fastapi_analyze_photo_compatibility(self):
        os.environ["CAREVORA_FACE_DETECTOR"] = "yunet"
        img_bytes = _to_jpeg_bytes(_load_senior_happy())
        resp = self.client.post(
            "/api/ml/analyze-photo",
            files={"file": ("senior_happy.jpg", img_bytes, "image/jpeg")},
        )
        self.assertEqual(resp.status_code, 200)
        body = resp.json()
        self.assertTrue(body["success"])
        self.assertEqual(body["status"], "success")
        an = body["analysis"]
        self.assertTrue(an["face_detected"])
        self.assertEqual(an["five_class_emotion"], "happy")
        self.assertIn("affect_score", an)
        self.assertIn("emotion_5class_percent", an)
        self.assertEqual(len(an["emotion_breakdown_percent"]), 7)


if __name__ == "__main__":
    unittest.main()
