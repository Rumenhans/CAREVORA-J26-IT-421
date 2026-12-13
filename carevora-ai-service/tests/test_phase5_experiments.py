import json
import os
import sys
import unittest

current_dir = os.path.dirname(os.path.abspath(__file__))
parent_dir = os.path.dirname(current_dir)
if parent_dir not in sys.path:
    sys.path.insert(0, parent_dir)

from ralpa_engine import RALPAEngine


class TestPhase5IEEEExperiments(unittest.TestCase):
    def test_01_adaptive_recommender_matches_domain_deficits_and_mobility_safety(self):
        engine = RALPAEngine()

        # Case A: Mobility barrier + family deficit -> courtyard mobility down-ranked, family + safe seated prioritized
        recs_a = engine._generate_recommendations(
            risk_score=68.0,
            trajectory="DETERIORATING",
            current_scores={"questionnaire": 45.0, "social": 35.0, "facial": 72.0, "vocal": 74.0},
            raw_features={
                "health_mobility_barriers": True,
                "family_contacts_per_week": 0.0,
                "social_interactions_per_week": 2.0,
                "q6_family_lack": True,
            },
            intervention_history=None,
        )
        self.assertGreaterEqual(len(recs_a), 3)
        self.assertEqual(recs_a[0]["methodology"], "CAREVORA-ADAPT-REC-V1")
        titles_top3 = [r["title"] for r in recs_a[:3]]
        self.assertNotIn("Courtyard Mobility & Creative Circle", titles_top3)
        self.assertIn("Assisted Family Video & Phone Check-In", titles_top3)

    def test_02_closed_loop_history_reweights_recommendations(self):
        engine = RALPAEngine()
        base_recs = engine._generate_recommendations(
            risk_score=58.0,
            trajectory="STABLE",
            current_scores={"questionnaire": 60.0, "social": 55.0, "facial": 55.0, "vocal": 55.0},
            raw_features={"health_mobility_barriers": True},
            intervention_history=None,
        )
        updated_recs = engine._generate_recommendations(
            risk_score=58.0,
            trajectory="STABLE",
            current_scores={"questionnaire": 60.0, "social": 55.0, "facial": 55.0, "vocal": 55.0},
            raw_features={"health_mobility_barriers": True},
            intervention_history=[
                {"activity_type": "reading", "status": "COMPLETED", "outcome_delta": 8.5},
                {"activity_type": "music", "status": "COMPLETED", "outcome_delta": -6.0},
            ],
        )
        base_by_type = {r["linked_activity_type"]: r for r in base_recs}
        upd_by_type = {r["linked_activity_type"]: r for r in updated_recs}
        if "reading" in base_by_type and "reading" in upd_by_type:
            self.assertEqual(upd_by_type["reading"]["observed_pre_post_delta"], 8.5)
            self.assertGreater(upd_by_type["reading"]["adaptive_score"], base_by_type["reading"]["adaptive_score"])
        if "music" in base_by_type and "music" in upd_by_type:
            self.assertLess(upd_by_type["music"]["adaptive_score"], base_by_type["music"]["adaptive_score"])

    def test_03_phase5_experiments_artifact_is_transparent_and_complete(self):
        json_path = os.path.join(parent_dir, "models", "PHASE5_IEEE_EXPERIMENTS.json")
        self.assertTrue(os.path.exists(json_path), "PHASE5_IEEE_EXPERIMENTS.json must exist")
        with open(json_path, "r", encoding="utf-8") as f:
            data = json.load(f)

        self.assertEqual(data["schema_version"], "phase5_ieee_experiments_v1")
        ds = data["dataset_transparency"]
        self.assertTrue(ds["is_synthetic"])
        self.assertEqual(ds["real_data_samples"], 0)
        self.assertEqual(ds["empirical_clinical_validation_status"], "PENDING_REAL_DATA_COLLECTION")

        self.assertIn("exp1_multimodal_weight_sensitivity", data)
        self.assertIn("exp2_social_audit_domain_ablation", data)
        self.assertIn("exp3_closed_loop_recommender_ablation", data)
        self.assertIn("exp4_deployed_vs_recalibrated_ralpa", data)

        # Verify canonical beats Q-only and mobility exemption prevents false positives
        self.assertTrue(data["exp1_multimodal_weight_sensitivity"]["paired_canonical_vs_q_only_mae"]["significant_alpha_0_05"])
        self.assertTrue(data["exp2_social_audit_domain_ablation"]["paired_exemption_fp_reduction"]["significant_alpha_0_05"])
        self.assertTrue(data["exp3_closed_loop_recommender_ablation"]["paired_closed_loop_vs_static_reduction"]["significant_alpha_0_05"])

    def test_04_fastapi_exposes_phase5_experiments_with_auth_guard(self):
        from fastapi.testclient import TestClient
        from main import app

        prev = os.environ.get("CAREVORA_AI_API_KEY")
        try:
            os.environ["CAREVORA_AI_API_KEY"] = "phase5-test-secret"
            client = TestClient(app)
            self.assertEqual(client.get("/api/ml/phase5-experiments").status_code, 401)
            r_ok = client.get(
                "/api/ml/phase5-experiments",
                headers={"X-Carevora-Internal-Key": "phase5-test-secret"},
            )
            self.assertEqual(r_ok.status_code, 200)
            body = r_ok.json()
            self.assertTrue(body["success"])
            self.assertIn("exp1_multimodal_weight_sensitivity", body["data"])
        finally:
            if prev is None:
                os.environ.pop("CAREVORA_AI_API_KEY", None)
            else:
                os.environ["CAREVORA_AI_API_KEY"] = prev


if __name__ == "__main__":
    unittest.main()
