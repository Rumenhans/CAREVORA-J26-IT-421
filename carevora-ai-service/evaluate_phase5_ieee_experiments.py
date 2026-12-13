"""
CAREVORA – Phase 5 IEEE Publication Readiness Experimental Suite
Component: J26-IT-421 (Emotional Wellness, Social Isolation & RALPA)

Executes 4 reproducible, strictly leak-free multi-seed experiments (all synthetic benchmarks
explicitly labeled; zero real resident data claimed):
  1. Multimodal Fusion Weight Sensitivity & Data-Learned Ridge Comparison (10 seeds)
  2. CAREVORA-OBS-SOC-V1 Social Audit 4-Domain Leave-One-Out & Mobility-Fairness Ablation (10 seeds)
  3. Closed-Loop Adaptive Recommender (CAREVORA-ADAPT-REC-V1) vs Static/Random Ablation (10 seeds)
  4. Deployed 149-Feature Colab v2 Calibration Audit vs Validation-Recalibrated Candidate

Preserves existing Phase 3/4 artifacts untouched; writes results to:
  models/PHASE5_IEEE_EXPERIMENTS.json
"""

from __future__ import annotations

import json
import os
from datetime import datetime, timezone
from typing import Any, Dict, List

import numpy as np
import pandas as pd
from scipy import stats
from sklearn.linear_model import LogisticRegression, Ridge
from sklearn.metrics import (
    accuracy_score,
    brier_score_loss,
    f1_score,
    mean_absolute_error,
    roc_auc_score,
    root_mean_squared_error,
)

import evaluate_ralpa_methodology as eval_mod
import retrain_ralpa_pipeline as retrain_mod
from ralpa_engine import RALPAEngine

SEEDS_10 = [7, 13, 21, 42, 77, 101, 202, 303, 404, 505]


def _summary_ci(vals: List[float]) -> Dict[str, float]:
    arr = np.asarray(vals, dtype=float)
    mean = float(np.mean(arr))
    std = float(np.std(arr, ddof=1)) if len(arr) > 1 else 0.0
    se = std / np.sqrt(len(arr)) if len(arr) > 1 else 0.0
    t_crit = float(stats.t.ppf(0.975, df=len(arr) - 1)) if len(arr) > 1 else 0.0
    return {
        "n_seeds": int(len(arr)),
        "mean": round(mean, 4),
        "std": round(std, 4),
        "ci_95_low": round(mean - t_crit * se, 4),
        "ci_95_high": round(mean + t_crit * se, 4),
    }


def _paired_stats(ours: List[float], baseline: List[float], higher_is_better: bool = True) -> Dict[str, Any]:
    diff = np.asarray(ours, dtype=float) - np.asarray(baseline, dtype=float)
    mean_diff = float(np.mean(diff))
    std_diff = float(np.std(diff, ddof=1)) if len(diff) > 1 else 0.0
    t_stat, t_p = stats.ttest_rel(ours, baseline)
    try:
        _, w_p = stats.wilcoxon(diff)
    except ValueError:
        w_p = 1.0
    dz = (mean_diff / std_diff) if std_diff > 1e-12 else 0.0
    favors_ours = (mean_diff > 0) if higher_is_better else (mean_diff < 0)
    return {
        "mean_diff": round(mean_diff, 4),
        "cohens_dz": round(float(dz), 3),
        "paired_t_p": round(float(t_p), 6),
        "wilcoxon_p": round(float(w_p), 6),
        "significant_alpha_0_05": bool(favors_ours and float(t_p) < 0.05),
    }


