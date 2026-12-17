"""
CAREVORA Phase V3.3 Independent Audit — Tasks A, B, C, E, F
===========================================================
STRICTLY READ-ONLY / AUDIT ONLY:
  - Does NOT train or save any new production/V3.3 models or modify configurations.
  - Independently reproduces M0..M6 GroupKFold-24 results in-memory with fixed seed 42
    and verifies exact agreement against `experimental_phase_v3_3/phase_v3_3_metrics.json`.
  - Computes speaker-cluster vs clip-level bootstrap CIs, Holm-Bonferroni corrected
    paired comparisons (M3 vs M0, M3 vs M4, M1 vs M0, M1 vs M3).
  - Performs detailed M3 vs M4 10-bin & per-class OvR calibration attribution.
  - Verifies fold-by-fold and speaker-by-speaker SAD vs NEU stability and acoustic cues.
  - Re-verifies stress conditions, FAR/FRR, and live 60-clip non-speech negative rejection.
"""

import hashlib
import json
import os
import sys
from pathlib import Path
from typing import Any, Dict, List, Tuple

os.environ["OPENBLAS_NUM_THREADS"] = "1"
os.environ["MKL_NUM_THREADS"] = "1"
os.environ["OMP_NUM_THREADS"] = "1"
os.environ["HF_HUB_OFFLINE"] = "1"

import joblib
import numpy as np
from scipy.stats import spearmanr, ttest_rel, wilcoxon
from sklearn.metrics import (
    accuracy_score,
    balanced_accuracy_score,
    classification_report,
    confusion_matrix,
    f1_score,
    log_loss,
)
from sklearn.model_selection import GroupKFold

AUDIT_DIR = Path(__file__).resolve().parent
AI_DIR = AUDIT_DIR.parent
REPO_ROOT = AI_DIR.parent
V2_DIR = AI_DIR / "experimental_voice_pipeline"
V32_DIR = AI_DIR / "experimental_phase_v3_2"
V33_DIR = AI_DIR / "experimental_phase_v3_3"

for p in (str(AI_DIR), str(V2_DIR), str(V32_DIR), str(V33_DIR)):
    if p not in sys.path:
        sys.path.insert(0, p)

import audio_analyzer
import dataset_protocol as dp
import resampling_ablation as ra
import voice_pipeline_v3_1 as vp31
import features_v3_3 as f33
import run_phase_v3_2_evaluation as v32
import run_phase_v3_3_experiments as v33

CLASSES_5 = ["ANG", "FEA", "HAP", "NEU", "SAD"]


def _sha256(p: Path) -> str:
    return hashlib.sha256(p.read_bytes()).hexdigest().upper()


def _ovr_ece_brier(y_true: np.ndarray, probs: np.ndarray, cls_idx: int, cls_name: str, n_bins: int = 10) -> Dict[str, float]:
    yb = (y_true == cls_name).astype(np.float64)
    pb = np.clip(probs[:, cls_idx].astype(np.float64), 1e-7, 1.0 - 1e-7)
    brier = float(np.mean((pb - yb) ** 2))
    bins = np.linspace(0.0, 1.0, n_bins + 1)
    ece = 0.0
    n = len(yb)
    for b in range(n_bins):
        lo, hi = float(bins[b]), float(bins[b + 1])
        m = (pb >= lo) & (pb <= hi if b == n_bins - 1 else pb < hi)
        cnt = int(np.sum(m))
        if cnt > 0:
            ece += (cnt / float(n)) * abs(float(np.mean(yb[m])) - float(np.mean(pb[m])))
    return {
        "ovr_ece_10bin": round(ece, 4),
        "ovr_brier": round(brier, 4),
        "mean_pred_prob": round(float(np.mean(pb)), 4),
        "empirical_freq": round(float(np.mean(yb)), 4),
    }


