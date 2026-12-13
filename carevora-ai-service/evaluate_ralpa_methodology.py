"""
CAREVORA – RALPA Comparative Experimental Evaluation & Ablation Suite (Methodology Sec 3.3, 3.4, 3.5)
Component: J26-IT-421 (Carevora Emotional Wellness & RALPA Trajectory Engine)

Implements a fair, leak-free experimental comparison between:
  Model 1: Non-Personalized Machine-Learning Model (static multimodal features, no resident baseline)
  Model 2: Population-Level Model (training-cohort population curves & population-relative deviations, no individual resident baseline)
  Model 3: Current-State Prediction Model (single latest fused observation only, no history/deviation/trend)
  Model 4: Proposed RALPA Model (multimodal fusion + resident-specific causal baseline + deviation + temporal trend)

Also evaluates:
  - Equivalent model families separately: Logistic Regression / Ridge AND LightGBM
  - Deployed 149-feature RALPA ensemble (carevora_high_risk_model + carevora_trajectory_model) on the identical held-out test split
  - 4-stage Ablation Study (Current-State -> +Multimodal -> +Resident Baseline -> +Temporal Trend / Full RALPA)

Dataset Transparency:
  - Uses a reproducible synthetic longitudinal cohort (zero real elderly-care resident records available).
  - Clearly labels all outputs as SYNTHETIC and states that empirical clinical validation is pending.
"""

from __future__ import annotations

import json
import os
from datetime import datetime, timezone
from typing import Any, Dict, List, Optional, Tuple

import lightgbm as lgb
import numpy as np
import pandas as pd
from sklearn.impute import SimpleImputer
from sklearn.linear_model import LogisticRegression, Ridge
from sklearn.metrics import (
    accuracy_score,
    confusion_matrix,
    f1_score,
    mean_absolute_error,
    precision_recall_fscore_support,
    precision_score,
    recall_score,
    roc_auc_score,
    root_mean_squared_error,
)
from sklearn.pipeline import Pipeline
from sklearn.preprocessing import StandardScaler

from ralpa_engine import CORE_BASE_FEATURES, RALPAEngine

TRAJECTORY_LABELS = ["deteriorating", "improving", "stable"]
BINARY_LABELS = [0, 1]
BINARY_LABEL_NAMES = ["Not High Risk", "High Risk"]


def _causal_ols_slope(series: pd.Series) -> pd.Series:
    """
    Strictly causal OLS slope of risk over prior visits (shift(1) excluded future):
    For visit index i, uses observations [0..i] (up to and including current visit i, never > i).
    Requires >= 2 observations; returns 0.0 for the first observation.
    """
    vals = series.to_numpy(dtype=float)
    slopes = np.zeros(len(vals), dtype=float)
    for i in range(1, len(vals)):
        y = vals[: i + 1]
        x = np.arange(i + 1, dtype=float)
        if np.std(x) > 0:
            slopes[i] = float(np.polyfit(x, y, 1)[0])
    return pd.Series(slopes, index=series.index)


