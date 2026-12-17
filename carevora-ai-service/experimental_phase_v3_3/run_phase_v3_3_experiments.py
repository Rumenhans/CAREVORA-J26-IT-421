"""
CAREVORA Phase V3.3 — Voice Recognition Improvement & Reliability Enhancement Runner
===================================================================================
Strictly isolated inside `experimental_phase_v3_3/`. Does NOT alter production defaults,
pilot config, or protected model weights.

Compares:
  - Production `legacy` & Phase V3.1 Combined (`v3_1_p2`, quarantined `RAVDESS 6C`)
  - V3.2 `Exp 5` Baseline (`FP32 Wav2Vec2 + 177-dim Prosody`, 6-Fold GroupKFold)
  - V3.3 Fast Acoustic 5C (`198-dim SAD-NEU enhanced`, zero transformer, ~45ms CPU)
  - V3.3 INT8 12L Uniform (pure quantization ablation vs FP32)
  - V3.3 INT8 6L / 8L Layer-Pruned + Prosody
  - V3.3 INT8 12L Active-Masked + Enhanced 198-dim Hybrid Fusion (`V3.3 Primary`)
  - V3.3 INT8 Multi-Layer 9-12 Active-Masked Hybrid Fusion

Plus:
  - Root-cause SAD vs. NEU Cohen's d & acoustic separation diagnostic
  - Quiet (-18/-24 dB), Far-Field Room (RT60 + LPF), Pink Noise (20/10/5 dB SNR) & 60 Negative Safety Suite
  - Isolated fresh-process CPU latency & RSS memory benchmark
  - Provenance-separated External CREMA-D (n=8) & Sinhala Single-Speaker / Edge-TTS domain-shift audit
"""

import ctypes
import ctypes.wintypes as wt
import hashlib
import json
import os
import platform
import shutil
import subprocess
import sys
import time
from collections import Counter
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple

os.environ["OPENBLAS_NUM_THREADS"] = "1"
os.environ["MKL_NUM_THREADS"] = "1"
os.environ["OMP_NUM_THREADS"] = "1"
os.environ["HF_HUB_OFFLINE"] = "1"

import joblib
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np
from scipy.optimize import minimize_scalar
from scipy.stats import wilcoxon
from sklearn.calibration import CalibratedClassifierCV
from sklearn.compose import ColumnTransformer
from sklearn.decomposition import PCA
from sklearn.ensemble import HistGradientBoostingClassifier, VotingClassifier
from sklearn.linear_model import LogisticRegression
from sklearn.metrics import (
    accuracy_score,
    balanced_accuracy_score,
    classification_report,
    confusion_matrix,
    f1_score,
    log_loss,
    recall_score,
)
from sklearn.model_selection import GroupKFold
from sklearn.neural_network import MLPClassifier
from sklearn.pipeline import Pipeline
from sklearn.preprocessing import StandardScaler
from sklearn.svm import SVC

CURRENT_DIR = Path(__file__).resolve().parent
AI_DIR = CURRENT_DIR.parent
REPO_ROOT = AI_DIR.parent
V2_DIR = AI_DIR / "experimental_voice_pipeline"
V32_DIR = AI_DIR / "experimental_phase_v3_2"
CACHE_DIR = CURRENT_DIR / "cache"
OUT_DIR = CURRENT_DIR / "outputs"
CKPT_DIR = CURRENT_DIR / "checkpoints"
for d in (CACHE_DIR, OUT_DIR, CKPT_DIR):
    d.mkdir(parents=True, exist_ok=True)

for p in (str(AI_DIR), str(V2_DIR), str(V32_DIR), str(CURRENT_DIR)):
    if p not in sys.path:
        sys.path.insert(0, p)

import audio_analyzer
import vocal_feature_extractor as vfe
import resampling_ablation as ra
import voice_pipeline_v3_1 as vp31
import features_v3_3 as f33
import run_phase_v3_2_evaluation as v32

CLASSES_5 = ["ANG", "FEA", "HAP", "NEU", "SAD"]
STRESS_CONDITIONS = [
    "clean_0db",
    "quiet_-18db",
    "quiet_-24db",
    "far_field_room_rt60_15db",
    "pink_noise_20db_snr",
    "pink_noise_10db_snr",
    "pink_noise_5db_snr",
]


def get_win_mem_mb() -> Dict[str, float]:
    return v32.get_win_mem_mb()


def build_v33_fast_acoustic_5c():
    """Fast CPU (~45 ms) 5-class model on 198-dim prosody/spectral features (eliminates DIS mismatch)."""
    svm_b = Pipeline([
        ("sc", StandardScaler()),
        ("pca", PCA(n_components=96, random_state=42)),
        ("clf", SVC(C=2.5, kernel="rbf", probability=True, class_weight="balanced", random_state=42)),
    ])
    lr_b = Pipeline([
        ("sc", StandardScaler()),
        ("pca", PCA(n_components=112, random_state=42)),
        ("clf", LogisticRegression(C=0.35, max_iter=2000, class_weight="balanced", random_state=42)),
    ])
    # Dedicated un-compressed targeted 21 SAD-NEU + spectral-tilt cues + key prosody subset
    sad_cols = list(range(177, 198)) + list(range(152, 177))
    sad_b = Pipeline([
        ("sel", ColumnTransformer([("s", StandardScaler(), sad_cols)])),
        ("clf", HistGradientBoostingClassifier(max_iter=180, max_depth=4, learning_rate=0.06, min_samples_leaf=14, class_weight="balanced", random_state=42)),
    ])
    return VotingClassifier(
        [("svm_198", svm_b), ("lr_198", lr_b), ("hgb_prosody", sad_b)],
        voting="soft",
        weights=[1.4, 1.0, 1.1],
    )


def build_v33_enhanced_fusion(use_prior_balanced_w2v: bool = True):
    """
    Phase V3.3 Enhanced Multimodal Fusion (198-dim Enhanced Prosody + 1536-dim W2V):
      1. Prosody-198 branch: higher-rank PCA(96) RBF-SVM preserving pause/shimmer/tilt cues
      2. Targeted SAD-NEU Prosodic & Spectral-Tilt branch: direct un-PCA'd 46 scalar/prosody dims -> RBF-SVM
      3. W2V Active-Masked branch: PCA(160) LogisticRegression(C=0.20, balanced)
      4. Joint Multimodal branch: PCA(64) prosody + PCA(112) W2V -> RBF-SVM(C=2.5, balanced)
    All sub-learners retain class_weight='balanced' without inner sigmoid prior-distortion so
    post-hoc nested Temperature Scaling keeps calibration sharp without collapsing SAD recall.
    """
    p_cols = list(range(198))
    w_cols = list(range(198, 198 + 1536))
    prosody_scalar_cols = list(range(152, 198))  # 25 vfe scalars + 21 targeted V3.3 SAD-NEU features

    pros_main = Pipeline([
        ("sel", ColumnTransformer([("p", Pipeline([("sc", StandardScaler()), ("pca", PCA(n_components=96, random_state=42))]), p_cols)])),
        ("clf", SVC(C=3.0, kernel="rbf", probability=True, class_weight="balanced", random_state=42)),
    ])
    pros_sad_neu = Pipeline([
        ("sel", ColumnTransformer([("ps", StandardScaler(), prosody_scalar_cols)])),
        ("clf", SVC(C=2.0, kernel="rbf", probability=True, class_weight="balanced", random_state=42)),
    ])
    w2v_branch = Pipeline([
        ("sel", ColumnTransformer([("w", Pipeline([("sc", StandardScaler()), ("pca", PCA(n_components=160, random_state=42))]), w_cols)])),
        ("clf", LogisticRegression(C=0.20, max_iter=2000, class_weight="balanced" if use_prior_balanced_w2v else None, random_state=42)),
    ])
    joint_branch = Pipeline([
        ("sel", ColumnTransformer([
            ("p", Pipeline([("sc", StandardScaler()), ("pca", PCA(n_components=64, random_state=42))]), p_cols),
            ("w", Pipeline([("sc", StandardScaler()), ("pca", PCA(n_components=112, random_state=42))]), w_cols),
        ])),
        ("clf", SVC(C=2.5, kernel="rbf", probability=True, class_weight="balanced", random_state=42)),
    ])
    return VotingClassifier(
        [
            ("pros_198_svm", pros_main),
            ("pros_sadneu_scalar_svm", pros_sad_neu),
            ("w2v_160_lr", w2v_branch),
            ("joint_svm", joint_branch),
        ],
        voting="soft",
        weights=[0.9, 0.7, 1.4, 1.6],
    )


