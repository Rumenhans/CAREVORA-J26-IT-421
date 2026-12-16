import json
import os
import sys
import tempfile
import unittest
from pathlib import Path

os.environ.setdefault("OPENBLAS_NUM_THREADS", "1")
os.environ.setdefault("OMP_NUM_THREADS", "1")

MODULE_PARENT = Path(__file__).resolve().parents[2]
REPO_ROOT = MODULE_PARENT.parent
if str(MODULE_PARENT) not in sys.path:
    sys.path.insert(0, str(MODULE_PARENT))

from experimental_temporal_smoothing.phase3_2_validation_harness import (
    ALLOWED_HUMAN_LABELS,
    FROZEN_EXPERIMENTAL_ARMS,
    compute_cohens_kappa,
    evaluate_phase3_2_manifest,
    participant_cluster_bootstrap_ci,
    validate_manifest_and_ethics_gates,
)


class TestPhase32ValidationHarness(unittest.TestCase):
    def test_01_repo_manifest_reports_pending_without_fabrication(self):
        with tempfile.TemporaryDirectory() as td:
            res = evaluate_phase3_2_manifest(
                manifest_path=REPO_ROOT / "phase3_2_dataset_manifest.json",
                results_out_path=Path(td) / "r.json",
                chart_out_path=Path(td) / "c.png",
            )
            self.assertEqual(res["study_status"], "PENDING_ETHICS_AND_DATA_COLLECTION")
            self.assertEqual(res["real_consented_participants_enrolled"], 0)
            self.assertEqual(res["real_consented_sessions_collected"], 0)
            self.assertFalse(res["synthetic_substitution_used"])
            self.assertFalse(res["production_deployment_authorized"])
            self.assertEqual(res["global_default_detector"], "haar")
            self.assertIsNone(res["measured_results"])

    def test_02_frozen_arms_enforce_reset_on_no_face_and_expected_params(self):
        self.assertEqual(len(FROZEN_EXPERIMENTAL_ARMS), 4)
        for arm_id, cfg in FROZEN_EXPERIMENTAL_ARMS.items():
            self.assertTrue(cfg.reset_on_no_face, f"{arm_id} must reset on no_face")
        self.assertEqual(FROZEN_EXPERIMENTAL_ARMS["arm_1_raw_baseline"].mode, "raw")
        self.assertEqual(FROZEN_EXPERIMENTAL_ARMS["arm_2_ema_only_050"].alpha, 0.50)
        self.assertEqual(FROZEN_EXPERIMENTAL_ARMS["arm_2_ema_only_050"].hysteresis_margin, 0.00)
        self.assertEqual(FROZEN_EXPERIMENTAL_ARMS["arm_3_balanced_ema_hyst_060_005"].alpha, 0.60)
        self.assertEqual(FROZEN_EXPERIMENTAL_ARMS["arm_3_balanced_ema_hyst_060_005"].hysteresis_margin, 0.05)
        self.assertEqual(FROZEN_EXPERIMENTAL_ARMS["arm_4_low_lag_ema_hyst_080_008"].alpha, 0.80)
        self.assertEqual(FROZEN_EXPERIMENTAL_ARMS["arm_4_low_lag_ema_hyst_080_008"].hysteresis_margin, 0.08)

    def test_03_gate_rejects_withdrawn_consent_and_participant_split_leakage(self):
        bad_withdrawn = {
            "ethics_and_governance": {"irb_erc_approved": True, "irb_protocol_id": "IRB-2026-01"},
            "participants": [{"pseudonymous_participant_id": "P1", "consent_verified": True, "consent_withdrawn": True, "assigned_split": "val"}],
            "sessions": [{"session_id": "S1", "pseudonymous_participant_id": "P1", "split": "val"}],
        }
        with self.assertRaises(ValueError):
            validate_manifest_and_ethics_gates(bad_withdrawn)

        bad_leakage = {
            "ethics_and_governance": {"irb_erc_approved": True, "irb_protocol_id": "IRB-2026-01"},
            "participants": [{"pseudonymous_participant_id": "P1", "consent_verified": True, "consent_withdrawn": False, "assigned_split": "val"}],
            "sessions": [{"session_id": "S2", "pseudonymous_participant_id": "P1", "split": "locked_test"}],
        }
        with self.assertRaises(ValueError):
            validate_manifest_and_ethics_gates(bad_leakage)

    def test_04_participant_cluster_bootstrap_and_cohens_kappa(self):
        # Temporal frames clustered within 4 participants
        clustered = {
            "P1": [0.9, 0.9, 0.9],
            "P2": [0.7, 0.7, 0.7],
            "P3": [0.8, 0.8, 0.8],
            "P4": [0.6, 0.6, 0.6],
        }
        stats = participant_cluster_bootstrap_ci(clustered, n_resamples=500, seed=42)
        self.assertEqual(stats["n_participants"], 4)
        self.assertEqual(stats["n_observations"], 12)
        self.assertAlmostEqual(stats["mean"], 0.75, places=4)
        self.assertLessEqual(stats["ci95"][0], stats["mean"])
        self.assertGreaterEqual(stats["ci95"][1], stats["mean"])

        kappa = compute_cohens_kappa(
            ["happy", "sad", "uncertain", "calm", "happy"],
            ["happy", "sad", "uncertain", "calm", "calm"],
        )
        self.assertIsNotNone(kappa)
        self.assertGreater(kappa, 0.6)
        self.assertIn("uncertain", ALLOWED_HUMAN_LABELS)
        self.assertIn("ambiguous", ALLOWED_HUMAN_LABELS)


if __name__ == "__main__":
    unittest.main()
