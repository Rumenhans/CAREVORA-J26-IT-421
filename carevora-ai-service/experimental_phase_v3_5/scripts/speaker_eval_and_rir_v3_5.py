"""
CAREVORA Phase V3.5 — Sections E, F, G: Speaker-Independent Evaluation, RIR Trade-Off & Sinhala Prep
====================================================================================================
Strictly isolated inside `experimental_phase_v3_5/`. Zero production edits, zero retraining of protected models.
"""

import gc
import hashlib
import json
import os
import sys
import time
import warnings
from collections import Counter
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple

warnings.filterwarnings("ignore")

os.environ["OPENBLAS_NUM_THREADS"] = "1"
os.environ["MKL_NUM_THREADS"] = "1"
os.environ["OMP_NUM_THREADS"] = "1"
os.environ["HF_HUB_OFFLINE"] = "1"

import joblib
import numpy as np
import onnxruntime as ort
from scipy.stats import wilcoxon
from sklearn.metrics import (
    accuracy_score,
    balanced_accuracy_score,
    classification_report,
    confusion_matrix,
    f1_score,
    log_loss,
)
from sklearn.model_selection import GroupKFold

SCRIPTS_DIR = Path(__file__).resolve().parent
V35_DIR = SCRIPTS_DIR.parent
AI_DIR = V35_DIR.parent
REPO_ROOT = AI_DIR.parent
V34_DIR = AI_DIR / "experimental_phase_v3_4"
V33_DIR = AI_DIR / "experimental_phase_v3_3"
V32_DIR = AI_DIR / "experimental_phase_v3_2"
V2_DIR = AI_DIR / "experimental_voice_pipeline"

ARTIFACTS_DIR = V35_DIR / "artifacts"
CACHE_DIR = V35_DIR / "cache"
OUTPUTS_DIR = V35_DIR / "outputs"
for d in (CACHE_DIR, OUTPUTS_DIR):
    d.mkdir(parents=True, exist_ok=True)

for p in (str(AI_DIR), str(V2_DIR), str(V32_DIR), str(V33_DIR), str(V34_DIR / "scripts")):
    if p not in sys.path:
        sys.path.insert(0, p)

import audio_analyzer
import dataset_protocol as dp
import resampling_ablation as ra
import voice_pipeline_v3_1 as vp31
import fast_features_v3_4 as ff34
import run_phase_v3_2_evaluation as v32
import run_phase_v3_3_experiments as v33

CLASSES_5 = ["ANG", "FEA", "HAP", "NEU", "SAD"]

TRAIN_RIR_ROOMS = [
    (0.28, (3.2, 3.8, 2.6), 1.1, None, -6.0, None),
    (0.42, (4.8, 5.2, 2.9), 1.8, 24.0, -10.0, 3200.0),
    (0.62, (6.0, 7.0, 3.2), 2.5, 20.0, -12.0, 2400.0),
]

TEST_STRESS_PROFILES = [
    ("clean_speech", (0.0, (0.0, 0.0, 0.0), 0.5, None, 0.0, None)),
    ("mild_reverb_025s", (0.25, (3.6, 4.1, 2.7), 1.3, 28.0, -8.0, 4000.0)),
    ("moderate_reverb_045s", (0.45, (5.1, 6.2, 3.0), 2.1, 24.0, -12.0, 2800.0)),
    ("severe_reverb_072s", (0.72, (7.4, 8.8, 3.5), 3.2, 20.0, -15.0, 2000.0)),
    ("quiet_-18db", (0.0, (0.0, 0.0, 0.0), 0.5, None, -18.0, None)),
    ("pink_noise_15db_snr", (0.0, (0.0, 0.0, 0.0), 0.5, 15.0, 0.0, None)),
]


def _find_w2v_snap() -> Path:
    hub_root = Path(os.environ.get("USERPROFILE", "")) / ".cache" / "huggingface" / "hub" / "models--superb--wav2vec2-base-superb-er" / "snapshots"
    return [d for d in sorted(hub_root.iterdir()) if (d / "config.json").is_file()][0]