def generate_longitudinal_cohort(
    n_residents: int = 150,
    n_visits: int = 10,
    seed: int = 42,
) -> Tuple[pd.DataFrame, Dict[str, Any]]:
    """
    Generates a reproducible SYNTHETIC longitudinal multimodal elderly-care cohort with:
      - Distinct resident-specific baselines across Questionnaire, Social, Facial, and Vocal modalities
      - Realistic observation noise and transient fluctuations
      - Sustained trajectory regimes (stable, improving, deteriorating)
      - Strictly causal resident-specific baseline & temporal trend features (no future leakage)

    Returns:
      (eval_df, raw_cohort_meta)
    """
    rng = np.random.default_rng(seed)
    rows: List[Dict[str, Any]] = []

    for rid in range(1, n_residents + 1):
        regime = str(rng.choice(["stable", "improving", "deteriorating"], p=[0.42, 0.26, 0.32]))
        base_q = float(rng.uniform(48.0, 90.0))
        base_f = float(rng.uniform(48.0, 88.0))
        base_v = float(rng.uniform(48.0, 88.0))
        base_s = float(rng.uniform(45.0, 90.0))
        drift_rate = float(rng.uniform(2.6, 5.2))

        for visit in range(1, n_visits + 1):
            drift = 0.0
            if regime == "deteriorating":
                drift = -max(0.0, float(visit - 2)) * drift_rate
            elif regime == "improving":
                drift = max(0.0, float(visit - 2)) * (drift_rate * 0.85)

            q = float(np.clip(base_q + drift + rng.normal(0, 4.5), 8.0, 98.0))
            f = float(np.clip(base_f + drift * 0.85 + rng.normal(0, 5.5), 8.0, 98.0))
            v = float(np.clip(base_v + drift * 0.80 + rng.normal(0, 5.5), 8.0, 98.0))
            s = float(np.clip(base_s + drift * 0.90 + rng.normal(0, 5.0), 8.0, 98.0))

            # Unified research fusion weights: 0.40 Q, 0.25 S, 0.20 F, 0.15 V
            wellness = 0.40 * q + 0.25 * s + 0.20 * f + 0.15 * v
            risk_0_100 = float(np.clip(100.0 - wellness, 0.0, 100.0))

            facial_happy = float(np.clip(f / 100.0, 0.0, 1.0))
            facial_sad = float(np.clip((100.0 - f) / 100.0 * 0.65, 0.0, 1.0))
            facial_neutral = max(0.0, 1.0 - facial_happy - facial_sad)

            rows.append({
                "resident_id": rid,
                "visit_month": visit,
                "regime": regime,
                "q_score_0_100": round(q, 2),
                "s_score_0_100": round(s, 2),
                "f_score_0_100": round(f, 2),
                "v_score_0_100": round(v, 2),
                "facial_happy_prob": facial_happy,
                "facial_sad_prob": facial_sad,
                "facial_neutral_prob": facial_neutral,
                "vocal_positive_score": float(np.clip(v / 100.0, 0.0, 1.0)),
                "vocal_stress_score": float(np.clip((100.0 - v) / 100.0, 0.0, 1.0)),
                "vocal_energy_score": float(np.clip(v / 100.0, 0.0, 1.0)),
                "speech_rate_words_per_sec": float(np.clip(2.4 + (v - 70.0) / 80.0 + rng.normal(0, 0.15), 1.0, 4.5)),
                "response_latency_sec": float(np.clip(2.0 - (v - 70.0) / 60.0 + rng.normal(0, 0.2), 0.5, 5.0)),
                "questionnaire_loneliness_score_0_10": float(np.clip((100.0 - q) / 10.0, 0.0, 10.0)),
                "emotional_wellness_score_0_10": float(np.clip(q / 10.0, 0.0, 10.0)),
                "social_isolation_score_0_10": float(np.clip((100.0 - s) / 10.0, 0.0, 10.0)),
                "family_contacts_per_week": float(np.clip(round(s / 22.0 + rng.normal(0, 0.5)), 0.0, 10.0)),
                "social_interactions_per_week": float(np.clip(round(s / 14.0 + rng.normal(0, 0.8)), 0.0, 15.0)),
                "activity_participation_score_0_10": float(np.clip(s / 10.0, 0.0, 10.0)),
                "conversation_minutes_per_assessment": float(np.clip(14.0 + (s - 65.0) / 10.0 + rng.normal(0, 1.5), 4.0, 30.0)),
                "true_wellness_score_0_100": round(wellness, 2),
                "true_risk_score_0_100": round(risk_0_100, 2),
            })

    df = pd.DataFrame(rows)
    df = df.sort_values(["resident_id", "visit_month"]).reset_index(drop=True)

    # Strictly causal resident-specific historical baseline & trend features
    g = df.groupby("resident_id", sort=False)
    tracked_cols = [
        "facial_happy_prob",
        "facial_sad_prob",
        "vocal_positive_score",
        "vocal_stress_score",
        "questionnaire_loneliness_score_0_10",
        "emotional_wellness_score_0_10",
        "social_isolation_score_0_10",
        "activity_participation_score_0_10",
        "true_risk_score_0_100",
    ]
    for col in tracked_cols:
        df[f"{col}_lag1"] = g[col].shift(1)
        df[f"{col}_expmean"] = g[col].transform(lambda s: s.expanding().mean().shift(1))
        df[f"{col}_expstd"] = g[col].transform(lambda s: s.expanding().std(ddof=0).shift(1)).fillna(0.0)
        df[f"{col}_vs_hist"] = df[col] - df[f"{col}_expmean"]
        df[f"{col}_delta1"] = df[col] - df[f"{col}_lag1"]

    # Causal temporal trend slope (visits 1..t only)
    df["risk_temporal_slope"] = g["true_risk_score_0_100"].transform(_causal_ols_slope)
    df["wellness_baseline_deviation"] = (
        (df["true_risk_score_0_100_expmean"] - df["true_risk_score_0_100"]).fillna(0.0) / 10.0
    )
    df["social_baseline_deviation"] = (-df["social_isolation_score_0_10_vs_hist"]).fillna(0.0)
    df["positive_emotion_baseline_deviation"] = (df["facial_happy_prob_vs_hist"]).fillna(0.0) * 2.0

    # Future targets (next visit risk & high-risk alert & trajectory direction)
    df["next_risk_0_100"] = g["true_risk_score_0_100"].shift(-1)
    df["next_delta_vs_base"] = df["next_risk_0_100"] - df["true_risk_score_0_100_expmean"].fillna(df["true_risk_score_0_100"])
    df["future_high_risk"] = ((df["next_risk_0_100"] >= 45.0) | (df["next_delta_vs_base"] >= 8.0)).astype(int)

    def _traj_label(row: pd.Series) -> str:
        if row["regime"] == "deteriorating" and row["visit_month"] >= 3:
            return "deteriorating"
        if row["regime"] == "improving" and row["visit_month"] >= 3:
            return "improving"
        return "stable"

    df["trajectory_label"] = df.apply(_traj_label, axis=1)

    raw_meta = {
        "n_unique_residents_total": int(df["resident_id"].nunique()),
        "n_visits_per_resident": int(n_visits),
        "n_raw_observations_total": int(len(df)),
        "seed": int(seed),
    }

    # Require >= 2 prior visits (visit_month >= 3) and valid next-visit target
    eval_df = df[(df["visit_month"] >= 3) & df["next_risk_0_100"].notna()].copy().reset_index(drop=True)
    return df, eval_df, raw_meta