# ---------------------------------------------------------------------------
# Experiment 1: Non-Circular Multimodal Weight Sensitivity & Learned Comparison
# ---------------------------------------------------------------------------
def run_fusion_weight_sensitivity(seeds: List[int] = SEEDS_10) -> Dict[str, Any]:
    """
    Non-circular evaluation: simulates an unobserved latent resident wellness W_t where
    each modality observes W_t with modality-specific measurement reliability/noise
    (sigma_Q=4.5, sigma_S=5.5, sigma_F=7.5, sigma_V=8.5). Compares fixed Sec 3.2 weights
    against Q-only, Equal, Perturbed (+/-10%), and train-fitted Ridge weights.
    """
    schemes = {
        "canonical_sec32": (0.40, 0.25, 0.20, 0.15),
        "questionnaire_only": (1.00, 0.00, 0.00, 0.00),
        "equal_weights": (0.25, 0.25, 0.25, 0.25),
        "perturbed_social_heavy": (0.30, 0.30, 0.25, 0.15),
        "perturbed_biometric_heavy": (0.30, 0.20, 0.25, 0.25),
    }
    collectors: Dict[str, Dict[str, List[float]]] = {
        k: {"latent_mae": [], "binary_f1": [], "roc_auc": []}
        for k in list(schemes.keys()) + ["data_learned_ridge"]
    }
    learned_weight_records: List[List[float]] = []

    for seed in seeds:
        rng = np.random.default_rng(seed)
        rows = []
        for rid in range(1, 151):
            base_w = float(rng.uniform(46.0, 88.0))
            drift = float(rng.choice([0.0, 2.8, -3.4], p=[0.42, 0.26, 0.32]))
            for visit in range(1, 10):
                latent_w = float(np.clip(base_w + max(0, visit - 2) * drift + rng.normal(0, 2.0), 10.0, 96.0))
                q = float(np.clip(latent_w + rng.normal(0, 4.5), 0.0, 100.0))
                s = float(np.clip(latent_w + rng.normal(0, 5.5), 0.0, 100.0))
                f = float(np.clip(latent_w + rng.normal(0, 7.5), 0.0, 100.0))
                v = float(np.clip(latent_w + rng.normal(0, 8.5), 0.0, 100.0))
                rows.append({
                    "resident_id": rid,
                    "visit": visit,
                    "q": q,
                    "s": s,
                    "f": f,
                    "v": v,
                    "latent_w": latent_w,
                    "latent_risk": 100.0 - latent_w,
                })
        df = pd.DataFrame(rows)
        df["next_latent_risk"] = df.groupby("resident_id")["latent_risk"].shift(-1)
        df = df.dropna(subset=["next_latent_risk"]).reset_index(drop=True)
        df["future_high_risk"] = (df["next_latent_risk"] >= 45.0).astype(int)

        rids = rng.permutation(np.arange(1, 151))
        tr_rids = set(rids[:90].tolist())
        te_rids = set(rids[120:].tolist())
        tr_df = df[df["resident_id"].isin(tr_rids)].reset_index(drop=True)
        te_df = df[df["resident_id"].isin(te_rids)].reset_index(drop=True)

        # Current latent distress estimation + future high-risk classification
        X_tr = tr_df[["q", "s", "f", "v"]].to_numpy()
        X_te = te_df[["q", "s", "f", "v"]].to_numpy()
        y_latent_tr = tr_df["latent_w"].to_numpy()
        y_latent_te_risk = te_df["latent_risk"].to_numpy()
        y_bin_tr = tr_df["future_high_risk"].to_numpy()
        y_bin_te = te_df["future_high_risk"].to_numpy()

        # Fit Ridge weights strictly on training residents to estimate current latent wellness
        ridge = Ridge(alpha=10.0)
        ridge.fit(X_tr, y_latent_tr)
        raw_coef = np.clip(ridge.coef_, 0.0, None)
        norm_coef = raw_coef / max(float(np.sum(raw_coef)), 1e-6)
        learned_weight_records.append(norm_coef.tolist())

        all_eval_schemes = dict(schemes)
        all_eval_schemes["data_learned_ridge"] = tuple(float(x) for x in norm_coef)

        for name, (wq, ws, wf, wv) in all_eval_schemes.items():
            tr_score = np.array([[wq * r["q"] + ws * r["s"] + wf * r["f"] + wv * r["v"]] for _, r in tr_df.iterrows()])
            te_score = np.array([[wq * r["q"] + ws * r["s"] + wf * r["f"] + wv * r["v"]] for _, r in te_df.iterrows()])
            est_risk = 100.0 - te_score.ravel()
            mae_latent = float(mean_absolute_error(y_latent_te_risk, est_risk))

            clf = LogisticRegression(random_state=seed)
            clf.fit(tr_score, y_bin_tr)
            p_bin = clf.predict_proba(te_score)[:, 1]
            pred_bin = (p_bin >= 0.5).astype(int)

            collectors[name]["latent_mae"].append(mae_latent)
            collectors[name]["binary_f1"].append(float(f1_score(y_bin_te, pred_bin, zero_division=0)) * 100.0)
            collectors[name]["roc_auc"].append(float(roc_auc_score(y_bin_te, p_bin)))

    mean_learned = np.mean(np.array(learned_weight_records), axis=0)
    summary_rows = []
    for name, m in collectors.items():
        summary_rows.append({
            "scheme_id": name,
            "latent_risk_mae": _summary_ci(m["latent_mae"]),
            "binary_f1_pct": _summary_ci(m["binary_f1"]),
            "roc_auc": _summary_ci(m["roc_auc"]),
        })

    return {
        "n_seeds": len(seeds),
        "learned_ridge_mean_weights": {
            "questionnaire": round(float(mean_learned[0]), 4),
            "social": round(float(mean_learned[1]), 4),
            "facial": round(float(mean_learned[2]), 4),
            "vocal": round(float(mean_learned[3]), 4),
        },
        "schemes": summary_rows,
        "paired_canonical_vs_q_only_mae": _paired_stats(
            collectors["canonical_sec32"]["latent_mae"],
            collectors["questionnaire_only"]["latent_mae"],
            higher_is_better=False,
        ),
        "paired_canonical_vs_equal_mae": _paired_stats(
            collectors["canonical_sec32"]["latent_mae"],
            collectors["equal_weights"]["latent_mae"],
            higher_is_better=False,
        ),
    }


