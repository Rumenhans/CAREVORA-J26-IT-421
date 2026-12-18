"""
CAREVORA Phase V4.1 — Controlled Multi-Architecture Speaker-Disjoint Evaluation,
SAD-vs-NEU & Sinhala Acoustic Investigation, Synthetic Quiet/RIR Ablation & Latency Benchmarks
==============================================================================================
Strictly isolated inside `carevora-ai-service/experimental_phase_v4_1/`.
Zero modifications to production or V3.9 files. Zero large model downloads.
"""

from __future__ import annotations

import csv
import ctypes
import ctypes.wintypes as wt
import hashlib
import json
import os
import platform
import subprocess
import sys
import time
import warnings
from pathlib import Path
from typing import Any, Dict, List, Tuple

warnings.filterwarnings("ignore")

os.environ["OPENBLAS_NUM_THREADS"] = "1"
os.environ["MKL_NUM_THREADS"] = "1"
os.environ["OMP_NUM_THREADS"] = "1"
os.environ["HF_HUB_OFFLINE"] = "1"

import joblib
import numpy as np
import psutil
from scipy.stats import ks_2samp
from sklearn.compose import ColumnTransformer
from sklearn.decomposition import PCA
from sklearn.ensemble import HistGradientBoostingClassifier, VotingClassifier
from sklearn.linear_model import LogisticRegression
from sklearn.metrics import (
    accuracy_score,
    balanced_accuracy_score,
    confusion_matrix,
    f1_score,
    precision_recall_fscore_support,
)
from sklearn.model_selection import GroupKFold
from sklearn.pipeline import Pipeline
from sklearn.preprocessing import StandardScaler
from sklearn.svm import SVC

SCRIPTS_DIR = Path(__file__).resolve().parent
V41_DIR = SCRIPTS_DIR.parent
AI_DIR = V41_DIR.parent
V33_DIR = AI_DIR / "experimental_phase_v3_3"
V34_DIR = AI_DIR / "experimental_phase_v3_4"
V35_DIR = AI_DIR / "experimental_phase_v3_5"
V37_DIR = AI_DIR / "experimental_phase_v3_7"
V39_DIR = AI_DIR / "experimental_phase_v3_9"

ARTIFACTS_DIR = V41_DIR / "artifacts"
CACHE_DIR = V41_DIR / "cache"
OUTPUTS_DIR = V41_DIR / "outputs"
for d in (ARTIFACTS_DIR, CACHE_DIR, OUTPUTS_DIR):
    d.mkdir(parents=True, exist_ok=True)

for p in (str(V41_DIR), str(V39_DIR), str(V37_DIR), str(V33_DIR)):
    if p not in sys.path:
        sys.path.insert(0, p)

from engine.ood_and_calibration_v4_1 import (
    CLASSES_5,
    PCAMahalanobisOODDetector,
    apply_temperature,
    fit_temperature_val_only,
)
from engine.sinhala_acoustic_features_v4_1 import (
    EXTRA_18_FEATURE_NAMES,
    extract_features_216_and_qc,
    extract_frame_sequence_44,
)
from framework.metrics_and_calibration import (
    compute_calibration_metrics,
    speaker_clustered_bootstrap_ci,
)
from phase_v3_9_fast_voice_engine import (
    decode_wav_bytes_fast,
    prepare_reference_16k_audio,
)


def _mem_mb() -> Dict[str, float]:
    proc = psutil.Process(os.getpid())
    mi = proc.memory_info()
    peak_rss = mi.rss
    if os.name == "nt":
        k32 = ctypes.windll.kernel32
        psapi = ctypes.windll.psapi
        k32.GetCurrentProcess.restype = wt.HANDLE

        class PMC(ctypes.Structure):
            _fields_ = [
                ("cb", wt.DWORD), ("PageFaultCount", wt.DWORD),
                ("PeakWorkingSetSize", ctypes.c_size_t), ("WorkingSetSize", ctypes.c_size_t),
                ("QuotaPeakPagedPoolUsage", ctypes.c_size_t), ("QuotaPagedPoolUsage", ctypes.c_size_t),
                ("QuotaPeakNonPagedPoolUsage", ctypes.c_size_t), ("QuotaNonPagedPoolUsage", ctypes.c_size_t),
                ("PagefileUsage", ctypes.c_size_t), ("PeakPagefileUsage", ctypes.c_size_t),
            ]

        psapi.GetProcessMemoryInfo.argtypes = [wt.HANDLE, ctypes.POINTER(PMC), wt.DWORD]
        psapi.GetProcessMemoryInfo.restype = wt.BOOL
        p = PMC()
        p.cb = ctypes.sizeof(PMC)
        if psapi.GetProcessMemoryInfo(k32.GetCurrentProcess(), ctypes.byref(p), p.cb):
            peak_rss = p.PeakWorkingSetSize
    return {
        "rss_mb": round(mi.rss / 1048576.0, 2),
        "peak_rss_mb": round(peak_rss / 1048576.0, 2),
    }


def build_v41_lightweight_216_model() -> VotingClassifier:
    """Fast CPU-only 216-dim acoustic/formant/temporal/voice-quality classifier."""
    sad_neu_cols = list(range(177, 216)) + list(range(152, 177))
    svm = Pipeline([
        ("sc", StandardScaler()),
        ("pca", PCA(n_components=104, random_state=42)),
        ("clf", SVC(C=2.5, kernel="rbf", class_weight="balanced", probability=True, random_state=42)),
    ])
    lr = Pipeline([
        ("sc", StandardScaler()),
        ("pca", PCA(n_components=120, random_state=42)),
        ("clf", LogisticRegression(C=0.35, max_iter=1500, class_weight="balanced", random_state=42)),
    ])
    hgb = Pipeline([
        ("ct", ColumnTransformer([("s", StandardScaler(), sad_neu_cols)])),
        ("clf", HistGradientBoostingClassifier(
            max_iter=180, max_depth=4, learning_rate=0.06, min_samples_leaf=14,
            l2_regularization=1.5, class_weight="balanced", random_state=42
        )),
    ])
    return VotingClassifier(
        estimators=[("svm_216", svm), ("lr_216", lr), ("hgb_prosody_formant", hgb)],
        voting="soft",
        weights=[1.5, 1.0, 1.0],
    )


