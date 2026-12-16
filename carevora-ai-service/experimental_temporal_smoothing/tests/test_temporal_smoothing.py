import io
import os
import sys
import unittest
from pathlib import Path

os.environ.setdefault("OPENBLAS_NUM_THREADS", "1")
os.environ.setdefault("OMP_NUM_THREADS", "1")

MODULE_PARENT = Path(__file__).resolve().parents[2]
REPO_ROOT = MODULE_PARENT.parent
if str(MODULE_PARENT) not in sys.path:
    sys.path.insert(0, str(MODULE_PARENT))

from PIL import Image, ImageOps
import vision_analyzer
from experimental_temporal_smoothing import (
    SessionScopedTemporalSmoother,
    TemporalSmootherConfig,
    analyze_frame_with_temporal_smoothing,
)


def _fake_success_analysis(probs_pct: dict[str, float]) -> dict:
    dom = max(probs_pct, key=lambda k: probs_pct[k])
    conf = round(probs_pct[dom] / 100.0, 4)
    return {
        "status": "success",
        "model_available": True,
        "face_detected": True,
        "face_box": [0.2, 0.2, 0.5, 0.5],
        "modality": "Facial Expression Analysis",
        "dominant_emotion": dom,
        "five_class_emotion": dom,
        "mood_summary": dom.upper(),
        "is_happy": dom == "happy",
        "is_sad": dom == "sad",
        "confidence": conf,
        "affect_score": 75.0,
        "is_reliable": conf >= 0.35,
        "emotion_breakdown_percent": {
            "angry": probs_pct.get("angry", 0.0),
            "disgust": 0.0,
            "fear": probs_pct.get("fear", 0.0),
            "happy": probs_pct.get("happy", 0.0),
            "neutral": probs_pct.get("calm", 0.0),
            "sad": probs_pct.get("sad", 0.0),
            "surprise": 0.0,
        },
        "emotion_5class_percent": dict(probs_pct),
        "contributing_insight": "Synthetic test prediction.",
    }


def _fake_no_face() -> dict:
    return {
        "status": "no_face",
        "model_available": True,
        "face_detected": False,
        "face_box": None,
        "error": "No face detected.",
        "dominant_emotion": None,
        "confidence": 0.0,
        "emotion_breakdown_percent": {},
        "emotion_5class_percent": {},
    }