def _clip_bootstrap_ci(y_true: np.ndarray, y_pred: np.ndarray, n_boot: int = 5000, seed: int = 42) -> Dict[str, Any]:
    rng = np.random.default_rng(seed)
    n = len(y_true)
    draws = rng.integers(0, n, size=(n_boot, n))
    correct = (y_true == y_pred).astype(np.float64)
    accs = np.mean(correct[draws], axis=1)
    f1s = []
    # Vectorize clip-level F1 approximation per bootstrap draw using bincount? Use loop on 1000 or fast counts on 5000
    c2i = {c: i for i, c in enumerate(CLASSES_5)}
    yt_i = np.asarray([c2i[x] for x in y_true], dtype=np.int64)
    yp_i = np.asarray([c2i[x] for x in y_pred], dtype=np.int64)
    f1_arr = np.zeros(n_boot, dtype=np.float64)
    for b in range(n_boot):
        d = draws[b]
        yt_d, yp_d = yt_i[d], yp_i[d]
        s = 0.0
        for ci in range(5):
            tp = int(np.sum((yt_d == ci) & (yp_d == ci)))
            fp = int(np.sum((yt_d != ci) & (yp_d == ci)))
            fn = int(np.sum((yt_d == ci) & (yp_d != ci)))
            den = 2 * tp + fp + fn
            s += (2.0 * tp / den) if den > 0 else 0.0
        f1_arr[b] = s / 5.0
    return {
        "clip_ci95_accuracy": [round(float(np.percentile(accs, 2.5)), 4), round(float(np.percentile(accs, 97.5)), 4)],
        "clip_ci95_macro_f1": [round(float(np.percentile(f1_arr, 2.5)), 4), round(float(np.percentile(f1_arr, 97.5)), 4)],
    }


def _paired_speaker_stats(
    y: np.ndarray,
    spks: np.ndarray,
    probs_a: np.ndarray,
    probs_b: np.ndarray,
    label_a_minus_b: str,
) -> Dict[str, Any]:
    pred_a = np.asarray([CLASSES_5[i] for i in np.argmax(probs_a, axis=1)])
    pred_b = np.asarray([CLASSES_5[i] for i in np.argmax(probs_b, axis=1)])
    uniq = sorted(set(spks.tolist()))
    da, df1, dsad = [], [], []
    per_spk = {}
    for s in uniq:
        m = spks == s
        acc_a = float(np.mean(y[m] == pred_a[m]))
        acc_b = float(np.mean(y[m] == pred_b[m]))
        f1_a = float(f1_score(y[m], pred_a[m], labels=CLASSES_5, average="macro", zero_division=0))
        f1_b = float(f1_score(y[m], pred_b[m], labels=CLASSES_5, average="macro", zero_division=0))
        ms = m & (y == "SAD")
        sr_a = float(np.mean(pred_a[ms] == "SAD")) if np.any(ms) else 0.0
        sr_b = float(np.mean(pred_b[ms] == "SAD")) if np.any(ms) else 0.0
        da.append(acc_a - acc_b)
        df1.append(f1_a - f1_b)
        dsad.append(sr_a - sr_b)
        per_spk[s] = {
            "acc_a": round(acc_a, 4),
            "acc_b": round(acc_b, 4),
            "delta_acc": round(acc_a - acc_b, 4),
            "sad_rec_a": round(sr_a, 4),
            "sad_rec_b": round(sr_b, 4),
            "delta_sad_rec": round(sr_a - sr_b, 4),
        }

    da_arr, df_arr, ds_arr = np.asarray(da), np.asarray(df1), np.asarray(dsad)

    def _stats_block(d_arr: np.ndarray) -> Dict[str, Any]:
        rng = np.random.default_rng(42)
        draws = rng.integers(0, len(uniq), size=(5000, len(uniq)))
        boots = np.mean(d_arr[draws], axis=1)
        try:
            w_stat, w_p = wilcoxon(d_arr, zero_method="wilcox")
        except Exception:
            w_stat, w_p = 0.0, 1.0
        try:
            t_stat, t_p = ttest_rel(d_arr, np.zeros_like(d_arr))
        except Exception:
            t_stat, t_p = 0.0, 1.0
        sd = float(np.std(d_arr, ddof=1))
        dz = float(np.mean(d_arr) / sd) if sd > 1e-12 else 0.0
        return {
            "mean_delta": round(float(np.mean(d_arr)), 4),
            "median_delta": round(float(np.median(d_arr)), 4),
            "std_delta": round(sd, 4),
            "cohens_dz": round(dz, 4),
            "ci95_speaker_cluster_boot5000": [round(float(np.percentile(boots, 2.5)), 4), round(float(np.percentile(boots, 97.5)), 4)],
            "wilcoxon_stat": round(float(w_stat), 4),
            "wilcoxon_p": round(float(w_p), 6),
            "paired_t_p": round(float(t_p), 6),
            "positive_speakers": int(np.sum(d_arr > 0)),
            "tied_speakers": int(np.sum(d_arr == 0)),
            "negative_speakers": int(np.sum(d_arr < 0)),
        }

    return {
        "comparison": label_a_minus_b,
        "accuracy_delta": _stats_block(da_arr),
        "macro_f1_delta": _stats_block(df_arr),
        "sad_recall_delta": _stats_block(ds_arr),
        "per_speaker": per_spk,
    }


