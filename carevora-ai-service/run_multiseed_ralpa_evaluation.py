"""
CAREVORA – Phase 4 Multi-Seed Experimental Reliability & Paired Statistical Evaluation
Component: J26-IT-421 (Carevora Emotional Wellness & RALPA Trajectory Engine)

Evaluates the four Methodology Section 3.3 models and 4-stage ablation study across
10 independent random seeds, preserving strict resident-level zero-overlap splits
and zero future leakage on every seed.

Computes:
  - Mean, Sample SD, and 95% Student-t Confidence Intervals across seeds
  - Paired two-sided t-test, Wilcoxon signed-rank test, 95% CI of paired differences,
    and Cohen's d_z effect size comparing Model 4 (RALPA) vs. Models 1, 2, and 3
  - Preserves Phase 3's ralpa_evaluation_results.json untouched

Dataset Transparency:
  - Strictly SYNTHETIC longitudinal cohorts (real_data_samples = 0).
  - Empirical clinical validation on real elderly-care residents remains PENDING.
"""

from __future__ import annotations

import json
import math
import os
from datetime import datetime, timezone
from typing import Any, Dict, List

import numpy as np
from scipy import stats

import evaluate_ralpa_methodology as phase3_eval

DEFAULT_SEEDS = [7, 13, 21, 42, 77, 101, 202, 303, 404, 505]
KEY_METRICS = [
    ("binary_accuracy", lambda r: r["test"]["binary_high_risk"]["accuracy"]),
    ("binary_precision", lambda r: r["test"]["binary_high_risk"]["precision"]),
    ("binary_recall", lambda r: r["test"]["binary_high_risk"]["recall"]),
    ("binary_f1", lambda r: r["test"]["binary_high_risk"]["f1_score"]),
    ("binary_roc_auc", lambda r: r["test"]["binary_high_risk"]["roc_auc"]),
    ("trajectory_accuracy", lambda r: r["test"]["trajectory_3class"]["accuracy"]),
    ("trajectory_macro_f1", lambda r: r["test"]["trajectory_3class"]["macro_f1"]),
    ("trajectory_roc_auc_ovr", lambda r: r["test"]["trajectory_3class"]["roc_auc_ovr_macro"]),
    ("risk_mae", lambda r: r["test"]["risk_forecasting"]["mae"]),
    ("risk_rmse", lambda r: r["test"]["risk_forecasting"]["rmse"]),
]


def summarize_series(values: List[float], digits: int = 4) -> Dict[str, Any]:
    arr = np.asarray(values, dtype=float)
    n = int(len(arr))
    mean = float(np.mean(arr))
    sd = float(np.std(arr, ddof=1)) if n > 1 else 0.0
    se = sd / math.sqrt(n) if n > 1 else 0.0
    t_crit = float(stats.t.ppf(0.975, df=n - 1)) if n > 1 else 0.0
    ci_low = mean - t_crit * se
    ci_high = mean + t_crit * se
    return {
        "n_seeds": n,
        "mean": round(mean, digits),
        "std": round(sd, digits),
        "ci_95_low": round(ci_low, digits),
        "ci_95_high": round(ci_high, digits),
        "min": round(float(np.min(arr)), digits),
        "max": round(float(np.max(arr)), digits),
    }


def paired_comparison(
    ralpa_vals: List[float],
    baseline_vals: List[float],
    higher_is_better: bool = True,
) -> Dict[str, Any]:
    a = np.asarray(ralpa_vals, dtype=float)
    b = np.asarray(baseline_vals, dtype=float)
    diff = a - b
    n = int(len(diff))
    mean_diff = float(np.mean(diff))
    sd_diff = float(np.std(diff, ddof=1)) if n > 1 else 0.0
    se_diff = sd_diff / math.sqrt(n) if n > 1 else 0.0
    t_crit = float(stats.t.ppf(0.975, df=n - 1)) if n > 1 else 0.0

    if n > 1 and sd_diff > 1e-12:
        t_stat, t_pval = stats.ttest_rel(a, b)
        t_stat_f = round(float(t_stat), 4)
        t_pval_f = float(t_pval)
        cohens_dz = round(mean_diff / sd_diff, 4)
    else:
        t_stat_f = 0.0
        t_pval_f = 1.0
        cohens_dz = 0.0

    if n >= 2 and np.any(np.abs(diff) > 1e-12):
        try:
            w_stat, w_pval = stats.wilcoxon(a, b)
            w_stat_f = round(float(w_stat), 4)
            w_pval_f = float(w_pval)
        except Exception:
            w_stat_f = None
            w_pval_f = None
    else:
        w_stat_f = None
        w_pval_f = None

    favors_ralpa = (mean_diff > 0) if higher_is_better else (mean_diff < 0)
    return {
        "n_seeds": n,
        "mean_diff_ralpa_minus_baseline": round(mean_diff, 4),
        "std_diff": round(sd_diff, 4),
        "ci_95_diff_low": round(mean_diff - t_crit * se_diff, 4),
        "ci_95_diff_high": round(mean_diff + t_crit * se_diff, 4),
        "paired_t_stat": t_stat_f,
        "paired_t_p_value": round(t_pval_f, 6),
        "wilcoxon_stat": w_stat_f,
        "wilcoxon_p_value": round(w_pval_f, 6) if w_pval_f is not None else None,
        "cohens_dz": cohens_dz,
        "statistically_significant_alpha_0_05": bool(t_pval_f < 0.05),
        "direction_favors_ralpa": bool(favors_ralpa),
    }