def build_v41_enhanced_fusion_216_ssl() -> VotingClassifier:
    """Fuses 216-dim Sinhala/SAD-NEU acoustic+formant+temporal cues with 1536-dim 6L ONNX INT8 SSL."""
    ac_idx = list(range(0, 216))
    w2v_idx = list(range(216, 216 + 1536))
    sad_idx = list(range(177, 216)) + list(range(152, 177))

    ac_svm = Pipeline([
        ("ct", ColumnTransformer([("a", Pipeline([("sc", StandardScaler()), ("pca", PCA(n_components=104, random_state=42))]), ac_idx)])),
        ("clf", SVC(C=2.5, kernel="rbf", class_weight="balanced", probability=True, random_state=42)),
    ])
    sad_hgb = Pipeline([
        ("ct", ColumnTransformer([("s", StandardScaler(), sad_idx)])),
        ("clf", HistGradientBoostingClassifier(
            max_iter=160, max_depth=4, learning_rate=0.06, min_samples_leaf=14,
            l2_regularization=1.5, class_weight="balanced", random_state=42
        )),
    ])
    w2v_svm = Pipeline([
        ("ct", ColumnTransformer([("w", Pipeline([("sc", StandardScaler()), ("pca", PCA(n_components=128, random_state=42))]), w2v_idx)])),
        ("clf", SVC(C=3.0, kernel="rbf", class_weight="balanced", probability=True, random_state=42)),
    ])
    joint_svm = Pipeline([
        ("ct", ColumnTransformer([
            ("a", Pipeline([("sc", StandardScaler()), ("pca", PCA(n_components=72, random_state=42))]), ac_idx),
            ("w", Pipeline([("sc", StandardScaler()), ("pca", PCA(n_components=112, random_state=42))]), w2v_idx),
        ])),
        ("clf", SVC(C=2.5, kernel="rbf", class_weight="balanced", probability=True, random_state=42)),
    ])
    return VotingClassifier(
        estimators=[
            ("ac_svm_216", ac_svm),
            ("sad_formant_hgb", sad_hgb),
            ("w2v_svm", w2v_svm),
            ("joint_216_w2v_svm", joint_svm),
        ],
        voting="soft",
        weights=[0.95, 0.75, 1.4, 1.65],
    )


