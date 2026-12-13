import json
import os
import sys
import unittest

import numpy as np
from fastapi.testclient import TestClient

current_dir = os.path.dirname(os.path.abspath(__file__))
parent_dir = os.path.dirname(current_dir)
if parent_dir not in sys.path:
    sys.path.insert(0, parent_dir)

import evaluate_ralpa_methodology as eval_mod
from main import app


class TestRALPAPhase3Benchmark(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.full_raw_df, cls.eval_df, cls.raw_meta = eval_mod.generate_longitudinal_cohort(
            n_residents=60, n_visits=8, seed=42
        )
        cls.train_df, cls.val_df, cls.test_df = eval_mod.split_by_resident(
            cls.eval_df, train_ratio=0.60, val_ratio=0.20, seed=42
        )

    def test_01_resident_split_integrity_and_zero_leakage(self):
        train_rids = set(self.train_df["resident_id"].unique())
        val_rids = set(self.val_df["resident_id"].unique())
        test_rids = set(self.test_df["resident_id"].unique())

        self.assertGreater(len(train_rids), 0)
        self.assertGreater(len(val_rids), 0)
        self.assertGreater(len(test_rids), 0)
        self.assertEqual(len(train_rids & val_rids), 0)
        self.assertEqual(len(train_rids & test_rids), 0)
        self.assertEqual(len(val_rids & test_rids), 0)
        self.assertEqual(
            len(train_rids) + len(val_rids) + len(test_rids),
            self.eval_df["resident_id"].nunique(),
        )

    def test_02_causal_features_have_zero_future_leakage(self):
        # Take resident 1 up to visit 4 and verify that mutating visits >= 5 cannot affect visit 4 features
        res1 = self.full_raw_df[self.full_raw_df["resident_id"] == 1].copy().reset_index(drop=True)
        res1_mut = res1.copy()
        res1_mut.loc[res1_mut["visit_month"] >= 5, "true_risk_score_0_100"] = 99.9

        orig_slope = eval_mod._causal_ols_slope(res1["true_risk_score_0_100"])
        mut_slope = eval_mod._causal_ols_slope(res1_mut["true_risk_score_0_100"])

        orig_expmean = res1["true_risk_score_0_100"].expanding().mean().shift(1)
        mut_expmean = res1_mut["true_risk_score_0_100"].expanding().mean().shift(1)

        # Visit index 3 corresponds to visit_month == 4
        self.assertAlmostEqual(float(orig_slope.iloc[3]), float(mut_slope.iloc[3]), places=8)
        self.assertAlmostEqual(float(orig_expmean.iloc[3]), float(mut_expmean.iloc[3]), places=8)

    def test_03_population_features_fit_only_on_train_split(self):
        tr1, va1, te1, pop_cols = eval_mod.add_population_level_features(
            self.train_df, self.val_df, self.test_df
        )
        test_mut = self.test_df.copy()
        test_mut["true_risk_score_0_100"] = 99.0
        _, _, te2, _ = eval_mod.add_population_level_features(
            self.train_df, self.val_df, test_mut
        )
        self.assertTrue(len(pop_cols) >= 8)
        # Population curve means/stds on test rows must be identical (fitted strictly on train_df)
        np.testing.assert_allclose(
            te1["pop_visit_risk_mean"].to_numpy(),
            te2["pop_visit_risk_mean"].to_numpy(),
            atol=1e-8,
        )
        np.testing.assert_allclose(
            te1["pop_visit_risk_std"].to_numpy(),
            te2["pop_visit_risk_std"].to_numpy(),
            atol=1e-8,
        )

    def test_04_metric_calculation_and_confusion_matrix_consistency(self):
        y_true_bin = np.array([0, 0, 1, 1, 1, 0])
        y_pred_bin = np.array([0, 1, 1, 1, 0, 0])
        y_prob_bin = np.array([0.1, 0.6, 0.9, 0.8, 0.4, 0.2])

        y_true_traj = np.array(["deteriorating", "deteriorating", "improving", "improving", "stable", "stable"])
        y_pred_traj = np.array(["deteriorating", "stable", "improving", "improving", "stable", "deteriorating"])
        y_prob_traj = np.array([
            [0.8, 0.1, 0.1],
            [0.3, 0.2, 0.5],
            [0.1, 0.8, 0.1],
            [0.1, 0.7, 0.2],
            [0.1, 0.1, 0.8],
            [0.6, 0.1, 0.3],
        ])
        y_true_reg = np.array([20.0, 30.0, 60.0, 70.0, 50.0, 25.0])
        y_pred_reg = np.array([22.0, 28.0, 58.0, 72.0, 50.0, 27.0])

        rep = eval_mod._compute_classification_report_dict(
            y_true_bin=y_true_bin,
            y_pred_bin=y_pred_bin,
            y_prob_bin=y_prob_bin,
            y_true_traj=y_true_traj,
            y_pred_traj=y_pred_traj,
            y_prob_traj=y_prob_traj,
            traj_classes=eval_mod.TRAJECTORY_LABELS,
            y_true_reg=y_true_reg,
            y_pred_reg=y_pred_reg,
        )

        bin_cm = np.array(rep["binary_high_risk"]["confusion_matrix"]["matrix"])
        self.assertEqual(bin_cm.shape, (2, 2))
        self.assertEqual(int(bin_cm.sum()), len(y_true_bin))
        self.assertEqual(rep["binary_high_risk"]["accuracy"], round(4 / 6 * 100.0, 2))
        self.assertAlmostEqual(rep["risk_forecasting"]["mae"], 1.667, places=3)

        traj_cm = np.array(rep["trajectory_3class"]["confusion_matrix"]["matrix"])
        self.assertEqual(traj_cm.shape, (3, 3))
        self.assertEqual(int(traj_cm.sum()), len(y_true_traj))
        for i, lbl in enumerate(eval_mod.TRAJECTORY_LABELS):
            self.assertEqual(int(traj_cm[i].sum()), rep["trajectory_3class"]["per_class"][lbl]["support"])

    def test_05_saved_evaluation_json_completeness_and_transparency(self):
        json_path = os.path.join(parent_dir, "models", "ralpa_evaluation_results.json")
        self.assertTrue(os.path.exists(json_path), "ralpa_evaluation_results.json must exist")
        with open(json_path, "r", encoding="utf-8") as f:
            report = json.load(f)

        self.assertEqual(report["schema_version"], "phase3_v1")
        ds = report["dataset_transparency"]
        self.assertTrue(ds["is_synthetic"])
        self.assertEqual(ds["real_data_samples"], 0)
        self.assertEqual(ds["empirical_clinical_validation_status"], "PENDING_REAL_DATA_COLLECTION")
        self.assertTrue(ds["splits"]["resident_overlap_verified_zero"])

        for family in ["logistic_regression", "lightgbm"]:
            models = report["comparative_benchmark"]["by_model_family"][family]
            self.assertEqual(len(models), 4)
            ids = [m["model_id"] for m in models]
            self.assertEqual(
                ids,
                [
                    "model_1_non_personalized",
                    "model_2_population_level",
                    "model_3_current_state",
                    "model_4_ralpa",
                ],
            )
            ablation = report["ablation_study"]["by_model_family"][family]
            self.assertEqual(len(ablation), 4)

        self.assertTrue(report["deployed_ralpa_model_evaluation"]["available"])
        self.assertEqual(report["deployed_ralpa_model_evaluation"]["feature_count"], 149)

    def test_06_fastapi_evaluation_endpoint_loads_verified_json(self):
        client = TestClient(app)
        res = client.get("/api/ml/ralpa-evaluation")
        self.assertEqual(res.status_code, 200)
        body = res.json()
        self.assertTrue(body["success"])
        self.assertIn("comparative_benchmark", body["data"])
        self.assertIn("ablation_study", body["data"])
        self.assertIn("dataset_transparency", body["data"])


if __name__ == "__main__":
    unittest.main()
