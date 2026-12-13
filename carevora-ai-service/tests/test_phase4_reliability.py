import json
import os
import sys
import tempfile
import unittest

import numpy as np

current_dir = os.path.dirname(os.path.abspath(__file__))
parent_dir = os.path.dirname(current_dir)
if parent_dir not in sys.path:
    sys.path.insert(0, parent_dir)

import evaluate_ralpa_methodology as phase3_eval
import run_multiseed_ralpa_evaluation as ms_eval
import retrain_ralpa_pipeline as retrain_mod


class TestPhase4Reliability(unittest.TestCase):
    def test_01_summarize_series_and_ci_bounds(self):
        vals = [80.0, 82.0, 84.0, 86.0, 88.0]
        s = ms_eval.summarize_series(vals)
        self.assertEqual(s["n_seeds"], 5)
        self.assertAlmostEqual(s["mean"], 84.0, places=4)
        self.assertGreater(s["std"], 0.0)
        self.assertLess(s["ci_95_low"], s["mean"])
        self.assertGreater(s["ci_95_high"], s["mean"])

    def test_02_paired_statistical_comparison_detects_improvement(self):
        ralpa = [85.0, 86.0, 87.0, 88.0, 84.0, 89.0]
        base = [70.0, 72.0, 71.0, 73.0, 69.0, 74.0]
        comp = ms_eval.paired_comparison(ralpa, base, higher_is_better=True)
        self.assertTrue(comp["direction_favors_ralpa"])
        self.assertTrue(comp["statistically_significant_alpha_0_05"])
        self.assertGreater(comp["mean_diff_ralpa_minus_baseline"], 10.0)
        self.assertGreater(comp["cohens_dz"], 2.0)
        self.assertLess(comp["paired_t_p_value"], 0.001)

    def test_03_multiseed_json_artifact_exists_and_is_transparent(self):
        json_path = os.path.join(parent_dir, "models", "MULTI_SEED_EXPERIMENT_RESULTS.json")
        self.assertTrue(os.path.exists(json_path), "MULTI_SEED_EXPERIMENT_RESULTS.json must exist")
        with open(json_path, "r", encoding="utf-8") as f:
            data = json.load(f)

        self.assertEqual(data["schema_version"], "phase4_multiseed_v1")
        ds = data["dataset_transparency"]
        self.assertTrue(ds["is_synthetic"])
        self.assertEqual(ds["real_data_samples"], 0)
        self.assertEqual(ds["n_seeds"], 10)
        self.assertEqual(ds["empirical_clinical_validation_status"], "PENDING_REAL_DATA_COLLECTION")

        for family in ["logistic_regression", "lightgbm"]:
            self.assertEqual(len(data["comparative_benchmark_multiseed"][family]), 4)
            self.assertEqual(len(data["paired_statistical_tests"][family]), 3)
            self.assertEqual(len(data["ablation_study_multiseed"][family]), 4)

        self.assertTrue(data["deployed_ralpa_149f_multiseed"]["available"])

    def test_04_retrain_and_recalibrate_pipeline_runs_cleanly_without_touching_prod(self):
        _, eval_df, _ = phase3_eval.generate_longitudinal_cohort(n_residents=60, n_visits=8, seed=42)
        feature_cols = [
            c for c in eval_df.columns
            if c not in {"resident_id", "regime", "next_risk_0_100", "next_delta_vs_base", "future_high_risk", "trajectory_label"}
            and np.issubdtype(eval_df[c].dtype, np.number)
        ]
        with tempfile.TemporaryDirectory() as tmpdir:
            summary = retrain_mod.train_and_recalibrate_ralpa(
                eval_df=eval_df,
                feature_cols=feature_cols,
                data_origin="SYNTHETIC_UNIT_TEST",
                seed=42,
                output_dir=tmpdir,
            )
            self.assertTrue(0.20 <= summary["tuned_threshold_from_validation"] <= 0.80)
            self.assertIn("brier_score_calibrated", summary["calibration_diagnostics_test"])
            self.assertIn("binary_roc_auc", summary["held_out_test_metrics"])
            self.assertTrue(os.path.exists(os.path.join(tmpdir, "candidate_high_risk_model.joblib")))
            self.assertTrue(os.path.exists(os.path.join(tmpdir, "candidate_trajectory_model.joblib")))
            self.assertTrue(os.path.exists(os.path.join(tmpdir, "candidate_retrain_manifest.json")))

    def test_05_fastapi_rejects_unauthorized_requests_when_internal_key_configured(self):
        from fastapi.testclient import TestClient
        from main import app

        prev = os.environ.get("CAREVORA_AI_API_KEY")
        try:
            os.environ["CAREVORA_AI_API_KEY"] = "phase4c-test-internal-secret"
            client = TestClient(app)

            # Missing key -> 401
            r_missing = client.get("/api/ml/ralpa-evaluation")
            self.assertEqual(r_missing.status_code, 401)

            # Wrong key -> 401
            r_wrong = client.get("/api/ml/ralpa-evaluation", headers={"X-Carevora-Internal-Key": "wrong-key"})
            self.assertEqual(r_wrong.status_code, 401)

            # Valid key -> 200
            r_ok = client.get("/api/ml/ralpa-evaluation", headers={"X-Carevora-Internal-Key": "phase4c-test-internal-secret"})
            self.assertEqual(r_ok.status_code, 200)
        finally:
            if prev is None:
                os.environ.pop("CAREVORA_AI_API_KEY", None)
            else:
                os.environ["CAREVORA_AI_API_KEY"] = prev

    def test_06_fastapi_strict_opt_in_consent_enforcement(self):
        import io
        from PIL import Image
        from fastapi.testclient import TestClient
        from main import app

        img_buf = io.BytesIO()
        Image.new("RGB", (32, 32), color=(150, 150, 150)).save(img_buf, format="JPEG")
        img_bytes = img_buf.getvalue()

        client = TestClient(app)

        # 1. Explicit consent_verified=false must ALWAYS be blocked with 403
        r_ralpa_false = client.post(
            "/api/ml/predict-ralpa",
            json={"resident_id": 1, "questionnaire_score": 80.0, "consent_verified": False},
        )
        self.assertEqual(r_ralpa_false.status_code, 403)

        r_photo_false = client.post(
            "/api/ml/analyze-photo",
            files={"file": ("face.jpg", img_bytes, "image/jpeg")},
            headers={"X-Carevora-Consent-Verified": "false"},
        )
        self.assertEqual(r_photo_false.status_code, 403)

        # 2. With CAREVORA_STRICT_CONSENT=true, missing consent header -> 403; true header -> 200
        prev_strict = os.environ.get("CAREVORA_STRICT_CONSENT")
        try:
            os.environ["CAREVORA_STRICT_CONSENT"] = "true"
            r_missing = client.post(
                "/api/ml/predict-ralpa",
                json={"resident_id": 1, "questionnaire_score": 80.0},
            )
            self.assertEqual(r_missing.status_code, 403)

            r_ok = client.post(
                "/api/ml/predict-ralpa",
                json={"resident_id": 1, "questionnaire_score": 80.0, "consent_verified": True},
                headers={"X-Carevora-Consent-Verified": "true"},
            )
            self.assertEqual(r_ok.status_code, 200)
        finally:
            if prev_strict is None:
                os.environ.pop("CAREVORA_STRICT_CONSENT", None)
            else:
                os.environ["CAREVORA_STRICT_CONSENT"] = prev_strict


if __name__ == "__main__":
    unittest.main()
