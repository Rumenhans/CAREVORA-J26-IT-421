"""
CAREVORA Phase V5 — Comprehensive Unit & Governance Test Suite
===============================================================
Tests all 7 implemented Phase V5 research modules without touching production files,
without downloading large pretrained models, and without training on ineligible data.
Exports machine-readable test summary to `outputs/phase_v5_unit_test_results.json`.
"""

from __future__ import annotations

import io
import json
import os
import sys
import unittest
import wave
from datetime import datetime, timezone
from pathlib import Path

os.environ.setdefault("OPENBLAS_NUM_THREADS", "1")
os.environ.setdefault("MKL_NUM_THREADS", "1")
os.environ.setdefault("OMP_NUM_THREADS", "1")

import numpy as np
import torch

TESTS_DIR = Path(__file__).resolve().parent
V5_DIR = TESTS_DIR.parent
OUTPUTS_DIR = V5_DIR / "outputs"
OUTPUTS_DIR.mkdir(parents=True, exist_ok=True)

if str(V5_DIR) not in sys.path:
    sys.path.insert(0, str(V5_DIR))

from src.acoustic_feature_extractor_v5 import (
    AcousticFeatureExtractorV5,
    FRAME_TEMPORAL_DIM,
    SR_TARGET,
    UTTERANCE_FEATURE_NAMES,
)
from src.dataset_eligibility_v5 import (
    UtteranceMetadataRecord,
    V5EligibilityRequirements,
    assert_zero_leakage,
    audit_dataset_eligibility_v5,
    compute_krippendorff_alpha,
    create_speaker_independent_splits,
)
from src.emotion_classifier_v5 import (
    EmotionClassifierV5,
    UntrainedModelError,
    V5ResearchGovernanceContext,
    assert_training_allowed,
)
from src.evaluation_engine_v5 import (
    V5_EXPERIMENTS_E1_TO_E7,
    benchmark_cpu_latency_and_memory,
    evaluate_predictions_v5,
    run_gated_v5_training_pipeline_preflight,
)
from src.hybrid_fusion_model_v5 import (
    AgeAdaptiveHybridAttentionV5,
    EncoderBiLSTMHeadV5,
    EncoderMLPHeadV5,
    HybridFusionV5Config,
    LateAcousticFusionV5,
    count_model_parameters,
)
from src.uncertainty_and_ood_v5 import (
    ReliabilityGateConfig,
    RepresentationMahalanobisOOD,
    V5_EMOTION_CLASSES,
    apply_temperature_probs,
    compute_ece_mce,
    compute_ood_false_acceptance_rate,
    decide_single_prediction_v5,
    fit_temperature_val_only,
)
from src.wavlm_encoder_v5 import (
    BACKBONE_REGISTRY,
    DownloadApprovalRequiredError,
    EncoderAdapterConfig,
    FrozenSpeechEncoderAdapter,
    inspect_backbone_availability,
)


def _make_speech_like_signal(duration_sec: float = 2.5, sr: int = 16000, amp: float = 0.06, f0: float = 170.0) -> np.ndarray:
    t = np.arange(int(duration_sec * sr), dtype=np.float64) / float(sr)
    syllable_env = 0.55 * (1.0 + np.sin(2.0 * np.pi * 2.8 * t)) * ((t > 0.25) & (t < duration_sec - 0.25))
    sig = syllable_env * (
        amp * np.sin(2.0 * np.pi * f0 * t)
        + 0.55 * amp * np.sin(2.0 * np.pi * 2.0 * f0 * t)
        + 0.30 * amp * np.sin(2.0 * np.pi * 3.0 * f0 * t)
    )
    rng = np.random.default_rng(123)
    return sig + rng.normal(0.0, amp * 0.03, size=t.size)


