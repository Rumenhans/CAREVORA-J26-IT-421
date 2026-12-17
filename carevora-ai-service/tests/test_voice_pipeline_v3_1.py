"""
CAREVORA Phase V3.1 Comprehensive Unit, Safety, Concurrency & Security Suite
"""

import concurrent.futures
import hashlib
import io
import json
import os
import sys
import tempfile
import unittest
import wave
from pathlib import Path
from unittest.mock import patch

import numpy as np
from fastapi.testclient import TestClient

CURRENT_DIR = os.path.dirname(os.path.abspath(__file__))
AI_DIR = os.path.dirname(CURRENT_DIR)
if AI_DIR not in sys.path:
    sys.path.insert(0, AI_DIR)

import audio_analyzer
import main
import voice_pipeline_v3_1 as v31


def _float_to_wav(samples: np.ndarray, sr: int = 16000) -> bytes:
    pcm = np.clip(samples * 32767.0, -32768, 32767).astype("<i2")
    buf = io.BytesIO()
    with wave.open(buf, "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(sr)
        wf.writeframes(pcm.tobytes())
    return buf.getvalue()


def _synth_speech_wave(sr: int = 16000, dur: float = 2.4, amp: float = 0.20, f0_hz: float = 150.0) -> bytes:
    t = np.linspace(0.0, dur, int(sr * dur), endpoint=False)
    env = np.zeros_like(t)
    for start, end in [(0.15, 0.75), (0.90, 1.55), (1.70, 2.25)]:
        mask = (t >= start) & (t <= end)
        env[mask] = amp * np.sin(np.pi * (t[mask] - start) / (end - start)) ** 0.35
    f0 = f0_hz + 10.0 * np.sin(2.0 * np.pi * 1.1 * t)
    phase = 2.0 * np.pi * np.cumsum(f0) / float(sr)
    sig = (0.65 * np.sin(phase) + 0.25 * np.sin(2.0 * phase) + 0.10 * np.sin(3.0 * phase)) * env
    return _float_to_wav(sig, sr)


class TestVoicePipelineV31(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.client = TestClient(main.app)

    def setUp(self):
        audio_analyzer.reset_voice_telemetry()

    def test_01_global_default_stays_legacy_and_pilot_disabled(self):
        self.assertEqual(audio_analyzer.DEFAULT_VOICE_PIPELINE, "legacy")
        self.assertEqual(audio_analyzer.get_configured_voice_pipeline(), "legacy")
        cfg = main._load_pilot_voice_config()
        self.assertEqual(cfg["global_default"], "legacy")
        self.assertFalse(cfg["pilot_enabled"])
        self.assertTrue(cfg["quarantine_sinhala_hybrid_in_pilot"])

        resp = self.client.get("/api/ml/voice-pilot-status")
        self.assertEqual(resp.status_code, 200)
        body = resp.json()
        self.assertEqual(body["global_default_pipeline"], "legacy")
        self.assertFalse(body["pilot_config"]["pilot_enabled"])

    def test_02_malformed_or_missing_config_fails_safe_to_legacy(self):
        with tempfile.TemporaryDirectory() as tmpdir:
            missing_path = Path(tmpdir) / "nonexistent.json"
            with patch.object(main, "_PILOT_VOICE_CONFIG_PATH", missing_path):
                cfg = main._load_pilot_voice_config()
                self.assertEqual(cfg["global_default"], "legacy")
                self.assertFalse(cfg["pilot_enabled"])

            bad_json = Path(tmpdir) / "bad.json"
            bad_json.write_text("{corrupt_json", encoding="utf-8")
            with patch.object(main, "_PILOT_VOICE_CONFIG_PATH", bad_json):
                cfg = main._load_pilot_voice_config()
                self.assertEqual(cfg["global_default"], "legacy")
                self.assertFalse(cfg["pilot_enabled"])

            wrong_type = Path(tmpdir) / "list.json"
            wrong_type.write_text('["not", "a", "dict"]', encoding="utf-8")
            with patch.object(main, "_PILOT_VOICE_CONFIG_PATH", wrong_type):
                cfg = main._load_pilot_voice_config()
                self.assertEqual(cfg["global_default"], "legacy")
                self.assertFalse(cfg["pilot_enabled"])

    def test_03_spectral_flatness_zero_falsy_bug_fixed_in_v31(self):
        feats = {
            "has_non_zero_signal": True,
            "usable_audio": True,
            "voiced_duration_sec": 1.8,
            "spectral_flatness_mean": 0.0,
            "harmonicity_mean": 0.92,
            "rms_mean": 0.08,
            "rms_cv": 0.18,
            "zcr_mean": 0.04,
            "f0_mean_hz": 140.0,
            "f0_cv": 0.05,
            "f0_jitter": 0.01,
            "f0_slope_hz_per_sec": 0.0,
            "spectral_centroid_mean_hz": 480.0,
            "burst_count": 2,
            "burst_rate_hz": 1.0,
            "mean_burst_duration_ms": 500.0,
            "envelope_modulation": 0.3,
            "pause_ratio": 0.35,
        }
        res = v31.classify_from_acoustic_features_v3_1(feats, audio_analyzer.classify_from_acoustic_features)
        self.assertTrue(res["is_reliable"])
        self.assertNotEqual(res["profile"], "INSUFFICIENT")

        # Verify zero in gate does not coerce to 1.0 broadband noise
        gate_feats = dict(feats, snr_ratio=12.0, voiced_ratio=0.65)
        ok, reason = v31.check_audio_quality_gate_v2(gate_feats)
        self.assertTrue(ok, reason)

    def test_04_adaptive_vad_recovers_quiet_speech_and_rejects_noise_hum_silence_click(self):
        sr = 16000
        rng = np.random.default_rng(7)

        # 1. Soft quiet harmonic speech (rms ~ 0.003 < legacy 0.0085 threshold)
        quiet_wav = _synth_speech_wave(sr=sr, dur=2.5, amp=0.0055, f0_hz=155.0)
        with audio_analyzer.use_voice_pipeline_override(pipeline="legacy", quarantine_sinhala=False):
            leg_res = audio_analyzer.analyze_vocal_affect(audio_bytes=quiet_wav)
        self.assertFalse(leg_res["is_reliable"])
        self.assertEqual(leg_res["acoustic_profile"], "INSUFFICIENT")

        with audio_analyzer.use_voice_pipeline_override(pipeline="v3_1_p2", quarantine_sinhala=True):
            q_res = audio_analyzer.analyze_vocal_affect(audio_bytes=quiet_wav)
            self.assertTrue(q_res["is_reliable"], f"Quiet speech should recover in V3.1: {q_res}")

            # 2. Digital silence -> rejected
            silence_wav = _float_to_wav(np.zeros(sr * 2, dtype=np.float64), sr)
            s_res = audio_analyzer.analyze_vocal_affect(audio_bytes=silence_wav)
            self.assertFalse(s_res["is_reliable"])
            self.assertEqual(s_res["acoustic_profile"], "INSUFFICIENT")

            # 3. White noise (rms 0.025) -> rejected
            noise_wav = _float_to_wav(rng.normal(0.0, 0.025, sr * 2), sr)
            n_res = audio_analyzer.analyze_vocal_affect(audio_bytes=noise_wav)
            self.assertFalse(n_res["is_reliable"])
            self.assertEqual(n_res["acoustic_profile"], "INSUFFICIENT")

            # 4. Stationary 60 Hz electrical hum -> rejected
            t = np.linspace(0.0, 2.0, sr * 2, endpoint=False)
            hum_wav = _float_to_wav(0.05 * np.sin(2.0 * np.pi * 60.0 * t), sr)
            h_res = audio_analyzer.analyze_vocal_affect(audio_bytes=hum_wav)
            self.assertFalse(h_res["is_reliable"])
            self.assertEqual(h_res["acoustic_profile"], "INSUFFICIENT")

            # 5. Short 0.15s micro-click -> rejected
            click = np.zeros(sr * 2, dtype=np.float64)
            click[4000:4000 + int(0.15 * sr)] = 0.25 * np.sin(2.0 * np.pi * 240.0 * np.linspace(0.0, 0.15, int(0.15 * sr)))
            c_res = audio_analyzer.analyze_vocal_affect(audio_bytes=_float_to_wav(click, sr))
            self.assertFalse(c_res["is_reliable"])
            self.assertEqual(c_res["acoustic_profile"], "INSUFFICIENT")

    def test_05_real_ravdess_clean_and_farfield_plus_laughter_non_bypass(self):
        rav_clip = os.path.join(AI_DIR, "data", "ravdess", "audio_speech", "Actor_21", "03-01-03-01-01-01-21.wav")
        if not os.path.exists(rav_clip):
            self.skipTest("RAVDESS Actor_21 sample not present on disk")
        with open(rav_clip, "rb") as f:
            wav_bytes = f.read()

        with audio_analyzer.use_voice_pipeline_override(pipeline="v3_1_p2", quarantine_sinhala=True):
            res = audio_analyzer.analyze_vocal_affect(audio_bytes=wav_bytes)
            self.assertTrue(res["is_reliable"])
            me = res["model_evaluation"]
            self.assertEqual(me["pipeline_version"], "v3_1_p2")
            self.assertTrue(me["sinhala_model_quarantined"])
            self.assertFalse(me["used_sinhala_hybrid_model"])
            self.assertTrue(me["used_ravdess_model"])
            self.assertEqual(me["active_speech_model"], "ravdess")

        # Far-field scaled 0.08x test
        samples, sr, _ = audio_analyzer._decode_audio_bytes(wav_bytes)
        far_wav = _float_to_wav(samples * 0.08, sr)
        with audio_analyzer.use_voice_pipeline_override(pipeline="v3_1_p2", quarantine_sinhala=True):
            far_res = audio_analyzer.analyze_vocal_affect(audio_bytes=far_wav)
            # Far-field signal must not cause exceptions and must never emit Sinhala model
            self.assertIn(far_res["acoustic_profile"], {"ANG", "FEA", "HAP", "NEU", "SAD", "INSUFFICIENT"})
            self.assertFalse(far_res["model_evaluation"]["used_sinhala_hybrid_model"])

        # Synthetic narrowband staccato laughter still classifies as Happy (Laughter)
        sr_l = 16000
        t_l = np.linspace(0.0, 2.2, int(sr_l * 2.2), endpoint=False)
        env_l = np.zeros_like(t_l)
        for i in range(8):
            s = 0.12 + i * 0.25
            e = s + 0.135
            m = (t_l >= s) & (t_l < e)
            env_l[m] = 0.28 * np.sin(np.pi * (t_l[m] - s) / (e - s))
        phase_l = 2.0 * np.pi * np.cumsum(230.0 + 18.0 * np.sin(2.0 * np.pi * 4.0 * t_l)) / sr_l
        laugh_sig = (0.48 * np.sin(phase_l) + 0.30 * np.sin(2.0 * phase_l) + 0.22 * np.sin(3.0 * phase_l)) * env_l
        laugh_wav = _float_to_wav(laugh_sig, sr_l)
        with audio_analyzer.use_voice_pipeline_override(pipeline="v3_1_p2", quarantine_sinhala=True):
            l_res = audio_analyzer.analyze_vocal_affect(audio_bytes=laugh_wav)
            self.assertEqual(l_res["acoustic_profile"], "HAP")

    def test_06_sinhala_quarantine_toggle_and_mutually_exclusive_flags(self):
        rav_clip = os.path.join(AI_DIR, "data", "ravdess", "audio_speech", "Actor_21", "03-01-03-01-01-01-21.wav")
        if not os.path.exists(rav_clip):
            self.skipTest("RAVDESS Actor_21 sample not present on disk")
        with open(rav_clip, "rb") as f:
            wav = f.read()

        # V3.1 default quarantine=True -> uses RAVDESS only, never Sinhala
        with audio_analyzer.use_voice_pipeline_override(pipeline="v3_1_p2", quarantine_sinhala=True):
            r_q = audio_analyzer.analyze_vocal_affect(audio_bytes=wav)
            self.assertTrue(r_q["is_reliable"])
            self.assertFalse(r_q["model_evaluation"]["used_sinhala_hybrid_model"])
            self.assertTrue(r_q["model_evaluation"]["used_ravdess_model"])
            self.assertEqual(r_q["model_evaluation"]["active_speech_model"], "ravdess")

        # V3.1 quarantine=False (research ablation mode) -> mutually exclusive Sinhala True, RAVDESS False
        with audio_analyzer.use_voice_pipeline_override(pipeline="v3_1_p2", quarantine_sinhala=False):
            r_u = audio_analyzer.analyze_vocal_affect(audio_bytes=wav)
            self.assertTrue(r_u["is_reliable"])
            self.assertTrue(r_u["model_evaluation"]["used_sinhala_hybrid_model"])
            self.assertFalse(r_u["model_evaluation"]["used_ravdess_model"])
            self.assertEqual(r_u["model_evaluation"]["active_speech_model"], "sinhala_hybrid")

    def test_07_forged_and_revoked_consent_protection_on_analyze_and_enroll(self):
        wav = _synth_speech_wave()
        pilot_cfg_enabled = {
            "global_default": "legacy",
            "pilot_enabled": True,
            "pilot_pipeline": "v3_1_p2",
            "pilot_resident_ids": ["42"],
            "quarantine_sinhala_hybrid_in_pilot": True,
            "require_server_consent": True,
        }
        with tempfile.TemporaryDirectory() as tmpdir:
            cfg_file = Path(tmpdir) / "pilot_voice_config.json"
            cfg_file.write_text(json.dumps(pilot_cfg_enabled), encoding="utf-8")

            with patch.object(main, "_PILOT_VOICE_CONFIG_PATH", cfg_file):
                # 1. Forged client headers without server internal key must NEVER activate V3.1 pilot
                r_forged = self.client.post(
                    "/api/ml/analyze-audio",
                    headers={
                        "X-Carevora-Consent-Verified": "true",
                        "X-Carevora-Voice-Pilot": "v3_1_p2",
                        "X-Carevora-Trusted-Voice-Pilot": "v3_1_p2",
                    },
                    data={"resident_id": "42"},
                    files={"file": ("spoof.wav", wav, "audio/wav")},
                )
                self.assertEqual(r_forged.status_code, 200)
                self.assertEqual(r_forged.json()["analysis"]["model_evaluation"]["pipeline_version"], "legacy")

                # 2. Revoked consent header (`false`) blocked on analyze-audio, analyze-audio-json, AND enroll-voice
                for ep, kwargs in [
                    ("/api/ml/analyze-audio", {"files": {"file": ("a.wav", wav, "audio/wav")}}),
                    ("/api/ml/enroll-voice", {"files": {"file": ("e.wav", wav, "audio/wav")}}),
                    ("/api/ml/analyze-audio-json", {"json": {"spoken_text": "hello"}}),
                ]:
                    rev = self.client.post(ep, headers={"X-Carevora-Consent-Verified": "false"}, **kwargs)
                    self.assertEqual(rev.status_code, 403, f"Revoked consent failed for {ep}")

                # 3. Strict consent mode rejects forged consent header lacking trusted internal key
                with patch.dict(os.environ, {"CAREVORA_STRICT_VOICE_CONSENT": "true", "CAREVORA_AI_API_KEY": "secret-srv-key"}):
                    bad_direct = self.client.post(
                        "/api/ml/enroll-voice",
                        headers={"X-Carevora-Consent-Verified": "true", "X-Carevora-Internal-Key": "wrong-key"},
                        files={"file": ("e.wav", wav, "audio/wav")},
                    )
                    self.assertEqual(bad_direct.status_code, 401)

                    trusted_enroll = self.client.post(
                        "/api/ml/enroll-voice",
                        headers={
                            "X-Carevora-Internal-Key": "secret-srv-key",
                            "X-Carevora-Consent-Verified": "true",
                            "X-Carevora-Trusted-Voice-Pilot": "v3_1_p2",
                        },
                        data={"resident_id": "42"},
                        files={"file": ("e.wav", wav, "audio/wav")},
                    )
                    self.assertEqual(trusted_enroll.status_code, 200)
                    self.assertTrue(trusted_enroll.json()["enrolled"])

                    trusted_analyze = self.client.post(
                        "/api/ml/analyze-audio",
                        headers={
                            "X-Carevora-Internal-Key": "secret-srv-key",
                            "X-Carevora-Consent-Verified": "true",
                            "X-Carevora-Trusted-Voice-Pilot": "v3_1_p2",
                        },
                        data={"resident_id": "42"},
                        files={"file": ("s.wav", wav, "audio/wav")},
                    )
                    self.assertEqual(trusted_analyze.status_code, 200)
                    self.assertEqual(trusted_analyze.json()["analysis"]["model_evaluation"]["pipeline_version"], "v3_1_p2")

    def test_08_concurrent_request_contextvar_isolation(self):
        wav = _synth_speech_wave(amp=0.22)

        def _worker(idx: int):
            pipe = "v3_1_p2" if (idx % 2 == 0) else "legacy"
            with audio_analyzer.use_voice_pipeline_override(pipeline=pipe, quarantine_sinhala=(pipe == "v3_1_p2")):
                res = audio_analyzer.analyze_vocal_affect(audio_bytes=wav)
                return pipe, res["model_evaluation"]["pipeline_version"]

        with concurrent.futures.ThreadPoolExecutor(max_workers=8) as pool:
            results = list(pool.map(_worker, range(24)))

        for expected_pipe, observed_pipe in results:
            self.assertEqual(observed_pipe, expected_pipe)

    def test_09_protected_model_sha256_integrity_unchanged(self):
        expected = {
            os.path.join(AI_DIR, "models", "carevora_vocal_model.joblib"): "5DE3753C81F247858B1A4250A20FAF8CB19BF747A8682449AF66D0A22659B5BD",
            os.path.join(AI_DIR, "models", "carevora_vocal_ravdess_model.joblib"): "5CFCE6932ECEF4D3866FCA4D5BA0A4A5AAEC83F72C6371679B5BB9DE44A4BB79",
            os.path.join(AI_DIR, "models", "carevora_vocal_sinhala_model.joblib"): "DA77FD7B2A05710B4E668E0D15C48E49E5E046DEDA9188FE3773AEBD2D457CEA",
        }
        for path, digest in expected.items():
            self.assertTrue(os.path.exists(path), f"Missing protected model: {path}")
            h = hashlib.sha256(Path(path).read_bytes()).hexdigest().upper()
            self.assertEqual(h, digest, f"SHA-256 mismatch on {path}")


if __name__ == "__main__":
    unittest.main()