def split_by_resident(
    eval_df: pd.DataFrame,
    train_ratio: float = 0.60,
    val_ratio: float = 0.20,
    seed: int = 42,
) -> Tuple[pd.DataFrame, pd.DataFrame, pd.DataFrame]:
    """
    Resident-level train / validation / test split with strict zero-overlap guarantee.
    """
    residents = np.sort(eval_df["resident_id"].unique())
    rng = np.random.default_rng(seed)
    shuffled = rng.permutation(residents)

    n_total = len(shuffled)
    n_train = int(round(n_total * train_ratio))
    n_val = int(round(n_total * val_ratio))

    train_rids = set(shuffled[:n_train].tolist())
    val_rids = set(shuffled[n_train : n_train + n_val].tolist())
    test_rids = set(shuffled[n_train + n_val :].tolist())

    # Hard leak-prevention assertions
    assert len(train_rids & val_rids) == 0, "Resident leakage detected between train and validation splits"
    assert len(train_rids & test_rids) == 0, "Resident leakage detected between train and test splits"
    assert len(val_rids & test_rids) == 0, "Resident leakage detected between validation and test splits"
    assert len(train_rids) + len(val_rids) + len(test_rids) == n_total

    train_df = eval_df[eval_df["resident_id"].isin(train_rids)].copy().reset_index(drop=True)
    val_df = eval_df[eval_df["resident_id"].isin(val_rids)].copy().reset_index(drop=True)
    test_df = eval_df[eval_df["resident_id"].isin(test_rids)].copy().reset_index(drop=True)

    return train_df, val_df, test_df


def add_population_level_features(
    train_df: pd.DataFrame,
    val_df: pd.DataFrame,
    test_df: pd.DataFrame,
) -> Tuple[pd.DataFrame, pd.DataFrame, pd.DataFrame, List[str]]:
    """
    Fits population-level historical norms STRICTLY on train_df (preventing leakage)
    and transforms train_df, val_df, test_df without using any individual resident history.
    """
    pop_global_risk_mean = float(train_df["true_risk_score_0_100"].mean())
    pop_global_risk_std = float(train_df["true_risk_score_0_100"].std(ddof=0) or 1.0)
    pop_global_well_mean = float(train_df["emotional_wellness_score_0_10"].mean())
    pop_global_soc_mean = float(train_df["social_isolation_score_0_10"].mean())

    visit_stats = (
        train_df.groupby("visit_month")
        .agg(
            pop_visit_risk_mean=("true_risk_score_0_100", "mean"),
            pop_visit_risk_std=("true_risk_score_0_100", "std"),
            pop_visit_well_mean=("emotional_wellness_score_0_10", "mean"),
            pop_visit_soc_mean=("social_isolation_score_0_10", "mean"),
        )
        .reset_index()
    )
    visit_stats["pop_visit_risk_std"] = visit_stats["pop_visit_risk_std"].fillna(pop_global_risk_std).replace(0.0, pop_global_risk_std)

    def _transform(part: pd.DataFrame) -> pd.DataFrame:
        out = part.merge(visit_stats, on="visit_month", how="left")
        out["pop_visit_risk_mean"] = out["pop_visit_risk_mean"].fillna(pop_global_risk_mean)
        out["pop_visit_risk_std"] = out["pop_visit_risk_std"].fillna(pop_global_risk_std)
        out["pop_visit_well_mean"] = out["pop_visit_well_mean"].fillna(pop_global_well_mean)
        out["pop_visit_soc_mean"] = out["pop_visit_soc_mean"].fillna(pop_global_soc_mean)

        out["risk_vs_pop_visit_mean"] = out["true_risk_score_0_100"] - out["pop_visit_risk_mean"]
        out["risk_pop_zscore"] = (out["true_risk_score_0_100"] - out["pop_visit_risk_mean"]) / out["pop_visit_risk_std"]
        out["wellness_vs_pop_mean"] = out["emotional_wellness_score_0_10"] - out["pop_visit_well_mean"]
        out["social_vs_pop_mean"] = out["social_isolation_score_0_10"] - out["pop_visit_soc_mean"]
        return out

    pop_features = [
        "visit_month",
        "true_risk_score_0_100",
        "emotional_wellness_score_0_10",
        "questionnaire_loneliness_score_0_10",
        "social_isolation_score_0_10",
        "pop_visit_risk_mean",
        "pop_visit_risk_std",
        "risk_vs_pop_visit_mean",
        "risk_pop_zscore",
        "wellness_vs_pop_mean",
        "social_vs_pop_mean",
    ]
    return _transform(train_df), _transform(val_df), _transform(test_df), pop_features


