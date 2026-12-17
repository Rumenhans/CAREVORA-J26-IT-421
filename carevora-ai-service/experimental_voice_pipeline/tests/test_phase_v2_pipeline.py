import os
import sys
import unittest
import numpy as np

CUR = os.path.dirname(os.path.abspath(__file__))
MOD = os.path.dirname(CUR)
AI = os.path.dirname(MOD)
for p in (AI, MOD):
    if p not in sys.path:
        sys.path.insert(0, p)

import audio_quality_gates as aqg
import dataset_protocol as dp
import resampling_ablation as ra


class TestPhaseV2ExperimentalVoicePipeline(unittest.TestCase):
    def test_01_safety_gates_reject_silence_white_noise_and_hum(self):
        sr = 16000
        rng = np.random.default_rng(123)
        t = np.linspace(0, 2.0, sr * 2, endpoint=False)
        silence = np.zeros(sr * 2)
        white = rng.normal(0.0, 0.025, sr * 2)
        hum = 0.05 * np.sin(2.0 * np.pi * 60.0 * t)
        for qmode in ("Q0_prod_raw_rms", "Q1_vad_snr_adaptive", "Q2_vad_snr_soft_norm"):
            for sig in (silence, white, hum):
                f = aqg.extract_prod_summary(sig, sr) if qmode == "Q0_prod_raw_rms" else aqg.extract_adaptive_summary(sig, sr)
                ok, _ = aqg.check_audio_quality_gate(f, mode=qmode)
                self.assertFalse(ok, f"{qmode} must reject non-speech signal")

    def test_02_adaptive_gate_admits_quiet_high_snr_speech(self):
        sr = 16000
        t = np.linspace(0, 2.4, int(sr * 2.4), endpoint=False)
        env = np.zeros_like(t)
        for st, en in [(0.15, 0.70), (0.85, 1.45), (1.60, 2.25)]:
            m = (t >= st) & (t <= en)
            env[m] = 0.008 * np.sin(np.pi * (t[m] - st) / (en - st)) ** 0.4
        f0 = 155.0 + 18.0 * np.sin(2.0 * np.pi * 1.4 * t)
        phase = 2.0 * np.pi * np.cumsum(f0) / float(sr)
        sig = (0.65 * np.sin(phase) + 0.25 * np.sin(2.0 * phase) + 0.12 * np.sin(3.0 * phase)) * env
        ok_prod, _ = aqg.check_audio_quality_gate(aqg.extract_prod_summary(sig, sr), mode="Q0_prod_raw_rms")
        ok_adap, _ = aqg.check_audio_quality_gate(aqg.extract_adaptive_summary(sig, sr), mode="Q1_vad_snr_adaptive")
        self.assertFalse(ok_prod)
        self.assertTrue(ok_adap)

    def test_03_connected_speech_not_overridden_by_l1_or_l2(self):
        feats = {
            "burst_count": 6,
            "active_burst_rate_hz": 3.5,
            "mean_burst_duration_ms": 130.0,
            "pause_ratio": 0.55,
            "envelope_modulation": 0.52,
            "rms_cv": 0.45,
            "f0_mean_hz": 165.0,
            "f0_jitter": 0.04,
            "f0_slope_hz_per_sec": -4.0,
            "spectral_centroid_mean_hz": 440.0,
            "high_freq_ratio_mean": 0.15,
            "zcr_std": 0.03,
            "spectral_flatness_mean": 0.12,
        }
        hit_l1, _ = aqg.check_laughter_override(feats, mode="L1_strict_staccato")
        hit_l2, _ = aqg.check_laughter_override(feats, mode="L2_ml_priority_no_bypass")
        self.assertFalse(hit_l1)
        self.assertFalse(hit_l2)

    def test_04_worklet_fir_suppresses_aliasing_above_box_average(self):
        res = ra.measure_aliasing_rejection_48k_to_16k()
        box_sfdr = res["legacy_box_average_scriptprocessor"]["inband_to_alias_sfdr_db"]
        fir_sfdr = res["worklet_hamming_fir_63tap"]["inband_to_alias_sfdr_db"]
        self.assertGreater(fir_sfdr, box_sfdr + 20.0)

    def test_05_locked_protocol_has_zero_speaker_overlap(self):
        prot = dp.build_and_save_locked_protocol()
        sp = prot["v2_ravdess_real_human_splits"]
        tr = set(sp["v2_train"]["speaker_ids"])
        dv = set(sp["v2_dev"]["speaker_ids"])
        ev = set(sp["v2_quarantined_eval"]["speaker_ids"])
        self.assertEqual(len(tr & dv), 0)
        self.assertEqual(len(tr & ev), 0)
        self.assertEqual(len(dv & ev), 0)


if __name__ == "__main__":
    unittest.main()
