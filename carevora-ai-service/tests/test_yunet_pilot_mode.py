import io
import os
import sys
import unittest
from pathlib import Path
from unittest.mock import patch

os.environ.setdefault("OPENBLAS_NUM_THREADS", "1")
os.environ.setdefault("OMP_NUM_THREADS", "1")

AI_DIR = Path(__file__).resolve().parents[1]
if str(AI_DIR) not in sys.path:
    sys.path.insert(0, str(AI_DIR))

from fastapi.testclient import TestClient
from PIL import Image, ImageEnhance, ImageOps

import vision_analyzer
from main import app

REPO_DIR = AI_DIR.parent


def _make_portrait_jpeg(brightness: float = 1.0) -> bytes:
    sample_path = REPO_DIR / "assets" / "images" / "landing" / "senior_happy_face.jpg"
    with Image.open(sample_path) as im:
        rgb = ImageOps.exif_transpose(im).convert("RGB")
        canvas = Image.new("RGB", (480, 480), (212, 208, 200))
        face = rgb.resize((300, 300), Image.Resampling.BILINEAR)
        canvas.paste(face, (90, 90))
        if abs(brightness - 1.0) > 0.01:
            canvas = ImageEnhance.Brightness(canvas).enhance(brightness)
        buf = io.BytesIO()
        canvas.save(buf, format="JPEG", quality=90)
        return buf.getvalue()


class TestYuNetControlledPilot(unittest.TestCase):
    def setUp(self):
        self.client = TestClient(app)
        vision_analyzer.reset_detector_telemetry()
        self.env_patch = patch.dict(os.environ, {}, clear=False)
        self.env_patch.start()
        os.environ.pop("CAREVORA_FACE_DETECTOR", None)
        os.environ.pop("CAREVORA_ENABLE_YUNET_DETECTOR", None)
        os.environ.pop("CAREVORA_STRICT_CONSENT", None)

    def tearDown(self):
        self.env_patch.stop()
        vision_analyzer._yunet_detector_instance = None
        vision_analyzer._yunet_model_path_loaded = None

    def test_global_default_stays_haar_without_pilot_opt_in(self):
        status_resp = self.client.get("/api/ml/detector-pilot-status")
        self.assertEqual(status_resp.status_code, 200)
        self.assertEqual(status_resp.json()["global_default_detector"], "haar")

        jpg = _make_portrait_jpeg(1.0)
        resp = self.client.post(
            "/api/ml/analyze-photo",
            data={"resident_id": "non-pilot-resident-99"},
            files={"file": ("regular.jpg", jpg, "image/jpeg")},
        )
        self.assertEqual(resp.status_code, 200)
        telemetry = vision_analyzer.get_detector_telemetry()
        self.assertEqual(telemetry["haar_calls"], 1)
        self.assertEqual(telemetry["yunet_calls"], 0)

    def test_scoped_pilot_header_and_allowlist_activate_yunet(self):
        jpg = _make_portrait_jpeg(0.25)

        # 1. Opted-in via pilot header
        r_hdr = self.client.post(
            "/api/ml/analyze-photo",
            headers={"X-Carevora-Detector-Pilot": "yunet", "X-Carevora-Consent-Verified": "true"},
            files={"file": ("pilot_hdr.jpg", jpg, "image/jpeg")},
        )
        self.assertEqual(r_hdr.status_code, 200)
        self.assertEqual(r_hdr.json()["status"], "success")

        # 2. Opted-in via allowlisted pilot resident_id
        r_res = self.client.post(
            "/api/ml/analyze-photo",
            headers={"X-Carevora-Consent-Verified": "true"},
            data={"resident_id": "pilot-resident-1"},
            files={"file": ("pilot_res.jpg", jpg, "image/jpeg")},
        )
        self.assertEqual(r_res.status_code, 200)
        self.assertEqual(r_res.json()["status"], "success")

        telemetry = vision_analyzer.get_detector_telemetry()
        self.assertEqual(telemetry["yunet_calls"], 2)
        self.assertEqual(telemetry["yunet_success"], 2)
        self.assertEqual(telemetry["haar_calls"], 0)

        # 3. Immediate per-request rollback to Haar
        r_rb = self.client.post(
            "/api/ml/analyze-photo",
            headers={"X-Carevora-Detector-Pilot": "haar", "X-Carevora-Consent-Verified": "true"},
            files={"file": ("rollback.jpg", _make_portrait_jpeg(1.0), "image/jpeg")},
        )
        self.assertEqual(r_rb.status_code, 200)
        self.assertEqual(vision_analyzer.get_detector_telemetry()["haar_calls"], 1)

    def test_pilot_telemetry_counts_fallback_to_haar(self):
        with patch.dict(
            os.environ,
            {"CAREVORA_YUNET_MODEL_PATH": str(AI_DIR / "models" / "missing_pilot.onnx")},
        ):
            vision_analyzer._yunet_detector_instance = None
            vision_analyzer._yunet_model_path_loaded = None
            resp = self.client.post(
                "/api/ml/analyze-photo",
                headers={"X-Carevora-Detector-Pilot": "yunet", "X-Carevora-Consent-Verified": "true"},
                files={"file": ("fallback.jpg", _make_portrait_jpeg(1.0), "image/jpeg")},
            )
            self.assertEqual(resp.status_code, 200)
            self.assertEqual(resp.json()["status"], "success")
            telemetry = vision_analyzer.get_detector_telemetry()
            self.assertEqual(telemetry["yunet_calls"], 1)
            self.assertEqual(telemetry["yunet_fallback_to_haar"], 1)
            self.assertEqual(telemetry["haar_calls"], 1)

    def test_camera_disconnect_recovery_and_strict_consent(self):
        with patch.dict(os.environ, {"CAREVORA_STRICT_CONSENT": "true"}):
            jpg = _make_portrait_jpeg(1.0)
            r_deny = self.client.post(
                "/api/ml/analyze-photo",
                headers={"X-Carevora-Detector-Pilot": "yunet", "X-Carevora-Consent-Verified": "false"},
                files={"file": ("deny.jpg", jpg, "image/jpeg")},
            )
            self.assertEqual(r_deny.status_code, 403)

            r_bad = self.client.post(
                "/api/ml/analyze-photo",
                headers={"X-Carevora-Detector-Pilot": "yunet", "X-Carevora-Consent-Verified": "true"},
                files={"file": ("corrupt.jpg", b"disconnect_corrupt_bytes", "image/jpeg")},
            )
            self.assertEqual(r_bad.status_code, 200)
            self.assertEqual(r_bad.json()["status"], "error")

            r_rec = self.client.post(
                "/api/ml/analyze-photo",
                headers={"X-Carevora-Detector-Pilot": "yunet", "X-Carevora-Consent-Verified": "true"},
                files={"file": ("recover.jpg", jpg, "image/jpeg")},
            )
            self.assertEqual(r_rec.status_code, 200)
            self.assertEqual(r_rec.json()["status"], "success")


if __name__ == "__main__":
    unittest.main()