def run_multiseed_evaluation(
    seeds: List[int] = DEFAULT_SEEDS,
    n_residents: int = 150,
    n_visits: int = 10,
    save_outputs: bool = True,
) -> Dict[str, Any]:
    per_seed_reports: List[Dict[str, Any]] = []
    for s in seeds:
        rep = phase3_eval.run_benchmark(
            n_residents=n_residents,
            n_visits=n_visits,
            seed=s,
            save_json=False,  # Never overwrite Phase 3 single-seed JSON
        )
        # Verify zero resident overlap on every seed
        assert rep["dataset_transparency"]["splits"]["resident_overlap_verified_zero"] is True
        per_seed_reports.append({"seed": s, "report": rep})

    families = ["logistic_regression", "lightgbm"]
    model_ids = [
        "model_1_non_personalized",
        "model_2_population_level",
        "model_3_current_state",
        "model_4_ralpa",
    ]
    ablation_ids = [
        "ablation_1_current_state",
        "ablation_2_multimodal_fusion",
        "ablation_3_resident_baseline",
        "ablation_4_full_ralpa",
    ]

    aggregated_models: Dict[str, Dict[str, Any]] = {}
    paired_stats: Dict[str, Dict[str, Any]] = {}
    aggregated_ablation: Dict[str, Dict[str, Any]] = {}

    for family in families:
        aggregated_models[family] = {}
        raw_series: Dict[str, Dict[str, List[float]]] = {mid: {m: [] for m, _ in KEY_METRICS} for mid in model_ids}
        model_names: Dict[str, str] = {}

        for item in per_seed_reports:
            rows = item["report"]["comparative_benchmark"]["by_model_family"][family]
            by_id = {r["model_id"]: r for r in rows}
            for mid in model_ids:
                r = by_id[mid]
                model_names[mid] = r["model"]
                for mname, extractor in KEY_METRICS:
                    raw_series[mid][mname].append(float(extractor(r)))

        for mid in model_ids:
            aggregated_models[family][mid] = {
                "model": model_names[mid],
                "metrics": {
                    mname: summarize_series(raw_series[mid][mname])
                    for mname, _ in KEY_METRICS
                },
            }

        # Paired statistical comparisons: Model 4 (RALPA) vs Models 1, 2, 3
        paired_stats[family] = {}
        for base_id in model_ids[:3]:
            paired_stats[family][f"ralpa_vs_{base_id}"] = {
                "baseline_model": model_names[base_id],
                "comparisons": {
                    "binary_f1": paired_comparison(
                        raw_series["model_4_ralpa"]["binary_f1"],
                        raw_series[base_id]["binary_f1"],
                        higher_is_better=True,
                    ),
                    "binary_roc_auc": paired_comparison(
                        raw_series["model_4_ralpa"]["binary_roc_auc"],
                        raw_series[base_id]["binary_roc_auc"],
                        higher_is_better=True,
                    ),
                    "trajectory_macro_f1": paired_comparison(
                        raw_series["model_4_ralpa"]["trajectory_macro_f1"],
                        raw_series[base_id]["trajectory_macro_f1"],
                        higher_is_better=True,
                    ),
                    "risk_mae": paired_comparison(
                        raw_series["model_4_ralpa"]["risk_mae"],
                        raw_series[base_id]["risk_mae"],
                        higher_is_better=False,
                    ),
                    "risk_rmse": paired_comparison(
                        raw_series["model_4_ralpa"]["risk_rmse"],
                        raw_series[base_id]["risk_rmse"],
                        higher_is_better=False,
                    ),
                },
            }

        # Ablation aggregation
        aggregated_ablation[family] = {}
        ab_series: Dict[str, Dict[str, List[float]]] = {aid: {m: [] for m, _ in KEY_METRICS} for aid in ablation_ids}
        ab_names: Dict[str, str] = {}
        for item in per_seed_reports:
            rows = item["report"]["ablation_study"]["by_model_family"][family]
            by_id = {r["model_id"]: r for r in rows}
            for aid in ablation_ids:
                r = by_id[aid]
                ab_names[aid] = r["model"]
                for mname, extractor in KEY_METRICS:
                    ab_series[aid][mname].append(float(extractor(r)))
        for aid in ablation_ids:
            aggregated_ablation[family][aid] = {
                "stage": ab_names[aid],
                "metrics": {
                    mname: summarize_series(ab_series[aid][mname])
                    for mname, _ in KEY_METRICS
                },
            }

    # Deployed 149-feature RALPA cross-distribution stability across all 10 seeds
    deployed_series: Dict[str, List[float]] = {m: [] for m, _ in KEY_METRICS}
    for item in per_seed_reports:
        dep = item["report"]["deployed_ralpa_model_evaluation"]
        if dep.get("available"):
            for mname, extractor in KEY_METRICS:
                deployed_series[mname].append(float(extractor(dep)))

    deployed_summary = {
        "available": len(deployed_series["binary_f1"]) == len(seeds),
        "note": "Actual deployed 149-feature Colab v2 ensembles evaluated across all 10 synthetic held-out test splits without refitting (cross-distribution stability).",
        "metrics": {
            mname: summarize_series(deployed_series[mname])
            for mname, _ in KEY_METRICS
        } if deployed_series["binary_f1"] else {},
    }

    result = {
        "schema_version": "phase4_multiseed_v1",
        "generated_at_utc": datetime.now(timezone.utc).isoformat(),
        "dataset_transparency": {
            "data_origin": "SYNTHETIC_LONGITUDINAL_COHORT",
            "is_synthetic": True,
            "real_data_samples": 0,
            "n_seeds": len(seeds),
            "seeds": seeds,
            "n_residents_per_seed": n_residents,
            "n_visits_per_resident": n_visits,
            "split_strategy": "Resident-Level 60% Train / 20% Validation / 20% Test (verified zero resident overlap & zero future leakage per seed)",
            "empirical_clinical_validation_status": "PENDING_REAL_DATA_COLLECTION",
            "disclosure": (
                "All multi-seed metrics and statistical tests were executed on reproducible synthetic "
                "longitudinal cohorts. They measure algorithmic reliability and variance under synthetic "
                "data-generating assumptions and do NOT constitute clinical or real-world elderly-care validation."
            ),
        },
        "comparative_benchmark_multiseed": aggregated_models,
        "paired_statistical_tests": paired_stats,
        "ablation_study_multiseed": aggregated_ablation,
        "deployed_ralpa_149f_multiseed": deployed_summary,
    }

    if save_outputs:
        ai_dir = os.path.dirname(os.path.abspath(__file__))
        repo_root = os.path.dirname(ai_dir)
        model_out = os.path.join(ai_dir, "models", "MULTI_SEED_EXPERIMENT_RESULTS.json")
        docs_dir = os.path.join(repo_root, "docs", "phase4")
        os.makedirs(docs_dir, exist_ok=True)
        docs_out = os.path.join(docs_dir, "MULTI_SEED_EXPERIMENT_RESULTS.json")

        for path in (model_out, docs_out):
            with open(path, "w", encoding="utf-8") as f:
                json.dump(result, f, indent=2)
            print(f"Saved multi-seed results to: {path}")

    return result