def _compute_classification_report_dict(
    y_true_bin: np.ndarray,
    y_pred_bin: np.ndarray,
    y_prob_bin: Optional[np.ndarray],
    y_true_traj: np.ndarray,
    y_pred_traj: np.ndarray,
    y_prob_traj: Optional[np.ndarray],
    traj_classes: List[str],
    y_true_reg: Optional[np.ndarray] = None,
    y_pred_reg: Optional[np.ndarray] = None,
) -> Dict[str, Any]:
    """
    Computes complete classification + confusion matrix + per-class + regression metrics.
    """
    bin_cm = confusion_matrix(y_true_bin, y_pred_bin, labels=BINARY_LABELS).tolist()
    bin_p, bin_r, bin_f1, bin_sup = precision_recall_fscore_support(
        y_true_bin, y_pred_bin, labels=BINARY_LABELS, zero_division=0
    )
    bin_per_class = {
        BINARY_LABEL_NAMES[i]: {
            "precision": round(float(bin_p[i]) * 100.0, 2),
            "recall": round(float(bin_r[i]) * 100.0, 2),
            "f1_score": round(float(bin_f1[i]) * 100.0, 2),
            "support": int(bin_sup[i]),
        }
        for i in range(len(BINARY_LABELS))
    }

    bin_roc_auc: Optional[float] = None
    if y_prob_bin is not None and len(np.unique(y_true_bin)) == 2:
        bin_roc_auc = round(float(roc_auc_score(y_true_bin, y_prob_bin)), 4)

    traj_cm = confusion_matrix(y_true_traj, y_pred_traj, labels=TRAJECTORY_LABELS).tolist()
    t_p, t_r, t_f1, t_sup = precision_recall_fscore_support(
        y_true_traj, y_pred_traj, labels=TRAJECTORY_LABELS, zero_division=0
    )
    traj_per_class = {
        TRAJECTORY_LABELS[i]: {
            "precision": round(float(t_p[i]) * 100.0, 2),
            "recall": round(float(t_r[i]) * 100.0, 2),
            "f1_score": round(float(t_f1[i]) * 100.0, 2),
            "support": int(t_sup[i]),
        }
        for i in range(len(TRAJECTORY_LABELS))
    }

    traj_roc_auc_ovr: Optional[float] = None
    if y_prob_traj is not None and len(np.unique(y_true_traj)) == len(TRAJECTORY_LABELS):
        try:
            # Align probability columns to TRAJECTORY_LABELS order
            col_indices = [traj_classes.index(lbl) for lbl in TRAJECTORY_LABELS]
            aligned_probs = y_prob_traj[:, col_indices]
            traj_roc_auc_ovr = round(
                float(roc_auc_score(y_true_traj, aligned_probs, multi_class="ovr", average="macro", labels=TRAJECTORY_LABELS)),
                4,
            )
        except Exception:
            traj_roc_auc_ovr = None

    mae_val: Optional[float] = None
    rmse_val: Optional[float] = None
    if y_true_reg is not None and y_pred_reg is not None:
        mae_val = round(float(mean_absolute_error(y_true_reg, y_pred_reg)), 3)
        rmse_val = round(float(root_mean_squared_error(y_true_reg, y_pred_reg)), 3)

    return {
        "binary_high_risk": {
            "accuracy": round(float(accuracy_score(y_true_bin, y_pred_bin)) * 100.0, 2),
            "precision": round(float(precision_score(y_true_bin, y_pred_bin, zero_division=0)) * 100.0, 2),
            "recall": round(float(recall_score(y_true_bin, y_pred_bin, zero_division=0)) * 100.0, 2),
            "f1_score": round(float(f1_score(y_true_bin, y_pred_bin, zero_division=0)) * 100.0, 2),
            "macro_f1": round(float(f1_score(y_true_bin, y_pred_bin, average="macro", zero_division=0)) * 100.0, 2),
            "roc_auc": bin_roc_auc,
            "confusion_matrix": {
                "labels": BINARY_LABEL_NAMES,
                "matrix": bin_cm,
            },
            "per_class": bin_per_class,
        },
        "trajectory_3class": {
            "accuracy": round(float(accuracy_score(y_true_traj, y_pred_traj)) * 100.0, 2),
            "macro_precision": round(float(precision_score(y_true_traj, y_pred_traj, average="macro", zero_division=0)) * 100.0, 2),
            "macro_recall": round(float(recall_score(y_true_traj, y_pred_traj, average="macro", zero_division=0)) * 100.0, 2),
            "macro_f1": round(float(f1_score(y_true_traj, y_pred_traj, average="macro", zero_division=0)) * 100.0, 2),
            "weighted_f1": round(float(f1_score(y_true_traj, y_pred_traj, average="weighted", zero_division=0)) * 100.0, 2),
            "roc_auc_ovr_macro": traj_roc_auc_ovr,
            "confusion_matrix": {
                "labels": TRAJECTORY_LABELS,
                "matrix": traj_cm,
            },
            "per_class": traj_per_class,
        },
        "risk_forecasting": {
            "mae": mae_val,
            "rmse": rmse_val,
        },
    }


def _build_estimators(model_family: str, seed: int = 42):
    if model_family == "lightgbm":
        clf_bin = Pipeline([
            ("imp", SimpleImputer(strategy="median")),
            ("clf", lgb.LGBMClassifier(n_estimators=120, learning_rate=0.05, random_state=seed, verbose=-1)),
        ])
        clf_traj = Pipeline([
            ("imp", SimpleImputer(strategy="median")),
            ("clf", lgb.LGBMClassifier(n_estimators=120, learning_rate=0.05, random_state=seed, verbose=-1)),
        ])
        reg = Pipeline([
            ("imp", SimpleImputer(strategy="median")),
            ("reg", lgb.LGBMRegressor(n_estimators=120, learning_rate=0.05, random_state=seed, verbose=-1)),
        ])
    elif model_family == "logistic_regression":
        clf_bin = Pipeline([
            ("imp", SimpleImputer(strategy="median")),
            ("scaler", StandardScaler()),
            ("clf", LogisticRegression(max_iter=1000, random_state=seed)),
        ])
        clf_traj = Pipeline([
            ("imp", SimpleImputer(strategy="median")),
            ("scaler", StandardScaler()),
            ("clf", LogisticRegression(max_iter=1000, random_state=seed)),
        ])
        reg = Pipeline([
            ("imp", SimpleImputer(strategy="median")),
            ("scaler", StandardScaler()),
            ("reg", Ridge(alpha=1.0)),
        ])
    else:
        raise ValueError(f"Unsupported model_family: {model_family}")
    return clf_bin, clf_traj, reg


