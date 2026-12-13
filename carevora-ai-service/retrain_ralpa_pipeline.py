"""
CAREVORA – Phase 4 Reproducible RALPA Retraining & Probability Recalibration Pipeline
Component: J26-IT-421 (Carevora Emotional Wellness & RALPA Trajectory Engine)

Purpose:
  Provides a leak-free, version-pinned retraining and probability recalibration pipeline
  for future ethically approved real elderly-care longitudinal datasets.

Key Guarantees:
  1. Enforces resident-level train / validation / test split with zero resident overlap.
  2. Constructs strictly causal resident-specific baseline & temporal trend features.
  3. Calibrates binary high-risk probabilities on the validation split only.
  4. Tunes the high-risk alert threshold strictly on the validation split (never on test).
  5. Records exact runtime versions (scikit-learn, lightgbm, numpy, pandas), feature
     order, dataset origin, and held-out test metrics alongside the saved artifact.
  6. Never overwrites deployed production models by default; writes to a versioned
     candidate directory until clinical review approves promotion.
"""

from __future__ import annotations

import argparse
import json
import os
from datetime import datetime, timezone
from typing import Any, Dict, List, Optional, Tuple

import joblib
import lightgbm as lgb
import numpy as np
import pandas as pd
import sklearn
from sklearn.calibration import CalibratedClassifierCV
from sklearn.ensemble import HistGradientBoostingClassifier
from sklearn.frozen import FrozenEstimator
from sklearn.impute import SimpleImputer
from sklearn.linear_model import LogisticRegression
from sklearn.metrics import (
    accuracy_score,
    brier_score_loss,
    f1_score,
    roc_auc_score,
)
from sklearn.pipeline import Pipeline
from sklearn.preprocessing import StandardScaler

import evaluate_ralpa_methodology as eval_mod

REQUIRED_REAL_SCHEMA_COLUMNS = [
    "resident_id",
    "visit_month",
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
    "true_risk_score_0_100",
    "future_high_risk",
    "trajectory_label",
]


def select_optimal_threshold_on_validation(
    y_val: np.ndarray,
    val_probs: np.ndarray,
    grid: Optional[np.ndarray] = None,
) -> Tuple[float, float]:
    """
    Tunes binary classification threshold STRICTLY on validation probabilities
    to maximize F1-score. Never touches the held-out test split.
    """
    if grid is None:
        grid = np.linspace(0.20, 0.80, 61)
    best_thr = 0.50
    best_f1 = -1.0
    for thr in grid:
        preds = (val_probs >= thr).astype(int)
        score = float(f1_score(y_val, preds, zero_division=0))
        if score > best_f1:
            best_f1 = score
            best_thr = float(thr)
    return round(best_thr, 4), round(best_f1 * 100.0, 2)


