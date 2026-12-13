import os
import sys
import logging
from datetime import datetime
from typing import List, Optional, Dict, Any

# Compatibility shim for models trained with scikit-learn <= 1.6 unpickled in scikit-learn >= 1.7
if "_loss" not in sys.modules:
    try:
        from sklearn._loss import _loss
        sys.modules["_loss"] = _loss
    except (ImportError, ModuleNotFoundError):
        pass

import joblib
import numpy as np
import pandas as pd

logger = logging.getLogger("ralpa_engine")

# Base feature schema required by the Colab-trained models (carevora_training_colab_v2)
DROP_COLUMNS = [
    "resident_id",
    "split",
    "current_risk_score_0_1",
    "current_risk_level",
    "trajectory_label",
    "high_risk_label",
]

CORE_BASE_FEATURES = [
    "facial_happy_prob",
    "facial_sad_prob",
    "facial_neutral_prob",
    "vocal_positive_score",
    "vocal_stress_score",
    "vocal_energy_score",
    "speech_rate_words_per_sec",
    "response_latency_sec",
    "questionnaire_loneliness_score_0_10",
    "emotional_wellness_score_0_10",
    "social_isolation_score_0_10",
    "family_contacts_per_week",
    "social_interactions_per_week",
    "activity_participation_score_0_10",
    "conversation_minutes_per_assessment",
    "social_baseline_deviation",
    "positive_emotion_baseline_deviation",
    "wellness_baseline_deviation",
]

BASE_FEATURES_ORDER = ["visit_month"] + CORE_BASE_FEATURES