if __name__ == "__main__":
    res = run_multiseed_evaluation(save_outputs=True)
    for fam in ["logistic_regression", "lightgbm"]:
        print(f"\n=== 10-SEED SUMMARY ({fam.upper()}) ===")
        for mid, payload in res["comparative_benchmark_multiseed"][fam].items():
            m = payload["metrics"]
            print(
                f"{payload['model']:<52} | BinF1={m['binary_f1']['mean']:5.2f}±{m['binary_f1']['std']:4.2f} | "
                f"AUC={m['binary_roc_auc']['mean']:.4f}±{m['binary_roc_auc']['std']:.4f} | "
                f"MacroF1={m['trajectory_macro_f1']['mean']:5.2f}±{m['trajectory_macro_f1']['std']:4.2f} | "
                f"MAE={m['risk_mae']['mean']:.3f}±{m['risk_mae']['std']:.3f}"
            )
        print(f"--- Paired Statistical Tests ({fam.upper()}) ---")
        for comp_key, comp_data in res["paired_statistical_tests"][fam].items():
            tf1 = comp_data["comparisons"]["trajectory_macro_f1"]
            bf1 = comp_data["comparisons"]["binary_f1"]
            mae = comp_data["comparisons"]["risk_mae"]
            print(
                f"  {comp_key:<35} | ΔBinF1={bf1['mean_diff_ralpa_minus_baseline']:+6.2f} (p={bf1['paired_t_p_value']:.4f}, dz={bf1['cohens_dz']:+.2f}) | "
                f"ΔMacroF1={tf1['mean_diff_ralpa_minus_baseline']:+6.2f} (p={tf1['paired_t_p_value']:.4f}, dz={tf1['cohens_dz']:+.2f}) | "
                f"ΔMAE={mae['mean_diff_ralpa_minus_baseline']:+6.3f} (p={mae['paired_t_p_value']:.4f})"
            )
    dep = res["deployed_ralpa_149f_multiseed"]["metrics"]
    print(
        f"\n=== DEPLOYED 149-FEATURE RALPA (10 SEEDS, NO REFIT) ===\n"
        f"BinF1={dep['binary_f1']['mean']:.2f}±{dep['binary_f1']['std']:.2f} | "
        f"AUC={dep['binary_roc_auc']['mean']:.4f}±{dep['binary_roc_auc']['std']:.4f} | "
        f"MacroF1={dep['trajectory_macro_f1']['mean']:.2f}±{dep['trajectory_macro_f1']['std']:.2f} | "
        f"MAE={dep['risk_mae']['mean']:.3f}±{dep['risk_mae']['std']:.3f}"
    )