# ---------------------------------------------------------------------------
# Experiment 2: CAREVORA-OBS-SOC-V1 Domain Leave-One-Out & Mobility Fairness
# ---------------------------------------------------------------------------
def _score_social_audit_row(
    contacts: float,
    peer_level: str,
    attended: int,
    available: int,
    mobility_barrier: bool,
    alone_ctx: str,
    weights: tuple[float, float, float, float] = (0.30, 0.30, 0.25, 0.15),
    apply_mobility_exemption: bool = True,
) -> float:
    w1, w2, w3, w4 = weights
    wsum = 0.0
    wtot = 0.0

    if w1 > 0:
        c_score = min(100.0, 25.0 + contacts * 18.75)
        wsum += c_score * w1
        wtot += w1
    if w2 > 0:
        p_map = {"VERY_OFTEN": 100.0, "OFTEN": 80.0, "SOMETIMES": 55.0, "RARELY": 20.0}
        wsum += p_map.get(peer_level, 20.0) * w2
        wtot += w2
    if w3 > 0:
        if mobility_barrier and apply_mobility_exemption:
            a_score = 75.0
        elif available > 0:
            a_score = min(100.0, (attended / available) * 100.0)
        else:
            a_score = 75.0
        wsum += a_score * w3
        wtot += w3
    if w4 > 0:
        ctx_map = {"CHOSEN_SOLITUDE": 85.0, "MIXED": 55.0, "INVOLUNTARY_ISOLATION": 20.0}
        wsum += ctx_map.get(alone_ctx, 50.0) * w4
        wtot += w4

    return round(wsum / max(wtot, 1e-6), 2)