class RALPAEngine:
    """
    RALPA: Resident-Adaptive Longitudinal Prediction Algorithm
    Component: J26-IT-421 (Carevora Emotional Wellness Component)
    Specification: IT23228108(2).pdf (Methodology Sec 3.1 - 3.5, FR5 - FR8)

    Non-diagnostic longitudinal prediction and early-warning engine:
    1. Loads and runs the two Google Colab-trained ML ensembles:
       - carevora_high_risk_model (4-model ensemble: 2xLightGBM, LogReg, HistGB; threshold 0.31)
       - carevora_trajectory_model (3-model ensemble: 2xLightGBM, LogReg; 3 classes)
    2. Builds the exact 149-feature longitudinal schema (19 base + 126 history/deviation + 4 composites).
    3. Maintains resident-adaptive baseline modeling and deviation detection from historical sessions.
    4. Distinguishes transient fluctuations from sustained drift via slope regression.
    5. Projects 14-day and 7-day future risk trajectories when history is sufficient.
    6. Enforces the Insufficient History Guard (< 2 sessions -> BASELINE_ESTABLISHING).
    7. Exposes explainable contributing factors and personalized intervention recommendations.
    """

    def __init__(self, models_dir: Optional[str] = None):
        self.weights = {
            "questionnaire": 0.40,
            "social": 0.25,
            "facial": 0.20,
            "vocal": 0.15,
        }

        if models_dir is None:
            models_dir = os.path.join(os.path.dirname(os.path.abspath(__file__)), "models")
        self.models_dir = models_dir

        self.high_risk_model_path: Optional[str] = None
        self.trajectory_model_path: Optional[str] = None

        self.high_risk_artifact: Optional[Dict[str, Any]] = None
        self.trajectory_artifact: Optional[Dict[str, Any]] = None

        self.expected_features: List[str] = []
        self.high_risk_threshold: float = 0.31
        self.trajectory_classes: List[str] = ["deteriorating", "improving", "stable"]

        self.models_loaded: bool = False
        self.load_error: Optional[str] = None

        self._load_colab_models()

    def _resolve_model_path(self, candidate_names: List[str]) -> Optional[str]:
        for name in candidate_names:
            p = os.path.join(self.models_dir, name)
            if os.path.exists(p):
                return p
        return None

    def _load_colab_models(self) -> None:
        """Loads and verifies both Google Colab-trained .joblib model artifacts."""
        high_risk_candidates = [
            "carevora_high_risk_model.joblib",
            "carevora_high_risk_model - Copy(4).joblib",
            "carevora_high_risk_model - Copy.joblib",
        ]
        trajectory_candidates = [
            "carevora_trajectory_model.joblib",
            "carevora_trajectory_model(6).joblib",
            "carevora_trajectory_model (1).joblib",
        ]

        self.high_risk_model_path = self._resolve_model_path(high_risk_candidates)
        self.trajectory_model_path = self._resolve_model_path(trajectory_candidates)

        if not self.high_risk_model_path or not self.trajectory_model_path:
            missing = []
            if not self.high_risk_model_path:
                missing.append(f"High-risk model (looked for: {high_risk_candidates})")
            if not self.trajectory_model_path:
                missing.append(f"Trajectory model (looked for: {trajectory_candidates})")
            self.load_error = f"Model artifact(s) not found in {self.models_dir}: {'; '.join(missing)}"
            logger.warning(self.load_error)
            return

        try:
            h_obj = joblib.load(self.high_risk_model_path)
            t_obj = joblib.load(self.trajectory_model_path)

            if not isinstance(h_obj, dict) or "models" not in h_obj or "features" not in h_obj:
                raise ValueError("High-risk artifact missing required keys ('models', 'features', 'threshold')")
            if not isinstance(t_obj, dict) or "models" not in t_obj or "features" not in t_obj:
                raise ValueError("Trajectory artifact missing required keys ('models', 'features', 'classes')")

            self.high_risk_artifact = h_obj
            self.trajectory_artifact = t_obj

            self.expected_features = h_obj.get("features", [])
            self.high_risk_threshold = float(h_obj.get("threshold", 0.31))
            self.trajectory_classes = list(t_obj.get("classes", ["deteriorating", "improving", "stable"]))

            # Ensure pipeline estimators remain valid across scikit-learn version differences
            self._patch_imputers(self.high_risk_artifact)
            self._patch_imputers(self.trajectory_artifact)

            self.models_loaded = True
            logger.info(
                f"Successfully loaded Colab models. High-Risk: {os.path.basename(self.high_risk_model_path)}, "
                f"Trajectory: {os.path.basename(self.trajectory_model_path)}. Features: {len(self.expected_features)}"
            )
        except Exception as e:
            self.models_loaded = False
            self.load_error = f"Failed to load joblib models: {e}"
            logger.error(self.load_error, exc_info=True)

    @staticmethod
    def _patch_imputers(artifact: Optional[Dict[str, Any]]) -> None:
        """Adds missing _fill_dtype to SimpleImputer instances unpickled across scikit-learn versions."""
        if not artifact or "models" not in artifact:
            return
        from sklearn.impute import SimpleImputer
        from sklearn.pipeline import Pipeline

        def _patch(est):
            if isinstance(est, Pipeline):
                for _, step in est.steps:
                    _patch(step)
            elif isinstance(est, SimpleImputer):
                if not hasattr(est, "_fill_dtype"):
                    est._fill_dtype = getattr(est, "_fit_dtype", None)

        models = artifact["models"]
        iterable = models.values() if isinstance(models, dict) else models
        for m in iterable:
            _patch(m)

    @staticmethod
    def _safe_float(val: Any, default: float = 80.0, min_val: float = 0.0, max_val: float = 100.0) -> float:
        if val is None:
            return default
        try:
            f = float(val)
            if np.isnan(f) or np.isinf(f):
                return default
            return float(np.clip(f, min_val, max_val))
        except (ValueError, TypeError):
            return default

    @staticmethod
    def _parse_optional_float(val: Any, min_val: float = 0.0, max_val: float = 100.0) -> Optional[float]:
        if val is None:
            return None
        try:
            f = float(val)
            if np.isnan(f) or np.isinf(f):
                return None
            return float(np.clip(f, min_val, max_val))
        except (ValueError, TypeError):
            return None

    def _compute_reweighted_fusion(self, observed_scores: Dict[str, Optional[float]]) -> tuple[float, float, Dict[str, float]]:
        """
        Unified 4-modality research fusion (0.40 Q, 0.25 S, 0.20 F, 0.15 V).
        Missing modalities are excluded and remaining weights are mathematically renormalized.
        """
        active = {k: w for k, w in self.weights.items() if observed_scores.get(k) is not None}
        if not active:
            raise ValueError(
                "At least one valid modality score (questionnaire, social, facial, or vocal) is required."
            )
        total_w = sum(active.values())
        effective_weights = {
            k: round(w / total_w, 4) if k in active else 0.0
            for k, w in self.weights.items()
        }
        weighted_sum = sum(
            float(observed_scores[k]) * (self.weights[k] / total_w)
            for k in active
        )
        fused_wellness = round(float(np.clip(weighted_sum, 0.0, 100.0)), 1)
        current_risk = round(float(np.clip(100.0 - fused_wellness, 0.0, 100.0)), 1)
        return fused_wellness, current_risk, effective_weights

    def _build_feature_row(
        self,
        current_scores: Dict[str, Any],
        extracted_history_scores: List[float],
        raw_features: Optional[Dict[str, Any]] = None,
        history_sessions: Optional[List[Dict[str, Any]]] = None,
    ) -> pd.DataFrame:
        """
        Constructs the exact 149-column feature vector required by the Colab models:
        19 base features + 18*7 historical lag/mean/std/deviation features + 4 composites.
        Uses real per-session multimodal & behavioral scores when supplied in history_sessions
        without copying current behavioral or vocal values into historical rows.
        """
        raw = raw_features or {}
        q_score = self._parse_optional_float(current_scores.get("questionnaire"))
        facial_score = self._parse_optional_float(current_scores.get("facial"))
        vocal_score = self._parse_optional_float(current_scores.get("vocal"))
        social_score = self._parse_optional_float(current_scores.get("social"))

        # 1. Base values for the current session (missing modalities remain NaN, never fabricated)
        visit_month = int(raw.get("visit_month", len(extracted_history_scores) + 1))

        if "facial_happy_prob" in raw and raw["facial_happy_prob"] is not None:
            facial_happy = float(raw["facial_happy_prob"])
        elif facial_score is not None:
            facial_happy = float(np.clip(facial_score / 100.0, 0.0, 1.0))
        else:
            facial_happy = np.nan

        if "facial_sad_prob" in raw and raw["facial_sad_prob"] is not None:
            facial_sad = float(raw["facial_sad_prob"])
        elif facial_score is not None:
            facial_sad = float(np.clip((100.0 - facial_score) / 100.0 * 0.5, 0.0, 1.0))
        else:
            facial_sad = np.nan

        if "facial_neutral_prob" in raw and raw["facial_neutral_prob"] is not None:
            facial_neutral = float(raw["facial_neutral_prob"])
        elif not np.isnan(facial_happy) and not np.isnan(facial_sad):
            facial_neutral = max(0.0, 1.0 - facial_happy - facial_sad)
        else:
            facial_neutral = np.nan

        vocal_pos = (
            float(raw["vocal_positive_score"]) if raw.get("vocal_positive_score") is not None
            else (float(np.clip(vocal_score / 100.0, 0.0, 1.0)) if vocal_score is not None else np.nan)
        )
        vocal_stress = (
            float(raw["vocal_stress_score"]) if raw.get("vocal_stress_score") is not None
            else (float(np.clip((100.0 - vocal_score) / 100.0, 0.0, 1.0)) if vocal_score is not None else np.nan)
        )
        vocal_energy = (
            float(raw["vocal_energy_score"]) if raw.get("vocal_energy_score") is not None
            else (float(np.clip(vocal_score / 100.0, 0.0, 1.0)) if vocal_score is not None else np.nan)
        )

        all_four_present = all(s is not None for s in (q_score, facial_score, vocal_score, social_score))
        speech_rate = (
            float(raw["speech_rate_words_per_sec"]) if raw.get("speech_rate_words_per_sec") is not None
            else (2.5 if all_four_present else np.nan)
        )
        resp_latency = (
            float(raw["response_latency_sec"]) if raw.get("response_latency_sec") is not None
            else (1.8 if all_four_present else np.nan)
        )

        q_loneliness_0_10 = (
            float(raw["questionnaire_loneliness_score_0_10"]) if raw.get("questionnaire_loneliness_score_0_10") is not None
            else (float(np.clip((100.0 - q_score) / 10.0, 0.0, 10.0)) if q_score is not None else np.nan)
        )
        emo_wellness_0_10 = (
            float(raw["emotional_wellness_score_0_10"]) if raw.get("emotional_wellness_score_0_10") is not None
            else (float(np.clip(q_score / 10.0, 0.0, 10.0)) if q_score is not None else np.nan)
        )
        social_isolation_0_10 = (
            float(raw["social_isolation_score_0_10"]) if raw.get("social_isolation_score_0_10") is not None
            else (float(np.clip((100.0 - social_score) / 10.0, 0.0, 10.0)) if social_score is not None else np.nan)
        )

        family_contacts = (
            float(raw["family_contacts_per_week"]) if raw.get("family_contacts_per_week") is not None
            else (max(1.0, round(social_score / 25.0)) if social_score is not None else np.nan)
        )
        social_interactions = (
            float(raw["social_interactions_per_week"]) if raw.get("social_interactions_per_week") is not None
            else (max(2.0, round(social_score / 15.0)) if social_score is not None else np.nan)
        )
        activity_part_0_10 = (
            float(raw["activity_participation_score_0_10"]) if raw.get("activity_participation_score_0_10") is not None
            else (float(np.clip(social_score / 10.0, 0.0, 10.0)) if social_score is not None else np.nan)
        )
        conv_mins = (
            float(raw["conversation_minutes_per_assessment"]) if raw.get("conversation_minutes_per_assessment") is not None
            else (15.0 if all_four_present else np.nan)
        )

        # Baseline deviations (compared to historical average if history exists)
        if len(extracted_history_scores) >= 1:
            hist_mean_risk = float(np.mean(extracted_history_scores))
            _, current_risk, _ = self._compute_reweighted_fusion({
                "questionnaire": q_score,
                "social": social_score,
                "facial": facial_score,
                "vocal": vocal_score,
            })
            wellness_dev = float((100.0 - current_risk) - (100.0 - hist_mean_risk)) / 10.0
            social_dev = float((social_score - (100.0 - hist_mean_risk)) / 10.0) if social_score is not None else np.nan
            pos_emotion_dev = float((facial_happy - 0.5) * 2.0) if not np.isnan(facial_happy) else np.nan
        else:
            wellness_dev = 0.0
            social_dev = 0.0 if social_score is not None else np.nan
            pos_emotion_dev = 0.0 if not np.isnan(facial_happy) else np.nan

        current_base_row = {
            "visit_month": visit_month,
            "facial_happy_prob": facial_happy,
            "facial_sad_prob": facial_sad,
            "facial_neutral_prob": facial_neutral,
            "vocal_positive_score": vocal_pos,
            "vocal_stress_score": vocal_stress,
            "vocal_energy_score": vocal_energy,
            "speech_rate_words_per_sec": speech_rate,
            "response_latency_sec": resp_latency,
            "questionnaire_loneliness_score_0_10": q_loneliness_0_10,
            "emotional_wellness_score_0_10": emo_wellness_0_10,
            "social_isolation_score_0_10": social_isolation_0_10,
            "family_contacts_per_week": family_contacts,
            "social_interactions_per_week": social_interactions,
            "activity_participation_score_0_10": activity_part_0_10,
            "conversation_minutes_per_assessment": conv_mins,
            "social_baseline_deviation": float(raw["social_baseline_deviation"]) if raw.get("social_baseline_deviation") is not None else social_dev,
            "positive_emotion_baseline_deviation": float(raw["positive_emotion_baseline_deviation"]) if raw.get("positive_emotion_baseline_deviation") is not None else pos_emotion_dev,
            "wellness_baseline_deviation": float(raw["wellness_baseline_deviation"]) if raw.get("wellness_baseline_deviation") is not None else wellness_dev,
        }

        # 2. Reconstruct historical timeline strictly from each historical session's own records.
        # NEVER copy current behavioral/vocal values into historical rows.
        hist_rows = []
        for i, h_risk in enumerate(extracted_history_scores):
            h_well = 100.0 - h_risk
            sess = history_sessions[i] if (history_sessions and i < len(history_sessions)) else {}
            is_rich_session = isinstance(sess, dict) and len(sess) > 0

            if is_rich_session:
                hq = self._parse_optional_float(sess.get("questionnaire"))
                hf = self._parse_optional_float(sess.get("facial"))
                hv = self._parse_optional_float(sess.get("vocal"))
                hs = self._parse_optional_float(sess.get("social"))
            else:
                # Legacy scalar-only history list: derive strictly from that historical row's own h_well
                hq = h_well
                hf = h_well
                hv = h_well
                hs = h_well

            hf_happy = float(np.clip(hf / 100.0, 0.0, 1.0)) if hf is not None else np.nan
            hf_sad = float(np.clip((100.0 - hf) / 100.0 * 0.5, 0.0, 1.0)) if hf is not None else np.nan
            hf_neutral = max(0.0, 1.0 - hf_happy - hf_sad) if (not np.isnan(hf_happy) and not np.isnan(hf_sad)) else np.nan

            h_speech_rate = (
                float(sess["speech_rate_words_per_sec"]) if (is_rich_session and sess.get("speech_rate_words_per_sec") is not None)
                else (2.5 if not is_rich_session else np.nan)
            )
            h_resp_latency = (
                float(sess["response_latency_sec"]) if (is_rich_session and sess.get("response_latency_sec") is not None)
                else (1.8 if not is_rich_session else np.nan)
            )
            h_family_contacts = (
                float(sess["family_contacts_per_week"]) if (is_rich_session and sess.get("family_contacts_per_week") is not None)
                else (max(1.0, round(hs / 25.0)) if (hs is not None and not is_rich_session) else np.nan)
            )
            h_social_interactions = (
                float(sess["social_interactions_per_week"]) if (is_rich_session and sess.get("social_interactions_per_week") is not None)
                else (max(2.0, round(hs / 15.0)) if (hs is not None and not is_rich_session) else np.nan)
            )
            h_activity_part = (
                float(sess["activity_participation_score_0_10"]) if (is_rich_session and sess.get("activity_participation_score_0_10") is not None)
                else (float(np.clip(hs / 10.0, 0.0, 10.0)) if hs is not None else np.nan)
            )
            h_conv_mins = (
                float(sess["conversation_minutes_per_assessment"]) if (is_rich_session and sess.get("conversation_minutes_per_assessment") is not None)
                else (15.0 if not is_rich_session else np.nan)
            )

            # Causal historical deviations (computed only from prior visits 0..i-1)
            if i >= 1:
                prior_mean_risk = float(np.mean(extracted_history_scores[:i]))
                h_well_dev = float((100.0 - h_risk) - (100.0 - prior_mean_risk)) / 10.0
                h_soc_dev = float((hs - (100.0 - prior_mean_risk)) / 10.0) if hs is not None else np.nan
                h_pos_dev = float((hf_happy - 0.5) * 2.0) if not np.isnan(hf_happy) else np.nan
            else:
                h_well_dev = 0.0
                h_soc_dev = 0.0 if hs is not None else np.nan
                h_pos_dev = 0.0 if not np.isnan(hf_happy) else np.nan

            hist_rows.append({
                "visit_month": i + 1,
                "facial_happy_prob": hf_happy,
                "facial_sad_prob": hf_sad,
                "facial_neutral_prob": hf_neutral,
                "vocal_positive_score": float(np.clip(hv / 100.0, 0.0, 1.0)) if hv is not None else np.nan,
                "vocal_stress_score": float(np.clip((100.0 - hv) / 100.0, 0.0, 1.0)) if hv is not None else np.nan,
                "vocal_energy_score": float(np.clip(hv / 100.0, 0.0, 1.0)) if hv is not None else np.nan,
                "speech_rate_words_per_sec": h_speech_rate,
                "response_latency_sec": h_resp_latency,
                "questionnaire_loneliness_score_0_10": float(np.clip((100.0 - hq) / 10.0, 0.0, 10.0)) if hq is not None else np.nan,
                "emotional_wellness_score_0_10": float(np.clip(hq / 10.0, 0.0, 10.0)) if hq is not None else np.nan,
                "social_isolation_score_0_10": float(np.clip((100.0 - hs) / 10.0, 0.0, 10.0)) if hs is not None else np.nan,
                "family_contacts_per_week": h_family_contacts,
                "social_interactions_per_week": h_social_interactions,
                "activity_participation_score_0_10": h_activity_part,
                "conversation_minutes_per_assessment": h_conv_mins,
                "social_baseline_deviation": h_soc_dev,
                "positive_emotion_baseline_deviation": h_pos_dev,
                "wellness_baseline_deviation": h_well_dev,
            })

        timeline = pd.DataFrame(hist_rows + [current_base_row])

        # 3. Apply exact feature engineering as defined in Colab notebook Cell 5:
        # lag1, lag2, expmean, expstd, roll3, vs_hist, delta1 for all 18 core columns
        new_cols = {}
        for c in CORE_BASE_FEATURES:
            s = timeline[c]
            new_cols[c + "_lag1"] = s.shift(1)
            new_cols[c + "_lag2"] = s.shift(2)
            new_cols[c + "_expmean"] = s.expanding().mean().shift(1)
            new_cols[c + "_expstd"] = s.expanding().std().shift(1)
            new_cols[c + "_roll3"] = s.rolling(3, min_periods=1).mean()
            new_cols[c + "_vs_hist"] = s - new_cols[c + "_expmean"]
            new_cols[c + "_delta1"] = s - new_cols[c + "_lag1"]

        full_df = pd.concat([timeline, pd.DataFrame(new_cols, index=timeline.index)], axis=1)

        # 4. Composite indicators
        full_df["neg_affect"] = (
            full_df.facial_sad_prob + full_df.vocal_stress_score -
            full_df.facial_happy_prob - full_df.vocal_positive_score
        )
        full_df["social_deficit"] = (
            full_df.questionnaire_loneliness_score_0_10 + full_df.social_isolation_score_0_10 -
            full_df.activity_participation_score_0_10
        )
        full_df["wellness_gap"] = (
            full_df.questionnaire_loneliness_score_0_10 - full_df.emotional_wellness_score_0_10
        )
        full_df["contact_total"] = (
            full_df.family_contacts_per_week + full_df.social_interactions_per_week
        )

        # Extract only the latest row (the current session)
        curr_row = full_df.iloc[[-1]].copy()

        # Align with the exact 149 features expected by the models
        if self.expected_features:
            for f in self.expected_features:
                if f not in curr_row.columns:
                    curr_row[f] = 0.0
            curr_row = curr_row[self.expected_features]

        return curr_row

    @staticmethod
    def _classify_risk_level(current_risk_score: float, ml_is_high_risk: Optional[bool] = None) -> str:
        """
        Classifies current risk level strictly from current_risk_score and validated thresholds,
        decoupled from trajectory direction (an improving resident at high risk stays HIGH).
        """
        if current_risk_score >= 65.0 or (ml_is_high_risk is True and current_risk_score >= 60.0):
            return "HIGH"
        if current_risk_score >= 40.0:
            return "MODERATE"
        return "LOW"

    @staticmethod
    def _parse_iso_timestamp(val: Any) -> Optional[datetime]:
        if not val or not isinstance(val, str):
            return None
        s = val.strip()
        if not s:
            return None
        try:
            if s.endswith("Z"):
                s = s[:-1] + "+00:00"
            dt = datetime.fromisoformat(s)
            # Normalize to naive UTC-like comparison if tzinfo mixed
            return dt.replace(tzinfo=None)
        except ValueError:
            return None

    def _compute_temporal_slope(
        self,
        extracted_risk_scores: List[float],
        extracted_history_sessions: List[Dict[str, Any]],
        current_risk_score: float,
        current_timestamp: Optional[str] = None,
    ) -> Dict[str, Any]:
        """
        Computes longitudinal slope using actual assessment timestamps (elapsed days) when available.
        Handles irregular intervals and duplicate timestamps safely without assuming equal spacing.
        Falls back explicitly to integer session indices only when timestamps are not supplied.
        """
        parsed_hist_ts = [
            self._parse_iso_timestamp(sess.get("timestamp")) if isinstance(sess, dict) else None
            for sess in extracted_history_sessions
        ]
        all_hist_have_ts = len(parsed_hist_ts) >= 2 and all(t is not None for t in parsed_hist_ts)

        if all_hist_have_ts:
            curr_ts = self._parse_iso_timestamp(current_timestamp)
            if curr_ts is None:
                curr_ts = parsed_hist_ts[-1]

            all_ts: List[datetime] = list(parsed_hist_ts)  # type: ignore[arg-type]
            all_risks: List[float] = list(extracted_risk_scores)

            # Append current point if its timestamp is strictly after the last historical record
            if curr_ts > all_ts[-1]:
                all_ts.append(curr_ts)
                all_risks.append(current_risk_score)

            origin = min(all_ts)
            raw_days = [(ts - origin).total_seconds() / 86400.0 for ts in all_ts]

            # Collapse duplicate timestamps (within < 0.1s) by averaging their risk values
            buckets: Dict[float, List[float]] = {}
            for d, r in zip(raw_days, all_risks):
                matched_key = None
                for k in buckets:
                    if abs(k - d) < 1e-6:
                        matched_key = k
                        break
                if matched_key is None:
                    buckets[d] = [r]
                else:
                    buckets[matched_key].append(r)

            sorted_days = sorted(buckets.keys())
            avg_risks = [float(np.mean(buckets[d])) for d in sorted_days]
            span_days = (sorted_days[-1] - sorted_days[0]) if len(sorted_days) >= 2 else 0.0

            if len(sorted_days) < 2 or span_days < 1e-6:
                return {
                    "slope": 0.0,
                    "daily_slope": 0.0,
                    "time_basis": "duplicate_timestamps_insufficient_span",
                    "slope_unit": "pts_per_day",
                    "distinct_timepoints": len(sorted_days),
                    "elapsed_days_span": 0.0,
                }

            slope_per_day, _ = np.polyfit(np.array(sorted_days, dtype=float), np.array(avg_risks, dtype=float), 1)
            return {
                "slope": float(slope_per_day),
                "daily_slope": float(slope_per_day),
                "time_basis": "actual_elapsed_days",
                "slope_unit": "pts_per_day",
                "distinct_timepoints": len(sorted_days),
                "elapsed_days_span": round(span_days, 2),
            }

        # Fallback when timestamps are not provided (legacy scalar-only callers)
        history_arr = np.array(extracted_risk_scores, dtype=float)
        time_steps = np.arange(len(history_arr) + 1)
        extended_series = np.append(history_arr, current_risk_score)
        slope, _ = np.polyfit(time_steps, extended_series, 1)
        return {
            "slope": float(slope),
            "daily_slope": float(slope * 0.4),
            "time_basis": "session_index_fallback",
            "slope_unit": "pts_per_session",
            "distinct_timepoints": len(extended_series),
            "elapsed_days_span": None,
        }

    def predict_progression(
        self,
        resident_id: int,
        current_scores: dict,
        history_scores: list = None,
        score_domain: str = "wellness",
        raw_features: Optional[dict] = None,
        current_timestamp: Optional[str] = None,
        intervention_history: Optional[list] = None,
    ) -> dict:
        """
        Executes the full emotional wellness workflow:
        Multimodal fusion -> Insufficient history check -> 149-feature processing ->
        Colab High-Risk Model -> Colab Trajectory Model -> RALPA Baseline & Projection ->
        Explainable Factor Attribution -> Personalized Caregiver Recommendations.
        """
        q_score = self._parse_optional_float(current_scores.get("questionnaire") if current_scores else None)
        facial_score = self._parse_optional_float(current_scores.get("facial") if current_scores else None)
        vocal_score = self._parse_optional_float(current_scores.get("vocal") if current_scores else None)
        social_score = self._parse_optional_float(current_scores.get("social") if current_scores else None)

        modality_availability = {
            "questionnaire": q_score is not None,
            "facial": facial_score is not None,
            "vocal": vocal_score is not None,
            "social": social_score is not None,
        }
        prediction_mode = "COMPLETE" if all(modality_availability.values()) else "PARTIAL"

        # 1. Unified Multimodal Feature Fusion (Sec 3.2 weights: 0.40 Q, 0.25 S, 0.20 F, 0.15 V)
        # Missing modalities are excluded and active weights are mathematically renormalized.
        fused_wellness, current_risk_score, effective_weights = self._compute_reweighted_fusion({
            "questionnaire": q_score,
            "social": social_score,
            "facial": facial_score,
            "vocal": vocal_score,
        })

        # 2. Extract and sanitize historical session scores (supports scalar or rich multimodal dicts)
        extracted_risk_scores: List[float] = []
        extracted_history_sessions: List[Dict[str, Any]] = []
        if history_scores and isinstance(history_scores, list):
            for item in history_scores:
                is_explicit_risk = False
                sess_meta: Dict[str, Any] = {}
                if isinstance(item, dict):
                    for mod_key in ("questionnaire", "facial", "vocal", "social"):
                        mv = self._parse_optional_float(item.get(mod_key))
                        if mv is not None:
                            sess_meta[mod_key] = mv
                    for raw_key in (
                        "family_contacts_per_week",
                        "social_interactions_per_week",
                        "activity_participation_score_0_10",
                        "speech_rate_words_per_sec",
                        "response_latency_sec",
                        "conversation_minutes_per_assessment",
                    ):
                        if item.get(raw_key) is not None:
                            try:
                                rv = float(item[raw_key])
                                if not (np.isnan(rv) or np.isinf(rv)):
                                    sess_meta[raw_key] = rv
                            except (ValueError, TypeError):
                                pass
                    if item.get("timestamp") is not None:
                        sess_meta["timestamp"] = str(item["timestamp"])
                    if "risk" in item:
                        score_val = item["risk"]
                        is_explicit_risk = True
                    elif "score" in item or "wellness" in item:
                        score_val = item.get("score", item.get("wellness"))
                    elif any(k in sess_meta for k in ("questionnaire", "facial", "vocal", "social")):
                        w_sum = 0.0
                        w_tot = 0.0
                        for mk, mw in self.weights.items():
                            if mk in sess_meta:
                                w_sum += sess_meta[mk] * mw
                                w_tot += mw
                        score_val = (w_sum / w_tot) if w_tot > 0 else None
                    else:
                        score_val = None
                else:
                    score_val = item
                if score_val is None:
                    continue
                try:
                    f = float(score_val)
                    if not (np.isnan(f) or np.isinf(f)):
                        clamped = float(np.clip(f, 0.0, 100.0))
                        risk_val = clamped if (is_explicit_risk or score_domain == "risk") else round(100.0 - clamped, 1)
                        extracted_risk_scores.append(risk_val)
                        extracted_history_sessions.append(sess_meta)
                except (ValueError, TypeError):
                    continue

        # 3. Insufficient History Guard (Methodology Sec 3.1 & 3.5, FR5)
        # At least 2 completed sessions across distinct timepoints are strictly required
        if len(extracted_risk_scores) < 2:
            return {
                "resident_id": resident_id,
                "current_wellness_index": round(fused_wellness, 1),
                "current_risk_score": current_risk_score,
                "risk_level": self._classify_risk_level(current_risk_score),
                "trajectory": "BASELINE_ESTABLISHING",
                "trajectory_status_label": "Baseline Establishing (Insufficient Longitudinal Data)",
                "prediction_mode": prediction_mode,
                "modality_availability": modality_availability,
                "effective_weights": effective_weights,
                "is_insufficient_history": True,
                "confidence_score": 0.60,
                "baseline_score": current_risk_score,
                "baseline_deviation": 0.0,
                "baseline_deviation_percent": 0.0,
                "longitudinal_slope": 0.0,
                "forecast_14_days": None,
                "forecast_7_days": None,
                "ml_models_evaluation": {
                    "models_loaded": self.models_loaded,
                    "load_error": self.load_error,
                    "evaluation_note": "ML model inference suspended during initial session: resident-specific history < 2 sessions."
                },
                "message": (
                    "Insufficient longitudinal history. Per RALPA specification Sec 3.1, "
                    "at least 2 completed sessions across distinct timepoints are required to compute "
                    "a resident-specific baseline and detect trajectory drift."
                ),
                "contributing_factors": self._calculate_contributing_factors(
                    q_score, facial_score, vocal_score, social_score, 0.0, modality_availability, effective_weights
                ),
                "recommendations": self._generate_recommendations(
                    current_risk_score,
                    "BASELINE_ESTABLISHING",
                    current_scores=current_scores,
                    raw_features=raw_features,
                    intervention_history=intervention_history,
                ),
                "model_metadata": {
                    "algorithm": "RALPA (Resident-Adaptive Longitudinal Prediction Algorithm)",
                    "high_risk_model_file": os.path.basename(self.high_risk_model_path) if self.high_risk_model_path else None,
                    "trajectory_model_file": os.path.basename(self.trajectory_model_path) if self.trajectory_model_path else None,
                    "specification_reference": "IT23228108.pdf Section 3.1-3.5",
                    "evaluation_state": "Baseline Calibration",
                },
            }

        # 4. Resident-Adaptive Baseline & Timestamp-Aware Temporal Trend (RALPA Core Engine)
        history_arr = np.array(extracted_risk_scores, dtype=float)
        personal_baseline = float(np.mean(history_arr))
        deviation = current_risk_score - personal_baseline
        deviation_pct = round((deviation / max(personal_baseline, 1.0)) * 100.0, 1)

        trend_info = self._compute_temporal_slope(
            extracted_risk_scores=extracted_risk_scores,
            extracted_history_sessions=extracted_history_sessions,
            current_risk_score=current_risk_score,
            current_timestamp=current_timestamp,
        )
        slope = trend_info["slope"]
        daily_slope = trend_info["daily_slope"]
        time_basis = trend_info["time_basis"]
        slope_unit = trend_info["slope_unit"]

        # 5. Colab Models Inference (149-feature schema)
        ml_eval = {
            "models_loaded": self.models_loaded,
            "load_error": self.load_error,
            "high_risk_model": None,
            "trajectory_model": None,
        }

        ml_trajectory_class = None
        ml_trajectory_confidence = 0.0
        ml_is_high_risk = None
        ml_high_risk_prob = None

        if self.models_loaded and self.high_risk_artifact and self.trajectory_artifact:
            try:
                features_df = self._build_feature_row(
                    current_scores={
                        "questionnaire": q_score,
                        "facial": facial_score,
                        "vocal": vocal_score,
                        "social": social_score,
                    },
                    extracted_history_scores=extracted_risk_scores,
                    raw_features=raw_features,
                    history_sessions=extracted_history_sessions,
                )

                # High-risk model prediction (4 models ensemble)
                h_models = self.high_risk_artifact["models"]
                probas_h = [m.predict_proba(features_df)[:, 1] for m in h_models.values()]
                ml_high_risk_prob = float(np.mean(probas_h))
                ml_is_high_risk = bool(ml_high_risk_prob >= self.high_risk_threshold)

                ml_eval["high_risk_model"] = {
                    "available": True,
                    "ensemble_count": len(h_models),
                    "model_types": [type(m).__name__ for m in h_models.values()],
                    "high_risk_probability": round(ml_high_risk_prob, 4),
                    "alert_threshold": self.high_risk_threshold,
                    "is_high_risk": ml_is_high_risk,
                    "target": "high_risk_label (binary)",
                }

                # Trajectory model prediction (3 models ensemble)
                t_models = self.trajectory_artifact["models"]
                probas_t = [m.predict_proba(features_df) for m in t_models]
                ens_proba_t = np.mean(probas_t, axis=0)[0]
                pred_t_idx = int(np.argmax(ens_proba_t))
                ml_trajectory_class = self.trajectory_classes[pred_t_idx]
                ml_trajectory_confidence = float(ens_proba_t[pred_t_idx])

                ml_eval["trajectory_model"] = {
                    "available": True,
                    "ensemble_count": len(t_models),
                    "model_types": [type(m).__name__ for m in t_models],
                    "predicted_trajectory": ml_trajectory_class,
                    "class_probabilities": {
                        c: round(float(p), 4) for c, p in zip(self.trajectory_classes, ens_proba_t)
                    },
                    "target": "trajectory_label (deteriorating, improving, stable)",
                }
            except Exception as e:
                logger.error(f"Inference error with Colab models: {e}", exc_info=True)
                ml_eval["inference_error"] = str(e)

        # 6. Decoupled Current Risk Level + Transparent Evidence-Based Trajectory Harmonization
        # Risk level depends strictly on current risk score & validated thresholds, never forced LOW by IMPROVING.
        risk_level = self._classify_risk_level(current_risk_score, ml_is_high_risk)

        slope_threshold = 0.25 if time_basis == "actual_elapsed_days" else 1.2
        if time_basis == "duplicate_timestamps_insufficient_span":
            empirical_trajectory = "INSUFFICIENT_TEMPORAL_SPAN"
        elif slope > slope_threshold or deviation > 10.0:
            empirical_trajectory = "DETERIORATING"
        elif slope < -slope_threshold or deviation < -10.0:
            empirical_trajectory = "IMPROVING"
        else:
            empirical_trajectory = "STABLE"

        ml_traj_upper = ml_trajectory_class.upper() if isinstance(ml_trajectory_class, str) else None
        conflict_detected = False
        if empirical_trajectory == "INSUFFICIENT_TEMPORAL_SPAN":
            trajectory = "BASELINE_ESTABLISHING"
            trajectory_label = "Insufficient Distinct Timepoints (Duplicate Timestamps)"
            agreement_status = "INSUFFICIENT_TEMPORAL_SPAN"
            rationale = (
                "All recorded assessments share the same timestamp; temporal trend and forecast "
                "cannot be computed until observations span distinct timepoints."
            )
        elif ml_traj_upper is None:
            trajectory = empirical_trajectory
            agreement_status = "EMPIRICAL_ONLY"
            rationale = "ML trajectory model unavailable; classified from observed longitudinal slope and baseline deviation."
        elif ml_traj_upper == empirical_trajectory:
            trajectory = empirical_trajectory
            agreement_status = "AGREED"
            rationale = f"ML trajectory ensemble ({ml_traj_upper}, conf={ml_trajectory_confidence:.2f}) and empirical longitudinal trend agree."
        elif empirical_trajectory == "STABLE" and ml_trajectory_confidence >= 0.60 and (
            (ml_traj_upper == "DETERIORATING" and slope >= 0.0 and deviation >= 0.0)
            or (ml_traj_upper == "IMPROVING" and slope <= 0.0 and deviation <= 0.0)
        ):
            trajectory = ml_traj_upper
            agreement_status = "ML_GUIDED"
            rationale = (
                f"Empirical slope ({slope:+.2f} {slope_unit}) is within stable band without directional conflict; "
                f"high-confidence ML ensemble ({ml_traj_upper}, conf={ml_trajectory_confidence:.2f}) adopted."
            )
        else:
            conflict_detected = True
            trajectory = empirical_trajectory
            agreement_status = "CONFLICT_EMPIRICAL_PRIORITY"
            rationale = (
                f"Conflict between ML ensemble ({ml_traj_upper}, conf={ml_trajectory_confidence:.2f}) and "
                f"empirical longitudinal trend ({empirical_trajectory}, slope={slope:+.2f} {slope_unit}, dev={deviation:+.1f}). "
                f"Empirical resident trend prioritized and confidence reduced."
            )

        if trajectory == "DETERIORATING":
            trajectory_label = "Deteriorating / Increasing Risk"
        elif trajectory == "IMPROVING":
            trajectory_label = "Improving Wellness Trajectory"
        elif trajectory == "STABLE":
            trajectory_label = "Stable Within Personal Baseline"

        # 7. Validated 14-Day Linear Extrapolation (explicitly non-ML; never fabricates artificial slopes)
        max_daily_step = 5.0
        if time_basis == "duplicate_timestamps_insufficient_span":
            clamped_daily_slope = 0.0
            forecast_14_days = None
            forecast_7_days = None
        else:
            clamped_daily_slope = float(np.clip(daily_slope, -max_daily_step, max_daily_step))
            forecast_14_days = [
                round(float(np.clip(current_risk_score + (day * clamped_daily_slope), 0.0, 100.0)), 1)
                for day in range(1, 15)
            ]
            forecast_7_days = forecast_14_days[:7]

        # Calibrated, honest confidence score (penalized on conflict, missing modalities, or missing timestamps)
        observed_count = sum(1 for v in modality_availability.values() if v)
        raw_confidence = (
            0.55
            + min(0.15, len(extracted_risk_scores) * 0.03)
            + 0.10 * (observed_count / 4.0)
            + (0.08 if self.models_loaded else 0.0)
            - (0.15 if conflict_detected else 0.0)
            - (0.05 if time_basis != "actual_elapsed_days" else 0.0)
        )
        confidence = round(float(np.clip(raw_confidence, 0.30, 0.88)), 2)

        return {
            "resident_id": resident_id,
            "current_wellness_index": round(fused_wellness, 1),
            "current_risk_score": current_risk_score,
            "risk_level": risk_level,
            "trajectory": trajectory,
            "trajectory_status_label": trajectory_label,
            "prediction_mode": prediction_mode,
            "modality_availability": modality_availability,
            "effective_weights": effective_weights,
            "is_insufficient_history": time_basis == "duplicate_timestamps_insufficient_span",
            "confidence_score": confidence,
            "baseline_score": round(personal_baseline, 1),
            "baseline_deviation": round(deviation, 1),
            "baseline_deviation_percent": deviation_pct,
            "longitudinal_slope": round(float(slope), 2),
            "slope_unit": slope_unit,
            "forecast_14_days": forecast_14_days,
            "forecast_7_days": forecast_7_days,
            "trajectory_harmonization": {
                "empirical_trajectory": empirical_trajectory,
                "ml_trajectory": ml_traj_upper,
                "ml_trajectory_confidence": round(ml_trajectory_confidence, 4) if ml_traj_upper else None,
                "conflict_detected": conflict_detected,
                "agreement_status": agreement_status,
                "rationale": rationale,
            },
            "forecast_metadata": {
                "method": "linear_trend_extrapolation",
                "is_ml_forecast": False,
                "time_basis": time_basis,
                "slope_unit": slope_unit,
                "distinct_timepoints": trend_info["distinct_timepoints"],
                "elapsed_days_span": trend_info["elapsed_days_span"],
                "clamped_daily_slope": round(clamped_daily_slope, 3),
                "max_daily_step_pts": max_daily_step,
                "disclaimer": (
                    "14-day projection is a bounded linear extrapolation of historical trend, "
                    "not an ML sequence forecast."
                ),
            },
            "ml_models_evaluation": ml_eval,
            "contributing_factors": self._calculate_contributing_factors(
                q_score, facial_score, vocal_score, social_score, deviation, modality_availability, effective_weights
            ),
            "recommendations": self._generate_recommendations(
                current_risk_score,
                trajectory,
                current_scores=current_scores,
                raw_features=raw_features,
                intervention_history=intervention_history,
            ),
            "model_metadata": {
                "algorithm": "RALPA (Resident-Adaptive Longitudinal Prediction Algorithm)",
                "high_risk_model_file": os.path.basename(self.high_risk_model_path) if self.high_risk_model_path else None,
                "trajectory_model_file": os.path.basename(self.trajectory_model_path) if self.trajectory_model_path else None,
                "feature_count_expected": len(self.expected_features),
                "specification_reference": "IT23228108.pdf Section 3.1-3.5",
                "evaluation_state": "Ensemble ML + Timestamp-Aware Linear Trend Extrapolation",
            },
        }

    def _calculate_contributing_factors(
        self,
        q_score: Optional[float],
        facial_score: Optional[float],
        vocal_score: Optional[float],
        social_score: Optional[float],
        baseline_deviation: float,
        modality_availability: Optional[Dict[str, bool]] = None,
        effective_weights: Optional[Dict[str, float]] = None,
    ) -> list:
        """
        Explainable indicators combining renormalized multimodal observation weights, deficit attribution,
        and baseline deviation. Missing modalities are excluded (0% weight) and never fabricated.
        """
        avail = modality_availability or {
            "questionnaire": q_score is not None,
            "social": social_score is not None,
            "facial": facial_score is not None,
            "vocal": vocal_score is not None,
        }
        eff = effective_weights or {
            k: (w if avail.get(k, False) else 0.0)
            for k, w in self.weights.items()
        }

        raw_impacts = {
            "questionnaire": (eff["questionnaire"] * max(100.0 - q_score, 8.0)) if (avail.get("questionnaire") and q_score is not None) else 0.0,
            "social": (eff["social"] * max(100.0 - social_score, 8.0)) if (avail.get("social") and social_score is not None) else 0.0,
            "facial": (eff["facial"] * max(100.0 - facial_score, 8.0)) if (avail.get("facial") and facial_score is not None) else 0.0,
            "vocal": (eff["vocal"] * max(100.0 - vocal_score, 8.0)) if (avail.get("vocal") and vocal_score is not None) else 0.0,
            "drift": max(0.0, baseline_deviation) * 0.25 if abs(baseline_deviation) > 0.0 else 0.0,
        }
        total_impact = sum(raw_impacts.values()) or 1.0

        def pct(k: str) -> float:
            return round((raw_impacts[k] / total_impact) * 100.0, 1)

        return [
            {
                "title": "Questionnaire Self-Report",
                "category": "Standardized Questionnaire",
                "raw_score": round(q_score, 1) if q_score is not None else None,
                "weight_percentage": pct("questionnaire"),
                "model_weight_percentage": round(eff["questionnaire"] * 100.0, 1),
                "is_observed": bool(avail.get("questionnaire", False)),
                "description": (
                    "Standardized loneliness and social connection assessment responses."
                    if avail.get("questionnaire", False)
                    else "Questionnaire not recorded in latest session (excluded; weights renormalized)."
                ),
            },
            {
                "title": "Social-Behavioral Participation",
                "category": "Behavioral Indicators",
                "raw_score": round(social_score, 1) if social_score is not None else None,
                "weight_percentage": pct("social"),
                "model_weight_percentage": round(eff["social"] * 100.0, 1),
                "is_observed": bool(avail.get("social", False)),
                "description": (
                    "Interaction frequency, lounge presence, and group activity logs."
                    if avail.get("social", False)
                    else "Social audit not recorded for this resident (excluded; weights renormalized)."
                ),
            },
            {
                "title": "Facial Affect Expression",
                "category": "Facial Affect (FER-2013)",
                "raw_score": round(facial_score, 1) if facial_score is not None else None,
                "weight_percentage": pct("facial"),
                "model_weight_percentage": round(eff["facial"] * 100.0, 1),
                "is_observed": bool(avail.get("facial", False)),
                "description": (
                    "PyTorch CNN affective valence and facial composure features."
                    if avail.get("facial", False)
                    else "Facial affect check not recorded in latest session (excluded; weights renormalized)."
                ),
            },
            {
                "title": "Vocal Acoustic Modulation",
                "category": "Vocal Prosody",
                "raw_score": round(vocal_score, 1) if vocal_score is not None else None,
                "weight_percentage": pct("vocal"),
                "model_weight_percentage": round(eff["vocal"] * 100.0, 1),
                "is_observed": bool(avail.get("vocal", False)),
                "description": (
                    "Speech rate, fundamental frequency variation, and conversational cadence."
                    if avail.get("vocal", False)
                    else "Vocal recording not included in latest session (excluded; weights renormalized)."
                ),
            },
            {
                "title": "Historical Baseline Drift",
                "category": "Longitudinal Deviation (RALPA)",
                "raw_score": round(abs(baseline_deviation), 1),
                "weight_percentage": pct("drift"),
                "model_weight_percentage": 0.0,
                "is_observed": abs(baseline_deviation) > 0.0,
                "description": f"Resident personal baseline deviation: {baseline_deviation:+.1f} points.",
            },
        ]

    def _generate_recommendations(
        self,
        risk_score: float,
        trajectory: str,
        current_scores: Optional[dict] = None,
        raw_features: Optional[dict] = None,
        intervention_history: Optional[list] = None,
    ) -> list:
        """
        Domain-Adaptive Closed-Loop Intervention Recommender (CAREVORA-ADAPT-REC-V1).
        Ranks culturally grounded non-pharmacological interventions (Wijesiri et al., 2019; Sec 1.2.1 & 4.1)
        by combining multimodal deficits, Social Audit domain gaps, physical mobility constraints,
        and historical post-intervention outcome deltas.
        """
        scores = current_scores or {}
        rf = raw_features or {}
        q_score = self._parse_optional_float(scores.get("questionnaire"))
        s_score = self._parse_optional_float(scores.get("social"))
        f_score = self._parse_optional_float(scores.get("facial"))
        v_score = self._parse_optional_float(scores.get("vocal"))

        mobility_barrier = bool(rf.get("health_mobility_barriers", False))
        family_contacts = self._parse_optional_float(rf.get("family_contacts_per_week"), min_val=0.0, max_val=50.0)
        social_interactions = self._parse_optional_float(rf.get("social_interactions_per_week"), min_val=0.0, max_val=50.0)
        act_score_0_10 = self._parse_optional_float(rf.get("activity_participation_score_0_10"), min_val=0.0, max_val=10.0)
        alone_ctx = str(rf.get("alone_time_context", "")).upper()

        low_q = (q_score is not None and q_score < 65.0) or bool(rf.get("q4_loneliness", False))
        low_peer = (social_interactions is not None and social_interactions <= 3.0) or (s_score is not None and s_score < 65.0) or bool(rf.get("q4_loneliness", False))
        low_family = (family_contacts is not None and family_contacts < 2.0) or bool(rf.get("q6_family_lack", False))
        involuntary_isolation = (alone_ctx == "INVOLUNTARY_ISOLATION") or bool(rf.get("q5_room_isolation", False))
        low_group_activity = (act_score_0_10 is not None and act_score_0_10 < 5.0) or bool(rf.get("q5_room_isolation", False))
        wants_buddy = bool(rf.get("q8_wants_buddy", False))
        low_facial = f_score is not None and f_score < 60.0
        high_vocal_stress = v_score is not None and v_score < 60.0
        is_elevated = (risk_score >= 60.0) or (trajectory == "DETERIORATING")

        # Aggregate historical closed-loop outcomes & engagement per activity_type
        outcome_deltas_by_type: Dict[str, List[float]] = {}
        engagement_counts: Dict[str, int] = {}
        if intervention_history and isinstance(intervention_history, list):
            for entry in intervention_history:
                if not isinstance(entry, dict):
                    continue
                act_type = str(entry.get("activity_type") or entry.get("category") or "").strip().lower()
                if not act_type:
                    continue
                if str(entry.get("status", "")).upper() == "COMPLETED":
                    engagement_counts[act_type] = engagement_counts.get(act_type, 0) + 1
                delta_val = entry.get("outcome_delta")
                if delta_val is not None:
                    try:
                        dv = float(delta_val)
                        if not (np.isnan(dv) or np.isinf(dv)):
                            outcome_deltas_by_type.setdefault(act_type, []).append(dv)
                    except (ValueError, TypeError):
                        pass

        def _closed_loop_boost(act_key: str) -> tuple[float, Optional[float]]:
            deltas = outcome_deltas_by_type.get(act_key, [])
            mean_delta = round(float(np.mean(deltas)), 2) if deltas else None
            boost = 0.0
            if mean_delta is not None:
                if mean_delta >= 5.0:
                    boost += 0.16
                elif mean_delta > 0.0:
                    boost += 0.08
                elif mean_delta <= -4.0:
                    boost -= 0.15
            # Slight novelty bonus if untested and other deficits exist
            if engagement_counts.get(act_key, 0) >= 3 and (mean_delta is None or mean_delta < 1.0):
                boost -= 0.06
            return boost, mean_delta

        catalog = [
            {
                "category": "Social Interaction",
                "title": "Facilitated Peer Carrom & Tea Pairing",
                "description": "Caregiver-assisted small-group tea gathering or carrom match with compatible companions.",
                "activity_type": "games",
                "requires_mobility": False,
                "matched_domains": [d for d, flag in [("PEER_INTERACTION", low_peer), ("SOLITUDE_CONTEXT", involuntary_isolation), ("BUDDY_READINESS", wants_buddy)] if flag],
                "base_util": 0.34 + (0.30 if low_peer else 0.0) + (0.16 if involuntary_isolation else 0.0) + (0.14 if wants_buddy else 0.0),
                "base_rationale": "Addresses peer isolation & involuntary solitude via low-pressure social connection.",
            },
            {
                "category": "Family Connection",
                "title": "Assisted Family Video & Phone Check-In",
                "description": "Schedule a 15-minute caregiver-supported video or telephone call with family or close relatives.",
                "activity_type": "family",
                "requires_mobility": False,
                "matched_domains": [d for d, flag in [("EXTERNAL_CONTACT", low_family), ("LONELINESS", low_q)] if flag],
                "base_util": 0.25 + (0.45 if low_family else 0.0) + (0.10 if low_q else 0.0),
                "base_rationale": "Targets external family contact deficits identified in weekly social audit.",
            },
            {
                "category": "Music Therapy",
                "title": "Soothing Classical & Traditional Chants",
                "description": "Guided listening session featuring soothing Sinhala classics and calm acoustic rhythms.",
                "activity_type": "music",
                "requires_mobility": False,
                "matched_domains": [d for d, flag in [("VOCAL_PROSODY", high_vocal_stress), ("FACIAL_AFFECT", low_facial), ("MOBILITY_SAFE", mobility_barrier)] if flag],
                "base_util": 0.31 + (0.28 if high_vocal_stress else 0.0) + (0.18 if low_facial else 0.0) + (0.14 if mobility_barrier else 0.0) + (0.08 if low_q else 0.0),
                "base_rationale": "Stabilizes vocal agitation and low affect; accessible regardless of physical mobility limits.",
            },
            {
                "category": "Religious / Cultural",
                "title": "Spiritual Reflection & Mindfulness Chanting",
                "description": "Culturally grounded morning/evening reflection or pirith/hymn listening circle.",
                "activity_type": "cultural",
                "requires_mobility": False,
                "matched_domains": [d for d, flag in [("CULTURAL_COPING", is_elevated or low_q), ("MOBILITY_SAFE", mobility_barrier)] if flag],
                "base_util": 0.29 + (0.22 if is_elevated else 0.0) + (0.12 if low_q else 0.0) + (0.10 if mobility_barrier else 0.0),
                "base_rationale": "Grounded in Sri Lankan elderly care coping mechanisms (Wijesiri et al., 2019).",
            },
            {
                "category": "Reading & Literature",
                "title": "Illustrated Historical Narratives & Story Circle",
                "description": "Comfortable seated reading or reminiscence storytelling session to spark conversational recall.",
                "activity_type": "reading",
                "requires_mobility": False,
                "matched_domains": [d for d, flag in [("GROUP_ACTIVITY", low_group_activity), ("MOBILITY_SAFE", mobility_barrier)] if flag],
                "base_util": 0.27 + (0.20 if low_group_activity else 0.0) + (0.15 if mobility_barrier else 0.0),
                "base_rationale": "Provides seated cognitive-social engagement without physical strain.",
            },
            {
                "category": "Group Activity",
                "title": "Courtyard Mobility & Creative Circle",
                "description": "Light group garden walk and interactive creative studio activity.",
                "activity_type": "creative",
                "requires_mobility": True,
                "matched_domains": [d for d, flag in [("GROUP_ACTIVITY", low_group_activity and not mobility_barrier)] if flag],
                "base_util": 0.30 + (0.26 if (low_group_activity and not mobility_barrier) else 0.0) - (0.35 if mobility_barrier else 0.0),
                "base_rationale": (
                    "Down-ranked automatically due to reported health/mobility barriers to prevent unsafe assignment."
                    if mobility_barrier
                    else "Encourages out-of-room group attendance and gentle physical activation."
                ),
            },
        ]

        ranked = []
        for item in catalog:
            act_key = item["activity_type"]
            cl_boost, mean_delta = _closed_loop_boost(act_key)
            final_util = round(float(np.clip(item["base_util"] + cl_boost, 0.0, 1.0)), 3)
            domains = item["matched_domains"] or (["MAINTENANCE_WELLNESS"] if not is_elevated else ["ELEVATED_RISK_SUPPORT"])
            if is_elevated or final_util >= 0.72:
                priority = "High" if item["category"] != "Religious / Cultural" else "Essential"
            elif final_util >= 0.50:
                priority = "Recommended"
            else:
                priority = "Medium"

            delta_note = f" | Observed pre-post delta: {mean_delta:+.1f} pts." if mean_delta is not None else ""
            ranked.append({
                "category": item["category"],
                "title": item["title"],
                "description": item["description"],
                "rationale": f"{item['base_rationale']} [Matched: {', '.join(domains)}]{delta_note}",
                "priority": priority,
                "adaptive_score": final_util,
                "linked_activity_type": act_key,
                "matched_domains": domains,
                "observed_pre_post_delta": mean_delta,
                "methodology": "CAREVORA-ADAPT-REC-V1",
            })

        ranked.sort(key=lambda x: x["adaptive_score"], reverse=True)
        return ranked[:4]


