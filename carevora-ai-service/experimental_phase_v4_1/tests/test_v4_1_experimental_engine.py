"""
CAREVORA Phase V4.1 — Unit & Regression Test Suite for Isolated Experimental Voice Engine
=========================================================================================
Tests:
  1. Strict 5-class taxonomy (no DIS/Confusion) & 216D feature parity vs frozen V3.9 198D.
  2. Invalid / insufficient audio QC (truncated WAV, <0.45s, silence, white noise, clipping).
  3. 16 kHz mono PCM16 zero-resample handling & repeated-call determinism.
  4. Out-of-domain detection (non-speech tonal wave & unadapted Sinhala speech flagged OUT_OF_DOMAIN).
  5. Confidence & margin-based UNCERTAIN abstention (never invents emotion when uncertain).
  6. Non-bypassable Ethics & Consent invocation guard (ResearchInvocationContext).
  7. Engine isolation (zero torch/transformers/cv2/audio_analyzer loaded at runtime).
"""

from __future__ import annotations

import json
import math
import sys
import unittest
from datetime import datetime, timezone
from pathlib import Path

import numpy as np

V41_DIR = Path(__file__).resolve().parent.parent
AI_DIR = V41_DIR.parent
V39_DIR = AI_DIR / "experimental_phase_v3_9"

for p in (str(V41_DIR), str(V39_DIR)):
    if p not in sys.path:
        sys.path.insert(0, p)

from engine.ood_and_calibration_v4_1 import CLASSES_5, evaluate_single_reliability_decision
from engine.phase_v4_1_sinhala_voice_engine import (
    ExperimentalSinhalaVoiceEngineV41,
    ResearchInvocationContext,
    V41EngineConfig,
)
from engine.sinhala_acoustic_features_v4_1 import extract_features_216_and_qc
from phase_v3_9_fast_voice_engine import (
    decode_wav_bytes_fast,
    extract_features_198_and_qc,
    prepare_reference_16k_audio,
)