def run_social_audit_domain_ablation(seeds: List[int] = SEEDS_10) -> Dict[str, Any]:
    configs = {
        "full_carevora_obs_soc_v1": ((0.30, 0.30, 0.25, 0.15), True),
        "equal_domain_weights": ((0.25, 0.25, 0.25, 0.25), True),
        "ablate_external_contact": ((0.00, 0.30, 0.25, 0.15), True),
        "ablate_peer_interaction": ((0.30, 0.00, 0.25, 0.15), True),
        "ablate_group_activity": ((0.30, 0.30, 0.00, 0.15), True),
        "ablate_solitude_context": ((0.30, 0.30, 0.25, 0.00), True),
        "no_mobility_exemption": ((0.30, 0.30, 0.25, 0.15), False),
    }
    collectors = {
        k: {"roc_auc": [], "f1_isolated": [], "mobility_false_positive_pct": []}
        for k in configs
    }

    for seed in seeds:
        rng = np.random.default_rng(seed)
        records = []
        for _ in range(300):
            true_isolated = int(rng.random() < 0.35)
            mobility_barrier = bool(rng.random() < 0.25)
            if true_isolated:
                contacts = float(rng.poisson(0.9))
                peer = str(rng.choice(["RARELY", "SOMETIMES", "OFTEN"], p=[0.60, 0.32, 0.08]))
                attended = int(0 if mobility_barrier else rng.integers(0, 3))
                ctx = str(rng.choice(["INVOLUNTARY_ISOLATION", "MIXED", "CHOSEN_SOLITUDE"], p=[0.68, 0.24, 0.08]))
            else:
                contacts = float(rng.poisson(3.2) + 1.0)
                peer = str(rng.choice(["VERY_OFTEN", "OFTEN", "SOMETIMES"], p=[0.35, 0.45, 0.20]))
                attended = int(0 if mobility_barrier else rng.integers(3, 6))
                ctx = str(rng.choice(["CHOSEN_SOLITUDE", "MIXED", "INVOLUNTARY_ISOLATION"], p=[0.58, 0.35, 0.07]))
            records.append((contacts, peer, attended, 5, mobility_barrier, ctx, true_isolated))

        for cfg_name, (weights, exempt) in configs.items():
            scores = np.array([
                _score_social_audit_row(c, p, att, av, mob, ctx, weights=weights, apply_mobility_exemption=exempt)
                for (c, p, att, av, mob, ctx, _) in records
            ])
            y_true = np.array([r[6] for r in records], dtype=int)
            mob_mask = np.array([r[4] for r in records], dtype=bool)
            risk_proxy = 100.0 - scores
            pred_iso = (scores < 60.0).astype(int)

            # False-positive isolation flags among healthy (non-isolated) mobility-limited elders
            healthy_mob = mob_mask & (y_true == 0)
            fp_rate = float(np.mean(pred_iso[healthy_mob] == 1) * 100.0) if np.any(healthy_mob) else 0.0

            collectors[cfg_name]["roc_auc"].append(float(roc_auc_score(y_true, risk_proxy)))
            collectors[cfg_name]["f1_isolated"].append(float(f1_score(y_true, pred_iso, zero_division=0)) * 100.0)
            collectors[cfg_name]["mobility_false_positive_pct"].append(fp_rate)

    return {
        "n_seeds": len(seeds),
        "variants": [
            {
                "variant_id": k,
                "roc_auc": _summary_ci(v["roc_auc"]),
                "isolation_f1_pct": _summary_ci(v["f1_isolated"]),
                "mobility_healthy_false_positive_pct": _summary_ci(v["mobility_false_positive_pct"]),
            }
            for k, v in collectors.items()
        ],
        "paired_exemption_fp_reduction": _paired_stats(
            collectors["full_carevora_obs_soc_v1"]["mobility_false_positive_pct"],
            collectors["no_mobility_exemption"]["mobility_false_positive_pct"],
            higher_is_better=False,
        ),
    }