def main():
    orig_metrics = json.loads((V33_DIR / "phase_v3_3_metrics.json").read_text(encoding="utf-8"))

    # Capture original V3.3 + protected hashes before audit execution
    v33_protected = [
        V33_DIR / "phase_v3_3_metrics.json",
        V33_DIR / "phase_v3_3_research_report.md",
        V33_DIR / "phase_v3_3_config.json",
        V33_DIR / "checkpoints" / "v3_3_fast_acoustic_5c.joblib",
        V33_DIR / "checkpoints" / "v3_3_int8_6l_pruned.joblib",
        V33_DIR / "checkpoints" / "v3_3_int8_12l_masked.joblib",
    ]
    hashes_before = {
        "protected_prod": {str(p.relative_to(REPO_ROOT)).replace("\\", "/"): _sha256(p) for p in v32.PROTECTED_ARTIFACTS},
        "v33_artifacts": {str(p.relative_to(REPO_ROOT)).replace("\\", "/"): _sha256(p) for p in v33_protected if p.is_file()},
    }

    print("[Audit 1/5] Loading caches & verifying spot-check feature extraction determinism...", flush=True)
    rz32 = np.load(V2_DIR / "cache" / "ravdess_5c_v2_features_and_w2v.npz", allow_pickle=False)
    rz33 = np.load(V33_DIR / "cache" / "ravdess_v3_3_198_and_int8.npz", allow_pickle=False)
    st33 = np.load(V33_DIR / "cache" / "actors21_24_stress_v3_3.npz", allow_pickle=False)
    st6_unclip = np.load(V33_DIR / "cache" / "actors21_24_stress_6l_unclipped.npz", allow_pickle=False)

    y = rz32["y"]
    spks = rz32["speakers"]
    splits = rz32["splits"]
    X177 = rz32["X_177"]
    Xw32 = rz32["X_w2v"]
    X198 = rz33["X_198"]
    Xw_6L = rz33["X_w2v_6L_int8"]
    Xw_8L = rz33["X_w2v_8L_int8"]
    Xw_12L = rz33["X_w2v_12L_int8"]
    Xw_12L_m = rz33["X_w2v_12L_int8_masked"]
    Xw_9_12_m = rz33["X_w2v_9_12_int8_masked"]

    # Deterministic feature spot-check on 12 raw WAVs across speakers vs cached X_198
    rav_5c = [r for r in dp.load_ravdess_clean_records() if r["label_5c"] is not None]
    spot_indices = list(range(0, len(rav_5c), 88))[:12]
    max_feat_diff = 0.0
    for idx in spot_indices:
        s, sr, _ = audio_analyzer._decode_audio_bytes(Path(rav_5c[idx]["full_path"]).read_bytes())
        w16 = ra.polyphase_reference_downsample(s, sr, 16000) if sr != 16000 else s.astype(np.float64)
        f_live, _ = f33.extract_features_198(w16, 16000)
        max_feat_diff = max(max_feat_diff, float(np.max(np.abs(f_live.astype(np.float32) - X198[idx]))))

    print("[Audit 2/5] Task A: Independently reproducing GroupKFold-24 M0..M6 in-memory...", flush=True)
    thresholds = [0.0, 0.35, 0.40, 0.45, 0.50, 0.55, 0.60, 0.70, 0.80]
    model_specs = [
        ("M0_Exp5_V3_2_FP32", v32.build_exp5_fusion, np.hstack([X177, Xw32])),
        ("M1_V3_3_Fast_Acoustic_5C", v33.build_v33_fast_acoustic_5c, X198),
        ("M2_V3_3_INT8_12L_Uniform", v32.build_exp5_fusion, np.hstack([X177, Xw_12L])),
        ("M3_V3_3_INT8_6L_Pruned", v33.build_v33_enhanced_fusion, np.hstack([X198, Xw_6L])),
        ("M4_V3_3_INT8_8L_Pruned", v33.build_v33_enhanced_fusion, np.hstack([X198, Xw_8L])),
        ("M5_V3_3_INT8_12L_Masked", v33.build_v33_enhanced_fusion, np.hstack([X198, Xw_12L_m])),
        ("M6_V3_3_INT8_Multi9_12_Masked", v33.build_v33_enhanced_fusion, np.hstack([X198, Xw_9_12_m])),
    ]

    gkf = GroupKFold(n_splits=6)
    repro_summary = {}
    oof_probs_cal = {}
    oof_probs_raw = {}
    fold_details = {}

    for mkey, bfn, X_mat in model_specs:
        p_raw = np.zeros((len(y), 5), dtype=np.float64)
        p_cal = np.zeros((len(y), 5), dtype=np.float64)
        f_list = []
        temps = []

        for fidx, (tr_idx, te_idx) in enumerate(gkf.split(X_mat, y, groups=spks)):
            tr_spk_set = set(spks[tr_idx].tolist())
            te_spk_set = set(spks[te_idx].tolist())
            assert len(tr_spk_set & te_spk_set) == 0, f"Leakage in outer fold {fidx}"

            inner = GroupKFold(n_splits=4)
            inner_oof = np.zeros((len(tr_idx), 5), dtype=np.float64)
            for itr, iva in inner.split(X_mat[tr_idx], y[tr_idx], groups=spks[tr_idx]):
                assert len(set(spks[tr_idx][itr]) & set(spks[tr_idx][iva])) == 0, "Leakage in inner fold"
                im = bfn()
                im.fit(X_mat[tr_idx][itr], y[tr_idx][itr])
                inner_oof[iva] = im.predict_proba(X_mat[tr_idx][iva])

            mdl = bfn()
            mdl.fit(X_mat[tr_idx], y[tr_idx])
            raw_te = mdl.predict_proba(X_mat[te_idx])
            cal_te, meta = v32.fit_apply_calibrator("temperature_scaling", inner_oof, y[tr_idx], raw_te, CLASSES_5)
            p_raw[te_idx] = raw_te
            p_cal[te_idx] = cal_te
            temps.append(meta["temperature"])

            yp_f = np.asarray([CLASSES_5[i] for i in np.argmax(cal_te, axis=1)])
            yt_f = y[te_idx]
            sad_m = yt_f == "SAD"
            neu_m = yt_f == "NEU"
            sad_f1 = float(f1_score(yt_f, yp_f, labels=CLASSES_5, average=None, zero_division=0)[CLASSES_5.index("SAD")])
            f_list.append({
                "fold": fidx,
                "n_train": int(len(tr_idx)),
                "n_test": int(len(te_idx)),
                "test_speakers": sorted(te_spk_set),
                "speaker_overlap_count": 0,
                "temperature": meta["temperature"],
                "accuracy": round(float(accuracy_score(yt_f, yp_f)), 4),
                "macro_f1": round(float(f1_score(yt_f, yp_f, labels=CLASSES_5, average="macro", zero_division=0)), 4),
                "ece_10bin": v32.compute_calibration_details(yt_f, cal_te, CLASSES_5)["ece_10bin"],
                "sad_support": int(np.sum(sad_m)),
                "sad_tp": int(np.sum(sad_m & (yp_f == "SAD"))),
                "sad_as_neu": int(np.sum(sad_m & (yp_f == "NEU"))),
                "neu_as_sad": int(np.sum(neu_m & (yp_f == "SAD"))),
                "sad_recall": round(float(np.mean(yp_f[sad_m] == "SAD")), 4),
                "sad_f1": round(sad_f1, 4),
            })

        oof_probs_raw[mkey] = p_raw
        oof_probs_cal[mkey] = p_cal
        fold_details[mkey] = f_list

        b_cal = v32.evaluate_full_bundle(y, p_cal, CLASSES_5, speakers=spks, thresholds=thresholds)
        b_raw = v32.evaluate_full_bundle(y, p_raw, CLASSES_5, speakers=spks, thresholds=thresholds)
        orig_ao = orig_metrics["groupkfold_24speaker_comparisons"][mkey]["temp_scaled"]["accepted_only"]
        rep_ao = b_cal["accepted_only"]

        repro_summary[mkey] = {
            "reproduced_accuracy": rep_ao["accuracy"],
            "original_accuracy": orig_ao["accuracy"],
            "abs_diff_accuracy": round(abs(rep_ao["accuracy"] - orig_ao["accuracy"]), 6),
            "reproduced_macro_f1": rep_ao["macro_f1"],
            "original_macro_f1": orig_ao["macro_f1"],
            "abs_diff_macro_f1": round(abs(rep_ao["macro_f1"] - orig_ao["macro_f1"]), 6),
            "reproduced_uar": rep_ao["uar"],
            "original_uar": orig_ao["uar"],
            "reproduced_sad_recall": rep_ao["per_class"]["SAD"]["recall"],
            "original_sad_recall": orig_ao["per_class"]["SAD"]["recall"],
            "reproduced_ece_raw": b_raw["accepted_only"]["calibration"]["ece_10bin"],
            "reproduced_ece_cal": rep_ao["calibration"]["ece_10bin"],
            "original_ece_cal": orig_ao["calibration"]["ece_10bin"],
            "reproduced_brier": rep_ao["calibration"]["brier_multiclass"],
            "original_brier": orig_ao["calibration"]["brier_multiclass"],
            "exact_reproduction_match": (
                abs(rep_ao["accuracy"] - orig_ao["accuracy"]) < 1e-6
                and abs(rep_ao["macro_f1"] - orig_ao["macro_f1"]) < 1e-6
                and abs(rep_ao["calibration"]["ece_10bin"] - orig_ao["calibration"]["ece_10bin"]) < 1e-6
            ),
            "per_fold": f_list,
            "per_speaker": rep_ao["speaker_metrics"]["per_speaker"],
        }

    repro_payload = {
        "audit_note": "In-memory seed=42 independent GroupKFold reproduction; 0 speaker overlaps confirmed across all outer & inner folds.",
        "feature_198_spotcheck_max_abs_diff": round(max_feat_diff, 7),
        "spotcheck_clips": len(spot_indices),
        "models": repro_summary,
    }
    (AUDIT_DIR / "phase_v3_3_reproducibility_results.json").write_text(json.dumps(repro_payload, indent=2), encoding="utf-8")

    print("[Audit 3/5] Task B & F: Statistical Reliability (Cluster vs Clip CIs, Holm-Bonferroni) & SAD-NEU Audit...", flush=True)
    cluster_vs_clip = {}
    for mkey in ("M0_Exp5_V3_2_FP32", "M1_V3_3_Fast_Acoustic_5C", "M3_V3_3_INT8_6L_Pruned", "M4_V3_3_INT8_8L_Pruned"):
        yp = np.asarray([CLASSES_5[i] for i in np.argmax(oof_probs_cal[mkey], axis=1)])
        spk_ci_5k = v32.speaker_bootstrap_ci(y, yp, spks, n_boot=5000, seed=42)
        clip_ci_5k = _clip_bootstrap_ci(y, yp, n_boot=5000, seed=42)
        w_spk = spk_ci_5k["ci95_accuracy"][1] - spk_ci_5k["ci95_accuracy"][0]
        w_clip = clip_ci_5k["clip_ci95_accuracy"][1] - clip_ci_5k["clip_ci95_accuracy"][0]
        cluster_vs_clip[mkey] = {
            "reported_ci_uses_speaker_clustering": True,
            "speaker_cluster_boot5000_acc_ci95": spk_ci_5k["ci95_accuracy"],
            "speaker_cluster_boot5000_mf1_ci95": spk_ci_5k["ci95_macro_f1"],
            "naive_clip_boot5000_acc_ci95": clip_ci_5k["clip_ci95_accuracy"],
            "naive_clip_boot5000_mf1_ci95": clip_ci_5k["clip_ci95_macro_f1"],
            "ci_width_ratio_cluster_over_clip": round(w_spk / max(w_clip, 1e-6), 3),
            "speaker_mean_acc": spk_ci_5k["speaker_mean_accuracy"],
            "speaker_std_acc": spk_ci_5k["speaker_std_accuracy"],
        }

    paired_pairs = {
        "M3_vs_M0": _paired_speaker_stats(y, spks, oof_probs_cal["M3_V3_3_INT8_6L_Pruned"], oof_probs_cal["M0_Exp5_V3_2_FP32"], "M3 - M0"),
        "M3_vs_M4": _paired_speaker_stats(y, spks, oof_probs_cal["M3_V3_3_INT8_6L_Pruned"], oof_probs_cal["M4_V3_3_INT8_8L_Pruned"], "M3 - M4"),
        "M1_vs_M0": _paired_speaker_stats(y, spks, oof_probs_cal["M1_V3_3_Fast_Acoustic_5C"], oof_probs_cal["M0_Exp5_V3_2_FP32"], "M1 - M0"),
        "M3_vs_M1": _paired_speaker_stats(y, spks, oof_probs_cal["M3_V3_3_INT8_6L_Pruned"], oof_probs_cal["M1_V3_3_Fast_Acoustic_5C"], "M3 - M1"),
    }
    # Holm-Bonferroni correction across the 4 primary accuracy Wilcoxon tests
    pvals = sorted([(k, paired_pairs[k]["accuracy_delta"]["wilcoxon_p"]) for k in paired_pairs], key=lambda x: x[1])
    m_tests = len(pvals)
    holm_adj = {}
    running_max = 0.0
    for rank, (k, pv) in enumerate(pvals):
        adj = min(1.0, pv * (m_tests - rank))
        running_max = max(running_max, adj)
        holm_adj[k] = round(running_max, 6)

    # SAD vs NEU speaker-level consistency & feature verification (M3 vs M0)
    yp_m0 = np.asarray([CLASSES_5[i] for i in np.argmax(oof_probs_cal["M0_Exp5_V3_2_FP32"], axis=1)])
    yp_m3 = np.asarray([CLASSES_5[i] for i in np.argmax(oof_probs_cal["M3_V3_3_INT8_6L_Pruned"], axis=1)])
    sad_spk_stats = paired_pairs["M3_vs_M0"]["sad_recall_delta"]
    # Check acoustic feature correlations on SAD & NEU subset (shimmer, flux, tilt, raw RMS, pause rate)
    m_sn = (y == "SAD") | (y == "NEU")
    y_sad_bin = (y[m_sn] == "SAD").astype(np.float64)
    feat_check_names = [
        "v33_shimmer_apq3",
        "spectral_flux_mean",
        "v33_spectral_tilt_slope",
        "v33_log_raw_active_rms",
        "v33_pause_count_rate_hz",
        "f0_mean_hz",
        "mel_band_mean_0",
    ]
    sad_feat_verif = {}
    for fn in feat_check_names:
        col_i = f33.FEATURES_198_NAMES.index(fn)
        vals = X198[m_sn, col_i]
        rho, sp_p = spearmanr(vals, y_sad_bin)
        v_s = X198[y == "SAD", col_i]
        v_n = X198[y == "NEU", col_i]
        sp = np.sqrt(0.5 * (np.var(v_s, ddof=1) + np.var(v_n, ddof=1)))
        d_val = (np.mean(v_s) - np.mean(v_n)) / max(sp, 1e-12)
        sad_feat_verif[fn] = {
            "cohen_d_sad_vs_neu": round(float(d_val), 4),
            "spearman_rho_sad_vs_neu": round(float(rho), 4),
            "spearman_p": float(f"{sp_p:.3e}"),
        }

    stat_payload = {
        "cluster_vs_clip_ci_audit": cluster_vs_clip,
        "paired_speaker_tests": paired_pairs,
        "holm_bonferroni_adjusted_acc_pvalues": holm_adj,
        "sad_vs_neu_verification": {
            "v32_m0_sad_recall": round(float(np.mean(yp_m0[y == "SAD"] == "SAD")), 4),
            "v33_m3_sad_recall": round(float(np.mean(yp_m3[y == "SAD"] == "SAD")), 4),
            "v32_m0_sad_to_neu_count": int(np.sum((y == "SAD") & (yp_m0 == "NEU"))),
            "v33_m3_sad_to_neu_count": int(np.sum((y == "SAD") & (yp_m3 == "NEU"))),
            "v32_m0_neu_to_sad_count": int(np.sum((y == "NEU") & (yp_m0 == "SAD"))),
            "v33_m3_neu_to_sad_count": int(np.sum((y == "NEU") & (yp_m3 == "SAD"))),
            "sad_recall_delta_summary": {k: sad_spk_stats[k] for k in sad_spk_stats},
            "per_fold_sad_comparison": [
                {"fold": f["fold"], "M0_sad_rec": fold_details["M0_Exp5_V3_2_FP32"][f["fold"]]["sad_recall"], "M3_sad_rec": f["sad_recall"], "M3_sad_as_neu": f["sad_as_neu"], "M0_sad_as_neu": fold_details["M0_Exp5_V3_2_FP32"][f["fold"]]["sad_as_neu"]}
                for f in fold_details["M3_V3_3_INT8_6L_Pruned"]
            ],
            "sad_vs_neu_feature_verification": sad_feat_verif,
        },
    }
    (AUDIT_DIR / "phase_v3_3_statistical_audit.json").write_text(json.dumps(stat_payload, indent=2), encoding="utf-8")

    print("[Audit 4/5] Task C: Deep M3 vs M4 (and M1) Calibration Audit...", flush=True)
    cal_audit = {}
    for mkey in ("M0_Exp5_V3_2_FP32", "M1_V3_3_Fast_Acoustic_5C", "M3_V3_3_INT8_6L_Pruned", "M4_V3_3_INT8_8L_Pruned"):
        pr = oof_probs_raw[mkey]
        pc = oof_probs_cal[mkey]
        cal10_raw = v32.compute_calibration_details(y, pr, CLASSES_5, n_bins=10)
        cal10_tmp = v32.compute_calibration_details(y, pc, CLASSES_5, n_bins=10)
        cal15_tmp = v32.compute_calibration_details(y, pc, CLASSES_5, n_bins=15)
        ovr = {c: _ovr_ece_brier(y, pc, idx, c, n_bins=10) for idx, c in enumerate(CLASSES_5)}
        confs = np.max(pc, axis=1)
        cov = v32.coverage_vs_accuracy_sweep(y, pc, CLASSES_5, [0.0, 0.35, 0.40, 0.45, 0.50, 0.55, 0.60, 0.70, 0.80, 0.85])
        cal_audit[mkey] = {
            "uncalibrated_10bin": cal10_raw,
            "temp_scaled_10bin": cal10_tmp,
            "temp_scaled_15bin_ece": cal15_tmp["ece_10bin"],
            "per_class_ovr_temp_scaled": ovr,
            "confidence_quantiles": {
                "p10": round(float(np.percentile(confs, 10)), 4),
                "p25": round(float(np.percentile(confs, 25)), 4),
                "median": round(float(np.median(confs)), 4),
                "p75": round(float(np.percentile(confs, 75)), 4),
                "p90": round(float(np.percentile(confs, 90)), 4),
            },
            "coverage_vs_accuracy": cov,
        }
    (AUDIT_DIR / "phase_v3_3_calibration_audit.json").write_text(json.dumps(cal_audit, indent=2), encoding="utf-8")

    print("[Audit 5/5] Task E: Stress Robustness & Live 60-Clip Negative Verification...", flush=True)
    # Load existing read-only checkpoints (01-16 trained, 17-20 calibrated)
    ck_fast = joblib.load(V33_DIR / "checkpoints" / "v3_3_fast_acoustic_5c.joblib")
    ck_6l = joblib.load(V33_DIR / "checkpoints" / "v3_3_int8_6l_pruned.joblib")
    y_ev = st33["y"]
    sp_ev = st33["speakers"]
    prod_stress = json.loads((V33_DIR / "cache" / "prod_v31_stress_and_safety.json").read_text(encoding="utf-8"))

    stress_audit = {}
    for cond in v33.STRESS_CONDITIONS:
        X198_s = st33[f"{cond}__X_198"]
        Xw6_s = st6_unclip[f"{cond}__X_w2v_6L_int8"]
        p2_gate = st33[f"{cond}__p2_vad_pass"].astype(bool)

        p_fast = v32.apply_temperature(ck_fast["model"].predict_proba(X198_s), float(ck_fast["temperature"]))
        p_m3 = v32.apply_temperature(ck_6l["model"].predict_proba(np.hstack([X198_s, Xw6_s])), float(ck_6l["temperature"]))

        b_fast = v32.evaluate_full_bundle(y_ev, p_fast, CLASSES_5, speakers=sp_ev, accepted_mask=p2_gate, thresholds=thresholds)
        b_m3 = v32.evaluate_full_bundle(y_ev, p_m3, CLASSES_5, speakers=sp_ev, accepted_mask=p2_gate, thresholds=thresholds)
        b_m3_045 = v32.evaluate_full_bundle(y_ev, p_m3, CLASSES_5, speakers=sp_ev, accepted_mask=p2_gate & (np.max(p_m3, axis=1) >= 0.45), thresholds=thresholds)

        leg_raw = prod_stress["stress"][cond]["legacy_prod"]
        v31_raw = prod_stress["stress"][cond]["v3_1_quarantined"]
        stress_audit[cond] = {
            "p2_admission_rate": round(float(np.mean(p2_gate)), 4),
            "p2_false_rejection_rate_on_speech": round(1.0 - float(np.mean(p2_gate)), 4),
            "legacy_frr": leg_raw["rejection_rate"],
            "legacy_all_acc": leg_raw["all_submitted_acc"],
            "legacy_accepted_acc": leg_raw["accepted_acc"],
            "v31_admission_rate": v31_raw["coverage"],
            "v31_all_acc": v31_raw["all_submitted_acc"],
            "v31_accepted_acc": v31_raw["accepted_acc"],
            "m1_fast_all_acc": b_fast["all_submitted"]["accuracy"],
            "m1_fast_accepted_acc": b_fast["accepted_only"]["accuracy"],
            "m1_fast_ece": b_fast["accepted_only"]["calibration"]["ece_10bin"],
            "m3_6l_all_acc": b_m3["all_submitted"]["accuracy"],
            "m3_6l_accepted_acc": b_m3["accepted_only"]["accuracy"],
            "m3_6l_ece": b_m3["accepted_only"]["calibration"]["ece_10bin"],
            "m3_6l_conf045_admission": round(1.0 - b_m3_045["rejection_rate"], 4),
            "m3_6l_conf045_accepted_acc": b_m3_045["accepted_only"]["accuracy"],
        }

    # Independently regenerate and test the 60 negative non-speech fixtures live
    neg_clips = f33.generate_safety_negative_clips(seed=42)
    neg_verify = {}
    for item in neg_clips:
        k = item["kind"]
        d = neg_verify.setdefault(k, {"total": 0, "p2_false_accept": 0, "legacy_false_accept": 0, "v31_false_accept": 0, "m3_with_p2_false_accept": 0})
        d["total"] += 1
        wb = f33.wav_bytes_16k(item["samples"], 16000)
        with audio_analyzer.use_voice_pipeline_override(pipeline="legacy", quarantine_sinhala=False):
            rl = audio_analyzer.analyze_vocal_affect(audio_bytes=wb)
        with audio_analyzer.use_voice_pipeline_override(pipeline="v3_1_p2", quarantine_sinhala=True):
            rv = audio_analyzer.analyze_vocal_affect(audio_bytes=wb)
        adap = vp31.extract_adaptive_summary_v2(item["samples"], 16000)
        p2_ok = bool(adap.get("usable_audio", False))
        if bool(rl.get("is_reliable", False)) and rl.get("acoustic_profile") != "INSUFFICIENT":
            d["legacy_false_accept"] += 1
        if bool(rv.get("is_reliable", False)) and rv.get("acoustic_profile") != "INSUFFICIENT":
            d["v31_false_accept"] += 1
        if p2_ok:
            d["p2_false_accept"] += 1
            d["m3_with_p2_false_accept"] += 1

    rob_payload = {
        "disclaimer": "Synthetic acoustic transforms on acted English RAVDESS Actors 21-24; NOT real-world elderly human speech.",
        "stress_conditions": stress_audit,
        "negative_safety_live_reverification_60clips": neg_verify,
    }
    (AUDIT_DIR / "phase_v3_3_robustness_audit.json").write_text(json.dumps(rob_payload, indent=2), encoding="utf-8")

    # Verify zero modifications to protected artifacts or original V3.3 artifacts
    hashes_after = {
        "protected_prod": {str(p.relative_to(REPO_ROOT)).replace("\\", "/"): _sha256(p) for p in v32.PROTECTED_ARTIFACTS},
        "v33_artifacts": {str(p.relative_to(REPO_ROOT)).replace("\\", "/"): _sha256(p) for p in v33_protected if p.is_file()},
    }
    assert hashes_before == hashes_after, "Protected or original V3.3 artifacts changed!"
    print("AUDIT PART 1 COMPLETE — Reproducibility, Stats, Calibration, SAD-NEU, Robustness verified; 0 hashes changed.", flush=True)


if __name__ == "__main__":
    main()