class TestExperimentalTemporalSmoothing(unittest.TestCase):
    def test_01_ema_and_hysteresis_suppress_transient_spike(self):
        raw_seq = [
            _fake_success_analysis({"happy": 78.0, "sad": 8.0, "angry": 4.0, "fear": 4.0, "calm": 6.0}),
            _fake_success_analysis({"happy": 74.0, "sad": 10.0, "angry": 4.0, "fear": 4.0, "calm": 8.0}),
            _fake_success_analysis({"happy": 25.0, "sad": 32.0, "angry": 15.0, "fear": 14.0, "calm": 14.0}),  # noisy low-conf spike
            _fake_success_analysis({"happy": 75.0, "sad": 9.0, "angry": 4.0, "fear": 4.0, "calm": 8.0}),
        ]

        smoother_raw = SessionScopedTemporalSmoother(TemporalSmootherConfig(mode="raw"))
        smoother_ema = SessionScopedTemporalSmoother(TemporalSmootherConfig(mode="ema", alpha=0.35))
        smoother_hyst = SessionScopedTemporalSmoother(
            TemporalSmootherConfig(mode="ema_hysteresis", alpha=0.35, hysteresis_margin=0.08)
        )

        out_raw = [smoother_raw.update(x, "r1", "s1")["dominant_emotion"] for x in raw_seq]
        out_ema = [smoother_ema.update(x, "r1", "s1")["dominant_emotion"] for x in raw_seq]
        out_hyst = [smoother_hyst.update(x, "r1", "s1")["dominant_emotion"] for x in raw_seq]

        self.assertEqual(out_raw, ["happy", "happy", "sad", "happy"])
        self.assertEqual(out_ema, ["happy", "happy", "happy", "happy"])
        self.assertEqual(out_hyst, ["happy", "happy", "happy", "happy"])

    def test_02_hysteresis_blocks_borderline_oscillation(self):
        # Oscillating sequence right across the 50/50 boundary
        seq = [
            _fake_success_analysis({"calm": 52.0, "sad": 44.0, "happy": 2.0, "angry": 1.0, "fear": 1.0}),
            _fake_success_analysis({"calm": 41.0, "sad": 55.0, "happy": 2.0, "angry": 1.0, "fear": 1.0}),
            _fake_success_analysis({"calm": 56.0, "sad": 40.0, "happy": 2.0, "angry": 1.0, "fear": 1.0}),
            _fake_success_analysis({"calm": 41.0, "sad": 55.0, "happy": 2.0, "angry": 1.0, "fear": 1.0}),
            _fake_success_analysis({"calm": 56.0, "sad": 40.0, "happy": 2.0, "angry": 1.0, "fear": 1.0}),
        ]

        ema = SessionScopedTemporalSmoother(TemporalSmootherConfig(mode="ema", alpha=0.75, confidence_aware=False))
        hyst = SessionScopedTemporalSmoother(
            TemporalSmootherConfig(mode="ema_hysteresis", alpha=0.75, hysteresis_margin=0.14, confidence_aware=False)
        )

        labels_ema = [ema.update(x, "r1", "s1")["dominant_emotion"] for x in seq]
        labels_hyst = [hyst.update(x, "r1", "s1")["dominant_emotion"] for x in seq]

        ema_flips = sum(1 for a, b in zip(labels_ema[:-1], labels_ema[1:]) if a != b)
        hyst_flips = sum(1 for a, b in zip(labels_hyst[:-1], labels_hyst[1:]) if a != b)

        self.assertGreaterEqual(ema_flips, 3)
        self.assertLess(hyst_flips, ema_flips)
        self.assertEqual(hyst_flips, 0)

    def test_03_confidence_aware_filtering_reduces_low_confidence_weight(self):
        smoother = SessionScopedTemporalSmoother(
            TemporalSmootherConfig(mode="ema", alpha=0.40, confidence_aware=True, low_conf_threshold=0.35)
        )
        smoother.update(_fake_success_analysis({"happy": 80.0, "sad": 5.0, "angry": 5.0, "fear": 5.0, "calm": 5.0}), "r1", "s1")
        out_low = smoother.update(
            _fake_success_analysis({"happy": 20.0, "sad": 28.0, "angry": 20.0, "fear": 16.0, "calm": 16.0}),
            "r1",
            "s1",
            include_temporal_metadata=True,
        )
        self.assertLess(out_low["temporal_metadata"]["effective_alpha"], 0.20)
        self.assertEqual(out_low["dominant_emotion"], "happy")

    def test_04_immediate_reset_on_no_face(self):
        smoother = SessionScopedTemporalSmoother(TemporalSmootherConfig(mode="ema_hysteresis", alpha=0.25, hysteresis_margin=0.10))
        for _ in range(4):
            smoother.update(_fake_success_analysis({"happy": 90.0, "sad": 2.0, "angry": 2.0, "fear": 3.0, "calm": 3.0}), "r1", "s1")
        self.assertEqual(smoother.active_session_count(), 1)

        nf = smoother.update(_fake_no_face(), "r1", "s1", include_temporal_metadata=True)
        self.assertEqual(nf["status"], "no_face")
        self.assertTrue(nf["temporal_metadata"]["state_reset"])
        self.assertEqual(smoother.active_session_count(), 0)

        # Next valid frame must immediately adopt the new emotion without stale happy prior
        recovered = smoother.update(
            _fake_success_analysis({"happy": 10.0, "sad": 75.0, "angry": 5.0, "fear": 5.0, "calm": 5.0}),
            "r1",
            "s1",
        )
        self.assertEqual(recovered["dominant_emotion"], "sad")
        self.assertAlmostEqual(recovered["confidence"], 0.75, places=3)

    def test_05_resident_and_session_isolation(self):
        smoother = SessionScopedTemporalSmoother(TemporalSmootherConfig(mode="ema_hysteresis", alpha=0.35, hysteresis_margin=0.08))
        for _ in range(5):
            smoother.update(_fake_success_analysis({"happy": 92.0, "sad": 2.0, "angry": 2.0, "fear": 2.0, "calm": 2.0}), "resident_A", "s1")

        # Interleaved resident_B starts clean
        out_b = smoother.update(_fake_success_analysis({"happy": 5.0, "sad": 80.0, "angry": 5.0, "fear": 5.0, "calm": 5.0}), "resident_B", "s1")
        # Different session for resident_A also starts clean
        out_a_s2 = smoother.update(_fake_success_analysis({"happy": 5.0, "sad": 5.0, "angry": 80.0, "fear": 5.0, "calm": 5.0}), "resident_A", "s2")

        self.assertEqual(out_b["dominant_emotion"], "sad")
        self.assertEqual(out_a_s2["dominant_emotion"], "angry")

        # Resetting resident_B must not affect resident_A::s1
        smoother.update(_fake_no_face(), "resident_B", "s1")
        snap_a1 = smoother.get_session_snapshot("resident_A", "s1")
        self.assertIsNotNone(snap_a1)
        self.assertEqual(snap_a1["active_label"], "happy")

    def test_06_wrapper_preserves_api_schema_and_global_haar_default(self):
        img_path = REPO_ROOT / "assets" / "images" / "landing" / "senior_happy_face.jpg"
        with Image.open(img_path) as im:
            rgb = ImageOps.exif_transpose(im).convert("RGB").resize((420, 420), Image.Resampling.BILINEAR)
            buf = io.BytesIO()
            rgb.save(buf, format="JPEG", quality=90)
            jpg_bytes = buf.getvalue()

        smoother = SessionScopedTemporalSmoother(TemporalSmootherConfig(mode="ema_hysteresis"))
        before_default = vision_analyzer.get_configured_face_detector()
        res = analyze_frame_with_temporal_smoothing(
            jpg_bytes, smoother, resident_id="pilot-resident-1", session_id="unit-test", detector_override="yunet"
        )
        after_default = vision_analyzer.get_configured_face_detector()

        self.assertEqual(before_default, "haar")
        self.assertEqual(after_default, "haar")
        self.assertEqual(res["status"], "success")
        for key in (
            "dominant_emotion",
            "five_class_emotion",
            "confidence",
            "affect_score",
            "is_reliable",
            "emotion_breakdown_percent",
            "emotion_5class_percent",
            "contributing_insight",
        ):
            self.assertIn(key, res)


if __name__ == "__main__":
    unittest.main()