def analyze_sad_vs_neu(
    X_198: np.ndarray,
    X_w2v_unmasked: np.ndarray,
    X_w2v_masked: np.ndarray,
    y: np.ndarray,
    oof_preds_exp5: np.ndarray,
) -> Dict[str, Any]:
    """Empirical root-cause breakdown of why Exp 5 misclassifies SAD utterances as NEU."""
    m_sad_tp = (y == "SAD") & (oof_preds_exp5 == "SAD")
    m_sad_neu = (y == "SAD") & (oof_preds_exp5 == "NEU")
    m_sad_all = y == "SAD"
    m_neu_all = y == "NEU"
    m_neu_tn = (y == "NEU") & (oof_preds_exp5 == "NEU")

    def _cohen_d(a: np.ndarray, b: np.ndarray) -> float:
        na, nb = len(a), len(b)
        if na < 2 or nb < 2:
            return 0.0
        va, vb = float(np.var(a, ddof=1)), float(np.var(b, ddof=1))
        sp = np.sqrt(max(((na - 1) * va + (nb - 1) * vb) / float(na + nb - 2), 1e-12))
        return float((np.mean(a) - np.mean(b)) / sp)

    focus_indices = []
    # Highlight scalars (152..197) + key spectral/MFCC dynamics
    for idx in range(152, 198):
        focus_indices.append(idx)
    for idx in (0, 1, 2, 20, 21, 120, 121, 140, 141):
        focus_indices.append(idx)

    diag_rows = []
    for idx in focus_indices:
        name = f33.FEATURES_198_NAMES[idx]
        d_fn_vs_tp = _cohen_d(X_198[m_sad_neu, idx], X_198[m_sad_tp, idx])
        d_sad_vs_neu = _cohen_d(X_198[m_sad_all, idx], X_198[m_neu_all, idx])
        diag_rows.append({
            "feature": name,
            "cohen_d_SAD_FN_vs_TP": round(d_fn_vs_tp, 4),
            "cohen_d_SAD_vs_NEU": round(d_sad_vs_neu, 4),
            "mean_SAD_TP": round(float(np.mean(X_198[m_sad_tp, idx])), 4),
            "mean_SAD_FN_as_NEU": round(float(np.mean(X_198[m_sad_neu, idx])), 4),
            "mean_NEU_TN": round(float(np.mean(X_198[m_neu_tn, idx])), 4),
        })

    top_fn_drivers = sorted(diag_rows, key=lambda r: abs(r["cohen_d_SAD_FN_vs_TP"]), reverse=True)[:12]
    top_sad_neu_cues = sorted(diag_rows, key=lambda r: abs(r["cohen_d_SAD_vs_NEU"]), reverse=True)[:12]

    # Measure representation separation (Fisher distance ratio between SAD and NEU centroids) in W2V space
    def _centroid_sep(Xw: np.ndarray) -> Dict[str, float]:
        xs = Xw[m_sad_all]
        xn = Xw[m_neu_all]
        cs = np.mean(xs, axis=0)
        cn = np.mean(xn, axis=0)
        cos_sim = float(np.dot(cs, cn) / max(float(np.linalg.norm(cs) * np.linalg.norm(cn)), 1e-12))
        l2_dist = float(np.linalg.norm(cs - cn))
        pooled_spread = float(np.sqrt(0.5 * (np.mean(np.sum((xs - cs) ** 2, axis=1)) + np.mean(np.sum((xn - cn) ** 2, axis=1)))))
        return {
            "centroid_cosine_sim": round(cos_sim, 5),
            "centroid_l2_dist": round(l2_dist, 4),
            "normalized_fisher_sep": round(l2_dist / max(pooled_spread, 1e-9), 5),
        }

    return {
        "counts": {
            "sad_total": int(np.sum(m_sad_all)),
            "sad_true_positive": int(np.sum(m_sad_tp)),
            "sad_misclassified_as_neu": int(np.sum(m_sad_neu)),
            "neu_total": int(np.sum(m_neu_all)),
            "neu_true_negative": int(np.sum(m_neu_tn)),
        },
        "top_sad_false_negative_drivers": top_fn_drivers,
        "top_ground_truth_sad_vs_neu_separators": top_sad_neu_cues,
        "w2v_representation_separation": {
            "uniform_meanstd_int8": _centroid_sep(X_w2v_unmasked),
            "active_energy_masked_int8": _centroid_sep(X_w2v_masked),
        },
    }