def evaluate_model_on_splits(
    train_df: pd.DataFrame,
    val_df: pd.DataFrame,
    test_df: pd.DataFrame,
    feature_cols: List[str],
    model_id: str,
    model_name: str,
    model_family: str,
    description: str,
    seed: int = 42,
) -> Dict[str, Any]:
    """
    Trains on train_df ONLY, evaluates on both val_df and held-out test_df.
    """
    clf_bin, clf_traj, reg = _build_estimators(model_family, seed=seed)

    X_tr = train_df[feature_cols]
    y_bin_tr = train_df["future_high_risk"].to_numpy(dtype=int)
    y_traj_tr = train_df["trajectory_label"].to_numpy(dtype=str)
    y_reg_tr = train_df["next_risk_0_100"].to_numpy(dtype=float)

    clf_bin.fit(X_tr, y_bin_tr)
    clf_traj.fit(X_tr, y_traj_tr)
    reg.fit(X_tr, y_reg_tr)

    traj_classes = [str(c) for c in clf_traj.named_steps["clf"].classes_]

    def _eval_split(split_df: pd.DataFrame) -> Dict[str, Any]:
        X_s = split_df[feature_cols]
        y_bin_s = split_df["future_high_risk"].to_numpy(dtype=int)
        y_traj_s = split_df["trajectory_label"].to_numpy(dtype=str)
        y_reg_s = split_df["next_risk_0_100"].to_numpy(dtype=float)

        prob_bin = clf_bin.predict_proba(X_s)[:, 1]
        pred_bin = (prob_bin >= 0.5).astype(int)

        prob_traj = clf_traj.predict_proba(X_s)
        pred_traj = clf_traj.predict(X_s).astype(str)

        pred_reg = np.clip(reg.predict(X_s), 0.0, 100.0)

        return _compute_classification_report_dict(
            y_true_bin=y_bin_s,
            y_pred_bin=pred_bin,
            y_prob_bin=prob_bin,
            y_true_traj=y_traj_s,
            y_pred_traj=pred_traj,
            y_prob_traj=prob_traj,
            traj_classes=traj_classes,
            y_true_reg=y_reg_s,
            y_pred_reg=pred_reg,
        )

    val_metrics = _eval_split(val_df)
    test_metrics = _eval_split(test_df)

    return {
        "model_id": model_id,
        "model": model_name,
        "model_family": model_family,
        "description": description,
        "feature_count": len(feature_cols),
        "validation": val_metrics,
        "test": test_metrics,
    }