def _speaker_cluster_bootstrap(y_true: np.ndarray, y_pred: np.ndarray, spks: np.ndarray, n_boot: int = 5000, seed: int = 42) -> Dict[str, Any]:
    rng = np.random.default_rng(seed)
    uniq = sorted(set(spks.tolist()))
    k_spk = len(uniq)
    c2i = {c: i for i, c in enumerate(CLASSES_5)}
    yt_i = np.asarray([c2i[x] for x in y_true], dtype=np.int64)
    yp_i = np.asarray([c2i[x] for x in y_pred], dtype=np.int64)

    spk_blocks = []
    for s in uniq:
        m = spks == s
        yt_s, yp_s = yt_i[m], yp_i[m]
        tp = np.asarray([int(np.sum((yt_s == c) & (yp_s == c))) for c in range(5)], dtype=np.int64)
        fp = np.asarray([int(np.sum((yt_s != c) & (yp_s == c))) for c in range(5)], dtype=np.int64)
        fn = np.asarray([int(np.sum((yt_s == c) & (yp_s != c))) for c in range(5)], dtype=np.int64)
        spk_blocks.append((int(np.sum(yt_s == yp_s)), len(yt_s), tp, fp, fn))

    accs = np.zeros(n_boot, dtype=np.float64)
    mf1s = np.zeros(n_boot, dtype=np.float64)
    draws = rng.integers(0, k_spk, size=(n_boot, k_spk))
    for b in range(n_boot):
        corr_tot, n_tot = 0, 0
        tp_t = np.zeros(5, dtype=np.int64)
        fp_t = np.zeros(5, dtype=np.int64)
        fn_t = np.zeros(5, dtype=np.int64)
        for idx in draws[b]:
            c_s, n_s, tp_s, fp_s, fn_s = spk_blocks[idx]
            corr_tot += c_s
            n_tot += n_s
            tp_t += tp_s
            fp_t += fp_s
            fn_t += fn_s
        accs[b] = corr_tot / float(max(n_tot, 1))
        f1_sum = 0.0
        for ci in range(5):
            den = 2 * int(tp_t[ci]) + int(fp_t[ci]) + int(fn_t[ci])
            f1_sum += (2.0 * tp_t[ci] / den) if den > 0 else 0.0
        mf1s[b] = f1_sum / 5.0

    return {
        "n_speakers": k_spk,
        "n_boot": n_boot,
        "ci95_accuracy": [round(float(np.percentile(accs, 2.5)), 4), round(float(np.percentile(accs, 97.5)), 4)],
        "ci95_macro_f1": [round(float(np.percentile(mf1s, 2.5)), 4), round(float(np.percentile(mf1s, 97.5)), 4)],
    }