def run_gkf_experiment(
    exp_name: str,
    builder_fn,
    X_mat: np.ndarray,
    y: np.ndarray,
    spks: np.ndarray,
    thresholds: List[float],
) -> Tuple[Dict[str, Any], np.ndarray, np.ndarray]:
    gkf_outer = GroupKFold(n_splits=6)
    oof_raw = np.zeros((len(y), len(CLASSES_5)), dtype=np.float64)
    oof_temp = np.zeros((len(y), len(CLASSES_5)), dtype=np.float64)
    temps = []
    fold_rows = []

    for fidx, (tr_idx, te_idx) in enumerate(gkf_outer.split(X_mat, y, groups=spks)):
        assert len(set(spks[tr_idx].tolist()) & set(spks[te_idx].tolist())) == 0

        inner_gkf = GroupKFold(n_splits=4)
        inner_oof = np.zeros((len(tr_idx), len(CLASSES_5)), dtype=np.float64)
        for itr, iva in inner_gkf.split(X_mat[tr_idx], y[tr_idx], groups=spks[tr_idx]):
            im = builder_fn()
            im.fit(X_mat[tr_idx][itr], y[tr_idx][itr])
            inner_oof[iva] = im.predict_proba(X_mat[tr_idx][iva])

        mdl = builder_fn()
        mdl.fit(X_mat[tr_idx], y[tr_idx])
        p_raw = mdl.predict_proba(X_mat[te_idx])
        p_cal, meta = v32.fit_apply_calibrator("temperature_scaling", inner_oof, y[tr_idx], p_raw, CLASSES_5)

        oof_raw[te_idx] = p_raw
        oof_temp[te_idx] = p_cal
        temps.append(meta["temperature"])

        yp_cal = np.asarray([CLASSES_5[i] for i in np.argmax(p_cal, axis=1)])
        fold_rows.append({
            "fold": fidx,
            "test_speakers": sorted(set(spks[te_idx].tolist())),
            "accuracy": round(float(accuracy_score(y[te_idx], yp_cal)), 4),
            "macro_f1": round(float(f1_score(y[te_idx], yp_cal, labels=CLASSES_5, average="macro", zero_division=0)), 4),
            "ece_10bin": v32.compute_calibration_details(y[te_idx], p_cal, CLASSES_5)["ece_10bin"],
            "temperature": meta["temperature"],
        })

    b_raw = v32.evaluate_full_bundle(y, oof_raw, CLASSES_5, speakers=spks, thresholds=thresholds)
    b_cal = v32.evaluate_full_bundle(y, oof_temp, CLASSES_5, speakers=spks, thresholds=thresholds)
    res = {
        "model_name": exp_name,
        "mean_temperature": round(float(np.mean(temps)), 4),
        "std_temperature": round(float(np.std(temps)), 4),
        "per_fold": fold_rows,
        "uncalibrated": b_raw,
        "temp_scaled": b_cal,
    }
    print(
        f"  [GKF-24] {exp_name}: Acc={b_cal['accepted_only']['accuracy']*100:.2f}%, "
        f"MF1={b_cal['accepted_only']['macro_f1']*100:.2f}%, "
        f"SAD_Rec={b_cal['accepted_only']['calibration'] and b_cal['accepted_only']['per_class']['SAD']['recall']*100:.2f}%, "
        f"SAD_F1={b_cal['accepted_only']['per_class']['SAD']['f1']:.4f}, "
        f"ECE={b_raw['accepted_only']['calibration']['ece_10bin']:.4f}->{b_cal['accepted_only']['calibration']['ece_10bin']:.4f}",
        flush=True,
    )
    return res, oof_raw, oof_temp


def paired_speaker_comparison(
    y: np.ndarray,
    spks: np.ndarray,
    probs_base: np.ndarray,
    probs_new: np.ndarray,
) -> Dict[str, Any]:
    pred_b = np.asarray([CLASSES_5[i] for i in np.argmax(probs_base, axis=1)])
    pred_n = np.asarray([CLASSES_5[i] for i in np.argmax(probs_new, axis=1)])
    uniq = sorted(set(spks.tolist()))
    d_acc, d_sad_rec = [], []
    per_spk_delta = {}
    for s in uniq:
        m = spks == s
        ab = float(np.mean(y[m] == pred_b[m]))
        an = float(np.mean(y[m] == pred_n[m]))
        ms = m & (y == "SAD")
        sb = float(np.mean(pred_b[ms] == "SAD")) if np.any(ms) else 0.0
        sn = float(np.mean(pred_n[ms] == "SAD")) if np.any(ms) else 0.0
        d_acc.append(an - ab)
        d_sad_rec.append(sn - sb)
        per_spk_delta[s] = {
            "base_acc": round(ab, 4),
            "new_acc": round(an, 4),
            "delta_acc": round(an - ab, 4),
            "base_sad_recall": round(sb, 4),
            "new_sad_recall": round(sn, 4),
            "delta_sad_recall": round(sn - sb, 4),
        }

    try:
        stat_acc, p_acc = wilcoxon(d_acc, zero_method="wilcox")
    except Exception:
        stat_acc, p_acc = 0.0, 1.0
    try:
        stat_sad, p_sad = wilcoxon(d_sad_rec, zero_method="wilcox")
    except Exception:
        stat_sad, p_sad = 0.0, 1.0

    rng = np.random.default_rng(42)
    da = np.asarray(d_acc)
    ds = np.asarray(d_sad_rec)
    draws = rng.integers(0, len(uniq), size=(2000, len(uniq)))
    boot_da = np.mean(da[draws], axis=1)
    boot_ds = np.mean(ds[draws], axis=1)

    return {
        "mean_speaker_acc_delta": round(float(np.mean(da)), 4),
        "ci95_speaker_acc_delta": [round(float(np.percentile(boot_da, 2.5)), 4), round(float(np.percentile(boot_da, 97.5)), 4)],
        "wilcoxon_acc_p": round(float(p_acc), 5),
        "speakers_improved_acc": int(np.sum(da > 0)),
        "speakers_tied_acc": int(np.sum(da == 0)),
        "speakers_lower_acc": int(np.sum(da < 0)),
        "mean_speaker_sad_recall_delta": round(float(np.mean(ds)), 4),
        "ci95_speaker_sad_recall_delta": [round(float(np.percentile(boot_ds, 2.5)), 4), round(float(np.percentile(boot_ds, 97.5)), 4)],
        "wilcoxon_sad_recall_p": round(float(p_sad), 5),
        "per_speaker_deltas": per_spk_delta,
    }