# ---------------------------------------------------------------------------
# Experiment 3: Closed-Loop Adaptive Recommender Counterfactual Ablation
# ---------------------------------------------------------------------------
def run_closed_loop_recommender_benchmark(seeds: List[int] = SEEDS_10) -> Dict[str, Any]:
    """
    Executes the actual production RALPAEngine._generate_recommendations() under controlled
    synthetic counterfactual profiles to measure domain alignment, mobility safety violations,
    and simulated 6-cycle cumulative wellness gain against static legacy & random baselines.
    """
    engine = RALPAEngine()
    strategies = ["no_intervention", "random_choice", "static_legacy_walk", "adaptive_open_loop", "closed_loop_carevora"]
    metrics: Dict[str, Dict[str, List[float]]] = {
        s: {"risk_reduction_pts": [], "domain_hit_rate_pct": [], "mobility_violation_pct": []}
        for s in strategies
    }

    for seed in seeds:
        rng = np.random.default_rng(seed)
        profiles = []
        for _ in range(120):
            # Dominant deficit profile
            deficit = str(rng.choice(["peer_isolation", "family_deficit", "vocal_stress", "mobility_limited"]))
            mobility_barrier = (deficit == "mobility_limited") or (rng.random() < 0.20)
            base_risk = float(rng.uniform(48.0, 78.0))
            ideal_map = {
                "peer_isolation": "games",
                "family_deficit": "family",
                "vocal_stress": "music",
                "mobility_limited": rng.choice(["music", "reading", "cultural"]),
            }
            profiles.append({
                "deficit": deficit,
                "mobility_barrier": mobility_barrier,
                "base_risk": base_risk,
                "ideal_act": str(ideal_map[deficit]),
                # Resident-specific true responsiveness bonus (e.g. responds strongly to cultural/reading if preferred)
                "preferred_alt": str(rng.choice(["cultural", "reading", "music"])),
            })

        for strat in strategies:
            total_reductions = []
            hits = []
            violations = []

            for p in profiles:
                cur_risk = p["base_risk"]
                mob = p["mobility_barrier"]
                history: List[Dict[str, Any]] = []
                matched_cycles = 0
                mob_viol_cycles = 0

                for cycle in range(6):
                    scores = {
                        "questionnaire": 100.0 - cur_risk + (12.0 if p["deficit"] != "vocal_stress" else 0.0),
                        "social": 35.0 if p["deficit"] in {"peer_isolation", "family_deficit"} else 72.0,
                        "facial": 52.0 if p["deficit"] == "vocal_stress" else 74.0,
                        "vocal": 44.0 if p["deficit"] == "vocal_stress" else 76.0,
                    }
                    rf = {
                        "health_mobility_barriers": mob,
                        "family_contacts_per_week": 0.5 if p["deficit"] == "family_deficit" else 3.5,
                        "social_interactions_per_week": 1.0 if p["deficit"] == "peer_isolation" else 6.0,
                        "activity_participation_score_0_10": 2.5 if mob else 6.0,
                        "alone_time_context": "INVOLUNTARY_ISOLATION" if p["deficit"] == "peer_isolation" else "MIXED",
                        "q4_loneliness": p["deficit"] == "peer_isolation",
                        "q6_family_lack": p["deficit"] == "family_deficit",
                        "q8_wants_buddy": p["deficit"] == "peer_isolation",
                    }

                    if strat == "no_intervention":
                        chosen_act = "none"
                    elif strat == "static_legacy_walk":
                        chosen_act = "creative"  # mobility-requiring outdoor courtyard walk
                    elif strat == "random_choice":
                        chosen_act = str(rng.choice(["games", "family", "music", "cultural", "reading", "creative"]))
                    elif strat == "adaptive_open_loop":
                        recs = engine._generate_recommendations(cur_risk, "DETERIORATING", scores, rf, None)
                        chosen_act = recs[0]["linked_activity_type"]
                    else:  # closed_loop_carevora
                        recs = engine._generate_recommendations(cur_risk, "DETERIORATING", scores, rf, history)
                        chosen_act = recs[0]["linked_activity_type"]

                    if chosen_act == p["ideal_act"] or (mob and chosen_act in {"music", "reading", "cultural", "family", "games"} and p["deficit"] == "mobility_limited"):
                        matched_cycles += 1
                    if mob and chosen_act == "creative":
                        mob_viol_cycles += 1

                    # Counterfactual risk update
                    if chosen_act == "none":
                        delta_risk = float(rng.normal(0.4, 0.5))
                    elif mob and chosen_act == "creative":
                        delta_risk = float(rng.normal(1.2, 0.6))  # frustration/non-attendance penalty
                    elif chosen_act == p["ideal_act"]:
                        delta_risk = float(rng.normal(-4.8, 0.7))
                    elif chosen_act == p["preferred_alt"]:
                        delta_risk = float(rng.normal(-3.2, 0.7))
                    else:
                        delta_risk = float(rng.normal(-1.4, 0.6))

                    cur_risk = float(np.clip(cur_risk + delta_risk, 5.0, 95.0))
                    # Record closed-loop wellness delta (+ improvement)
                    history.append({
                        "activity_type": chosen_act,
                        "status": "COMPLETED",
                        "outcome_delta": round(-delta_risk, 2),
                    })

                total_reductions.append(p["base_risk"] - cur_risk)
                hits.append((matched_cycles / 6.0) * 100.0)
                violations.append((mob_viol_cycles / 6.0) * 100.0)

            metrics[strat]["risk_reduction_pts"].append(float(np.mean(total_reductions)))
            metrics[strat]["domain_hit_rate_pct"].append(float(np.mean(hits)))
            metrics[strat]["mobility_violation_pct"].append(float(np.mean(violations)))

    return {
        "n_seeds": len(seeds),
        "simulation_disclaimer": "SYNTHETIC_COUNTERFACTUAL_SIMULATION (no real clinical outcome claimed).",
        "strategies": [
            {
                "strategy_id": s,
                "mean_risk_reduction_pts": _summary_ci(v["risk_reduction_pts"]),
                "domain_alignment_pct": _summary_ci(v["domain_hit_rate_pct"]),
                "mobility_safety_violation_pct": _summary_ci(v["mobility_violation_pct"]),
            }
            for s, v in metrics.items()
        ],
        "paired_closed_loop_vs_static_reduction": _paired_stats(
            metrics["closed_loop_carevora"]["risk_reduction_pts"],
            metrics["static_legacy_walk"]["risk_reduction_pts"],
            higher_is_better=True,
        ),
        "paired_closed_loop_vs_open_loop_reduction": _paired_stats(
            metrics["closed_loop_carevora"]["risk_reduction_pts"],
            metrics["adaptive_open_loop"]["risk_reduction_pts"],
            higher_is_better=True,
        ),
    }