def train_and_recalibrate_ralpa(
    eval_df: pd.DataFrame,
    feature_cols: List[str],
    data_origin: str = "SYNTHETIC_DRY_RUN",
    seed: int = 42,
    output_dir: Optional[str] = None,
) -> Dict[str, Any]:
    """
    Trains candidate high-risk & trajectory ensembles on train_df, calibrates binary
    probabilities and tunes threshold on val_df ONLY, and reports unbiased test metrics.
    """
    train_df, val_df, test_df = eval_mod.split_by_resident(
        eval_df, train_ratio=0.60, val_ratio=0.20, seed=seed
    )

    X_tr, X_va, X_te = train_df[feature_cols], val_df[feature_cols], test_df[feature_cols]
    y_bin_tr = train_df["future_high_risk"].to_numpy(dtype=int)
    y_bin_va = val_df["future_high_risk"].to_numpy(dtype=int)
    y_bin_te = test_df["future_high_risk"].to_numpy(dtype=int)

    y_traj_tr = train_df["trajectory_label"].to_numpy(dtype=str)
    y_traj_te = test_df["trajectory_label"].to_numpy(dtype=str)

    # 1. High-risk binary ensemble (3 complementary families)
    hr_models = {
        "lgb": Pipeline([
            ("imp", SimpleImputer(strategy="median")),
            ("clf", lgb.LGBMClassifier(n_estimators=120, learning_rate=0.05, random_state=seed, verbose=-1)),
        ]),
        "lr": Pipeline([
            ("imp", SimpleImputer(strategy="median")),
            ("scaler", StandardScaler()),
            ("clf", LogisticRegression(max_iter=1000, random_state=seed)),
        ]),
        "hgb": Pipeline([
            ("imp", SimpleImputer(strategy="median")),
            ("clf", HistGradientBoostingClassifier(max_iter=120, learning_rate=0.05, random_state=seed)),
        ]),
    }

    calibrated_hr_models = {}
    val_probs_uncal_list = []
    val_probs_cal_list = []
    test_probs_uncal_list = []
    test_probs_cal_list = []

    for name, est in hr_models.items():
        est.fit(X_tr, y_bin_tr)
        val_probs_uncal_list.append(est.predict_proba(X_va)[:, 1])
        test_probs_uncal_list.append(est.predict_proba(X_te)[:, 1])

        # Sigmoid (Platt) calibration fitted strictly on validation split using FrozenEstimator
        cal = CalibratedClassifierCV(FrozenEstimator(est), method="sigmoid")
        cal.fit(X_va, y_bin_va)
        calibrated_hr_models[name] = cal
        val_probs_cal_list.append(cal.predict_proba(X_va)[:, 1])
        test_probs_cal_list.append(cal.predict_proba(X_te)[:, 1])

    val_prob_uncal = np.mean(val_probs_uncal_list, axis=0)
    val_prob_cal = np.mean(val_probs_cal_list, axis=0)
    test_prob_uncal = np.mean(test_probs_uncal_list, axis=0)
    test_prob_cal = np.mean(test_probs_cal_list, axis=0)

    tuned_threshold, val_tuned_f1 = select_optimal_threshold_on_validation(y_bin_va, val_prob_cal)
    test_pred_bin = (test_prob_cal >= tuned_threshold).astype(int)

    # 2. 3-Class trajectory ensemble
    traj_models = [
        Pipeline([
            ("imp", SimpleImputer(strategy="median")),
            ("clf", lgb.LGBMClassifier(n_estimators=120, learning_rate=0.05, random_state=seed, verbose=-1)),
        ]),
        Pipeline([
            ("imp", SimpleImputer(strategy="median")),
            ("scaler", StandardScaler()),
            ("clf", LogisticRegression(max_iter=1000, random_state=seed)),
        ]),
    ]
    for m in traj_models:
        m.fit(X_tr, y_traj_tr)

    traj_classes = [str(c) for c in traj_models[0].named_steps["clf"].classes_]
    test_prob_traj = np.mean([m.predict_proba(X_te) for m in traj_models], axis=0)
    test_pred_traj = np.array([traj_classes[int(np.argmax(p))] for p in test_prob_traj], dtype=str)

    summary = {
        "schema_version": "ralpa_retrain_candidate_v1",
        "trained_at_utc": datetime.now(timezone.utc).isoformat(),
        "data_origin": data_origin,
        "runtime_versions": {
            "scikit_learn": sklearn.__version__,
            "lightgbm": lgb.__version__,
            "numpy": np.__version__,
            "pandas": pd.__version__,
        },
        "feature_count": len(feature_cols),
        "tuned_threshold_from_validation": tuned_threshold,
        "validation_tuned_f1": val_tuned_f1,
        "calibration_diagnostics_test": {
            "brier_score_uncalibrated": round(float(brier_score_loss(y_bin_te, test_prob_uncal)), 4),
            "brier_score_calibrated": round(float(brier_score_loss(y_bin_te, test_prob_cal)), 4),
        },
        "held_out_test_metrics": {
            "binary_accuracy": round(float(accuracy_score(y_bin_te, test_pred_bin)) * 100.0, 2),
            "binary_f1": round(float(f1_score(y_bin_te, test_pred_bin, zero_division=0)) * 100.0, 2),
            "binary_roc_auc": round(float(roc_auc_score(y_bin_te, test_prob_cal)), 4),
            "trajectory_accuracy": round(float(accuracy_score(y_traj_te, test_pred_traj)) * 100.0, 2),
            "trajectory_macro_f1": round(float(f1_score(y_traj_te, test_pred_traj, average="macro", zero_division=0)) * 100.0, 2),
        },
    }

    if output_dir is not None:
        os.makedirs(output_dir, exist_ok=True)
        joblib.dump(
            {
                "models": calibrated_hr_models,
                "features": feature_cols,
                "threshold": tuned_threshold,
                "metadata": summary,
            },
            os.path.join(output_dir, "candidate_high_risk_model.joblib"),
        )
        joblib.dump(
            {
                "models": traj_models,
                "features": feature_cols,
                "classes": traj_classes,
                "metadata": summary,
            },
            os.path.join(output_dir, "candidate_trajectory_model.joblib"),
        )
        with open(os.path.join(output_dir, "candidate_retrain_manifest.json"), "w", encoding="utf-8") as f:
            json.dump(summary, f, indent=2)

    return summary


def main() -> None:
    parser = argparse.ArgumentParser(description="CAREVORA RALPA Reproducible Retraining & Recalibration Pipeline")
    parser.add_argument("--csv", type=str, default=None, help="Path to approved real-world longitudinal CSV")
    parser.add_argument("--output-dir", type=str, default=None, help="Optional directory to save candidate artifacts")
    parser.add_argument("--seed", type=int, default=42)
    args = parser.parse_args()

    if args.csv:
        df = pd.read_csv(args.csv)
        missing = [c for c in REQUIRED_REAL_SCHEMA_COLUMNS if c not in df.columns]
        if missing:
            raise ValueError(f"Input CSV is missing required real-world schema columns: {missing}")
        data_origin = f"APPROVED_EXTERNAL_CSV:{os.path.basename(args.csv)}"
        eval_df = df
    else:
        _, eval_df, _ = eval_mod.generate_longitudinal_cohort(n_residents=150, n_visits=10, seed=args.seed)
        data_origin = "SYNTHETIC_DRY_RUN_NO_REAL_DATA"

    feature_cols = [
        c for c in eval_df.columns
        if c not in {"resident_id", "regime", "next_risk_0_100", "next_delta_vs_base", "future_high_risk", "trajectory_label"}
        and pd.api.types.is_numeric_dtype(eval_df[c])
    ]
    summary = train_and_recalibrate_ralpa(
        eval_df=eval_df,
        feature_cols=feature_cols,
        data_origin=data_origin,
        seed=args.seed,
        output_dir=args.output_dir,
    )
    print(json.dumps(summary, indent=2))


if __name__ == "__main__":
    main()