def cpu_worker_mode(model_key: str) -> None:
    """Isolated fresh-process CPU latency & RSS measurement (3 warmup + 25 clean clips)."""
    w2v_snap = f33.Path(os.environ.get("USERPROFILE", "")) / ".cache" / "huggingface" / "hub" / "models--superb--wav2vec2-base-superb-er" / "snapshots"
    snap = [d for d in sorted(w2v_snap.iterdir()) if (d / "config.json").is_file()][0]
    rav_clips = [
        p for p in sorted((AI_DIR / "data" / "ravdess" / "audio_speech" / "Actor_21").glob("*.wav"))
        if p.stem.split("-")[2] in {"01", "02", "03", "04", "05", "06"}
    ][:25]
    raw_list = [p.read_bytes() for p in rav_clips]
    mem_start = get_win_mem_mb()

    t_load0 = time.perf_counter()
    fe_obj = w2v_obj = head_obj = None
    temp_val = 1.0
    if model_key == "Prod_Legacy":
        audio_analyzer._load_sinhala_hybrid_model()
        audio_analyzer._load_ravdess_model()
    elif model_key == "V3_1_Pilot_Quarantined":
        audio_analyzer._load_ravdess_model()
    elif model_key == "V3_3_Fast_Acoustic_5C":
        ck = joblib.load(CKPT_DIR / "v3_3_fast_acoustic_5c.joblib")
        head_obj = ck["model"]
        temp_val = float(ck["temperature"])
    elif model_key in ("Exp5_FP32_12L", "V3_3_INT8_12L_Masked", "V3_3_INT8_6L_Pruned"):
        import copy
        import gc
        import torch
        from transformers import AutoFeatureExtractor, AutoModelForAudioClassification

        if model_key == "Exp5_FP32_12L":
            torch.set_num_threads(4)
            fe_obj = AutoFeatureExtractor.from_pretrained(str(snap), local_files_only=True)
            w2v_obj = AutoModelForAudioClassification.from_pretrained(str(snap), local_files_only=True, output_hidden_states=True).eval()
            head_obj = joblib.load(V2_DIR / "checkpoints" / "exp5_w2v_prosody_fusion_5c_actors01_16.joblib")["model"]
        else:
            torch.set_num_threads(6)
            fe_obj = AutoFeatureExtractor.from_pretrained(str(snap), local_files_only=True)
            m_fp32 = AutoModelForAudioClassification.from_pretrained(str(snap), local_files_only=True, output_hidden_states=False).eval()
            if model_key == "V3_3_INT8_6L_Pruned":
                m_fp32.wav2vec2.encoder.layers = m_fp32.wav2vec2.encoder.layers[:6]
                ck_name = "v3_3_int8_6l_pruned.joblib"
            else:
                ck_name = "v3_3_int8_12l_masked.joblib"
            w2v_obj = torch.ao.quantization.quantize_dynamic(m_fp32, {torch.nn.Linear}, dtype=torch.qint8).wav2vec2
            del m_fp32
            gc.collect()
            ck = joblib.load(CKPT_DIR / ck_name)
            head_obj = ck["model"]
            temp_val = float(ck["temperature"])
    load_ms = (time.perf_counter() - t_load0) * 1000.0
    mem_after_load = get_win_mem_mb()

    def _run_once(raw_b: bytes) -> Tuple[float, float, float]:
        t0 = time.perf_counter()
        if model_key == "Prod_Legacy":
            with audio_analyzer.use_voice_pipeline_override(pipeline="legacy", quarantine_sinhala=False):
                _ = audio_analyzer.analyze_vocal_affect(audio_bytes=raw_b)
            t1 = time.perf_counter()
            return (t1 - t0) * 1000.0, 0.0, (t1 - t0) * 1000.0
        if model_key == "V3_1_Pilot_Quarantined":
            with audio_analyzer.use_voice_pipeline_override(pipeline="v3_1_p2", quarantine_sinhala=True):
                _ = audio_analyzer.analyze_vocal_affect(audio_bytes=raw_b)
            t1 = time.perf_counter()
            return (t1 - t0) * 1000.0, 0.0, (t1 - t0) * 1000.0
        if model_key == "V3_3_Fast_Acoustic_5C":
            s, sr, _ = audio_analyzer._decode_audio_bytes(raw_b)
            w16 = ra.polyphase_reference_downsample(s, sr, 16000) if sr != 16000 else s.astype(np.float64)
            _ = vp31.extract_adaptive_summary_v2(w16, 16000)
            f198, _ = f33.extract_features_198(w16, 16000)
            t_fe = time.perf_counter()
            _ = v32.apply_temperature(head_obj.predict_proba(f198.reshape(1, -1)), temp_val)
            t_end = time.perf_counter()
            return (t_fe - t0) * 1000.0, (t_end - t_fe) * 1000.0, (t_end - t0) * 1000.0

        import torch
        s, sr, _ = audio_analyzer._decode_audio_bytes(raw_b)
        w16 = ra.polyphase_reference_downsample(s, sr, 16000) if sr != 16000 else s.astype(np.float64)
        if model_key == "Exp5_FP32_12L":
            inps = fe_obj(w16.astype(np.float32), sampling_rate=16000, return_tensors="pt")
            with torch.no_grad():
                out = w2v_obj(**inps)
                hs = out.hidden_states[-1][0]
                w_emb = torch.cat([hs.mean(dim=0), hs.std(dim=0, unbiased=False)], dim=0).cpu().numpy().astype(np.float32)
            f177, _ = vfe.extract_features_from_waveform(w16, 16000)
            x_cat = np.hstack([f177.astype(np.float32), w_emb]).reshape(1, -1)
            t_fe = time.perf_counter()
            _ = head_obj.predict_proba(x_cat)
            t_end = time.perf_counter()
            return (t_fe - t0) * 1000.0, (t_end - t_fe) * 1000.0, (t_end - t0) * 1000.0

        _ = vp31.extract_adaptive_summary_v2(w16, 16000)
        if model_key == "V3_3_INT8_6L_Pruned":
            inps = fe_obj(w16.astype(np.float32), sampling_rate=16000, return_tensors="pt")
            with torch.no_grad():
                h_last = w2v_obj(**inps, output_hidden_states=False).last_hidden_state[0].cpu().numpy()
            w_emb = np.concatenate([h_last.mean(axis=0), h_last.std(axis=0)]).astype(np.float32)
        else:
            w_agc = f33.normalize_for_w2v_active_agc(w16)
            inps = fe_obj(w_agc, sampling_rate=16000, return_tensors="pt")
            with torch.no_grad():
                h_last = w2v_obj(**inps, output_hidden_states=False).last_hidden_state[0].cpu().numpy()
            w_emb = f33.active_masked_w2v_pool(h_last, w_agc.astype(np.float64))
        f198, _ = f33.extract_features_198(w16, 16000)
        x_cat = np.hstack([f198.astype(np.float32), w_emb]).reshape(1, -1)
        t_fe = time.perf_counter()
        _ = v32.apply_temperature(head_obj.predict_proba(x_cat), temp_val)
        t_end = time.perf_counter()
        return (t_fe - t0) * 1000.0, (t_end - t_fe) * 1000.0, (t_end - t0) * 1000.0

    for b in raw_list[:3]:
        _run_once(b)
    fe_ms, clf_ms, tot_ms = [], [], []
    for b in raw_list:
        a, b_t, c = _run_once(b)
        fe_ms.append(a)
        clf_ms.append(b_t)
        tot_ms.append(c)
    mem_after_infer = get_win_mem_mb()

    out = {
        "model": model_key,
        "load_time_ms": round(load_ms, 2),
        "timed_clips": len(tot_ms),
        "mean_e2e_ms": round(float(np.mean(tot_ms)), 2),
        "median_e2e_ms": round(float(np.median(tot_ms)), 2),
        "p95_e2e_ms": round(float(np.percentile(tot_ms, 95)), 2),
        "mean_feature_extract_ms": round(float(np.mean(fe_ms)), 2),
        "mean_classifier_head_ms": round(float(np.mean(clf_ms)), 2),
        "rss_before_load_mb": mem_start["rss_mb"],
        "rss_after_load_mb": mem_after_load["rss_mb"],
        "rss_after_infer_mb": mem_after_infer["rss_mb"],
        "peak_rss_mb": mem_after_infer["peak_rss_mb"],
    }
    print("CPU_WORKER_JSON:" + json.dumps(out))