def _extract_or_load_v41_features() -> Dict[str, Any]:
    cache_file = CACHE_DIR / "v4_1_ravdess_and_ood_features.npz"
    if cache_file.is_file():
        return dict(np.load(cache_file, allow_pickle=True))

    print("[V4.1] Extracting 216-dim acoustic+formant+temporal features & (200, 44) CNN-BiLSTM sequences for RAVDESS (n=1,056)...", flush=True)
    # Match exact clip ordering from V3.5 ONNX embeddings cache!
    z35 = np.load(V35_DIR / "cache" / "ravdess_onnx_int8_6l_embeddings.npz", allow_pickle=True)
    y_ref = z35["y"]
    spk_ref = z35["speakers"]
    X_w2v_rav = z35["X_w2v_6L_onnx_int8"].astype(np.float32)

    sys.path.insert(0, str(AI_DIR / "experimental_voice_pipeline"))
    import dataset_protocol as dp

    rav_5c = [r for r in dp.load_ravdess_clean_records() if r["label_5c"] is not None]
    assert len(rav_5c) == len(y_ref) == 1056

    X_216_rav = np.zeros((len(rav_5c), 216), dtype=np.float32)
    X_seq_rav = np.zeros((len(rav_5c), 200, 44), dtype=np.float32)
    len_seq_rav = np.zeros(len(rav_5c), dtype=np.int64)
    file_shas = []

    for i, rec in enumerate(rav_5c):
        assert rec["label_5c"] == y_ref[i] and rec["speaker_id"] == spk_ref[i]
        raw_b = Path(rec["full_path"]).read_bytes()
        file_shas.append(hashlib.sha256(raw_b).hexdigest())
        s, sr = decode_wav_bytes_fast(raw_b)
        y16, prep = prepare_reference_16k_audio(s, sr)
        f216, _ = extract_features_216_and_qc(y16, prep)
        X_216_rav[i] = f216.astype(np.float32) if f216 is not None else np.zeros(216, dtype=np.float32)
        seq, slen = extract_frame_sequence_44(y16, max_frames=200)
        X_seq_rav[i] = seq
        len_seq_rav[i] = slen

    # Extract 216D + ONNX INT8 embeddings for 100 Sinhala 1-Spk, 100 Sinhala Synth TTS, and 20 pure tonal OOD signals
    print("[V4.1] Extracting 216D + ONNX INT8 embeddings for OOD evaluation (Sinhala 1-Spk n=100, Synth TTS n=100, Tones n=20)...", flush=True)
    import onnxruntime as ort

    onnx_path = V39_DIR / "artifacts" / "m3_w2v_6l_int8_opt.onnx"
    so = ort.SessionOptions()
    so.intra_op_num_threads = 6
    so.inter_op_num_threads = 1
    so.graph_optimization_level = ort.GraphOptimizationLevel.ORT_DISABLE_ALL
    sess = ort.InferenceSession(str(onnx_path), sess_options=so, providers=["CPUExecutionProvider"])

    def _embed_wav_list(paths: List[Path]) -> Tuple[np.ndarray, np.ndarray]:
        f_mat = np.zeros((len(paths), 216), dtype=np.float32)
        w_mat = np.zeros((len(paths), 1536), dtype=np.float32)
        for idx, fp in enumerate(paths):
            s, sr = decode_wav_bytes_fast(fp.read_bytes())
            y16, prep = prepare_reference_16k_audio(s, sr)
            f216, _ = extract_features_216_and_qc(y16, prep)
            if f216 is not None:
                f_mat[idx] = f216.astype(np.float32)
            h = sess.run(["last_hidden_state"], {"input_values": y16.astype(np.float32)[None, :]})[0][0]
            w_mat[idx] = np.concatenate([h.mean(axis=0), h.std(axis=0)]).astype(np.float32)
        return f_mat, w_mat

    sin1_all = []
    with open(AI_DIR / "data" / "sinhala_emotional" / "sinhala_manifest.csv", encoding="utf-8") as fh:
        for row in csv.DictReader(fh):
            p = AI_DIR / row["rel_path"]
            if p.is_file():
                sin1_all.append(p)
    sin1_sample = sin1_all[:: max(1, len(sin1_all) // 100)][:100]
    X_216_sin1, X_w2v_sin1 = _embed_wav_list(sin1_sample)

    sintts_all = []
    with open(AI_DIR / "data" / "sinhala_multispeaker" / "sinhala_multispeaker_manifest.csv", encoding="utf-8") as fh:
        for row in csv.DictReader(fh):
            p = AI_DIR / row["rel_path"]
            if p.is_file():
                sintts_all.append(p)
    sintts_sample = sintts_all[:: max(1, len(sintts_all) // 100)][:100]
    X_216_tts, X_w2v_tts = _embed_wav_list(sintts_sample)

    # 20 non-speech tonal OOD waves (pure harmonic chords / beeps — passes speech-flatness check, must trigger OOD!)
    rng = np.random.default_rng(42)
    X_216_tone = np.zeros((20, 216), dtype=np.float32)
    X_w2v_tone = np.zeros((20, 1536), dtype=np.float32)
    t_arr = np.arange(32000, dtype=np.float64) / 16000.0
    for idx in range(20):
        f_base = 160.0 + idx * 14.0
        w_sig = 0.06 * np.sin(2.0 * np.pi * f_base * t_arr) + 0.03 * np.sin(2.0 * np.pi * (2.5 * f_base) * t_arr) + 0.002 * rng.normal(size=t_arr.size)
        y16, prep = prepare_reference_16k_audio(w_sig, 16000)
        f216, _ = extract_features_216_and_qc(y16, prep)
        if f216 is not None:
            X_216_tone[idx] = f216.astype(np.float32)
        h = sess.run(["last_hidden_state"], {"input_values": y16.astype(np.float32)[None, :]})[0][0]
        X_w2v_tone[idx] = np.concatenate([h.mean(axis=0), h.std(axis=0)]).astype(np.float32)

    data_dict = {
        "X_216_rav": X_216_rav,
        "X_w2v_rav": X_w2v_rav,
        "X_seq_rav": X_seq_rav,
        "len_seq_rav": len_seq_rav,
        "y_rav": y_ref,
        "spk_rav": spk_ref,
        "sha_rav": np.asarray(file_shas),
        "X_216_sin1": X_216_sin1,
        "X_w2v_sin1": X_w2v_sin1,
        "X_216_tts": X_216_tts,
        "X_w2v_tts": X_w2v_tts,
        "X_216_tone": X_216_tone,
        "X_w2v_tone": X_w2v_tone,
    }
    np.savez_compressed(cache_file, **data_dict)
    return data_dict


def _cohens_d(a: np.ndarray, b: np.ndarray) -> float:
    va, vb = float(np.var(a, ddof=1)), float(np.var(b, ddof=1))
    pooled = np.sqrt(max(((len(a) - 1) * va + (len(b) - 1) * vb) / max(len(a) + len(b) - 2, 1), 1e-12))
    return round(float((np.mean(b) - np.mean(a)) / pooled), 4)


def analyze_new_18_features_and_sad_neu(data: Dict[str, Any]) -> Dict[str, Any]:
    X_rav = data["X_216_rav"]
    y_rav = data["y_rav"]
    X_sin1 = data["X_216_sin1"]
    X_tts = data["X_216_tts"]

    sad_mask = y_rav == "SAD"
    neu_mask = y_rav == "NEU"

    sad_vs_neu = {}
    sin1_vs_rav = {}
    tts_vs_rav = {}
    for offset, name in enumerate(EXTRA_18_FEATURE_NAMES):
        col = 198 + offset
        s_vals = X_rav[sad_mask, col]
        n_vals = X_rav[neu_mask, col]
        all_rav = X_rav[:, col]
        s1_vals = X_sin1[:, col]
        tt_vals = X_tts[:, col]
        sad_vs_neu[name] = {
            "sad_median": round(float(np.median(s_vals)), 4),
            "neu_median": round(float(np.median(n_vals)), 4),
            "cohens_d_sad_vs_neu": _cohens_d(n_vals, s_vals),
            "ks_stat": round(float(ks_2samp(n_vals, s_vals).statistic), 4),
        }
        sin1_vs_rav[name] = {
            "rav_median": round(float(np.median(all_rav)), 4),
            "sin1_median": round(float(np.median(s1_vals)), 4),
            "cohens_d": _cohens_d(all_rav, s1_vals),
        }
        tts_vs_rav[name] = {
            "rav_median": round(float(np.median(all_rav)), 4),
            "tts_median": round(float(np.median(tt_vals)), 4),
            "cohens_d": _cohens_d(all_rav, tt_vals),
        }

    return {
        "sad_vs_neu_separability_18_new_features": sad_vs_neu,
        "sinhala_1spk_vs_ravdess_18_new_features": sin1_vs_rav,
        "sinhala_tts_vs_ravdess_18_new_features": tts_vs_rav,
    }


def _evaluate_15_metrics(
    y_true: np.ndarray,
    probs: np.ndarray,
    speakers: np.ndarray,
    pred_labels_gated: np.ndarray | None = None,
) -> Dict[str, Any]:
    n_total = len(y_true)
    cal = compute_calibration_metrics(y_true.tolist(), probs, CLASSES_5)
    forced_preds = np.asarray([CLASSES_5[i] for i in np.argmax(probs, axis=1)])

    if pred_labels_gated is None:
        pred_labels_gated = forced_preds

    ood_mask = pred_labels_gated == "OUT_OF_DOMAIN"
    unc_mask = pred_labels_gated == "UNCERTAIN"
    acc_mask = (~ood_mask) & (~unc_mask)

    n_acc = int(np.sum(acc_mask))
    n_unc = int(np.sum(unc_mask))
    n_ood = int(np.sum(ood_mask))

    y_acc = y_true[acc_mask]
    p_acc = pred_labels_gated[acc_mask]
    s_acc = speakers[acc_mask]

    acc_accepted = round(float(accuracy_score(y_acc, p_acc)), 4) if n_acc else 0.0
    all_sub_exact = round(float(np.mean(pred_labels_gated == y_true)), 4)
    mf1_acc = round(float(f1_score(y_acc, p_acc, labels=list(CLASSES_5), average="macro", zero_division=0)), 4) if n_acc else 0.0
    uar_acc = round(float(balanced_accuracy_score(y_acc, p_acc)), 4) if n_acc else 0.0

    prec, rec, f1v, sup = precision_recall_fscore_support(
        y_acc, p_acc, labels=list(CLASSES_5), zero_division=0
    )
    per_class = {
        CLASSES_5[i]: {
            "precision": round(float(prec[i]), 4),
            "recall": round(float(rec[i]), 4),
            "f1": round(float(f1v[i]), 4),
            "support_accepted": int(sup[i]),
            "abstained_uncertain": int(np.sum((y_true == CLASSES_5[i]) & unc_mask)),
            "rejected_ood": int(np.sum((y_true == CLASSES_5[i]) & ood_mask)),
        }
        for i in range(5)
    }
    cm_5x5 = confusion_matrix(y_acc, p_acc, labels=list(CLASSES_5)).tolist()
    cm_5x7 = []
    for ct in CLASSES_5:
        mt = y_true == ct
        cm_5x7.append([
            int(np.sum(mt & (pred_labels_gated == cp)))
            for cp in list(CLASSES_5) + ["UNCERTAIN", "OUT_OF_DOMAIN"]
        ])

    ci95 = speaker_clustered_bootstrap_ci(
        y_acc.tolist(), p_acc.tolist(), s_acc.tolist(), classes=CLASSES_5, n_boot=2000, seed=42
    )
    wrong_accepted = int(np.sum(y_acc != p_acc))

    return {
        "n_submitted": n_total,
        "n_accepted": n_acc,
        "n_uncertain": n_unc,
        "n_out_of_domain": n_ood,
        "coverage_pct": round(100.0 * n_acc / float(n_total), 2),
        "uncertain_rate_pct": round(100.0 * n_unc / float(n_total), 2),
        "ood_rejection_rate_pct": round(100.0 * n_ood / float(n_total), 2),
        "accepted_accuracy": acc_accepted,
        "all_submitted_exact_accuracy": all_sub_exact,
        "wrong_forced_predictions_count": wrong_accepted,
        "wrong_forced_predictions_pct_of_all": round(100.0 * wrong_accepted / float(n_total), 2),
        "macro_f1": mf1_acc,
        "uar": uar_acc,
        "speaker_clustered_ci95": ci95,
        "per_class": per_class,
        "confusion_matrix_5x5_accepted": cm_5x5,
        "confusion_matrix_5x7_all_submitted": cm_5x7,
        "ece_10bin": cal["ece_10bin"],
        "mce_10bin": cal["mce_10bin"],
        "brier": cal["brier_multiclass"],
        "nll": cal["nll_logloss"],
        "mean_confidence": cal["mean_confidence"],
    }


def run_multi_architecture_gkf24(data: Dict[str, Any]) -> Tuple[Dict[str, Any], Dict[str, Any]]:
    import run_phase_v3_3_experiments as v33
    from engine.compact_cnn_bilstm_v4_1 import train_and_predict_cnn_bilstm

    X_216 = data["X_216_rav"]
    X_198 = X_216[:, :198]
    X_w2v = data["X_w2v_rav"]
    X_seq = data["X_seq_rav"]
    len_seq = data["len_seq_rav"]
    y = data["y_rav"]
    spks = data["spk_rav"]
    shas = data["sha_rav"]

    X_m3_198 = np.hstack([X_198, X_w2v]).astype(np.float32)
    X_m3_216 = np.hstack([X_216, X_w2v]).astype(np.float32)

    X_ood_sin1 = np.hstack([data["X_216_sin1"], data["X_w2v_sin1"]]).astype(np.float32)
    X_ood_tts = np.hstack([data["X_216_tts"], data["X_w2v_tts"]]).astype(np.float32)
    X_ood_tone = np.hstack([data["X_216_tone"], data["X_w2v_tone"]]).astype(np.float32)

    c2i = {c: i for i, c in enumerate(CLASSES_5)}
    y_idx = np.asarray([c2i[v] for v in y], dtype=np.int64)

    gkf = GroupKFold(n_splits=6)
    n = len(y)

    oof_a1_cal = np.zeros((n, 5), dtype=np.float64)
    oof_a2_cal = np.zeros((n, 5), dtype=np.float64)
    oof_a3_cal = np.zeros((n, 5), dtype=np.float64)
    oof_a4_cal = np.zeros((n, 5), dtype=np.float64)
    oof_a5_cal = np.zeros((n, 5), dtype=np.float64)
    oof_a5_gated = np.empty(n, dtype=object)

    ood_sin1_rates, ood_tts_rates, ood_tone_rates = [], [], []
    fold_configs = []

    cand_grid = [(0.45, 0.08), (0.50, 0.12), (0.52, 0.12), (0.55, 0.15)]
    weight_grid = [(1.0, 0.0), (0.90, 0.10), (0.85, 0.15), (0.80, 0.20)]

    for fold_idx, (tr, te) in enumerate(gkf.split(X_m3_216, y, groups=spks)):
        # Hard speaker AND duplicate SHA-256 disjointness assertions
        assert len(set(spks[tr].tolist()) & set(spks[te].tolist())) == 0, "Speaker overlap!"
        assert len(set(shas[tr].tolist()) & set(shas[te].tolist())) == 0, "Duplicate SHA across splits!"
        print(f"  [GKF-24 Fold {fold_idx+1}/6] train={len(tr)} (20 spk), test={len(te)} (4 unseen spk)...", flush=True)

        # Inner 4-fold speaker-disjoint validation for ALL calibration, ensemble weights, OOD bounds & thresholds
        inner_gkf = GroupKFold(n_splits=4)
        in_a1 = np.zeros((len(tr), 5), dtype=np.float64)
        in_a2 = np.zeros((len(tr), 5), dtype=np.float64)
        in_a4 = np.zeros((len(tr), 5), dtype=np.float64)
        val_mahal_list, val_recon_list = [], []

        for itr, iva in inner_gkf.split(X_m3_216[tr], y[tr], groups=spks[tr]):
            m1_v39 = v33.build_v33_enhanced_fusion()
            m1_v39.fit(X_m3_198[tr][itr], y[tr][itr])
            in_a1[iva] = m1_v39.predict_proba(X_m3_198[tr][iva])

            m2_i = build_v41_lightweight_216_model()
            m2_i.fit(X_216[tr][itr], y[tr][itr])
            in_a2[iva] = m2_i.predict_proba(X_216[tr][iva])

            m4_i = build_v41_enhanced_fusion_216_ssl()
            m4_i.fit(X_m3_216[tr][itr], y[tr][itr])
            in_a4[iva] = m4_i.predict_proba(X_m3_216[tr][iva])

            # Inner-fold unseen-speaker OOD scores (zero test leakage!)
            ood_i = PCAMahalanobisOODDetector(n_components=32, reg_eps=0.05).fit_train_only(X_m3_216[tr][itr])
            dm, dr = ood_i.score_batch(X_m3_216[tr][iva])
            val_mahal_list.append(dm)
            val_recon_list.append(dr)

        val_mahal_all = np.concatenate(val_mahal_list)
        val_recon_all = np.concatenate(val_recon_list)
        ood_m_thresh = round(float(np.percentile(val_mahal_all, 99.0) * 1.10), 4)
        ood_r_thresh = round(float(np.percentile(val_recon_all, 99.0) * 1.10), 4)

        # Arch 3 (Compact 1D-CNN + BiLSTM) inner single val split for temperature (keeps runtime fast)
        itr_cnn, iva_cnn = next(inner_gkf.split(X_seq[tr], y[tr], groups=spks[tr]))
        p_cnn_val, _ = train_and_predict_cnn_bilstm(
            X_seq[tr][itr_cnn], len_seq[tr][itr_cnn], y_idx[tr][itr_cnn],
            X_seq[tr][iva_cnn], len_seq[tr][iva_cnn],
            epochs=22, seed=42 + fold_idx,
        )
        t_a3 = fit_temperature_val_only(p_cnn_val, y[tr][iva_cnn].tolist(), CLASSES_5)
        p_cnn_te, _ = train_and_predict_cnn_bilstm(
            X_seq[tr], len_seq[tr], y_idx[tr],
            X_seq[te], len_seq[te],
            epochs=24, seed=42 + fold_idx,
        )
        oof_a3_cal[te] = apply_temperature(p_cnn_te, t_a3)

        # Fit outer-fold models on full outer train fold
        t_a1 = fit_temperature_val_only(in_a1, y[tr].tolist(), CLASSES_5)
        mdl_a1 = v33.build_v33_enhanced_fusion().fit(X_m3_198[tr], y[tr])
        oof_a1_cal[te] = apply_temperature(mdl_a1.predict_proba(X_m3_198[te]), t_a1)

        t_a2 = fit_temperature_val_only(in_a2, y[tr].tolist(), CLASSES_5)
        mdl_a2 = build_v41_lightweight_216_model().fit(X_216[tr], y[tr])
        p_a2_te_raw = mdl_a2.predict_proba(X_216[te])
        oof_a2_cal[te] = apply_temperature(p_a2_te_raw, t_a2)

        t_a4 = fit_temperature_val_only(in_a4, y[tr].tolist(), CLASSES_5)
        mdl_a4 = build_v41_enhanced_fusion_216_ssl().fit(X_m3_216[tr], y[tr])
        p_a4_te_raw = mdl_a4.predict_proba(X_m3_216[te])
        oof_a4_cal[te] = apply_temperature(p_a4_te_raw, t_a4)

        # Select Arch 5 ensemble weight strictly on inner-val NLL / Macro-F1
        best_w = (0.90, 0.10)
        best_ens_nll = float("inf")
        for wf, wa in weight_grid:
            p_in = wf * in_a4 + wa * in_a2
            t_in = fit_temperature_val_only(p_in, y[tr].tolist(), CLASSES_5)
            p_in_c = apply_temperature(p_in, t_in)
            nll_v = compute_calibration_metrics(y[tr].tolist(), p_in_c, CLASSES_5)["nll_logloss"]
            if nll_v < best_ens_nll:
                best_ens_nll = nll_v
                best_w = (wf, wa)

        p_in_ens = best_w[0] * in_a4 + best_w[1] * in_a2
        t_a5 = fit_temperature_val_only(p_in_ens, y[tr].tolist(), CLASSES_5)
        p_in_ens_cal = apply_temperature(p_in_ens, t_a5)

        # Select (min_conf, min_margin) strictly on inner-val calibrated predictions
        best_pair = (0.50, 0.12)
        best_util = -1.0
        ord_in = np.argsort(p_in_ens_cal, axis=1)[:, ::-1]
        c_in = p_in_ens_cal[np.arange(len(tr)), ord_in[:, 0]]
        m_in = c_in - p_in_ens_cal[np.arange(len(tr)), ord_in[:, 1]]
        pred_in = np.asarray([CLASSES_5[i] for i in ord_in[:, 0]])
        for mc, mm in cand_grid:
            mk = (c_in >= mc) & (m_in >= mm)
            cov = float(np.mean(mk))
            if cov < 0.78:
                continue
            mf1_v = float(f1_score(y[tr][mk], pred_in[mk], labels=list(CLASSES_5), average="macro", zero_division=0))
            sad_m = (y[tr] == "SAD") & mk
            sad_r = float(np.mean(pred_in[sad_m] == "SAD")) if np.any(sad_m) else 0.0
            if sad_r < 0.65:
                continue
            if mf1_v + 0.10 * cov > best_util:
                best_util = mf1_v + 0.10 * cov
                best_pair = (mc, mm)

        # Fit OOD detector strictly on outer train fold & apply inner-val thresholds
        ood_fold = PCAMahalanobisOODDetector(n_components=32, reg_eps=0.05).fit_train_only(X_m3_216[tr])
        ood_fold.mahal_threshold = ood_m_thresh
        ood_fold.recon_threshold = ood_r_thresh

        # Evaluate cross-domain OOD detection rates
        ood_sin1_rates.append(float(np.mean(ood_fold.is_ood_batch(X_ood_sin1)[0])))
        ood_tts_rates.append(float(np.mean(ood_fold.is_ood_batch(X_ood_tts)[0])))
        ood_tone_rates.append(float(np.mean(ood_fold.is_ood_batch(X_ood_tone)[0])))

        # Evaluate Arch 5 on unseen outer test speakers
        p_te_ens_cal = apply_temperature(best_w[0] * p_a4_te_raw + best_w[1] * p_a2_te_raw, t_a5)
        oof_a5_cal[te] = p_te_ens_cal
        is_ood_te, _, _ = ood_fold.is_ood_batch(X_m3_216[te])
        ord_te = np.argsort(p_te_ens_cal, axis=1)[:, ::-1]
        c_te = p_te_ens_cal[np.arange(len(te)), ord_te[:, 0]]
        m_te = c_te - p_te_ens_cal[np.arange(len(te)), ord_te[:, 1]]
        for loc_i, glob_i in enumerate(te):
            if is_ood_te[loc_i]:
                oof_a5_gated[glob_i] = "OUT_OF_DOMAIN"
            elif c_te[loc_i] < best_pair[0] or m_te[loc_i] < best_pair[1]:
                oof_a5_gated[glob_i] = "UNCERTAIN"
            else:
                oof_a5_gated[glob_i] = CLASSES_5[int(ord_te[loc_i, 0])]

        fold_configs.append({
            "fold": fold_idx,
            "ensemble_weights": list(best_w),
            "val_temp": t_a5,
            "min_conf": best_pair[0],
            "min_margin": best_pair[1],
            "ood_mahal_thresh": ood_m_thresh,
            "ood_recon_thresh": ood_r_thresh,
        })

    models_eval = {
        "Arch_1_V3_9_M3_Baseline_198D": _evaluate_15_metrics(y, oof_a1_cal, spks),
        "Arch_2_V4_1_Lightweight_Acoustic_216D": _evaluate_15_metrics(y, oof_a2_cal, spks),
        "Arch_3_V4_1_Compact_CNN_BiLSTM": _evaluate_15_metrics(y, oof_a3_cal, spks),
        "Arch_4_V4_1_Enhanced_216D_M3_Fusion": _evaluate_15_metrics(y, oof_a4_cal, spks),
        "Arch_5_V4_1_Ensemble_Forced_100pct": _evaluate_15_metrics(y, oof_a5_cal, spks),
        "Arch_5_V4_1_Confidence_OOD_Ensemble": _evaluate_15_metrics(y, oof_a5_cal, spks, oof_a5_gated),
    }

    ood_cross_domain = {
        "in_domain_unseen_english_ravdess_false_ood_pct": models_eval["Arch_5_V4_1_Confidence_OOD_Ensemble"]["ood_rejection_rate_pct"],
        "out_of_domain_sinhala_1spk_human_detected_ood_pct": round(100.0 * float(np.mean(ood_sin1_rates)), 2),
        "out_of_domain_sinhala_synth_tts_detected_ood_pct": round(100.0 * float(np.mean(ood_tts_rates)), 2),
        "out_of_domain_synthetic_tonal_nonspeech_detected_ood_pct": round(100.0 * float(np.mean(ood_tone_rates)), 2),
    }

    # Build isolated deployable-for-research V4.1 bundle (fit on Actors 01-20, calibrated on inner-val Actors, NEVER touching production!)
    print("[V4.1] Saving isolated V4.1 experimental engine bundle to experimental_phase_v4_1/artifacts/...", flush=True)
    tr_mask = np.asarray([int(s.split("_")[1]) <= 20 for s in spks])
    inner_gkf_fin = GroupKFold(n_splits=4)
    in_f4 = np.zeros((int(np.sum(tr_mask)), 5), dtype=np.float64)
    in_f2 = np.zeros((int(np.sum(tr_mask)), 5), dtype=np.float64)
    vm_fin, vr_fin = [], []
    X_m3_tr, X_216_tr, y_tr, spk_tr = X_m3_216[tr_mask], X_216[tr_mask], y[tr_mask], spks[tr_mask]
    for itr, iva in inner_gkf_fin.split(X_m3_tr, y_tr, groups=spk_tr):
        in_f4[iva] = build_v41_enhanced_fusion_216_ssl().fit(X_m3_tr[itr], y_tr[itr]).predict_proba(X_m3_tr[iva])
        in_f2[iva] = build_v41_lightweight_216_model().fit(X_216_tr[itr], y_tr[itr]).predict_proba(X_216_tr[iva])
        od = PCAMahalanobisOODDetector(n_components=32, reg_eps=0.05).fit_train_only(X_m3_tr[itr])
        dm, dr = od.score_batch(X_m3_tr[iva])
        vm_fin.append(dm)
        vr_fin.append(dr)

    w_final = (0.90, 0.10)
    t_final = fit_temperature_val_only(w_final[0] * in_f4 + w_final[1] * in_f2, y_tr.tolist(), CLASSES_5)
    ood_final = PCAMahalanobisOODDetector(n_components=32, reg_eps=0.05).fit_train_only(X_m3_tr)
    ood_final.mahal_threshold = round(float(np.percentile(np.concatenate(vm_fin), 99.0) * 1.10), 4)
    ood_final.recon_threshold = round(float(np.percentile(np.concatenate(vr_fin), 99.0) * 1.10), 4)

    bundle = {
        "fusion_model_216_ssl": build_v41_enhanced_fusion_216_ssl().fit(X_m3_tr, y_tr),
        "acoustic_model_216": build_v41_lightweight_216_model().fit(X_216_tr, y_tr),
        "ensemble_weights": w_final,
        "temperature": t_final,
        "min_confidence": 0.50,
        "min_margin": 0.12,
        "ood_detector": ood_final,
        "classes": CLASSES_5,
        "training_provenance": "RAVDESS_EN_ACTORS_01_20_OFFLINE_ENGINEERING_ONLY",
    }
    joblib.dump(bundle, ARTIFACTS_DIR / "v4_1_selected_engine.joblib", compress=3)

    return {
        "models_gkf24": models_eval,
        "ood_cross_domain_summary": ood_cross_domain,
        "fold_selected_hyperparams": fold_configs,
    }, {k: {"cm_5x5_accepted": v["confusion_matrix_5x5_accepted"], "cm_5x7_all_submitted": v["confusion_matrix_5x7_all_submitted"]} for k, v in models_eval.items()}


def run_synthetic_training_only_quiet_rir_ablation() -> Dict[str, Any]:
    """
    Separate, clearly labeled SYNTHETIC_DEV_ONLY experiment testing training-time RIR/quiet/noise
    augmentation WITHOUT any test-time gain matching, HPF, or aggressive dereverberation.
    Reuses cached V3.5 RIR ONNX embeddings (zero redundant downloads/re-extraction!).
    """
    import run_phase_v3_3_experiments as v33

    # Load cached clean + RIR training chunks (Actors 01-16, n=704) and evaluation stress conditions (Actors 21-24, n=176, dev-exposed!)
    tr_chunks = [np.load(V35_DIR / "cache" / f"rir_tr_chunk_{a}_{b}.npz", allow_pickle=True) for a, b in [(0, 200), (200, 400), (400, 600), (600, 704)]]
    X_rir_tr = np.vstack([np.hstack([c["X198"], c["Xw6"]]) for c in tr_chunks]).astype(np.float32)

    z33 = np.load(V33_DIR / "cache" / "ravdess_v3_3_198_and_int8.npz", allow_pickle=True)
    z35 = np.load(V35_DIR / "cache" / "ravdess_onnx_int8_6l_embeddings.npz", allow_pickle=True)
    tr_16_m = np.asarray([int(s.split("_")[1]) <= 16 for s in z35["speakers"]])
    ev_21_24_m = np.asarray([int(s.split("_")[1]) >= 21 for s in z35["speakers"]])
    X_clean_tr = np.hstack([z33["X_198"][tr_16_m], z35["X_w2v_6L_onnx_int8"][tr_16_m]]).astype(np.float32)
    y_clean_tr = z35["y"][tr_16_m]
    y_rir_tr = y_clean_tr.copy()
    assert len(X_rir_tr) == len(X_clean_tr) == 704

    # Compare Clean-only head (Actors 01-16) vs Clean + Training-Only Synthetic RIR/Quiet/Noise head (raw unmodified test inference!)
    mdl_clean = v33.build_v33_enhanced_fusion().fit(X_clean_tr, y_clean_tr)
    X_aug = np.vstack([X_clean_tr, X_rir_tr])
    y_aug = np.concatenate([y_clean_tr, y_rir_tr])
    mdl_aug = v33.build_v33_enhanced_fusion().fit(X_aug, y_aug)

    conds = ["clean_speech", "quiet_-18db", "mild_reverb_025s", "moderate_reverb_045s", "severe_reverb_072s", "pink_noise_15db_snr"]
    out: Dict[str, Any] = {
        "provenance_warning": "SYNTHETIC_DEV_ONLY_EXPERIMENTS on development-exposed RAVDESS Actors 21-24 (trained strictly on Actors 01-16); NOT virgin external test and NOT real elderly speech. Test audio evaluated raw without test-time gain matching, HPF, or dereverberation.",
        "train_speakers": "RAV_01..RAV_16 (n=704 clean; +704 synthetic RIR/quiet/noise copies)",
        "eval_speakers": "RAV_21..RAV_24 (n=176 per condition, development-exposed)",
        "conditions": {},
    }
    y_ev = z35["y"][ev_21_24_m]
    for cond in conds:
        ev = np.load(V35_DIR / "cache" / f"rir_ev_{cond}_raw.npz", allow_pickle=True)
        X_ev = np.hstack([ev["X198"], ev["Xw6"]]).astype(np.float32)
        assert len(X_ev) == len(y_ev) == 176
        p_c = mdl_clean.predict_proba(X_ev)
        p_a = mdl_aug.predict_proba(X_ev)
        yp_c = np.asarray([CLASSES_5[i] for i in np.argmax(p_c, axis=1)])
        yp_a = np.asarray([CLASSES_5[i] for i in np.argmax(p_a, axis=1)])
        sad_m = y_ev == "SAD"
        out["conditions"][cond] = {
            "n_clips": int(len(y_ev)),
            "clean_trained_acc": round(float(accuracy_score(y_ev, yp_c)), 4),
            "clean_trained_macro_f1": round(float(f1_score(y_ev, yp_c, labels=list(CLASSES_5), average="macro", zero_division=0)), 4),
            "clean_trained_sad_recall": round(float(np.mean(yp_c[sad_m] == "SAD")), 4),
            "train_only_aug_acc": round(float(accuracy_score(y_ev, yp_a)), 4),
            "train_only_aug_macro_f1": round(float(f1_score(y_ev, yp_a, labels=list(CLASSES_5), average="macro", zero_division=0)), 4),
            "train_only_aug_sad_recall": round(float(np.mean(yp_a[sad_m] == "SAD")), 4),
        }
    return out


def _bench_v41_worker() -> None:
    """Fresh isolated subprocess benchmark measuring V4.1 cold start, warm latency, Peak RSS & determinism."""
    from engine.phase_v4_1_sinhala_voice_engine import ExperimentalSinhalaVoiceEngineV41, V41EngineConfig

    rav_root = AI_DIR / "data" / "ravdess" / "audio_speech"
    code_map = {"01": "NEU", "02": "NEU", "03": "HAP", "04": "SAD", "05": "ANG", "06": "FEA"}
    clips = []
    for actor_idx in range(21, 25):
        seen = set()
        for p in sorted((rav_root / f"Actor_{actor_idx:02d}").glob("*.wav")):
            code = p.stem.split("-")[2]
            if code in code_map and code_map[code] not in seen:
                seen.add(code_map[code])
                clips.append(p.read_bytes())
            if len(seen) == 5:
                break
    # Pad to 30 clips from Actor 01-02 for consistent n=30 timing sample
    for actor_idx in (1, 2):
        seen = set()
        for p in sorted((rav_root / f"Actor_{actor_idx:02d}").glob("*.wav")):
            code = p.stem.split("-")[2]
            if code in code_map and code_map[code] not in seen:
                seen.add(code_map[code])
                clips.append(p.read_bytes())
            if len(seen) == 5:
                break
    clips = clips[:30]

    pcm16_clips = []
    durs = []
    for b in clips:
        s, sr = decode_wav_bytes_fast(b)
        y16, meta = prepare_reference_16k_audio(s, sr)
        durs.append(float(meta["duration_sec"]) * 1000.0)
        pcm16_clips.append(np.clip(np.round(y16 * 32767.0), -32768, 32767).astype("<i2").tobytes())

    mem0 = _mem_mb()
    eng = ExperimentalSinhalaVoiceEngineV41(V41EngineConfig(ort_intra_threads=6))
    mem_load = _mem_mb()
    warmup_ms = eng.warmup()

    lat_wav = [eng.predict_wav_bytes(b)["timing_ms"]["total_ai_processing_ms"] for b in clips]
    lat_pcm = [eng.predict_pcm16_bytes(b, sample_rate=16000)["timing_ms"]["total_ai_processing_ms"] for b in pcm16_clips]

    # Repeated determinism & stability check (10 repeated calls on same clip)
    rep_outs = [eng.predict_pcm16_bytes(pcm16_clips[0], sample_rate=16000) for _ in range(10)]
    labels_set = {o["predicted_label"] for o in rep_outs}
    confs_spread = round(float(max(o["confidence"] for o in rep_outs) - min(o["confidence"] for o in rep_outs)), 6)

    heavy_loaded = [m for m in ("torch", "transformers", "cv2", "audio_analyzer") if m in sys.modules]
    mem_end = _mem_mb()
    eng.close()

    print("V41_BENCH_JSON:" + json.dumps({
        "hardware": {
            "os": platform.platform(),
            "processor": platform.processor(),
            "physical_cores": psutil.cpu_count(logical=False),
            "logical_cores": psutil.cpu_count(logical=True),
            "total_ram_gb": round(psutil.virtual_memory().total / 1e9, 2),
        },
        "n_clips": len(clips),
        "mean_audio_recording_duration_ms": round(float(np.mean(durs)), 1),
        "cold_init_ms": eng.cold_init_ms,
        "warmup_ms": warmup_ms,
        "wav48k_median_ms": round(float(np.median(lat_wav)), 2),
        "wav48k_p95_ms": round(float(np.percentile(lat_wav, 95)), 2),
        "pcm16_16k_median_ms": round(float(np.median(lat_pcm)), 2),
        "pcm16_16k_p95_ms": round(float(np.percentile(lat_pcm, 95)), 2),
        "repeated_10_deterministic_exact": len(labels_set) == 1 and confs_spread == 0.0,
        "repeated_10_confidence_spread": confs_spread,
        "heavy_imports_loaded": heavy_loaded,
        "rss_before_mb": mem0["rss_mb"],
        "rss_after_load_mb": mem_load["rss_mb"],
        "rss_steady_mb": mem_end["rss_mb"],
        "peak_rss_mb": mem_end["peak_rss_mb"],
        "artifact_disk_mb": eng._artifact_size_mb,
    }))


def main() -> None:
    if len(sys.argv) >= 2 and sys.argv[1] == "--bench-worker":
        _bench_v41_worker()
        return

    t0 = time.perf_counter()
    data = _extract_or_load_v41_features()
    acoustic_analysis = analyze_new_18_features_and_sad_neu(data)
    gkf_summary, cm_summary = run_multi_architecture_gkf24(data)
    synth_ablation = run_synthetic_training_only_quiet_rir_ablation()

    print("[V4.1] Running fresh isolated subprocess latency & memory benchmark...", flush=True)
    time.sleep(2.0)
    proc = subprocess.run(
        [sys.executable, str(Path(__file__).resolve()), "--bench-worker"],
        capture_output=True,
        text=True,
        check=True,
    )
    bench_line = [ln for ln in proc.stdout.splitlines() if ln.startswith("V41_BENCH_JSON:")][-1]
    bench_res = json.loads(bench_line.split("V41_BENCH_JSON:", 1)[1])

    eval_out = {
        "phase_id": "CAREVORA_PHASE_V4_1_EVALUATION_RESULTS",
        "elapsed_sec": round(time.perf_counter() - t0, 2),
        "sinhala_elderly_validation_status": "INSUFFICIENT_DATA_FOR_SINHALA_EMOTION_ACCURACY_VALIDATION",
        "acoustic_and_sad_neu_18_features": acoustic_analysis,
        "speaker_independent_gkf24": gkf_summary,
        "synthetic_dev_only_quiet_rir_ablation": synth_ablation,
    }
    (OUTPUTS_DIR / "phase_v4_1_evaluation_results.json").write_text(json.dumps(eval_out, indent=2), encoding="utf-8")
    (OUTPUTS_DIR / "phase_v4_1_confusion_matrices.json").write_text(json.dumps(cm_summary, indent=2), encoding="utf-8")
    (OUTPUTS_DIR / "phase_v4_1_latency_memory_results.json").write_text(json.dumps(bench_res, indent=2), encoding="utf-8")

    print("\n=== V4.1 MULTI-ARCHITECTURE SPEAKER-DISJOINT GKF-24 SUMMARY (n=1,056, 24 SPEAKERS) ===")
    for k, v in gkf_summary["models_gkf24"].items():
        print(
            f"{k:40s} | cov={v['coverage_pct']:6.2f}% | acc_acc={v['accepted_accuracy']:.4f} | all_acc={v['all_submitted_exact_accuracy']:.4f} "
            f"| mf1={v['macro_f1']:.4f} | uar={v['uar']:.4f} | SAD_R={v['per_class']['SAD']['recall']:.4f} "
            f"| FEA_R={v['per_class']['FEA']['recall']:.4f} | ECE={v['ece_10bin']:.4f} | OOD={v['ood_rejection_rate_pct']:4.1f}% | UNC={v['uncertain_rate_pct']:4.1f}%"
        )
    print("OOD CROSS-DOMAIN:", gkf_summary["ood_cross_domain_summary"])
    print("V4.1 LATENCY & MEM:", {k: bench_res[k] for k in ("cold_init_ms", "wav48k_median_ms", "wav48k_p95_ms", "pcm16_16k_median_ms", "pcm16_16k_p95_ms", "peak_rss_mb", "repeated_10_deterministic_exact", "heavy_imports_loaded")})


if __name__ == "__main__":
    main()