def _evaluate_gkf_model(key: str, builder_fn, X_mat: np.ndarray, y: np.ndarray, spks: np.ndarray) -> Tuple[Dict[str, Any], np.ndarray]:
    gkf = GroupKFold(n_splits=6)
    oof_raw = np.zeros((len(y), len(CLASSES_5)), dtype=np.float64)
    oof_cal = np.zeros((len(y), len(CLASSES_5)), dtype=np.float64)
    temps = []
    fold_rows = []

    for fidx, (tr, te) in enumerate(gkf.split(X_mat, y, groups=spks)):
        assert len(set(spks[tr].tolist()) & set(spks[te].tolist())) == 0
        inner_gkf = GroupKFold(n_splits=4)
        inner_oof = np.zeros((len(tr), len(CLASSES_5)), dtype=np.float64)
        for itr, iva in inner_gkf.split(X_mat[tr], y[tr], groups=spks[tr]):
            im = builder_fn()
            im.fit(X_mat[tr][itr], y[tr][itr])
            inner_oof[iva] = im.predict_proba(X_mat[tr][iva])

        mdl = builder_fn()
        mdl.fit(X_mat[tr], y[tr])
        p_raw = mdl.predict_proba(X_mat[te])
        p_cal, meta = v32.fit_apply_calibrator("temperature_scaling", inner_oof, y[tr], p_raw, CLASSES_5)
        oof_raw[te] = p_raw
        oof_cal[te] = p_cal
        temps.append(meta["temperature"])

        yp_f = np.asarray([CLASSES_5[i] for i in np.argmax(p_cal, axis=1)])
        fold_rows.append({
            "fold": fidx,
            "test_speakers": sorted(set(spks[te].tolist())),
            "accuracy": round(float(accuracy_score(y[te], yp_f)), 4),
            "macro_f1": round(float(f1_score(y[te], yp_f, labels=CLASSES_5, average="macro", zero_division=0)), 4),
            "temperature": meta["temperature"],
        })

    yp_cal = np.asarray([CLASSES_5[i] for i in np.argmax(oof_cal, axis=1)])
    rep = classification_report(y, yp_cal, labels=CLASSES_5, output_dict=True, zero_division=0)
    cm = confusion_matrix(y, yp_cal, labels=CLASSES_5)
    cal_raw = v32.compute_calibration_details(y, oof_raw, CLASSES_5)
    cal_temp = v32.compute_calibration_details(y, oof_cal, CLASSES_5)
    boot = _speaker_cluster_bootstrap(y, yp_cal, spks, n_boot=5000, seed=42)

    sad_idx = CLASSES_5.index("SAD")
    neu_idx = CLASSES_5.index("NEU")
    sad_vs_neu = {
        "sad_recall": round(float(rep["SAD"]["recall"]), 4),
        "sad_precision": round(float(rep["SAD"]["precision"]), 4),
        "sad_f1": round(float(rep["SAD"]["f1-score"]), 4),
        "neu_recall": round(float(rep["NEU"]["recall"]), 4),
        "neu_f1": round(float(rep["NEU"]["f1-score"]), 4),
        "sad_misclassified_as_neu_count": int(cm[sad_idx, neu_idx]),
        "neu_misclassified_as_sad_count": int(cm[neu_idx, sad_idx]),
        "sad_total": int(np.sum(y == "SAD")),
        "neu_total": int(np.sum(y == "NEU")),
    }

    per_speaker = {}
    spk_accs = []
    for s in sorted(set(spks.tolist())):
        ms = spks == s
        acc_s = float(accuracy_score(y[ms], yp_cal[ms]))
        mf1_s = float(f1_score(y[ms], yp_cal[ms], labels=CLASSES_5, average="macro", zero_division=0))
        msad = ms & (y == "SAD")
        srec = float(np.mean(yp_cal[msad] == "SAD")) if np.any(msad) else 0.0
        spk_accs.append(acc_s)
        per_speaker[s] = {"n": int(np.sum(ms)), "accuracy": round(acc_s, 4), "macro_f1": round(mf1_s, 4), "sad_recall": round(srec, 4)}

    per_class = {
        c: {
            "precision": round(float(rep[c]["precision"]), 4),
            "recall": round(float(rep[c]["recall"]), 4),
            "f1": round(float(rep[c]["f1-score"]), 4),
            "support": int(rep[c]["support"]),
        }
        for c in CLASSES_5
    }

    res = {
        "model_key": key,
        "accuracy": round(float(accuracy_score(y, yp_cal)), 4),
        "macro_f1": round(float(f1_score(y, yp_cal, labels=CLASSES_5, average="macro", zero_division=0)), 4),
        "uar": round(float(balanced_accuracy_score(y, yp_cal)), 4),
        "speaker_cluster_ci95": boot,
        "uncalibrated_ece": cal_raw["ece_10bin"],
        "temp_scaled_ece": cal_temp["ece_10bin"],
        "mce_10bin": cal_temp["mce_10bin"],
        "brier": cal_temp["brier_multiclass"],
        "nll": cal_temp["nll_logloss"],
        "mean_temperature": round(float(np.mean(temps)), 4),
        "per_class": per_class,
        "sad_vs_neu": sad_vs_neu,
        "confusion_matrix": cm.tolist(),
        "per_fold": fold_rows,
        "speaker_summary": {
            "mean_acc": round(float(np.mean(spk_accs)), 4),
            "std_acc": round(float(np.std(spk_accs)), 4),
            "min_acc": round(float(np.min(spk_accs)), 4),
            "max_acc": round(float(np.max(spk_accs)), 4),
        },
        "per_speaker": per_speaker,
        "calibration_bins": cal_temp["bins"],
    }
    print(
        f"  [GKF-24] {key}: Acc={res['accuracy']*100:.2f}% (CI {boot['ci95_accuracy']}), "
        f"MF1={res['macro_f1']*100:.2f}%, UAR={res['uar']*100:.2f}%, ECE={res['temp_scaled_ece']:.4f}, "
        f"SAD_Rec={sad_vs_neu['sad_recall']*100:.2f}%",
        flush=True,
    )
    return res, oof_cal