def generate_v33_charts(
    cm_panels: List[Tuple[str, List[List[int]]]],
    gkf_summary_rows: List[Dict[str, Any]],
    stress_rows: Dict[str, Any],
    cpu_bench: List[Dict[str, Any]],
) -> None:
    # 1. Confusion Matrices (4 panels) -> outputs/phase_v3_3_confusion_matrices.png & repo root
    fig, axes = plt.subplots(1, len(cm_panels), figsize=(4.8 * len(cm_panels), 4.7), dpi=160)
    for ax, (title, cm_raw) in zip(axes, cm_panels):
        cm = np.asarray(cm_raw, dtype=np.float64)
        cm_norm = cm / np.maximum(cm.sum(axis=1, keepdims=True), 1.0)
        ax.imshow(cm_norm, cmap="Blues", vmin=0.0, vmax=1.0)
        ax.set_xticks(range(5))
        ax.set_yticks(range(5))
        ax.set_xticklabels(CLASSES_5, fontsize=8.5)
        ax.set_yticklabels(CLASSES_5, fontsize=8.5)
        ax.set_xlabel("Predicted", fontsize=8.5)
        ax.set_ylabel("True", fontsize=8.5)
        ax.set_title(title, fontsize=9.2, fontweight="bold")
        for i in range(5):
            for j in range(5):
                val = int(cm[i, j])
                pct = cm_norm[i, j] * 100.0
                col = "white" if cm_norm[i, j] > 0.55 else "#1F2937"
                ax.text(j, i, f"{val}\n({pct:.0f}%)", ha="center", va="center", fontsize=7.2, color=col)
    fig.suptitle("CAREVORA Phase V3.3 — 5-Class Confusion Matrices (24-Speaker GroupKFold OOF / Eval)", fontsize=11.8, fontweight="bold", y=0.99)
    plt.tight_layout(rect=[0, 0.01, 1, 0.93])
    p_cm = OUT_DIR / "phase_v3_3_confusion_matrices.png"
    fig.savefig(p_cm, dpi=160)
    plt.close(fig)
    shutil.copy2(p_cm, REPO_ROOT / "phase_v3_3_confusion_matrices.png")

    # 2. Comprehensive Model & Robustness Comparison (3-panel dashboard)
    fig, axes = plt.subplots(1, 3, figsize=(18.0, 5.2), dpi=160)
    ax0, ax1, ax2 = axes

    # Panel A: Accuracy, Macro-F1 & SAD Recall across GroupKFold models
    names = [r["short_label"] for r in gkf_summary_rows]
    accs = [r["acc"] * 100.0 for r in gkf_summary_rows]
    mf1s = [r["mf1"] * 100.0 for r in gkf_summary_rows]
    sads = [r["sad_rec"] * 100.0 for r in gkf_summary_rows]
    x = np.arange(len(names))
    w = 0.25
    ax0.bar(x - w, accs, w, label="Accuracy (%)", color="#2E86C1")
    ax0.bar(x, mf1s, w, label="Macro-F1 (%)", color="#16A085")
    ax0.bar(x + w, sads, w, label="SAD Recall (%)", color="#D35400")
    ax0.set_xticks(x)
    ax0.set_xticklabels(names, rotation=22, ha="right", fontsize=7.8)
    ax0.set_ylim(20, 88)
    ax0.set_ylabel("Percentage (%)", fontsize=9)
    ax0.set_title("GroupKFold-24: Accuracy, MF1 & SAD Recall", fontsize=10, fontweight="bold")
    ax0.grid(axis="y", alpha=0.3)
    ax0.legend(fontsize=7.8, loc="upper left")

    # Panel B: Acoustic Stress All-Submitted Accuracy across Quiet / Far-Field / Pink Noise
    cond_labels = ["Clean", "-18dB", "-24dB", "FarField", "20dB SNR", "10dB SNR", "5dB SNR"]
    xc = np.arange(len(STRESS_CONDITIONS))
    series_spec = [
        ("legacy_prod", "Prod Legacy", "#C0392B", "--"),
        ("v3_1_quarantined", "V3.1 Quarantined 6C", "#E67E22", ":"),
        ("v3_3_fast_acoustic_p2", "V3.3 Fast Acoustic 5C + P2", "#2E86C1", "-."),
        ("v3_2_exp5_with_p2", "V3.2 Exp5 + P2 VAD", "#7D3C98", "--"),
        ("v3_3_int8_6l_pruned_p2", "V3.3 INT8 6L Pruned + P2", "#1E8449", "-"),
    ]
    for skey, slbl, col, ls in series_spec:
        vals = [stress_rows[cond][skey]["all_submitted_acc"] * 100.0 for cond in STRESS_CONDITIONS]
        ax1.plot(xc, vals, marker="o", linewidth=1.9, linestyle=ls, color=col, label=slbl)
    ax1.set_xticks(xc)
    ax1.set_xticklabels(cond_labels, rotation=22, ha="right", fontsize=7.8)
    ax1.set_ylim(0, 85)
    ax1.set_ylabel("All-Submitted Accuracy (%)", fontsize=9)
    ax1.set_title("Quiet, Far-Field & Noise Robustness (Actors 21-24)", fontsize=10, fontweight="bold")
    ax1.grid(alpha=0.3)
    ax1.legend(fontsize=7.4, loc="lower left")

    # Panel C: CPU Latency (ms) vs Peak RSS / Accuracy Pareto
    c_names = [b["model"].replace("V3_1_Pilot_Quarantined", "V3.1 6C").replace("V3_3_Fast_Acoustic_5C", "V3.3 Fast 5C").replace("Exp5_FP32_12L", "Exp5 FP32").replace("V3_3_INT8_12L_Masked", "V3.3 INT8 12L").replace("V3_3_INT8_6L_Pruned", "V3.3 INT8 6L").replace("Prod_Legacy", "Legacy") for b in cpu_bench]
    c_lat = [b["median_e2e_ms"] for b in cpu_bench]
    c_rss = [b["peak_rss_mb"] for b in cpu_bench]
    xb = np.arange(len(c_names))
    bars = ax2.bar(xb, c_lat, color=["#C0392B", "#E67E22", "#2E86C1", "#7D3C98", "#1E8449", "#16A085"][:len(xb)])
    for bar, lat, rss in zip(bars, c_lat, c_rss):
        ax2.text(bar.get_x() + bar.get_width() / 2.0, lat + 12.0, f"{lat:.0f}ms\n({rss:.0f}MB)", ha="center", va="bottom", fontsize=7.2)
    ax2.set_xticks(xb)
    ax2.set_xticklabels(c_names, rotation=22, ha="right", fontsize=7.8)
    ax2.set_ylim(0, max(c_lat) * 1.25)
    ax2.set_ylabel("Median CPU E2E Latency (ms)", fontsize=9)
    ax2.set_title("CPU Latency & Peak RSS Memory Footprint", fontsize=10, fontweight="bold")
    ax2.grid(axis="y", alpha=0.3)

    fig.suptitle("CAREVORA Phase V3.3 — Accuracy, SAD Recall, Acoustic Robustness & CPU Efficiency", fontsize=12.0, fontweight="bold", y=0.99)
    plt.tight_layout(rect=[0, 0.01, 1, 0.93])
    p_cmp = OUT_DIR / "phase_v3_3_model_comparison.png"
    fig.savefig(p_cmp, dpi=160)
    plt.close(fig)
    shutil.copy2(p_cmp, REPO_ROOT / "phase_v3_3_model_comparison.png")