def _encode_pcm16_wav(samples: np.ndarray, sr: int = 16000) -> bytes:
    buf = io.BytesIO()
    with wave.open(buf, "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(sr)
        pcm = np.clip(np.round(samples * 32767.0), -32768, 32767).astype("<i2")
        wf.writeframes(pcm.tobytes())
    return buf.getvalue()


class TestPhaseV5Modules(unittest.TestCase):
    def test_01_backbone_registry_and_download_approval_guard(self) -> None:
        self.assertEqual(set(BACKBONE_REGISTRY.keys()), {"wavlm_base_plus", "hubert_base", "xls_r_300m"})
        for key in BACKBONE_REGISTRY:
            info = inspect_backbone_availability(key)
            self.assertIn("locally_cached", info)
            self.assertIn("available_ram_gb", info)
            self.assertIn("disk_free_gb", info)
            adapter = FrozenSpeechEncoderAdapter(EncoderAdapterConfig(backbone_key=key, allow_remote_download=False))
            self.assertFalse(adapter.weights_loaded)
            if not info["locally_cached"]:
                with self.assertRaises(DownloadApprovalRequiredError):
                    adapter.load_weights()
            # Forward without loaded weights must refuse
            with self.assertRaises(RuntimeError):
                adapter(torch.zeros(1, 16000))
            # Contract stub works offline & clearly marks itself synthetic/untrained
            stub, lens, meta = adapter.make_contract_test_stub_output(batch_size=2, n_frames=50)
            self.assertEqual(tuple(stub.shape), (2, 50, adapter.spec.hidden_size))
            self.assertEqual(tuple(lens.shape), (2,))
            self.assertTrue(meta["stub_untrained"])

    def test_02_acoustic_extractor_84d_and_50hz_sequence_plus_qc(self) -> None:
        ext = AcousticFeatureExtractorV5()
        self.assertEqual(len(UTTERANCE_FEATURE_NAMES), 84)

        # Valid 2.5s voiced speech at 16 kHz and 48 kHz WAV
        sig16 = _make_speech_like_signal(2.5, sr=16000, amp=0.06, f0=175.0)
        res = ext.extract_from_waveform(sig16, sample_rate=16000)
        self.assertTrue(res.usable_audio)
        self.assertEqual(res.qc_status, "ok")
        assert res.utterance_vector is not None and res.temporal_sequence is not None
        self.assertEqual(res.utterance_vector.shape, (84,))
        self.assertEqual(res.temporal_sequence.shape[1], FRAME_TEMPORAL_DIM)
        self.assertTrue(np.all(np.isfinite(res.utterance_vector)))
        self.assertTrue(np.all(np.isfinite(res.temporal_sequence)))
        # Verify HNR & F0 extracted sensibly on clean harmonic voice
        self.assertGreater(res.qc_metrics["hnr_mean_db"], 3.0)
        self.assertGreater(res.qc_metrics["f0_median_hz"], 100.0)

        # WAV bytes path
        wav_b = _encode_pcm16_wav(sig16, sr=16000)
        res_wav = ext.extract_from_wav_bytes(wav_b)
        self.assertTrue(res_wav.usable_audio)

        # Quiet speech (-18 dB equivalent) must still be preserved (no harsh RMS rejection)
        quiet_sig = _make_speech_like_signal(2.5, sr=16000, amp=0.006, f0=165.0)
        res_q = ext.extract_from_waveform(quiet_sig, sample_rate=16000)
        self.assertTrue(res_q.usable_audio)

        # Invalid audio (<0.45s or corrupt WAV) -> INVALID_AUDIO
        short_res = ext.extract_from_waveform(np.zeros(3200, dtype=np.float64), sample_rate=16000)
        self.assertFalse(short_res.usable_audio)
        self.assertEqual(short_res.qc_status, "invalid_audio")
        corrupt_res = ext.extract_from_wav_bytes(b"NOT_A_WAV")
        self.assertEqual(corrupt_res.qc_status, "invalid_audio")

        # Silence & pure broadband white noise -> NO_SPEECH
        sil_res = ext.extract_from_waveform(np.zeros(SR_TARGET * 2, dtype=np.float64), sample_rate=16000)
        self.assertEqual(sil_res.qc_status, "no_speech")
        rng = np.random.default_rng(7)
        noise_res = ext.extract_from_waveform(rng.normal(0.0, 0.05, size=SR_TARGET * 2), sample_rate=16000)
        self.assertEqual(noise_res.qc_status, "no_speech")

    def test_03_hybrid_fusion_architectures_e2_to_e5_contracts_and_gradients(self) -> None:
        torch.manual_seed(42)
        bsz, t_frames = 3, 60
        ssl_seq = torch.randn(bsz, t_frames, 768)
        ssl_lens = torch.tensor([60, 45, 30], dtype=torch.long)
        ac_seq = torch.randn(bsz, t_frames, 32)
        ac_utt = torch.randn(bsz, 84)
        age_ids = torch.tensor([0, 1, 3], dtype=torch.long)
        targets = torch.tensor([0, 1, 4], dtype=torch.long)

        # E2, E3, E4, E5 forward contracts & explicit untrained marker
        models = [
            EncoderMLPHeadV5(ssl_dim=768),
            EncoderBiLSTMHeadV5(ssl_dim=768),
            LateAcousticFusionV5(ssl_dim=768),
            AgeAdaptiveHybridAttentionV5(HybridFusionV5Config(ssl_dim=768)),
        ]
        for mdl in models:
            self.assertFalse(mdl.is_trained)
            self.assertEqual(mdl.IMPLEMENTATION_STATUS, "ARCHITECTURE_HYPOTHESIS_UNTRAINED")
            pc = count_model_parameters(mdl)
            self.assertGreater(pc["total_params"], 10_000)

            out = mdl(
                ssl_seq=ssl_seq,
                ssl_lengths=ssl_lens,
                acoustic_seq=ac_seq,
                acoustic_utt=ac_utt,
                age_band_ids=age_ids,
            )
            self.assertEqual(tuple(out["logits"].shape), (bsz, 5))
            self.assertEqual(tuple(out["representation"].shape), (bsz, 128))
            loss = torch.nn.functional.cross_entropy(out["logits"], targets)
            loss.backward()
            has_grad = any(p.grad is not None and torch.isfinite(p.grad).all() for p in mdl.parameters())
            self.assertTrue(has_grad)

    def test_04_uncertainty_temperature_scaling_and_mahalanobis_ood(self) -> None:
        rng = np.random.default_rng(42)
        # Overconfident synthetic logits on 5 classes -> temperature T > 1 should improve calibration
        y_idx = np.tile(np.arange(5), 40)
        y_lbl = [V5_EMOTION_CLASSES[i] for i in y_idx]
        logits = rng.normal(0.0, 1.8, size=(len(y_idx), 5))
        logits[np.arange(len(y_idx)), y_idx] += 2.6
        raw_probs = np.exp(logits - logits.max(axis=1, keepdims=True))
        raw_probs /= raw_probs.sum(axis=1, keepdims=True)
        t_opt = fit_temperature_val_only(logits, y_lbl, is_logits=True)
        cal_probs = apply_temperature_probs(raw_probs, t_opt)
        ece_before = compute_ece_mce(raw_probs, y_lbl)["ece"]
        ece_after = compute_ece_mce(cal_probs, y_lbl)["ece"]
        self.assertGreater(t_opt, 0.25)
        self.assertLessEqual(ece_after, ece_before + 0.02)

        # Representation-based OOD detection: Gaussian in-domain clusters vs shifted OOD
        X_tr = np.vstack([rng.normal(loc=i * 0.4, scale=0.8, size=(40, 64)) for i in range(5)])
        y_tr = [V5_EMOTION_CLASSES[i] for i in range(5) for _ in range(40)]
        X_val = np.vstack([rng.normal(loc=i * 0.4, scale=0.8, size=(12, 64)) for i in range(5)])
        X_ood = rng.normal(loc=8.0, scale=1.5, size=(50, 64))

        ood = RepresentationMahalanobisOOD(n_components=16, reg_eps=0.05).fit_train_only(X_tr, y_tr)
        ood.calibrate_thresholds_val_only(X_val, percentile=99.0, margin_multiplier=1.10)
        flags_id, _, _ = ood.predict_ood_flags(X_val)
        flags_ood, _, _ = ood.predict_ood_flags(X_ood)
        ood_metrics = compute_ood_false_acceptance_rate(flags_ood, flags_id)
        self.assertEqual(ood_metrics["ood_false_acceptance_rate"], 0.0)
        self.assertLessEqual(ood_metrics["in_domain_false_ood_rate"], 0.05)

        # 5-way decision hierarchy: OOD > UNCERTAIN (low conf/margin/entropy) > 5-class label
        dec_ood = decide_single_prediction_v5(
            calibrated_probs=np.array([0.85, 0.05, 0.04, 0.03, 0.03]),
            ood_mahal=ood.mahal_threshold + 2.0,
            ood_recon=0.2,
            mahal_threshold=ood.mahal_threshold,
            recon_threshold=ood.recon_threshold,
        )
        self.assertEqual(dec_ood.final_label, "OUT_OF_DOMAIN")

        dec_unc = decide_single_prediction_v5(
            calibrated_probs=np.array([0.36, 0.31, 0.12, 0.11, 0.10]),
            ood_mahal=1.0,
            ood_recon=0.2,
            mahal_threshold=10.0,
            recon_threshold=2.0,
            gate_cfg=ReliabilityGateConfig(min_confidence=0.52, min_margin=0.12, max_norm_entropy=0.78),
        )
        self.assertEqual(dec_unc.final_label, "UNCERTAIN")

        dec_ok = decide_single_prediction_v5(
            calibrated_probs=np.array([0.05, 0.78, 0.05, 0.07, 0.05]),
            ood_mahal=1.0,
            ood_recon=0.2,
            mahal_threshold=10.0,
            recon_threshold=2.0,
        )
        self.assertEqual(dec_ok.final_label, "SAD")
        self.assertEqual(dec_ok.status, "ok")

    def test_05_krippendorff_alpha_3_annotators_and_missing_ratings(self) -> None:
        # Perfect 3-annotator agreement across all 5 classes + UNCERTAIN
        labels = ["HAPPY", "SAD", "ANGRY", "FEAR", "CALM", "UNCERTAIN"] * 4
        perfect = [labels, labels, labels]
        res_perf = compute_krippendorff_alpha(perfect)
        self.assertEqual(res_perf["alpha"], 1.0)
        self.assertTrue(res_perf["meets_v5_target_0_800"])

        # High realistic agreement with occasional missing ratings (None) -> alpha >= 0.80
        r1 = list(labels)
        r2 = list(labels)
        r3 = list(labels)
        r2[0] = "CALM"
        r3[5] = None
        r3[11] = "SAD"
        res_hi = compute_krippendorff_alpha([r1, r2, r3])
        self.assertGreaterEqual(res_hi["alpha"], 0.80)
        self.assertTrue(res_hi["meets_v5_minimum_0_667"])

        # Poor/random disagreement -> fails < 0.667 gate
        bad = [
            ["HAPPY", "SAD", "ANGRY", "FEAR", "CALM", "HAPPY", "SAD", "ANGRY", "FEAR", "CALM"],
            ["SAD", "ANGRY", "FEAR", "CALM", "HAPPY", "FEAR", "CALM", "HAPPY", "SAD", "ANGRY"],
            ["ANGRY", "FEAR", "CALM", "HAPPY", "SAD", "SAD", "ANGRY", "FEAR", "CALM", "HAPPY"],
        ]
        res_bad = compute_krippendorff_alpha(bad)
        self.assertLess(res_bad["alpha"], 0.2)
        self.assertFalse(res_bad["meets_v5_minimum_0_667"])

    def test_06_dataset_eligibility_neu_vs_calm_quarantine_and_zero_leakage(self) -> None:
        # 1. Empty corpus -> INSUFFICIENT_DATA
        empty_rep = audit_dataset_eligibility_v5([], dataset_name="empty_elderly")
        self.assertFalse(empty_rep["eligible_for_training_and_validation"])
        self.assertEqual(empty_rep["decision"], "INSUFFICIENT_DATA_FOR_SINHALA_ELDERLY_VALIDATION")

        # 2. Construct a valid synthetic metadata mock (25 elderly speakers x 15 clips = 375 clips)
        valid_recs = []
        for s in range(25):
            for k in range(15):
                lbl = V5_EMOTION_CLASSES[k % 5]
                valid_recs.append(
                    UtteranceMetadataRecord(
                        clip_id=f"c_{s:02d}_{k:02d}",
                        speaker_id=f"SIN_ELDER_{s:03d}",
                        session_id=f"SES_{s:02d}_01",
                        audio_sha256=f"sha_{s:02d}_{k:02d}",
                        language="si-LK",
                        speaker_age_years=65 + (s % 22),
                        is_synthetic=False,
                        erc_protocol_id="ERC-MOCK-TEST-001",
                        consent_verified=True,
                        verbal_assent_verified=True,
                        vocal_expression_label=lbl,
                        self_reported_state=lbl,
                        annotator_ratings=(lbl, lbl, lbl),
                        audio_qc_passed=True,
                    )
                )
        pass_rep = audit_dataset_eligibility_v5(valid_recs, dataset_name="mock_valid_elderly_metadata")
        self.assertTrue(pass_rep["eligible_for_training_and_validation"])

        # 3. Injecting raw NEU label MUST FAIL (NEVER auto-treat NEU as CALM!)
        neu_recs = list(valid_recs)
        neu_recs[0] = UtteranceMetadataRecord(**{**neu_recs[0].__dict__, "vocal_expression_label": "NEU"})
        neu_rep = audit_dataset_eligibility_v5(neu_recs, dataset_name="mock_with_neu_label")
        self.assertFalse(neu_rep["eligible_for_training_and_validation"])
        self.assertTrue(any("NEUTRAL_NOT_DISTINGUISHED_FROM_CALM" in b for b in neu_rep["blockers"]))

        # 4. Zero-leakage speaker-independent splits
        splits = create_speaker_independent_splits(valid_recs, seed=42)
        leak_info = assert_zero_leakage(splits)
        self.assertTrue(leak_info["zero_speaker_overlap"])
        self.assertTrue(leak_info["zero_session_overlap"])
        self.assertTrue(leak_info["zero_audio_sha256_overlap"])

        # Inject speaker leakage -> must raise AssertionError
        bad_splits = {"train": splits["train"] + [splits["locked_test"][0]], "locked_test": splits["locked_test"]}
        with self.assertRaises(AssertionError):
            assert_zero_leakage(bad_splits)

    def test_07_classifier_ethics_guard_untrained_guard_and_training_gate(self) -> None:
        clf = EmotionClassifierV5()
        sig = _make_speech_like_signal(2.0, sr=16000)

        # 1. Refuses real prediction while untrained
        with self.assertRaises(UntrainedModelError):
            clf.predict_waveform(sig, 16000)

        # 2. Explicit contract dry run works cleanly and explicitly labels UNTRAINED_DRY_RUN
        dry = clf.predict_waveform(sig, 16000, dry_run_contract_only=True)
        self.assertEqual(dry["predicted_label"], "UNTRAINED_DRY_RUN")
        self.assertFalse(dry["is_trained_model"])
        self.assertFalse(dry["is_reliable"])
        self.assertTrue(dry["used_untrained_encoder_stub"])

        # 3. Live elderly participant audio blocked without ERC + consent + assent
        bad_ctx = V5ResearchGovernanceContext(
            participant_pseudonym="SIN_ELDER_001",
            is_live_elderly_participant=True,
            consent_verified=True,
            verbal_assent_verified=False,
            erc_protocol_id=None,
        )
        with self.assertRaises(PermissionError):
            clf.predict_waveform(sig, 16000, context=bad_ctx, dry_run_contract_only=True)

        # 4. Non-pseudonymous real name rejected
        with self.assertRaises(ValueError):
            V5ResearchGovernanceContext(participant_pseudonym="Nimal_Perera").validate()

        # 5. Training gate refuses ineligible dataset
        ineligible = audit_dataset_eligibility_v5([], dataset_name="zero_clips")
        with self.assertRaises(PermissionError):
            assert_training_allowed(ineligible)

    def test_08_evaluation_engine_all_section7_metrics_and_production_isolation(self) -> None:
        # Confirm complete E1–E7 experiment registry
        self.assertEqual([e.exp_id for e in V5_EXPERIMENTS_E1_TO_E7], ["E1", "E2", "E3", "E4", "E5", "E6", "E7"])

        # Confirm zero production modules imported
        for forbidden in ("audio_analyzer", "main", "vision_analyzer"):
            self.assertNotIn(forbidden, sys.modules)

        # Test all Section 7 metrics on deterministic synthetic speaker-clustered predictions
        rng = np.random.default_rng(99)
        speakers = [f"SPK_{i // 10:02d}" for i in range(100)]
        y_true = [V5_EMOTION_CLASSES[i % 5] for i in range(100)]
        probs = np.full((100, 5), 0.05, dtype=np.float64)
        final_labels = []
        for i, yt in enumerate(y_true):
            c_idx = V5_EMOTION_CLASSES.index(yt)
            if i % 10 == 0:
                probs[i] = np.array([0.28, 0.25, 0.17, 0.15, 0.15])
                final_labels.append("UNCERTAIN")
            elif i == 99:
                probs[i, c_idx] = 0.80
                final_labels.append("OUT_OF_DOMAIN")
            elif i % 7 == 0:
                wrong_idx = (c_idx + 1) % 5
                probs[i, wrong_idx] = 0.72
                probs[i] /= probs[i].sum()
                final_labels.append(V5_EMOTION_CLASSES[wrong_idx])
            else:
                probs[i, c_idx] = 0.80
                probs[i] /= probs[i].sum()
                final_labels.append(yt)

        res = evaluate_predictions_v5(
            y_true=y_true,
            final_labels=final_labels,
            calibrated_probs=probs,
            speakers=speakers,
            ood_flags_on_true_ood=[True] * 18 + [False] * 2,
            n_boot=200,
        )
        # Denominators explicitly separated: accepted_accuracy > all_submitted_exact_accuracy when abstaining!
        self.assertGreater(res["accepted_accuracy"], res["all_submitted_exact_accuracy"])
        self.assertEqual(len(res["confusion_matrix_5x5_accepted"]), 5)
        self.assertEqual(len(res["confusion_matrix_5x7_all_submitted"][0]), 7)
        self.assertEqual(res["ood_metrics"]["ood_false_acceptance_rate"], 0.1)
        self.assertIn("aurc", res["coverage_risk"])
        self.assertIn("accuracy_ci95", res["speaker_clustered_ci95"])
        self.assertIn("sad_recall_safety_alert", res)
        self.assertIn("fear_recall_safety_alert", res)

        # Preflight halts cleanly on 0 records
        pf = run_gated_v5_training_pipeline_preflight([], dataset_name="none")
        self.assertEqual(pf["pipeline_status"], "HALTED_INELIGIBLE_DATA")
        self.assertFalse(pf["training_executed"])

        # Latency/memory profiler works cleanly
        prof = benchmark_cpu_latency_and_memory(lambda: np.sum(rng.normal(size=1000)), n_warmup=1, n_runs=3, audio_duration_ms=2000.0)
        self.assertEqual(prof["audio_recording_duration_ms"], 2000.0)
        self.assertGreater(prof["peak_rss_mb"], 0.0)


def main() -> None:
    suite = unittest.defaultTestLoader.loadTestsFromTestCase(TestPhaseV5Modules)
    test_names = [t._testMethodName for t in suite]
    runner = unittest.TextTestRunner(verbosity=2)
    result = runner.run(suite)
    summary = {
        "phase_id": "CAREVORA_PHASE_V5_UNIT_TESTS",
        "tests_run": result.testsRun,
        "failures": len(result.failures),
        "errors": len(result.errors),
        "all_passed": result.wasSuccessful(),
        "test_names": test_names,
        "executed_at_utc": datetime.now(timezone.utc).isoformat(),
    }
    (OUTPUTS_DIR / "phase_v5_unit_test_results.json").write_text(json.dumps(summary, indent=2), encoding="utf-8")
    if not result.wasSuccessful():
        raise SystemExit(1)


if __name__ == "__main__":
    main()