def _paired_spk_test(name: str, spks: np.ndarray, y: np.ndarray, p_a: np.ndarray, p_b: np.ndarray) -> Dict[str, Any]:
    pred_a = np.asarray([CLASSES_5[i] for i in np.argmax(p_a, axis=1)])
    pred_b = np.asarray([CLASSES_5[i] for i in np.argmax(p_b, axis=1)])
    diffs = [float(np.mean(pred_b[spks == s] == y[spks == s]) - np.mean(pred_a[spks == s] == y[spks == s])) for s in sorted(set(spks.tolist()))]
    nonzero = [d for d in diffs if abs(d) > 1e-12]
    p_val = float(wilcoxon(nonzero, zero_method="wilcox").pvalue) if len(nonzero) >= 3 else 1.0
    return {
        "comparison": name,
        "mean_speaker_acc_delta": round(float(np.mean(diffs)), 4),
        "median_speaker_acc_delta": round(float(np.median(diffs)), 4),
        "wilcoxon_p": round(p_val, 6),
        "nonzero_speakers": len(nonzero),
    }


def _reverb_tail_score(wave_16k: np.ndarray, sr: int = 16000) -> float:
    """
    Blind unsupervised reverberation-tail proxy: ratio of sustained mid-frame decay persistence
    after high-energy syllable peaks (higher when late exponential room tail smears silence gaps).
    Zero ground-truth or test information used.
    """
    w = wave_16k.astype(np.float64)
    if len(w) < sr // 2:
        return 0.0
    hop = int(0.010 * sr)  # 10ms RMS envelope
    n_fr = len(w) // hop
    if n_fr < 12:
        return 0.0
    env = np.sqrt(np.mean(w[: n_fr * hop].reshape(n_fr, hop) ** 2, axis=1) + 1e-12)
    env_db = 20.0 * np.log10(env / max(float(np.max(env)), 1e-9) + 1e-6)
    # Peakiness / dynamic range: dry speech has sharp pauses (-35 to -50 dB gaps); reverberant speech fills gaps (-18 to -28 dB)
    p90 = float(np.percentile(env_db, 90))
    p25 = float(np.percentile(env_db, 25))
    dyn_range_db = p90 - p25
    # Autocorrelation at lag 80..200 ms of log-envelope captures smearing
    de = env - np.mean(env)
    denom = float(np.sum(de * de)) + 1e-12
    ac_tail = float(np.mean([np.sum(de[:-lag] * de[lag:]) / denom for lag in (6, 9, 12, 15)]))
    return float(ac_tail - 0.012 * max(dyn_range_db - 18.0, 0.0))


def _load_onnx_sess_and_fe():
    snap = _find_w2v_snap()
    from transformers import AutoFeatureExtractor
    fe = AutoFeatureExtractor.from_pretrained(str(snap), local_files_only=True)
    so = ort.SessionOptions()
    so.intra_op_num_threads = 4
    so.inter_op_num_threads = 1
    so.enable_cpu_mem_arena = False
    so.enable_mem_pattern = False
    so.graph_optimization_level = ort.GraphOptimizationLevel.ORT_ENABLE_ALL
    sess = ort.InferenceSession(str(ARTIFACTS_DIR / "m3_w2v_6l_int8.onnx"), sess_options=so, providers=["CPUExecutionProvider"])
    return fe, sess


def _extract_198_and_ort(wave_16k: np.ndarray, fe, sess, dereverb: bool) -> Tuple[np.ndarray, np.ndarray]:
    w_use = ff34.spectral_dereverb_tail_suppress(wave_16k) if dereverb else wave_16k
    res198 = ff34.extract_features_198_fused(w_use, 16000)
    f198 = res198[0] if res198 is not None else np.zeros(198, dtype=np.float64)
    inps = fe(w_use.astype(np.float32), sampling_rate=16000, return_tensors="np")
    h6 = sess.run(["last_hidden_state"], {"input_values": inps["input_values"].astype(np.float32)})[0][0]
    w_emb = np.concatenate([h6.mean(axis=0), h6.std(axis=0)]).astype(np.float32)
    return f198.astype(np.float32), w_emb