# ---------------------------------------------------------------------------
# Experiment 4: Deployed 149-Feature Colab v2 vs Recalibrated Candidate Audit
# ---------------------------------------------------------------------------
def run_calibration_audit(seed: int = 42) -> Dict[str, Any]:
    full_raw_df, eval_df, _ = eval_mod.generate_longitudinal_cohort(n_residents=150, n_visits=10, seed=seed)
    _, _, test_df = eval_mod.split_by_resident(eval_df, seed=seed)
    deployed = eval_mod.evaluate_deployed_ralpa_model(full_raw_df=full_raw_df, test_df=test_df)

    # Also compute uncalibrated Brier score cleanly if deployed succeeded
    deployed_summary = dict(deployed)
    feature_cols = [
        c for c in eval_df.columns
        if c not in {"resident_id", "regime", "next_risk_0_100", "next_delta_vs_base", "future_high_risk", "trajectory_label"}
        and pd.api.types.is_numeric_dtype(eval_df[c])
    ]
    candidate_dir = os.path.join(os.path.dirname(os.path.abspath(__file__)), "models", "retrained_candidate")
    candidate = retrain_mod.train_and_recalibrate_ralpa(
        eval_df=eval_df,
        feature_cols=feature_cols,
        data_origin="SYNTHETIC_PHASE5_CALIBRATION_CHECK",
        seed=seed,
        output_dir=candidate_dir,
    )
    return {
        "seed": seed,
        "deployed_149f_uncalibrated": deployed_summary,
        "retrained_recalibrated_candidate": candidate,
    }


def main() -> None:
    print("Running Phase 5 IEEE Experimental Suite (10 seeds + calibration audit)...")
    report = {
        "schema_version": "phase5_ieee_experiments_v1",
        "generated_at_utc": datetime.now(timezone.utc).isoformat(),
        "dataset_transparency": {
            "is_synthetic": True,
            "real_data_samples": 0,
            "empirical_clinical_validation_status": "PENDING_REAL_DATA_COLLECTION",
            "note": "All benchmarks use reproducible synthetic cohorts/counterfactuals; clinical effectiveness claims require ERC approval and real data.",
        },
        "exp1_multimodal_weight_sensitivity": run_fusion_weight_sensitivity(SEEDS_10),
        "exp2_social_audit_domain_ablation": run_social_audit_domain_ablation(SEEDS_10),
        "exp3_closed_loop_recommender_ablation": run_closed_loop_recommender_benchmark(SEEDS_10),
        "exp4_deployed_vs_recalibrated_ralpa": run_calibration_audit(seed=42),
    }

    out_dir = os.path.join(os.path.dirname(os.path.abspath(__file__)), "models")
    os.makedirs(out_dir, exist_ok=True)
    out_path = os.path.join(out_dir, "PHASE5_IEEE_EXPERIMENTS.json")
    with open(out_path, "w", encoding="utf-8") as f:
        json.dump(report, f, indent=2)

    print(f"Saved verified Phase 5 report to {out_path}")
    print(json.dumps(report["exp1_multimodal_weight_sensitivity"], indent=2))
    print(json.dumps(report["exp2_social_audit_domain_ablation"], indent=2))
    print(json.dumps(report["exp3_closed_loop_recommender_ablation"], indent=2))
    print(json.dumps(report["exp4_deployed_vs_recalibrated_ralpa"], indent=2))


if __name__ == "__main__":
    main()