def evaluate_deployed_ralpa_model(
    full_raw_df: pd.DataFrame,
    test_df: pd.DataFrame,
) -> Dict[str, Any]:
    """
    Evaluates the ACTUAL deployed 149-feature RALPA joblib ensembles
    (carevora_high_risk_model.joblib and carevora_trajectory_model.joblib)
    on the IDENTICAL held-out test split using strictly causal resident histories.
    """
    engine = RALPAEngine()
    if not engine.models_loaded or not engine.high_risk_artifact or not engine.trajectory_artifact:
        return {
            "available": False,
            "error": engine.load_error or "Deployed 149-feature RALPA models could not be loaded.",
        }

    # Index raw history by resident_id for strictly causal lookup (visit_month < current_visit)
    raw_by_resident = {
        int(rid): grp.sort_values("visit_month")
        for rid, grp in full_raw_df.groupby("resident_id", sort=False)
    }

    h_models = engine.high_risk_artifact["models"]
    t_models = engine.trajectory_artifact["models"]
    deployed_traj_classes_raw = [str(c).lower() for c in engine.trajectory_classes]

    # Map deployed class label ("worsening" -> "deteriorating")
    def _normalize_label(lbl: str) -> str:
        low = lbl.lower()
        if "worsen" in low or "deteriorat" in low:
            return "deteriorating"
        if "improv" in low:
            return "improving"
        return "stable"

    deployed_traj_classes_norm = [_normalize_label(c) for c in deployed_traj_classes_raw]

    probs_bin: List[float] = []
    preds_bin: List[int] = []
    probs_traj: List[np.ndarray] = []
    preds_traj: List[str] = []
    preds_reg: List[float] = []

    for _, row in test_df.iterrows():
        rid = int(row["resident_id"])
        cur_visit = int(row["visit_month"])
        res_hist = raw_by_resident[rid]
        past_rows = res_hist[res_hist["visit_month"] < cur_visit]

        extracted_risk_scores = past_rows["true_risk_score_0_100"].to_numpy(dtype=float).tolist()
        history_sessions = [
            {
                "questionnaire": float(p["q_score_0_100"]),
                "social": float(p["s_score_0_100"]),
                "facial": float(p["f_score_0_100"]),
                "vocal": float(p["v_score_0_100"]),
                "speech_rate_words_per_sec": float(p["speech_rate_words_per_sec"]),
                "response_latency_sec": float(p["response_latency_sec"]),
                "family_contacts_per_week": float(p["family_contacts_per_week"]),
                "social_interactions_per_week": float(p["social_interactions_per_week"]),
                "activity_participation_score_0_10": float(p["activity_participation_score_0_10"]),
                "conversation_minutes_per_assessment": float(p["conversation_minutes_per_assessment"]),
            }
            for _, p in past_rows.iterrows()
        ]

        feat_df = engine._build_feature_row(
            current_scores={
                "questionnaire": float(row["q_score_0_100"]),
                "social": float(row["s_score_0_100"]),
                "facial": float(row["f_score_0_100"]),
                "vocal": float(row["v_score_0_100"]),
            },
            extracted_history_scores=extracted_risk_scores,
            raw_features={
                "speech_rate_words_per_sec": float(row["speech_rate_words_per_sec"]),
                "response_latency_sec": float(row["response_latency_sec"]),
                "family_contacts_per_week": float(row["family_contacts_per_week"]),
                "social_interactions_per_week": float(row["social_interactions_per_week"]),
                "activity_participation_score_0_10": float(row["activity_participation_score_0_10"]),
                "conversation_minutes_per_assessment": float(row["conversation_minutes_per_assessment"]),
            },
            history_sessions=history_sessions,
        )

        # Deployed high-risk ensemble
        p_h = float(np.mean([m.predict_proba(feat_df)[:, 1] for m in h_models.values()]))
        probs_bin.append(p_h)
        preds_bin.append(1 if p_h >= engine.high_risk_threshold else 0)

        # Deployed trajectory ensemble
        ens_t = np.mean([m.predict_proba(feat_df) for m in t_models], axis=0)[0]
        probs_traj.append(ens_t)
        preds_traj.append(deployed_traj_classes_norm[int(np.argmax(ens_t))])

        # Deployed next-visit linear extrapolation forecast (clamped slope from causal history)
        y_hist_and_cur = np.array(extracted_risk_scores + [float(row["true_risk_score_0_100"])], dtype=float)
        x_idx = np.arange(len(y_hist_and_cur), dtype=float)
        step_slope = float(np.polyfit(x_idx, y_hist_and_cur, 1)[0]) if len(y_hist_and_cur) >= 2 else 0.0
        preds_reg.append(float(np.clip(float(row["true_risk_score_0_100"]) + step_slope, 0.0, 100.0)))

    y_bin_test = test_df["future_high_risk"].to_numpy(dtype=int)
    y_traj_test = test_df["trajectory_label"].to_numpy(dtype=str)
    y_reg_test = test_df["next_risk_0_100"].to_numpy(dtype=float)

    metrics = _compute_classification_report_dict(
        y_true_bin=y_bin_test,
        y_pred_bin=np.array(preds_bin, dtype=int),
        y_prob_bin=np.array(probs_bin, dtype=float),
        y_true_traj=y_traj_test,
        y_pred_traj=np.array(preds_traj, dtype=str),
        y_prob_traj=np.vstack(probs_traj),
        traj_classes=deployed_traj_classes_norm,
        y_true_reg=y_reg_test,
        y_pred_reg=np.array(preds_reg, dtype=float),
    )

    return {
        "available": True,
        "model_id": "deployed_ralpa_149f",
        "model": "Deployed RALPA 149-Feature Ensemble (Colab v2)",
        "feature_count": 149,
        "high_risk_threshold": float(engine.high_risk_threshold),
        "high_risk_ensemble_models": [type(m).__name__ for m in h_models.values()],
        "trajectory_ensemble_models": [type(m).__name__ for m in t_models],
        "note": (
            "Evaluates the actual deployed 149-feature joblib ensembles on the identical held-out test split "
            "without refitting on this benchmark cohort (cross-distribution evaluation). "
            "Continuous next-visit risk uses the deployed causal linear trend extrapolation."
        ),
        "test": metrics,
    }


def _class_distribution(df: pd.DataFrame) -> Dict[str, Any]:
    bin_counts = df["future_high_risk"].value_counts().to_dict()
    traj_counts = df["trajectory_label"].value_counts().to_dict()
    return {
        "n_samples": int(len(df)),
        "n_unique_residents": int(df["resident_id"].nunique()),
        "binary_high_risk": {
            "Not High Risk (0)": int(bin_counts.get(0, 0)),
            "High Risk (1)": int(bin_counts.get(1, 0)),
        },
        "trajectory_3class": {
            lbl: int(traj_counts.get(lbl, 0)) for lbl in TRAJECTORY_LABELS
        },
    }