class TestV41ExperimentalEngine(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.engine = ExperimentalSinhalaVoiceEngineV41(V41EngineConfig(ort_intra_threads=4))
        cls.sample_rav_wav = sorted((AI_DIR / "data" / "ravdess" / "audio_speech" / "Actor_21").glob("*.wav"))[0].read_bytes()
        cls.sample_sin_wav = sorted((AI_DIR / "data" / "sinhala_emotional").rglob("*.wav"))[0].read_bytes()

    @classmethod
    def tearDownClass(cls) -> None:
        cls.engine.close()

    def test_01_taxonomy_and_216d_exact_parity_with_v39_198d(self) -> None:
        self.assertEqual(CLASSES_5, ("ANG", "FEA", "HAP", "NEU", "SAD"))
        self.assertNotIn("DIS", CLASSES_5)
        self.assertNotIn("CONFUSION", CLASSES_5)

        s, sr = decode_wav_bytes_fast(self.sample_rav_wav)
        y16, prep = prepare_reference_16k_audio(s, sr)
        f198, _ = extract_features_198_and_qc(y16, prep)
        f216, qc216 = extract_features_216_and_qc(y16, prep)
        self.assertIsNotNone(f198)
        self.assertIsNotNone(f216)
        self.assertEqual(f216.shape, (216,))
        self.assertTrue(np.all(np.isfinite(f216)))
        self.assertEqual(float(np.max(np.abs(f216[:198] - f198))), 0.0)
        self.assertIn("f1_proxy_mean_hz", qc216)
        self.assertIn("syllable_nucleus_rate_hz", qc216)

    def test_02_signal_qc_invalid_silence_noise_and_clipping(self) -> None:
        # Truncated / corrupt WAV bytes -> INVALID_AUDIO
        r_bad = self.engine.predict_wav_bytes(b"NOT_A_WAV")
        self.assertEqual(r_bad["predicted_label"], "INVALID_AUDIO")
        self.assertFalse(r_bad["usable_audio"])

        # Too-short utterance (0.20 s) -> INVALID_AUDIO
        short_wave = 0.05 * np.sin(2.0 * np.pi * 200.0 * np.arange(3200) / 16000.0)
        r_short = self.engine.predict_waveform(short_wave, 16000)
        self.assertEqual(r_short["predicted_label"], "INVALID_AUDIO")

        # Pure silence -> NO_SPEECH
        r_sil = self.engine.predict_waveform(np.zeros(32000, dtype=np.float64), 16000)
        self.assertEqual(r_sil["predicted_label"], "NO_SPEECH")
        self.assertFalse(r_sil["usable_audio"])

        # Broadband white noise -> NO_SPEECH
        rng = np.random.default_rng(123)
        r_noise = self.engine.predict_waveform(rng.normal(0.0, 0.08, size=32000), 16000)
        self.assertEqual(r_noise["predicted_label"], "NO_SPEECH")
        self.assertFalse(r_noise["usable_audio"])

        # Clipped audio flagged accurately
        t = np.arange(32000, dtype=np.float64) / 16000.0
        clipped = np.clip(1.9 * np.sin(2.0 * np.pi * 190.0 * t), -1.0, 1.0)
        r_clip = self.engine.predict_waveform(clipped, 16000)
        self.assertTrue(r_clip["audio_qc"]["is_clipped"])

    def test_03_pcm16_16khz_zero_resample_and_determinism(self) -> None:
        s, sr = decode_wav_bytes_fast(self.sample_rav_wav)
        y16, _ = prepare_reference_16k_audio(s, sr)
        pcm16 = np.clip(np.round(y16 * 32767.0), -32768, 32767).astype("<i2").tobytes()

        r1 = self.engine.predict_pcm16_bytes(pcm16, sample_rate=16000)
        r2 = self.engine.predict_pcm16_bytes(pcm16, sample_rate=16000)
        self.assertTrue(r1["usable_audio"])
        self.assertFalse(r1["audio_qc"]["resampled"])
        self.assertEqual(r1["predicted_label"], r2["predicted_label"])
        self.assertEqual(r1["probabilities"], r2["probabilities"])
        self.assertEqual(r1["confidence"], r2["confidence"])

    def test_04_out_of_domain_detection_on_tone_and_unadapted_sinhala(self) -> None:
        # Synthetic non-speech tonal chord must trigger OUT_OF_DOMAIN
        t = np.arange(32000, dtype=np.float64) / 16000.0
        tone = 0.06 * np.sin(2.0 * np.pi * 220.0 * t) + 0.03 * np.sin(2.0 * np.pi * 550.0 * t)
        r_tone = self.engine.predict_waveform(tone, 16000)
        self.assertEqual(r_tone["predicted_label"], "OUT_OF_DOMAIN")
        self.assertTrue(r_tone["is_out_of_domain"])
        self.assertFalse(r_tone["is_reliable"])

        # Unadapted Sinhala clip must not be blindly trusted as reliable in-domain English
        r_sin = self.engine.predict_wav_bytes(self.sample_sin_wav)
        self.assertIn(r_sin["predicted_label"], ("OUT_OF_DOMAIN", "UNCERTAIN"))
        self.assertFalse(r_sin["is_reliable"])

    def test_05_uncertain_abstention_without_ood_when_confidence_or_margin_low(self) -> None:
        # Low confidence, in-domain OOD metrics
        d_low = evaluate_single_reliability_decision(
            calibrated_probs=np.array([0.25, 0.20, 0.20, 0.18, 0.17]),
            ood_mahal=3.0, ood_recon=0.5,
            mahal_threshold=15.0, recon_threshold=2.0,
            min_confidence=0.50, min_margin=0.12,
        )
        self.assertEqual(d_low.final_label, "UNCERTAIN")
        self.assertFalse(d_low.is_ood)

        # High-ish confidence (0.51) but tiny top-2 margin (0.04 < 0.12)
        d_margin = evaluate_single_reliability_decision(
            calibrated_probs=np.array([0.01, 0.01, 0.00, 0.47, 0.51]),
            ood_mahal=3.0, ood_recon=0.5,
            mahal_threshold=15.0, recon_threshold=2.0,
            min_confidence=0.50, min_margin=0.12,
        )
        self.assertEqual(d_margin.final_label, "UNCERTAIN")
        self.assertEqual(d_margin.raw_top_candidate, "SAD")

        # Strong confidence + margin + in-domain -> valid emotion prediction
        d_ok = evaluate_single_reliability_decision(
            calibrated_probs=np.array([0.05, 0.05, 0.05, 0.15, 0.70]),
            ood_mahal=3.0, ood_recon=0.5,
            mahal_threshold=15.0, recon_threshold=2.0,
            min_confidence=0.50, min_margin=0.12,
        )
        self.assertEqual(d_ok.final_label, "SAD")
        self.assertEqual(d_ok.status, "ok")

    def test_06_ethics_invocation_guard_and_pseudonym_validation(self) -> None:
        # Live elderly participant without verified ERC + consent + assent -> BLOCKED
        bad_ctx = ResearchInvocationContext(
            participant_pseudonym="SIN_ELDER_001",
            session_id="SIN_ELDER_001_S01",
            consent_verified=False,
            verbal_assent_verified=False,
            erc_protocol_id=None,
            is_live_elderly_participant=True,
        )
        with self.assertRaises(PermissionError):
            self.engine.predict_wav_bytes(self.sample_rav_wav, context=bad_ctx)

        # Real name instead of pseudonym -> ValueError
        pii_ctx = ResearchInvocationContext(participant_pseudonym="Kamal_Perera")
        with self.assertRaises(ValueError):
            self.engine.predict_wav_bytes(self.sample_rav_wav, context=pii_ctx)

    def test_07_runtime_isolation_and_unapproved_multilingual_backbone_guard(self) -> None:
        heavy = [m for m in ("torch", "transformers", "cv2", "audio_analyzer") if m in sys.modules]
        self.assertEqual(heavy, [])
        with self.assertRaises(NotImplementedError):
            ExperimentalSinhalaVoiceEngineV41(V41EngineConfig(backbone_id="xls_r_300m_future_sinhala_adapter"))


def run_and_export(out_json: Path) -> int:
    suite = unittest.defaultTestLoader.loadTestsFromTestCase(TestV41ExperimentalEngine)
    names = [t._testMethodName for t in suite]
    res = unittest.TextTestRunner(verbosity=2).run(suite)
    payload = {
        "phase_id": "CAREVORA_PHASE_V4_1_UNIT_TESTS",
        "tests_run": res.testsRun,
        "failures": len(res.failures),
        "errors": len(res.errors),
        "all_passed": res.wasSuccessful(),
        "test_names": names,
        "executed_at_utc": datetime.now(timezone.utc).isoformat(),
    }
    out_json.parent.mkdir(parents=True, exist_ok=True)
    out_json.write_text(json.dumps(payload, indent=2), encoding="utf-8")
    return 0 if res.wasSuccessful() else 1


if __name__ == "__main__":
    raise SystemExit(run_and_export(V41_DIR / "outputs" / "phase_v4_1_unit_test_results.json"))
