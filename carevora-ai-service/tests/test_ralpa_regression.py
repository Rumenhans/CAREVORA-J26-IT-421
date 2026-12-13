import unittest
import numpy as np
import sys
import os

# Add service directory to path
current_dir = os.path.dirname(os.path.abspath(__file__))
parent_dir = os.path.dirname(current_dir)
if parent_dir not in sys.path:
    sys.path.insert(0, parent_dir)

from ralpa_engine import RALPAEngine
from vision_analyzer import compute_facial_affect_score, MIN_FACIAL_CONFIDENCE

class TestRALPARegression(unittest.TestCase):
    def setUp(self):
        self.engine = RALPAEngine()

    def test_01_insufficient_history_cases(self):
        # Case A: 0 historical sessions
        res_0 = self.engine.predict_progression(
            resident_id=1,
            current_scores={'questionnaire': 85.0, 'facial': 85.0, 'vocal': 80.0, 'social': 80.0},
            history_scores=[]
        )
        self.assertTrue(res_0["is_insufficient_history"])
        self.assertEqual(res_0["trajectory"], "BASELINE_ESTABLISHING")
        self.assertIsNone(res_0["forecast_14_days"])
        self.assertEqual(res_0["current_wellness_index"], 83.0)
        self.assertEqual(res_0["current_risk_score"], 17.0)
        self.assertEqual(res_0["baseline_score"], 17.0)
        self.assertEqual(res_0["baseline_deviation"], 0.0)

        # Case B: 1 historical session
        res_1 = self.engine.predict_progression(
            resident_id=1,
            current_scores={'questionnaire': 85.0, 'facial': 85.0, 'vocal': 80.0, 'social': 80.0},
            history_scores=[80.0]
        )
        self.assertTrue(res_1["is_insufficient_history"])
        self.assertEqual(res_1["trajectory"], "BASELINE_ESTABLISHING")
        self.assertIsNone(res_1["forecast_14_days"])

    def test_02_stable_wellness_scores(self):
        # Constant wellness of 80.0 across history and current observation
        res = self.engine.predict_progression(
            resident_id=2,
            current_scores={'questionnaire': 80.0, 'facial': 80.0, 'vocal': 80.0, 'social': 80.0},
            history_scores=[80.0, 80.0, 80.0]
        )
        self.assertFalse(res["is_insufficient_history"])
        self.assertEqual(res["trajectory"], "STABLE")
        self.assertEqual(res["current_wellness_index"], 80.0)
        self.assertEqual(res["current_risk_score"], 20.0)
        self.assertEqual(res["baseline_score"], 20.0)
        self.assertEqual(res["baseline_deviation"], 0.0)
        self.assertEqual(res["longitudinal_slope"], 0.0)
        self.assertIsNotNone(res["forecast_14_days"])
        self.assertEqual(len(res["forecast_14_days"]), 14)
        self.assertEqual(res["forecast_14_days"], [20.0] * 14)

    def test_03_increasing_wellness_scores(self):
        # Wellness improving: 60 -> 70 -> 80 (history), current = 90
        # Historical risk: 40 -> 30 -> 20, current risk = 10
        res = self.engine.predict_progression(
            resident_id=3,
            current_scores={'questionnaire': 90.0, 'facial': 90.0, 'vocal': 90.0, 'social': 90.0},
            history_scores=[60.0, 70.0, 80.0]
        )
        self.assertFalse(res["is_insufficient_history"])
        self.assertEqual(res["trajectory"], "IMPROVING")
        self.assertEqual(res["current_wellness_index"], 90.0)
        self.assertEqual(res["current_risk_score"], 10.0)
        self.assertEqual(res["baseline_score"], 30.0) # mean of [40, 30, 20]
        self.assertEqual(res["baseline_deviation"], -20.0) # 10 - 30
        self.assertLess(res["longitudinal_slope"], -1.2)
        self.assertEqual(res["longitudinal_slope"], -10.0)
        self.assertEqual(len(res["forecast_14_days"]), 14)
        # All forecast points should be non-increasing and bounded >= 0
        for i in range(len(res["forecast_14_days"]) - 1):
            self.assertGreaterEqual(res["forecast_14_days"][i], res["forecast_14_days"][i+1])
        self.assertGreaterEqual(res["forecast_14_days"][-1], 0.0)

    def test_04_decreasing_wellness_scores(self):
        # Wellness deteriorating: 85 -> 75 -> 65 (history), current = 50
        # Historical risk: 15 -> 25 -> 35, current risk = 50
        res = self.engine.predict_progression(
            resident_id=4,
            current_scores={'questionnaire': 50.0, 'facial': 50.0, 'vocal': 50.0, 'social': 50.0},
            history_scores=[85.0, 75.0, 65.0]
        )
        self.assertFalse(res["is_insufficient_history"])
        self.assertEqual(res["trajectory"], "DETERIORATING")
        self.assertEqual(res["current_wellness_index"], 50.0)
        self.assertEqual(res["current_risk_score"], 50.0)
        self.assertEqual(res["baseline_score"], 25.0) # mean of [15, 25, 35]
        self.assertEqual(res["baseline_deviation"], 25.0) # 50 - 25
        self.assertGreater(res["longitudinal_slope"], 1.2)
        self.assertEqual(res["longitudinal_slope"], 11.5)
        self.assertEqual(len(res["forecast_14_days"]), 14)
        # Forecast points should project increasing risk bounded <= 100
        for i in range(len(res["forecast_14_days"]) - 1):
            self.assertLessEqual(res["forecast_14_days"][i], res["forecast_14_days"][i+1])
        self.assertLessEqual(res["forecast_14_days"][-1], 100.0)

    def test_05_missing_and_out_of_range_clamping(self):
        # Out-of-range negative/large scores and non-numeric inputs
        res = self.engine.predict_progression(
            resident_id=5,
            current_scores={'questionnaire': -50.0, 'facial': None, 'vocal': 180.0, 'social': 'invalid'},
            history_scores=[None, -20.0, 140.0, 'bad_str']
        )
        self.assertFalse(res["is_insufficient_history"])
        # -50 clamped to 0.0 (w=0.40); vocal 180 clamped to 100.0 (w=0.15);
        # facial=None and social='invalid' are excluded (not fabricated as 80.0).
        # total_w = 0.55 -> fused = (0*0.40 + 100*0.15) / 0.55 = 27.3; risk = 72.7
        self.assertEqual(res["current_wellness_index"], 27.3)
        self.assertEqual(res["current_risk_score"], 72.7)
        self.assertEqual(res["prediction_mode"], "PARTIAL")
        self.assertEqual(res["effective_weights"]["facial"], 0.0)
        self.assertEqual(res["effective_weights"]["social"], 0.0)
        self.assertAlmostEqual(
            res["effective_weights"]["questionnaire"] + res["effective_weights"]["vocal"],
            1.0,
            places=3,
        )
        # history: -20 clamped to 0 -> risk 100; 140 clamped to 100 -> risk 0. mean risk = 50.0
        self.assertEqual(res["baseline_score"], 50.0)
        self.assertEqual(res["baseline_deviation"], 22.7)
        self.assertEqual(len(res["forecast_14_days"]), 14)
        for pt in res["forecast_14_days"]:
            self.assertTrue(0.0 <= pt <= 100.0)
            self.assertFalse(np.isnan(pt))
            self.assertFalse(np.isinf(pt))

    def test_06_unified_reweighted_fusion_and_no_fabrication(self):
        # Questionnaire-only (50.0) must remain 50.0 (not inflated by fabricated 80.0 defaults)
        res_q_only = self.engine.predict_progression(
            resident_id=6,
            current_scores={'questionnaire': 50.0, 'social': None, 'facial': None, 'vocal': None},
            history_scores=[60.0, 55.0]
        )
        self.assertEqual(res_q_only["current_wellness_index"], 50.0)
        self.assertEqual(res_q_only["current_risk_score"], 50.0)
        self.assertEqual(res_q_only["effective_weights"], {
            "questionnaire": 1.0, "social": 0.0, "facial": 0.0, "vocal": 0.0
        })

        # All 4 modalities missing must raise ValueError
        with self.assertRaises(ValueError):
            self.engine.predict_progression(
                resident_id=6,
                current_scores={'questionnaire': None, 'social': None, 'facial': None, 'vocal': None},
                history_scores=[60.0, 55.0]
            )

    def test_07_historical_integrity_does_not_copy_current_behavioral_values(self):
        # Historical session 1 had 2 family contacts; session 2 had no family_contacts recorded;
        # Current session has 9 family contacts and speech_rate=3.8.
        # Historical lag1/lag2 must NOT receive current session's 9 contacts or 3.8 speech_rate.
        feat_df = self.engine._build_feature_row(
            current_scores={'questionnaire': 80.0, 'social': 90.0, 'facial': 85.0, 'vocal': 80.0},
            extracted_history_scores=[30.0, 25.0],
            raw_features={
                'family_contacts_per_week': 9.0,
                'speech_rate_words_per_sec': 3.8,
            },
            history_sessions=[
                {'questionnaire': 70.0, 'social': 60.0, 'family_contacts_per_week': 2.0},
                {'questionnaire': 75.0, 'social': 65.0},
            ],
        )
        # lag1 is session 2 (no family_contacts -> NaN, NOT 9.0); lag2 is session 1 (2.0, NOT 9.0)
        self.assertTrue(np.isnan(feat_df["family_contacts_per_week_lag1"].iloc[0]))
        self.assertEqual(feat_df["family_contacts_per_week_lag2"].iloc[0], 2.0)
        self.assertTrue(np.isnan(feat_df["speech_rate_words_per_sec_lag1"].iloc[0]))
        self.assertTrue(np.isnan(feat_df["speech_rate_words_per_sec_lag2"].iloc[0]))

    def test_08_high_risk_resident_improving_stays_high_risk(self):
        # Historical wellness: 10 -> 15 -> 20 (risk: 90 -> 85 -> 80), current wellness = 30 (risk = 70)
        # Resident is IMPROVING, but current risk (70.0) is still HIGH (>= 65.0).
        res = self.engine.predict_progression(
            resident_id=8,
            current_scores={'questionnaire': 30.0, 'social': 30.0, 'facial': 30.0, 'vocal': 30.0},
            history_scores=[
                {'questionnaire': 10.0, 'social': 10.0, 'facial': 10.0, 'vocal': 10.0, 'timestamp': '2026-01-01T10:00:00'},
                {'questionnaire': 15.0, 'social': 15.0, 'facial': 15.0, 'vocal': 15.0, 'timestamp': '2026-01-08T10:00:00'},
                {'questionnaire': 20.0, 'social': 20.0, 'facial': 20.0, 'vocal': 20.0, 'timestamp': '2026-01-15T10:00:00'},
            ],
            current_timestamp='2026-01-22T10:00:00',
        )
        self.assertEqual(res["current_risk_score"], 70.0)
        self.assertEqual(res["trajectory"], "IMPROVING")
        self.assertEqual(res["risk_level"], "HIGH")
        self.assertNotEqual(res["risk_level"], "LOW")

    def test_09_low_risk_resident_deteriorating_stays_low_risk(self):
        # Historical wellness: 95 -> 90 -> 85 (risk: 5 -> 10 -> 15), current wellness = 72 (risk = 28)
        # Resident is DETERIORATING, but current risk (28.0) is still LOW (< 40.0).
        res = self.engine.predict_progression(
            resident_id=9,
            current_scores={'questionnaire': 72.0, 'social': 72.0, 'facial': 72.0, 'vocal': 72.0},
            history_scores=[
                {'questionnaire': 95.0, 'social': 95.0, 'facial': 95.0, 'vocal': 95.0, 'timestamp': '2026-01-01T10:00:00'},
                {'questionnaire': 90.0, 'social': 90.0, 'facial': 90.0, 'vocal': 90.0, 'timestamp': '2026-01-08T10:00:00'},
                {'questionnaire': 85.0, 'social': 85.0, 'facial': 85.0, 'vocal': 85.0, 'timestamp': '2026-01-15T10:00:00'},
            ],
            current_timestamp='2026-01-22T10:00:00',
        )
        self.assertEqual(res["current_risk_score"], 28.0)
        self.assertEqual(res["trajectory"], "DETERIORATING")
        self.assertEqual(res["risk_level"], "LOW")

    def test_10_irregular_assessment_intervals_use_elapsed_days(self):
        # Visits on Day 0 (risk 20), Day 2 (risk 24), Day 20 (risk 60) -> exact slope = +2.0 pts/day
        # Equal-interval index slope would have been +20.0 pts/session (10x off!).
        res = self.engine.predict_progression(
            resident_id=10,
            current_scores={'questionnaire': 40.0, 'social': 40.0, 'facial': 40.0, 'vocal': 40.0},
            history_scores=[
                {'questionnaire': 80.0, 'social': 80.0, 'facial': 80.0, 'vocal': 80.0, 'timestamp': '2026-01-01T10:00:00'},
                {'questionnaire': 76.0, 'social': 76.0, 'facial': 76.0, 'vocal': 76.0, 'timestamp': '2026-01-03T10:00:00'},
            ],
            current_timestamp='2026-01-21T10:00:00',
        )
        meta = res["forecast_metadata"]
        self.assertEqual(meta["time_basis"], "actual_elapsed_days")
        self.assertEqual(meta["slope_unit"], "pts_per_day")
        self.assertFalse(meta["is_ml_forecast"])
        self.assertEqual(meta["method"], "linear_trend_extrapolation")
        self.assertAlmostEqual(res["longitudinal_slope"], 2.0, places=2)
        self.assertAlmostEqual(meta["elapsed_days_span"], 20.0, places=2)
        self.assertEqual(len(res["forecast_14_days"]), 14)
        # Day 1 forecast should be ~60 + 2.0 = 62.0, bounded <= 100.0
        self.assertAlmostEqual(res["forecast_14_days"][0], 62.0, places=1)
        self.assertLessEqual(res["forecast_14_days"][-1], 100.0)
        # Confidence must never be hardcoded 0.95
        self.assertLessEqual(res["confidence_score"], 0.88)

    def test_11_duplicate_timestamps_handled_without_division_by_zero(self):
        # All sessions have the exact same timestamp -> zero elapsed span -> insufficient temporal span
        ts = '2026-02-10T09:00:00'
        res = self.engine.predict_progression(
            resident_id=11,
            current_scores={'questionnaire': 60.0, 'social': 60.0, 'facial': 60.0, 'vocal': 60.0},
            history_scores=[
                {'questionnaire': 70.0, 'social': 70.0, 'facial': 70.0, 'vocal': 70.0, 'timestamp': ts},
                {'questionnaire': 65.0, 'social': 65.0, 'facial': 65.0, 'vocal': 65.0, 'timestamp': ts},
            ],
            current_timestamp=ts,
        )
        self.assertTrue(res["is_insufficient_history"])
        self.assertIsNone(res["forecast_14_days"])
        self.assertEqual(res["longitudinal_slope"], 0.0)
        self.assertEqual(res["forecast_metadata"]["time_basis"], "duplicate_timestamps_insufficient_span")
        self.assertEqual(res["forecast_metadata"]["distinct_timepoints"], 1)

    def test_12_conflicting_ml_and_slope_predictions_harmonized_transparently(self):
        # Force a controlled conflict: empirical trend is strongly DETERIORATING,
        # while ML trajectory model predicts IMPROVING with high probability.
        classes = list(self.engine.trajectory_classes)
        improving_idx = next(
            (i for i, c in enumerate(classes) if "improv" in str(c).lower()),
            0,
        )
        proba_vec = np.full((1, len(classes)), 0.05, dtype=float)
        proba_vec[0, improving_idx] = 1.0 - 0.05 * (len(classes) - 1)

        class _MockImprovingModel:
            def predict_proba(self, X):
                return proba_vec

        original_artifact = self.engine.trajectory_artifact
        try:
            self.engine.trajectory_artifact = {
                **original_artifact,
                "models": [_MockImprovingModel()],
            }
            res = self.engine.predict_progression(
                resident_id=12,
                current_scores={'questionnaire': 50.0, 'social': 50.0, 'facial': 50.0, 'vocal': 50.0},
                history_scores=[
                    {'questionnaire': 80.0, 'social': 80.0, 'facial': 80.0, 'vocal': 80.0, 'timestamp': '2026-01-01T10:00:00'},
                    {'questionnaire': 70.0, 'social': 70.0, 'facial': 70.0, 'vocal': 70.0, 'timestamp': '2026-01-08T10:00:00'},
                    {'questionnaire': 60.0, 'social': 60.0, 'facial': 60.0, 'vocal': 60.0, 'timestamp': '2026-01-15T10:00:00'},
                ],
                current_timestamp='2026-01-22T10:00:00',
            )
        finally:
            self.engine.trajectory_artifact = original_artifact

        harm = res["trajectory_harmonization"]
        self.assertTrue(harm["conflict_detected"])
        self.assertEqual(harm["agreement_status"], "CONFLICT_EMPIRICAL_PRIORITY")
        self.assertEqual(harm["empirical_trajectory"], "DETERIORATING")
        self.assertEqual(harm["ml_trajectory"], "IMPROVING")
        # Empirical longitudinal evidence governs final trajectory without fabricating slope
        self.assertEqual(res["trajectory"], "DETERIORATING")
        self.assertGreater(res["longitudinal_slope"], 0.0)
        # Forecast reflects real positive slope, NOT a fabricated negative slope
        self.assertGreater(res["forecast_14_days"][-1], res["current_risk_score"])
        # Confidence is penalized when conflict is detected
        self.assertLess(res["confidence_score"], 0.75)

    def test_13_facial_affect_score_probability_weighted_and_low_confidence_handling(self):
        # 1. Pure high-confidence happy -> near 95.0 (50 + 0.90 * (95 - 50) = 90.5)
        score_happy, rel_happy = compute_facial_affect_score(
            {"happy": 100.0, "calm": 0.0, "sad": 0.0, "angry": 0.0, "fear": 0.0},
            confidence=0.90,
        )
        self.assertTrue(rel_happy)
        self.assertEqual(score_happy, 90.5)

        # 2. Mixed distribution (same dominant label "happy" at 55%, but 45% sad)
        # Must score lower than pure happy (proves it is NOT a hardcoded label lookup!)
        score_mixed, rel_mixed = compute_facial_affect_score(
            {"happy": 55.0, "calm": 0.0, "sad": 45.0, "angry": 0.0, "fear": 0.0},
            confidence=0.55,
        )
        self.assertTrue(rel_mixed)
        self.assertLess(score_mixed, score_happy)

        # 3. Low-confidence facial prediction (< MIN_FACIAL_CONFIDENCE = 0.35) -> (None, False)
        score_low, rel_low = compute_facial_affect_score(
            {"happy": 30.0, "calm": 25.0, "sad": 20.0, "angry": 15.0, "fear": 10.0},
            confidence=MIN_FACIAL_CONFIDENCE - 0.05,
        )
        self.assertFalse(rel_low)
        self.assertIsNone(score_low)

        # 4. Missing / empty probability distribution (no face detected) -> (None, False)
        score_empty, rel_empty = compute_facial_affect_score({}, confidence=0.0)
        self.assertFalse(rel_empty)
        self.assertIsNone(score_empty)

if __name__ == "__main__":
    unittest.main()