def run_benchmark(
    n_residents: int = 150,
    n_visits: int = 10,
    seed: int = 42,
    save_json: bool = True,
) -> Dict[str, Any]:
    full_raw_df, eval_df, raw_meta = generate_longitudinal_cohort(
        n_residents=n_residents,
        n_visits=n_visits,
        seed=seed,
    )
    train_df, val_df, test_df = split_by_resident(eval_df, train_ratio=0.60, val_ratio=0.20, seed=seed)
    train_df, val_df, test_df, pop_features = add_population_level_features(train_df, val_df, test_df)

    # Feature sets matching Research Methodology Sec 3.3 & 3.5
    current_state_features = [
        "true_risk_score_0_100",
        "emotional_wellness_score_0_10",
        "social_isolation_score_0_10",
    ]
    static_multimodal_features = [c for c in CORE_BASE_FEATURES if "deviation" not in c]
    baseline_adapted_features = static_multimodal_features + [
        "true_risk_score_0_100_expmean",
        "true_risk_score_0_100_expstd",
        "true_risk_score_0_100_vs_hist",
        "wellness_baseline_deviation",
        "social_baseline_deviation",
        "positive_emotion_baseline_deviation",
    ]
    full_ralpa_features = list(
        dict.fromkeys(
            baseline_adapted_features
            + ["risk_temporal_slope"]
            + [
                c
                for c in eval_df.columns
                if c.endswith("_lag1") or c.endswith("_delta1") or c.endswith("_vs_hist")
            ]
        )
    )

    model_specs = [
        (
            "model_1_non_personalized",
            "Model 1: Non-Personalized ML (Static Multimodal)",
            static_multimodal_features,
            "Uses current-visit multimodal features (facial, vocal, questionnaire, social) without resident-specific baseline adaptation.",
        ),
        (
            "model_2_population_level",
            "Model 2: Population-Level Model (Cohort Curves)",
            pop_features,
            "Uses population-level training-cohort means, standard deviations, and population-relative z-scores by visit month without individual resident history.",
        ),
        (
            "model_3_current_state",
            "Model 3: Current-State Prediction Model",
            current_state_features,
            "Uses only the latest single observation (current risk, emotional wellness, social isolation) without historical deviation or temporal trend.",
        ),
        (
            "model_4_ralpa",
            "Model 4: Proposed RALPA (Baseline + Deviation + Trend)",
            full_ralpa_features,
            "Uses multimodal fusion, resident-specific causal baseline, baseline deviation detection, and longitudinal temporal trend features.",
        ),
    ]

    comparisons_by_family: Dict[str, List[Dict[str, Any]]] = {}
    for family in ["logistic_regression", "lightgbm"]:
        comparisons_by_family[family] = [
            evaluate_model_on_splits(
                train_df=train_df,
                val_df=val_df,
                test_df=test_df,
                feature_cols=cols,
                model_id=mid,
                model_name=mname,
                model_family=family,
                description=desc,
                seed=seed,
            )
            for mid, mname, cols, desc in model_specs
        ]

    ablation_specs = [
        (
            "ablation_1_current_state",
            "Ablation 1: Current-State Only",
            current_state_features,
            "Latest fused risk, wellness, and social isolation scores only.",
        ),
        (
            "ablation_2_multimodal_fusion",
            "Ablation 2: Current-State + Multimodal Fusion",
            static_multimodal_features,
            "Adds full current-visit facial, vocal, questionnaire, and social-behavioral multimodal features.",
        ),
        (
            "ablation_3_resident_baseline",
            "Ablation 3: Multimodal Fusion + Resident-Specific Baseline",
            baseline_adapted_features,
            "Adds strictly causal resident-specific historical baseline mean/std and baseline deviation features.",
        ),
        (
            "ablation_4_full_ralpa",
            "Ablation 4: Full RALPA (+ Temporal Trend Analysis)",
            full_ralpa_features,
            "Adds causal temporal OLS slope, lag-1, and first-difference (delta-1) trajectory features.",
        ),
    ]

    ablation_by_family: Dict[str, List[Dict[str, Any]]] = {}
    for family in ["logistic_regression", "lightgbm"]:
        ablation_by_family[family] = [
            evaluate_model_on_splits(
                train_df=train_df,
                val_df=val_df,
                test_df=test_df,
                feature_cols=cols,
                model_id=aid,
                model_name=aname,
                model_family=family,
                description=desc,
                seed=seed,
            )
            for aid, aname, cols, desc in ablation_specs
        ]

    # Evaluate actual deployed 149-feature RALPA model on the identical held-out test split
    deployed_eval = evaluate_deployed_ralpa_model(full_raw_df=full_raw_df, test_df=test_df)

    # Feature importances from the LightGBM Full RALPA classifier fitted on train_df ONLY
    imp_pipe = Pipeline([
        ("imp", SimpleImputer(strategy="median")),
        ("clf", lgb.LGBMClassifier(n_estimators=120, learning_rate=0.05, random_state=seed, verbose=-1)),
    ])
    imp_pipe.fit(train_df[full_ralpa_features], train_df["future_high_risk"].to_numpy(dtype=int))
    raw_imp = imp_pipe.named_steps["clf"].feature_importances_
    total_imp = float(np.sum(raw_imp)) or 1.0
    feat_importance = sorted(
        [
            {"feature": col, "importance_pct": round(float(val) / total_imp * 100.0, 2)}
            for col, val in zip(full_ralpa_features, raw_imp)
        ],
        key=lambda x: x["importance_pct"],
        reverse=True,
    )[:12]

    dataset_transparency = {
        "data_origin": "SYNTHETIC_LONGITUDINAL_COHORT",
        "is_synthetic": True,
        "real_data_samples": 0,
        "synthetic_eval_samples": int(len(eval_df)),
        "synthetic_raw_observations": int(raw_meta["n_raw_observations_total"]),
        "n_unique_residents_total": int(raw_meta["n_unique_residents_total"]),
        "n_visits_per_resident": int(raw_meta["n_visits_per_resident"]),
        "empirical_clinical_validation_status": "PENDING_REAL_DATA_COLLECTION",
        "disclosure": (
            "All benchmark and ablation metrics in this report were produced on a reproducible synthetic "
            "longitudinal cohort. No real elderly-care resident longitudinal dataset is currently present "
            "in this repository; empirical clinical validation on real residents remains pending."
        ),
        "splits": {
            "strategy": "Resident-Level Stratified-Free Random Split (60% Train / 20% Validation / 20% Test, zero resident overlap)",
            "seed": int(seed),
            "resident_overlap_verified_zero": True,
            "future_leakage_prevented": True,
            "train": _class_distribution(train_df),
            "validation": _class_distribution(val_df),
            "test": _class_distribution(test_df),
        },
    }

    report = {
        "schema_version": "phase3_v1",
        "generated_at_utc": datetime.now(timezone.utc).isoformat(),
        "methodology_reference": "Section 3.3 (Comparative Benchmark), Section 3.4 (Metrics), Section 3.5 (Ablation Study)",
        "dataset_transparency": dataset_transparency,
        "comparative_benchmark": {
            "primary_family": "lightgbm",
            "by_model_family": comparisons_by_family,
        },
        "deployed_ralpa_model_evaluation": deployed_eval,
        "ablation_study": {
            "by_model_family": ablation_by_family,
        },
        "top_feature_importances_train_lgbm": feat_importance,
    }

    if save_json:
        out_path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "models", "ralpa_evaluation_results.json")
        with open(out_path, "w", encoding="utf-8") as f:
            json.dump(report, f, indent=2)
        print(f"Saved Phase 3 evaluation report to: {out_path}")

    return report