def main():
    if len(sys.argv) >= 3 and sys.argv[1] == "--worker-cpu-bench":
        cpu_worker_mode(sys.argv[2])
        return

    hashes_before = {str(p.relative_to(REPO_ROOT)).replace("\\", "/"): v32.sha256_file(p) for p in v32.PROTECTED_ARTIFACTS}
    assert audio_analyzer.DEFAULT_VOICE_PIPELINE == "legacy"
    pilot_cfg = json.loads((AI_DIR / "pilot_voice_config.json").read_text(encoding="utf-8"))
    assert pilot_cfg.get("pilot_enabled") is False

    print("[1/7] Loading Phase V3.2 & V3.3 cached features...", flush=True)
    rz32 = np.load(V2_DIR / "cache" / "ravdess_5c_v2_features_and_w2v.npz", allow_pickle=False)
    rz33 = np.load(CACHE_DIR / "ravdess_v3_3_198_and_int8.npz", allow_pickle=False)
    ext33 = np.load(CACHE_DIR / "external_and_sinhala_v3_3.npz", allow_pickle=False)
    ext6_unclip = np.load(CACHE_DIR / "external_6l_unclipped.npz", allow_pickle=False)
    st33 = np.load(CACHE_DIR / "actors21_24_stress_v3_3.npz", allow_pickle=False)
    st6_unclip = np.load(CACHE_DIR / "actors21_24_stress_6l_unclipped.npz", allow_pickle=False)
    prod_stress_json = json.loads((CACHE_DIR / "prod_v31_stress_and_safety.json").read_text(encoding="utf-8"))

    y = rz32["y"]
    spks = rz32["speakers"]
    splits = rz32["splits"]
    assert np.array_equal(y, rz33["y"]) and np.array_equal(spks, rz33["speakers"])

    X177 = rz32["X_177"]
    Xw32_fp32 = rz32["X_w2v"]
    X198 = rz33["X_198"]
    Xw_6L = rz33["X_w2v_6L_int8"]
    Xw_8L = rz33["X_w2v_8L_int8"]
    Xw_12L = rz33["X_w2v_12L_int8"]
    Xw_12L_m = rz33["X_w2v_12L_int8_masked"]
    Xw_9_12_m = rz33["X_w2v_9_12_int8_masked"]

    thresholds = [0.0, 0.35, 0.40, 0.45, 0.50, 0.55, 0.60, 0.70, 0.80]

    print("[2/7] Running 6-Fold Speaker-Independent GroupKFold Model Comparisons...", flush=True)
    gkf_models = {}
    oof_store = {}
    configs = [
        ("M0_Exp5_V3_2_FP32", "V3.2 Exp5 (FP32)", v32.build_exp5_fusion, np.hstack([X177, Xw32_fp32])),
        ("M1_V3_3_Fast_Acoustic_5C", "V3.3 Fast 5C", build_v33_fast_acoustic_5c, X198),
        ("M2_V3_3_INT8_12L_Uniform", "INT8 12L Unif.", v32.build_exp5_fusion, np.hstack([X177, Xw_12L])),
        ("M3_V3_3_INT8_6L_Pruned", "V3.3 INT8 6L", build_v33_enhanced_fusion, np.hstack([X198, Xw_6L])),
        ("M4_V3_3_INT8_8L_Pruned", "V3.3 INT8 8L", build_v33_enhanced_fusion, np.hstack([X198, Xw_8L])),
        ("M5_V3_3_INT8_12L_Masked", "V3.3 INT8 12L+Mask", build_v33_enhanced_fusion, np.hstack([X198, Xw_12L_m])),
        ("M6_V3_3_INT8_Multi9_12_Masked", "V3.3 INT8 9-12L", build_v33_enhanced_fusion, np.hstack([X198, Xw_9_12_m])),
    ]
    summary_rows = []
    for key, short_lbl, bfn, X_use in configs:
        res, p_raw, p_cal = run_gkf_experiment(key, bfn, X_use, y, spks, thresholds)
        gkf_models[key] = res
        oof_store[key] = (p_raw, p_cal)
        ao = res["temp_scaled"]["accepted_only"]
        summary_rows.append({
            "key": key,
            "short_label": short_lbl,
            "acc": ao["accuracy"],
            "mf1": ao["macro_f1"],
            "sad_rec": ao["per_class"]["SAD"]["recall"],
        })

    print("[3/7] Running SAD vs. NEU Root-Cause Diagnostic & Paired Speaker Statistics...", flush=True)
    exp5_cal_preds = np.asarray([CLASSES_5[i] for i in np.argmax(oof_store["M0_Exp5_V3_2_FP32"][1], axis=1)])
    sad_neu_diag = analyze_sad_vs_neu(X198, Xw_12L, Xw_12L_m, y, exp5_cal_preds)
    paired_m3_vs_m0 = paired_speaker_comparison(y, spks, oof_store["M0_Exp5_V3_2_FP32"][1], oof_store["M3_V3_3_INT8_6L_Pruned"][1])
    paired_m1_vs_m0 = paired_speaker_comparison(y, spks, oof_store["M0_Exp5_V3_2_FP32"][1], oof_store["M1_V3_3_Fast_Acoustic_5C"][1])
    paired_m5_vs_m0 = paired_speaker_comparison(y, spks, oof_store["M0_Exp5_V3_2_FP32"][1], oof_store["M5_V3_3_INT8_12L_Masked"][1])
    paired_m6_vs_m0 = paired_speaker_comparison(y, spks, oof_store["M0_Exp5_V3_2_FP32"][1], oof_store["M6_V3_3_INT8_Multi9_12_Masked"][1])

    # Choose top W2V INT8 candidate between M5 and M6 based cleanly on GKF balanced Macro-F1 / Acc
    best_w2v_key = "M5_V3_3_INT8_12L_Masked" if gkf_models["M5_V3_3_INT8_12L_Masked"]["temp_scaled"]["accepted_only"]["macro_f1"] >= gkf_models["M6_V3_3_INT8_Multi9_12_Masked"]["temp_scaled"]["accepted_only"]["macro_f1"] else "M6_V3_3_INT8_Multi9_12_Masked"

    print("[4/7] Training Fixed-Split Checkpoints (Actors 01-16 train, 17-20 TempCal) for Stress & CPU Tests...", flush=True)
    m_tr = splits == "v2_train"
    m_val = splits == "v2_dev"
    m_ev = splits == "v2_quarantined_eval"

    def _fit_fixed_with_temp(bfn, X_full, save_name: Optional[str] = None):
        m_v = bfn()
        m_v.fit(X_full[m_tr], y[m_tr])
        p_val = m_v.predict_proba(X_full[m_val])
        t_val = v32.fit_temperature_scaler(p_val, y[m_val], CLASSES_5)
        # Keep the 01-16 trained model + 17-20 temperature so Actors 21-24 remain strictly untouched!
        if save_name:
            joblib.dump({"model": m_v, "temperature": t_val, "classes": CLASSES_5}, CKPT_DIR / save_name)
        return m_v, t_val

    mdl_fast, t_fast = _fit_fixed_with_temp(build_v33_fast_acoustic_5c, X198, "v3_3_fast_acoustic_5c.joblib")
    mdl_6l, t_6l = _fit_fixed_with_temp(build_v33_enhanced_fusion, np.hstack([X198, Xw_6L]), "v3_3_int8_6l_pruned.joblib")
    mdl_12m, t_12m = _fit_fixed_with_temp(build_v33_enhanced_fusion, np.hstack([X198, Xw_12L_m]), "v3_3_int8_12l_masked.joblib")
    mdl_exp5_v2 = joblib.load(V2_DIR / "checkpoints" / "exp5_w2v_prosody_fusion_5c_actors01_16.joblib")["model"]
    t_exp5_v2 = v32.fit_temperature_scaler(mdl_exp5_v2.predict_proba(np.hstack([X177[m_val], Xw32_fp32[m_val]])), y[m_val], CLASSES_5)

    print("[5/7] Evaluating 7 Acoustic Stress Conditions on Actors 21-24 (n=176 x 7)...", flush=True)
    y_ev = st33["y"]
    spk_ev = st33["speakers"]
    stress_results: Dict[str, Any] = {}
    for cond in STRESS_CONDITIONS:
        X198_s = st33[f"{cond}__X_198"]
        X177_s = X198_s[:, :177]
        Xw_agc_s = st33[f"{cond}__X_w2v_int8_agc"]
        Xw_mask_s = st33[f"{cond}__X_w2v_int8_masked_agc"]
        Xw_6l_s = st6_unclip[f"{cond}__X_w2v_6L_int8"]
        p2_gate = st33[f"{cond}__p2_vad_pass"].astype(bool)

        p_fast = v32.apply_temperature(mdl_fast.predict_proba(X198_s), t_fast)
        p_exp5_s = v32.apply_temperature(mdl_exp5_v2.predict_proba(np.hstack([X177_s, Xw_agc_s])), t_exp5_v2)
        p_v33_s = v32.apply_temperature(mdl_12m.predict_proba(np.hstack([X198_s, Xw_mask_s])), t_12m)
        p_6l_s = v32.apply_temperature(mdl_6l.predict_proba(np.hstack([X198_s, Xw_6l_s])), t_6l)

        def _bundle_stress(probs_mat, gate_m):
            b = v32.evaluate_full_bundle(y_ev, probs_mat, CLASSES_5, speakers=spk_ev, accepted_mask=gate_m, thresholds=thresholds)
            return {
                "coverage": round(1.0 - b["rejection_rate"], 4),
                "rejection_rate": b["rejection_rate"],
                "all_submitted_acc": b["all_submitted"]["accuracy"],
                "all_submitted_mf1": b["all_submitted"]["macro_f1"],
                "accepted_acc": b["accepted_only"]["accuracy"],
                "accepted_mf1": b["accepted_only"]["macro_f1"],
                "sad_recall": b["accepted_only"]["per_class"].get("SAD", {}).get("recall", 0.0),
                "ece_10bin": b["accepted_only"]["calibration"].get("ece_10bin"),
            }

        leg_raw = prod_stress_json["stress"][cond]["legacy_prod"]
        v31_raw = prod_stress_json["stress"][cond]["v3_1_quarantined"]
        leg_cal = v32.compute_calibration_details(y_ev[np.asarray(leg_raw["accepted_mask"])], np.asarray(leg_raw["probs"])[np.asarray(leg_raw["accepted_mask"])], CLASSES_5) if any(leg_raw["accepted_mask"]) else {"ece_10bin": None}
        v31_cal = v32.compute_calibration_details(y_ev[np.asarray(v31_raw["accepted_mask"])], np.asarray(v31_raw["probs"])[np.asarray(v31_raw["accepted_mask"])], CLASSES_5) if any(v31_raw["accepted_mask"]) else {"ece_10bin": None}

        stress_results[cond] = {
            "p2_vad_pass_rate": prod_stress_json["stress"][cond]["p2_vad_pass_rate"],
            "p2_median_snr": prod_stress_json["stress"][cond]["p2_median_snr"],
            "legacy_prod": {
                "coverage": leg_raw["coverage"], "rejection_rate": leg_raw["rejection_rate"],
                "all_submitted_acc": leg_raw["all_submitted_acc"], "all_submitted_mf1": leg_raw["all_submitted_mf1"],
                "accepted_acc": leg_raw["accepted_acc"], "accepted_mf1": leg_raw["accepted_mf1"],
                "ece_10bin": leg_cal.get("ece_10bin"),
            },
            "v3_1_quarantined": {
                "coverage": v31_raw["coverage"], "rejection_rate": v31_raw["rejection_rate"],
                "all_submitted_acc": v31_raw["all_submitted_acc"], "all_submitted_mf1": v31_raw["all_submitted_mf1"],
                "accepted_acc": v31_raw["accepted_acc"], "accepted_mf1": v31_raw["accepted_mf1"],
                "ece_10bin": v31_cal.get("ece_10bin"),
            },
            "v3_3_fast_acoustic_p2": _bundle_stress(p_fast, p2_gate),
            "v3_2_exp5_with_p2": _bundle_stress(p_exp5_s, p2_gate),
            "v3_3_int8_masked_p2": _bundle_stress(p_v33_s, p2_gate),
            "v3_3_int8_masked_p2_conf045": _bundle_stress(p_v33_s, p2_gate & (np.max(p_v33_s, axis=1) >= 0.45)),
            "v3_3_int8_6l_pruned_p2": _bundle_stress(p_6l_s, p2_gate),
            "v3_3_int8_6l_pruned_p2_conf045": _bundle_stress(p_6l_s, p2_gate & (np.max(p_6l_s, axis=1) >= 0.45)),
        }
        print(
            f"  [Stress {cond}] Legacy={stress_results[cond]['legacy_prod']['all_submitted_acc']*100:.1f}% | "
            f"V3.1={stress_results[cond]['v3_1_quarantined']['all_submitted_acc']*100:.1f}% | "
            f"Fast5C={stress_results[cond]['v3_3_fast_acoustic_p2']['all_submitted_acc']*100:.1f}% | "
            f"V3.3_6L={stress_results[cond]['v3_3_int8_6l_pruned_p2']['all_submitted_acc']*100:.1f}%",
            flush=True,
        )

    print("[6/7] Running Cross-Corpus External & Sinhala Feasibility Audit + CPU Subprocess Benchmarks...", flush=True)
    ext_audit = {}
    corp_arr = ext33["corpora"]
    y_ext = ext33["y"]
    spk_ext = ext33["speakers"]
    X198_ext = ext33["X_198"]
    Xw_ext = ext33["X_w2v_12L_int8_masked"]
    Xw_ext_6l = ext6_unclip["X_w2v_6L_int8"]
    w2v_rav_mean = np.mean(Xw_12L_m, axis=0)
    w2v_rav_6l_mean = np.mean(Xw_6L, axis=0)

    for cname, disclosure in [
        ("crema_d_cached_sample", "Real Human Acted English (underpowered n=8 in 5C, 2 speakers — NOT generalizable)"),
        ("sinhala_single_speaker_jithara", "Single Human Sinhala Speaker SIN_01 (n=499 — 1 speaker only, NOT cross-speaker validated)"),
        ("sinhala_edge_tts_multispeaker", "Synthetic Microsoft Edge Neural TTS + DSP gain/tremor (n=540 — NOT genuine human speech)"),
    ]:
        cmask = corp_arr == cname
        Xc = np.hstack([X198_ext[cmask], Xw_ext[cmask]])
        Xc6 = np.hstack([X198_ext[cmask], Xw_ext_6l[cmask]])
        yc = y_ext[cmask]
        sc = spk_ext[cmask]
        p_zs = v32.apply_temperature(mdl_12m.predict_proba(Xc), t_12m)
        p_zs6 = v32.apply_temperature(mdl_6l.predict_proba(Xc6), t_6l)
        b_zs = v32.evaluate_full_bundle(yc, p_zs, CLASSES_5, speakers=sc, thresholds=[0.0, 0.45, 0.50])
        b_zs6 = v32.evaluate_full_bundle(yc, p_zs6, CLASSES_5, speakers=sc, thresholds=[0.0, 0.45, 0.50])
        c_mean = np.mean(Xw_ext[cmask], axis=0)
        c6_mean = np.mean(Xw_ext_6l[cmask], axis=0)
        cos_rav = float(np.dot(w2v_rav_mean, c_mean) / max(float(np.linalg.norm(w2v_rav_mean) * np.linalg.norm(c_mean)), 1e-12))
        cos_rav_6l = float(np.dot(w2v_rav_6l_mean, c6_mean) / max(float(np.linalg.norm(w2v_rav_6l_mean) * np.linalg.norm(c6_mean)), 1e-12))

        # Acoustic domain stats (F0, spectral tilt, pause ratio, voiced duration)
        ext_audit[cname] = {
            "provenance_disclosure": disclosure,
            "samples": int(np.sum(cmask)),
            "unique_speakers_or_voices": sorted(set(sc.tolist())),
            "zero_shot_v3_3_int8_6l_acc": b_zs6["accepted_only"]["accuracy"],
            "zero_shot_v3_3_int8_6l_mf1": b_zs6["accepted_only"]["macro_f1"],
            "zero_shot_v3_3_int8_6l_ece": b_zs6["accepted_only"]["calibration"]["ece_10bin"],
            "w2v_6l_centroid_cosine_to_ravdess": round(cos_rav_6l, 5),
            "zero_shot_v3_3_12l_agc_acc": b_zs["accepted_only"]["accuracy"],
            "zero_shot_v3_3_12l_agc_mf1": b_zs["accepted_only"]["macro_f1"],
            "w2v_12l_centroid_cosine_to_ravdess": round(cos_rav, 5),
            "acoustic_profile": {
                "mean_f0_hz": round(float(np.mean(X198_ext[cmask, 152])), 1),
                "mean_pause_ratio": round(float(np.mean(X198_ext[cmask, 177])), 3),
                "mean_spectral_tilt": round(float(np.mean(X198_ext[cmask, 187])), 3),
                "mean_shimmer_db": round(float(np.mean(X198_ext[cmask, 183])), 3),
            },
        }

    cpu_bench = []
    for mk in (
        "Prod_Legacy",
        "V3_1_Pilot_Quarantined",
        "V3_3_Fast_Acoustic_5C",
        "Exp5_FP32_12L",
        "V3_3_INT8_12L_Masked",
        "V3_3_INT8_6L_Pruned",
    ):
        sub = subprocess.run(
            [sys.executable, str(Path(__file__).resolve()), "--worker-cpu-bench", mk],
            capture_output=True,
            text=True,
            check=True,
        )
        for line in sub.stdout.splitlines():
            if line.startswith("CPU_WORKER_JSON:"):
                parsed = json.loads(line.split("CPU_WORKER_JSON:", 1)[1])
                cpu_bench.append(parsed)
                print(
                    f"  [CPU] {mk}: load={parsed['load_time_ms']}ms, "
                    f"median={parsed['median_e2e_ms']}ms, p95={parsed['p95_e2e_ms']}ms, "
                    f"peak_rss={parsed['peak_rss_mb']}MB",
                    flush=True,
                )

    print("[7/7] Generating Charts & Final Verifiable Metrics JSON...", flush=True)
    # Confusion matrices: V3.2 Exp5 vs V3.3 Fast 5C vs V3.3 INT8 6L vs V3.3 INT8 12L Masked
    cm_panels = [
        ("V3.2 Exp5 FP32 (69.1% / SAD 38.5%)", gkf_models["M0_Exp5_V3_2_FP32"]["temp_scaled"]["accepted_only"]["confusion_matrix"]),
        ("V3.3 Fast Acoustic 5C (~45ms)", gkf_models["M1_V3_3_Fast_Acoustic_5C"]["temp_scaled"]["accepted_only"]["confusion_matrix"]),
        ("V3.3 INT8 6L Pruned", gkf_models["M3_V3_3_INT8_6L_Pruned"]["temp_scaled"]["accepted_only"]["confusion_matrix"]),
        (f"V3.3 INT8 {best_w2v_key.split('_')[4]} Masked", gkf_models[best_w2v_key]["temp_scaled"]["accepted_only"]["confusion_matrix"]),
    ]
    generate_v33_charts(cm_panels, summary_rows, stress_results, cpu_bench)

    hashes_after = {str(p.relative_to(REPO_ROOT)).replace("\\", "/"): v32.sha256_file(p) for p in v32.PROTECTED_ARTIFACTS}
    all_unchanged = all(hashes_before[k] == hashes_after[k] for k in hashes_before)

    final_metrics = {
        "metadata": {
            "phase": "CAREVORA Phase V3.3 Voice Recognition Improvement & Reliability Enhancement",
            "seed": 42,
            "default_voice_pipeline": audio_analyzer.DEFAULT_VOICE_PIPELINE,
            "pilot_enabled": pilot_cfg.get("pilot_enabled"),
            "protected_artifacts_sha256_unchanged": all_unchanged,
            "protected_sha256_hashes": hashes_after,
            "hardware_software_environment": {
                "os": platform.platform(),
                "processor": platform.processor(),
                "logical_cpu_cores": os.cpu_count(),
                "python_version": sys.version.split()[0],
                "torch_version": __import__("torch").__version__,
                "transformers_version": __import__("transformers").__version__,
                "sklearn_version": __import__("sklearn").__version__,
                "cuda_available": False,
                "quantization_backend": __import__("torch").backends.quantized.engine,
            },
        },
        "sad_vs_neu_root_cause_diagnostic": sad_neu_diag,
        "groupkfold_24speaker_comparisons": gkf_models,
        "paired_speaker_significance": {
            "M3_INT8_6L_Pruned_vs_Exp5_V3_2": paired_m3_vs_m0,
            "M1_Fast_Acoustic_5C_vs_Exp5_V3_2": paired_m1_vs_m0,
            "M5_INT8_12L_Masked_vs_Exp5_V3_2": paired_m5_vs_m0,
            "M6_INT8_Multi9_12_Masked_vs_Exp5_V3_2": paired_m6_vs_m0,
        },
        "acoustic_stress_and_safety_actors_21_24": {
            "stress_conditions": stress_results,
            "negative_safety_suite_60clips": prod_stress_json["negative_safety_suite"],
        },
        "sinhala_and_external_feasibility_audit": {
            "real_sinhala_elderly_human_clips": 0,
            "corpora": ext_audit,
        },
        "cpu_performance_benchmark": cpu_bench,
    }

    txt = json.dumps(final_metrics, indent=2)
    (CURRENT_DIR / "phase_v3_3_metrics.json").write_text(txt, encoding="utf-8")
    (REPO_ROOT / "phase_v3_3_metrics.json").write_text(txt, encoding="utf-8")
    print(f"COMPLETE! Protected SHA-256 unchanged = {all_unchanged}", flush=True)


if __name__ == "__main__":
    main()