def main():
    t_start = time.perf_counter()
    print("[V3.5 E 1/3] Loading RAVDESS features & ONNX INT8 embeddings...", flush=True)
    rz33 = np.load(V33_DIR / "cache" / "ravdess_v3_3_198_and_int8.npz", allow_pickle=False)
    onz = np.load(CACHE_DIR / "ravdess_onnx_int8_6l_embeddings.npz", allow_pickle=False)

    y_all = rz33["y"]
    spk_all = rz33["speakers"]
    X198 = rz33["X_198"]
    Xw6_pt = rz33["X_w2v_6L_int8"]
    Xw8_pt = rz33["X_w2v_8L_int8"]
    Xw6_ort = onz["X_w2v_6L_onnx_int8"]

    # Recompute exact fused 198-dim matrix across RAVDESS so M1_V3_4_FusedFast matches V3.4 extractor cleanly
    rav_5c = [r for r in dp.load_ravdess_clean_records() if r["label_5c"] is not None]
    X198_fused = np.zeros((len(rav_5c), 198), dtype=np.float32)
    for i, rec in enumerate(rav_5c):
        s, sr, _ = audio_analyzer._decode_audio_bytes(Path(rec["full_path"]).read_bytes())
        w16 = ra.polyphase_reference_downsample(s, sr, 16000) if sr != 16000 else s.astype(np.float64)
        res = ff34.extract_features_198_fused(w16, 16000)
        X198_fused[i] = res[0].astype(np.float32) if res is not None else np.zeros(198, dtype=np.float32)

    print("[V3.5 E 2/3] Running 6-Fold Speaker-Independent GroupKFold-24 with Speaker-Clustered CIs...", flush=True)
    eval_models = {}
    oof_store = {}
    for key, builder_fn, X_use in [
        ("M1_V3_4_FusedFast", v33.build_v33_fast_acoustic_5c, X198_fused),
        ("M3_PreSerialized_INT8_6L", v33.build_v33_enhanced_fusion, np.hstack([X198_fused, Xw6_pt])),
        ("M3_ONNX_INT8_6L", v33.build_v33_enhanced_fusion, np.hstack([X198_fused, Xw6_ort])),
        ("M4_V3_3_INT8_8L_Ref", v33.build_v33_enhanced_fusion, np.hstack([X198_fused, Xw8_pt])),
    ]:
        res, oof_p = _evaluate_gkf_model(key, builder_fn, X_use, y_all, spk_all)
        eval_models[key] = res
        oof_store[key] = oof_p

    paired_tests = [
        _paired_spk_test("M3_ONNX_INT8_vs_M3_PyTorch_INT8", spk_all, y_all, oof_store["M3_PreSerialized_INT8_6L"], oof_store["M3_ONNX_INT8_6L"]),
        _paired_spk_test("M3_ONNX_INT8_vs_M1_FusedFast", spk_all, y_all, oof_store["M1_V3_4_FusedFast"], oof_store["M3_ONNX_INT8_6L"]),
        _paired_spk_test("M3_ONNX_INT8_vs_M4_INT8_8L", spk_all, y_all, oof_store["M4_V3_3_INT8_8L_Ref"], oof_store["M3_ONNX_INT8_6L"]),
        _paired_spk_test("M3_PyTorch_INT8_vs_M4_INT8_8L", spk_all, y_all, oof_store["M4_V3_3_INT8_8L_Ref"], oof_store["M3_PreSerialized_INT8_6L"]),
    ]

    (OUTPUTS_DIR / "phase_v3_5_gkf24.json").write_text(json.dumps({
        "speaker_independent_gkf24": eval_models,
        "paired_speaker_wilcoxon_tests": paired_tests,
    }, indent=2), encoding="utf-8")
    del oof_store, rz33, onz, Xw6_pt, Xw8_pt
    gc.collect()

    print("[V3.5 F 1/2] Training isolated RIR-augmented M1 & M3(ONNX INT8) strictly on Actors 01-16 & tuning blind gate on Val 17-20...", flush=True)
    fe, sess = _load_onnx_sess_and_fe()
    m_tr = np.isin(spk_all, [f"RAV_{i:02d}" for i in range(1, 17)])
    m_val = np.isin(spk_all, [f"RAV_{i:02d}" for i in range(17, 21)])
    m_ev = np.isin(spk_all, [f"RAV_{i:02d}" for i in range(21, 25)])

    tr_records = [r for i, r in enumerate(rav_5c) if m_tr[i]]
    val_records = [r for i, r in enumerate(rav_5c) if m_val[i]]
    ev_records = [r for i, r in enumerate(rav_5c) if m_ev[i]]

    # Tune unsupervised reverb-gate threshold strictly on Actors 17-20 clean vs moderate synthetic val
    dry_scores, rev_scores = [], []
    for idx_v, rec in enumerate(val_records[:60]):
        s, sr, _ = audio_analyzer._decode_audio_bytes(Path(rec["full_path"]).read_bytes())
        w16 = ra.polyphase_reference_downsample(s, sr, 16000) if sr != 16000 else s.astype(np.float64)
        dry_scores.append(_reverb_tail_score(w16, 16000))
        w_rv = ff34.apply_rir_and_noise(w16, 0.42, (4.8, 5.2, 2.9), 1.8, 24.0, 3200.0, -10.0, seed=5000 + idx_v)
        rev_scores.append(_reverb_tail_score(w_rv, 16000))
    # Midpoint threshold on Val only (never inspects Actors 21-24!)
    gate_thresh = round(float(0.5 * (np.median(dry_scores) + np.median(rev_scores))), 5)
    print(f"    Val-only blind reverb-gate threshold={gate_thresh} (dry median={np.median(dry_scores):.4f}, rev median={np.median(rev_scores):.4f})", flush=True)

    # Augment strictly Actors 01-16 (704 clean + 704 RIR copies = 1,408 clips, matching V3.4 protocol)
    Xtr198_aug, XtrW6_aug, ytr_aug = [], [], []
    for idx_k, rec in enumerate(tr_records):
        s, sr, _ = audio_analyzer._decode_audio_bytes(Path(rec["full_path"]).read_bytes())
        w16 = ra.polyphase_reference_downsample(s, sr, 16000) if sr != 16000 else s.astype(np.float64)
        Xtr198_aug.append(X198_fused[m_tr][idx_k])
        XtrW6_aug.append(Xw6_ort[m_tr][idx_k])
        ytr_aug.append(rec["label_5c"])

        rt60, dims, dist, snr, att, cut = TRAIN_RIR_ROOMS[idx_k % len(TRAIN_RIR_ROOMS)]
        w_aug = ff34.apply_rir_and_noise(w16, rt60, dims, dist, snr, cut, att, seed=7000 + idx_k)
        f198_a, w_emb_a = _extract_198_and_ort(w_aug, fe, sess, dereverb=True)
        Xtr198_aug.append(f198_a)
        XtrW6_aug.append(w_emb_a)
        ytr_aug.append(rec["label_5c"])
        if (idx_k + 1) % 100 == 0 or (idx_k + 1) == len(tr_records):
            gc.collect()
        if (idx_k + 1) % 180 == 0 or (idx_k + 1) == len(tr_records):
            print(f"    RIR train augmentation (ONNX INT8): {idx_k + 1}/{len(tr_records)}", flush=True)

    Xtr198_aug = np.vstack(Xtr198_aug)
    XtrM3_aug = np.hstack([Xtr198_aug, np.vstack(XtrW6_aug)])
    ytr_aug = np.asarray(ytr_aug)

    # Clean vs RIR M1 and M3_ONNX heads (calibrated strictly on Actors 17-20)
    m1_clean = v33.build_v33_fast_acoustic_5c().fit(X198_fused[m_tr], y_all[m_tr])
    t_m1_c = v32.fit_temperature_scaler(m1_clean.predict_proba(X198_fused[m_val]), y_all[m_val], CLASSES_5)

    m1_rir = v33.build_v33_fast_acoustic_5c().fit(Xtr198_aug, ytr_aug)
    t_m1_r = v32.fit_temperature_scaler(m1_rir.predict_proba(X198_fused[m_val]), y_all[m_val], CLASSES_5)

    XtrM3_clean = np.hstack([X198_fused[m_tr], Xw6_ort[m_tr]])
    XvalM3 = np.hstack([X198_fused[m_val], Xw6_ort[m_val]])
    m3_clean = v33.build_v33_enhanced_fusion().fit(XtrM3_clean, y_all[m_tr])
    t_m3_c = v32.fit_temperature_scaler(m3_clean.predict_proba(XvalM3), y_all[m_val], CLASSES_5)

    m3_rir = v33.build_v33_enhanced_fusion().fit(XtrM3_aug, ytr_aug)
    t_m3_r = v32.fit_temperature_scaler(m3_rir.predict_proba(XvalM3), y_all[m_val], CLASSES_5)
    del Xtr198_aug, XtrM3_aug, XtrM3_clean, XvalM3
    gc.collect()

    print("[V3.5 F 2/2] Evaluating 6 Disjoint Stress Conditions (Base vs RIR+Uncond vs RIR+Gate)...", flush=True)
    y_ev = np.asarray([r["label_5c"] for r in ev_records])
    rir_results: Dict[str, Any] = {"val_gate_threshold": gate_thresh, "conditions": {}}
    for cond_name, (rt60, dims, dist, snr, att, cut) in TEST_STRESS_PROFILES:
        n_ev = len(ev_records)
        X198_raw, Xw_raw = np.zeros((n_ev, 198), dtype=np.float32), np.zeros((n_ev, 1536), dtype=np.float32)
        X198_dr, Xw_dr = np.zeros((n_ev, 198), dtype=np.float32), np.zeros((n_ev, 1536), dtype=np.float32)
        X198_gt, Xw_gt = np.zeros((n_ev, 198), dtype=np.float32), np.zeros((n_ev, 1536), dtype=np.float32)
        vad_ok = np.zeros(n_ev, dtype=bool)
        gate_triggered = 0

        for i, rec in enumerate(ev_records):
            s, sr, _ = audio_analyzer._decode_audio_bytes(Path(rec["full_path"]).read_bytes())
            w16 = ra.polyphase_reference_downsample(s, sr, 16000) if sr != 16000 else s.astype(np.float64)
            w_st = ff34.apply_rir_and_noise(w16, rt60, dims, dist, snr, cut, att, seed=91000 + i)
            summ = vp31.extract_adaptive_summary_v2(w_st, 16000)
            vad_ok[i] = bool(summ.get("usable_audio", False))

            f_r, w_r = _extract_198_and_ort(w_st, fe, sess, dereverb=False)
            f_d, w_d = _extract_198_and_ort(w_st, fe, sess, dereverb=True)
            X198_raw[i], Xw_raw[i] = f_r, w_r
            X198_dr[i], Xw_dr[i] = f_d, w_d

            use_dr = _reverb_tail_score(w_st, 16000) >= gate_thresh
            if use_dr:
                gate_triggered += 1
                X198_gt[i], Xw_gt[i] = f_d, w_d
            else:
                X198_gt[i], Xw_gt[i] = f_r, w_r

        def _eval_arm(mdl, X_in, t_s):
            probs = v32.apply_temperature(mdl.predict_proba(X_in), t_s)
            preds = np.asarray([CLASSES_5[k] for k in np.argmax(probs, axis=1)])
            acc_all = float(accuracy_score(y_ev, preds))
            acc_vad = float(accuracy_score(y_ev[vad_ok], preds[vad_ok])) if np.any(vad_ok) else 0.0
            mf1_all = float(f1_score(y_ev, preds, labels=CLASSES_5, average="macro", zero_division=0))
            cal = v32.compute_calibration_details(y_ev, probs, CLASSES_5)
            sad_r = float(np.mean(preds[y_ev == "SAD"] == "SAD"))
            return {
                "all_submitted_acc": round(acc_all, 4),
                "accepted_acc": round(acc_vad, 4),
                "macro_f1": round(mf1_all, 4),
                "sad_recall": round(sad_r, 4),
                "ece_10bin": cal["ece_10bin"],
            }

        rir_results["conditions"][cond_name] = {
            "p2_vad_pass_rate": round(float(np.mean(vad_ok)), 4),
            "dereverb_gate_trigger_rate": round(gate_triggered / float(n_ev), 4),
            "M1_clean_base": _eval_arm(m1_clean, X198_raw, t_m1_c),
            "M1_rir_uncond_derev": _eval_arm(m1_rir, X198_dr, t_m1_r),
            "M1_rir_gated_derev": _eval_arm(m1_rir, X198_gt, t_m1_r),
            "M3_ONNX_clean_base": _eval_arm(m3_clean, np.hstack([X198_raw, Xw_raw]), t_m3_c),
            "M3_ONNX_rir_uncond_derev": _eval_arm(m3_rir, np.hstack([X198_dr, Xw_dr]), t_m3_r),
            "M3_ONNX_rir_gated_derev": _eval_arm(m3_rir, np.hstack([X198_gt, Xw_gt]), t_m3_r),
        }
        del X198_raw, Xw_raw, X198_dr, Xw_dr, X198_gt, Xw_gt
        gc.collect()
        c_r = rir_results["conditions"][cond_name]
        print(
            f"  [RIR {cond_name}] gate={c_r['dereverb_gate_trigger_rate']*100:.0f}% | "
            f"M1: {c_r['M1_clean_base']['all_submitted_acc']*100:.1f}% -> {c_r['M1_rir_uncond_derev']['all_submitted_acc']*100:.1f}% / Gate={c_r['M1_rir_gated_derev']['all_submitted_acc']*100:.1f}% | "
            f"M3_ONNX: {c_r['M3_ONNX_clean_base']['all_submitted_acc']*100:.1f}% -> {c_r['M3_ONNX_rir_uncond_derev']['all_submitted_acc']*100:.1f}% / Gate={c_r['M3_ONNX_rir_gated_derev']['all_submitted_acc']*100:.1f}%",
            flush=True,
        )

    print("[V3.5 G] Verifying V3.4 Sinhala IRB draft package & XLS-R readiness...", flush=True)
    draft_dir = V34_DIR / "sinhala_collection_docs"
    expected_drafts = [
        "01_sinhala_elderly_recording_protocol.md",
        "02_participant_information_sheet_draft.md",
        "03_informed_consent_form_template.md",
        "04_audio_recording_and_qc_instructions.md",
        "05_emotion_annotation_manual.md",
        "06_dataset_metadata_schema.json",
        "07_anonymization_storage_retention_and_ethics_checklist.md",
    ]
    draft_hashes = {
        fn: hashlib.sha256((draft_dir / fn).read_bytes()).hexdigest().upper()
        for fn in expected_drafts
        if (draft_dir / fn).is_file()
    }
    hf_hub = Path(os.environ.get("USERPROFILE", "")) / ".cache" / "huggingface" / "hub"
    xlsr_present = any("xls-r" in p.name.lower() or "xlsr" in p.name.lower() for p in hf_hub.iterdir()) if hf_hub.is_dir() else False

    v34_df = json.loads((V34_DIR / "outputs" / "ws_d_f_results.json").read_text(encoding="utf-8"))
    sinhala_prep = {
        "real_sinhala_elderly_human_clips": 0,
        "irb_erc_approval_status": "PENDING_SUBMISSION",
        "v34_draft_files_verified": len(draft_hashes),
        "v34_draft_files_expected": len(expected_drafts),
        "v34_draft_sha256": draft_hashes,
        "xlsr_300m_cached_locally": xlsr_present,
        "v34_empirical_acoustic_shift": v34_df["workstream_f_cross_lingual"],
        "sinhala_validation_claim_prohibited": True,
    }

    full_out = {
        "phase": "CAREVORA Phase V3.5",
        "dataset_scope": "RAVDESS (n=1,056, 24 speakers, zero speaker overlap) — strictly segregated from CREMA-D and Sinhala",
        "speaker_independent_gkf24": eval_models,
        "paired_speaker_wilcoxon_tests": paired_tests,
        "rir_validation_actors_21_24": rir_results,
        "sinhala_research_prep": sinhala_prep,
        "elapsed_sec": round(time.perf_counter() - t_start, 2),
    }
    (OUTPUTS_DIR / "phase_v3_5_eval_and_rir.json").write_text(json.dumps(full_out, indent=2), encoding="utf-8")
    print(f"[V3.5 E/F/G] Completed cleanly in {full_out['elapsed_sec']}s.", flush=True)


if __name__ == "__main__":
    main()