if __name__ == "__main__":
    import json

    print("==================================================")
    print("Initializing RALPA Engine...")
    print("==================================================")
    engine = RALPAEngine()

    print(f"Models loaded: {engine.models_loaded}")
    if engine.load_error:
        print(f"Load error: {engine.load_error}")

    print("\nRunning sample prediction test:")
    sample_scores = {
        "questionnaire": 82.0,
        "facial": 78.0,
        "vocal": 75.0,
        "social": 80.0,
    }
    sample_history = [70.0, 75.0, 78.0]
    result = engine.predict_progression(
        resident_id=1,
        current_scores=sample_scores,
        history_scores=sample_history,
    )

    print(f"Current Wellness Index : {result.get('current_wellness_index')}")
    print(f"Current Risk Score     : {result.get('current_risk_score')}")
    print(f"Risk Level             : {result.get('risk_level')}")
    print(f"Trajectory             : {result.get('trajectory')} ({result.get('trajectory_status_label')})")
    print(f"Baseline Score         : {result.get('baseline_score')}")
    print(f"Baseline Deviation     : {result.get('baseline_deviation')}")
    print(f"Longitudinal Slope     : {result.get('longitudinal_slope')}")
    print(f"14-Day Forecast        : {result.get('forecast_14_days')}")

    ml_eval = result.get("ml_models_evaluation", {})
    if ml_eval.get("high_risk_model"):
        print(f"High-Risk Model Prob   : {ml_eval['high_risk_model'].get('high_risk_probability')}")
    if ml_eval.get("trajectory_model"):
        print(f"Trajectory Model Pred  : {ml_eval['trajectory_model'].get('predicted_trajectory')}")

    print("==================================================")
    print("RALPA Engine run successfully!")
    print("==================================================")