def _print_summary(report: Dict[str, Any]) -> None:
    ds = report["dataset_transparency"]
    print("\n=== DATASET TRANSPARENCY ===")
    print(
        f"Origin={ds['data_origin']} | Real={ds['real_data_samples']} | "
        f"SyntheticEval={ds['synthetic_eval_samples']} ({ds['synthetic_raw_observations']} raw obs, "
        f"{ds['n_unique_residents_total']} residents)"
    )
    print(
        f"Splits: Train={ds['splits']['train']['n_samples']} ({ds['splits']['train']['n_unique_residents']} res) | "
        f"Val={ds['splits']['validation']['n_samples']} ({ds['splits']['validation']['n_unique_residents']} res) | "
        f"Test={ds['splits']['test']['n_samples']} ({ds['splits']['test']['n_unique_residents']} res)"
    )

    for family, rows in report["comparative_benchmark"]["by_model_family"].items():
        print(f"\n=== COMPARATIVE BENCHMARK – HELD-OUT TEST ({family.upper()}) ===")
        for r in rows:
            b = r["test"]["binary_high_risk"]
            t = r["test"]["trajectory_3class"]
            rg = r["test"]["risk_forecasting"]
            print(
                f"{r['model']:<52} | Acc={b['accuracy']:>5.1f}% | P={b['precision']:>5.1f}% | "
                f"R={b['recall']:>5.1f}% | F1={b['f1_score']:>5.1f}% | AUC={b['roc_auc']} | "
                f"TrajAcc={t['accuracy']:>5.1f}% | MacroF1={t['macro_f1']:>5.1f}% | "
                f"MAE={rg['mae']:.3f} | RMSE={rg['rmse']:.3f}"
            )

    dep = report["deployed_ralpa_model_evaluation"]
    if dep.get("available"):
        b = dep["test"]["binary_high_risk"]
        t = dep["test"]["trajectory_3class"]
        rg = dep["test"]["risk_forecasting"]
        print("\n=== DEPLOYED 149-FEATURE RALPA MODEL – HELD-OUT TEST ===")
        print(
            f"{dep['model']:<52} | Acc={b['accuracy']:>5.1f}% | P={b['precision']:>5.1f}% | "
            f"R={b['recall']:>5.1f}% | F1={b['f1_score']:>5.1f}% | AUC={b['roc_auc']} | "
            f"TrajAcc={t['accuracy']:>5.1f}% | MacroF1={t['macro_f1']:>5.1f}% | "
            f"MAE={rg['mae']:.3f} | RMSE={rg['rmse']:.3f}"
        )

    print("\n=== ABLATION STUDY – HELD-OUT TEST (LIGHTGBM) ===")
    for r in report["ablation_study"]["by_model_family"]["lightgbm"]:
        b = r["test"]["binary_high_risk"]
        t = r["test"]["trajectory_3class"]
        rg = r["test"]["risk_forecasting"]
        print(
            f"{r['model']:<52} | Acc={b['accuracy']:>5.1f}% | F1={b['f1_score']:>5.1f}% | "
            f"AUC={b['roc_auc']} | TrajAcc={t['accuracy']:>5.1f}% | MacroF1={t['macro_f1']:>5.1f}% | "
            f"MAE={rg['mae']:.3f} | RMSE={rg['rmse']:.3f}"
        )


if __name__ == "__main__":
    rep = run_benchmark(save_json=True)
    _print_summary(rep)
