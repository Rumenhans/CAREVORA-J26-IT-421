"""
CAREVORA Phase V3.5 — Chunked Subprocess RIR Robustness & Sinhala Prep Runner
=============================================================================
Runs ONNX Runtime extraction in bounded <=200-clip fresh subprocesses so Windows
C++/ORT heap allocation never fragments or hits commit limits, saves reusable caches,
fits clean/RIR models on Actors 01-16, tunes the blind reverb gate strictly on Val 17-20,
evaluates all 6 unseen Actors 21-24 conditions, and writes `outputs/phase_v3_5_eval_and_rir.json`.
"""

import gc
import hashlib
import json
import os
import subprocess
import sys
import time
import warnings
from pathlib import Path
from typing import Any, Dict

warnings.filterwarnings("ignore")

os.environ["OPENBLAS_NUM_THREADS"] = "1"
os.environ["MKL_NUM_THREADS"] = "1"
os.environ["OMP_NUM_THREADS"] = "1"
os.environ["HF_HUB_OFFLINE"] = "1"

import joblib
import numpy as np
import onnxruntime as ort
from sklearn.metrics import accuracy_score, f1_score

SCRIPTS_DIR = Path(__file__).resolve().parent
V35_DIR = SCRIPTS_DIR.parent
AI_DIR = V35_DIR.parent
V34_DIR = AI_DIR / "experimental_phase_v3_4"
V33_DIR = AI_DIR / "experimental_phase_v3_3"
V32_DIR = AI_DIR / "experimental_phase_v3_2"
V2_DIR = AI_DIR / "experimental_voice_pipeline"

ARTIFACTS_DIR = V35_DIR / "artifacts"
CACHE_DIR = V35_DIR / "cache"
OUTPUTS_DIR = V35_DIR / "outputs"
for d in (CACHE_DIR, OUTPUTS_DIR):
    d.mkdir(parents=True, exist_ok=True)

for p in (str(AI_DIR), str(V2_DIR), str(V32_DIR), str(V33_DIR), str(V34_DIR / "scripts"), str(SCRIPTS_DIR)):
    if p not in sys.path:
        sys.path.insert(0, p)

import audio_analyzer
import dataset_protocol as dp
import resampling_ablation as ra
import voice_pipeline_v3_1 as vp31
import fast_features_v3_4 as ff34
import run_phase_v3_2_evaluation as v32
import run_phase_v3_3_experiments as v33
import speaker_eval_and_rir_v3_5 as se35

CLASSES_5 = ["ANG", "FEA", "HAP", "NEU", "SAD"]
TRAIN_RIR_ROOMS = se35.TRAIN_RIR_ROOMS
TEST_STRESS_PROFILES = dict(se35.TEST_STRESS_PROFILES)


def _load_ort():
    snap = se35._find_w2v_snap()
    from transformers import AutoFeatureExtractor
    fe = AutoFeatureExtractor.from_pretrained(str(snap), local_files_only=True)
    so = ort.SessionOptions()
    so.intra_op_num_threads = 4
    so.inter_op_num_threads = 1
    so.graph_optimization_level = ort.GraphOptimizationLevel.ORT_ENABLE_ALL
    sess = ort.InferenceSession(str(ARTIFACTS_DIR / "m3_w2v_6l_int8.onnx"), sess_options=so, providers=["CPUExecutionProvider"])
    return fe, sess


def _extract_train_chunk(start_i: int, end_i: int):
    rav_5c = [r for r in dp.load_ravdess_clean_records() if r["label_5c"] is not None]
    tr_records = [r for r in rav_5c if r["speaker_id"] in {f"RAV_{i:02d}" for i in range(1, 17)}]
    sub = tr_records[start_i:end_i]
    fe, sess = _load_ort()
    X198 = np.zeros((len(sub), 198), dtype=np.float32)
    Xw6 = np.zeros((len(sub), 1536), dtype=np.float32)
    for local_i, rec in enumerate(sub):
        idx_k = start_i + local_i
        s, sr, _ = audio_analyzer._decode_audio_bytes(Path(rec["full_path"]).read_bytes())
        w16 = ra.polyphase_reference_downsample(s, sr, 16000) if sr != 16000 else s.astype(np.float64)
        rt60, dims, dist, snr, att, cut = TRAIN_RIR_ROOMS[idx_k % len(TRAIN_RIR_ROOMS)]
        w_aug = ff34.apply_rir_and_noise(w16, rt60, dims, dist, snr, cut, att, seed=7000 + idx_k)
        f198_a, w_emb_a = se35._extract_198_and_ort(w_aug, fe, sess, dereverb=True)
        X198[local_i] = f198_a
        Xw6[local_i] = w_emb_a
    np.savez_compressed(CACHE_DIR / f"rir_tr_chunk_{start_i}_{end_i}.npz", X198=X198, Xw6=Xw6)
    print(f"    Chunk {start_i}..{end_i} saved.", flush=True)


def _extract_test_part(cond_name: str, mode: str):
    rav_5c = [r for r in dp.load_ravdess_clean_records() if r["label_5c"] is not None]
    ev_records = [r for r in rav_5c if r["speaker_id"] in {f"RAV_{i:02d}" for i in range(21, 25)}]
    rt60, dims, dist, snr, att, cut = TEST_STRESS_PROFILES[cond_name]
    fe, sess = _load_ort()

    n_ev = len(ev_records)
    X198 = np.zeros((n_ev, 198), dtype=np.float32)
    Xw6 = np.zeros((n_ev, 1536), dtype=np.float32)
    vad_ok = np.zeros(n_ev, dtype=bool)
    tail_scores = np.zeros(n_ev, dtype=np.float32)

    dereverb = (mode == "derev")
    for i, rec in enumerate(ev_records):
        s, sr, _ = audio_analyzer._decode_audio_bytes(Path(rec["full_path"]).read_bytes())
        w16 = ra.polyphase_reference_downsample(s, sr, 16000) if sr != 16000 else s.astype(np.float64)
        w_st = ff34.apply_rir_and_noise(w16, rt60, dims, dist, snr, cut, att, seed=91000 + i)
        if not dereverb:
            summ = vp31.extract_adaptive_summary_v2(w_st, 16000)
            vad_ok[i] = bool(summ.get("usable_audio", False))
            tail_scores[i] = se35._reverb_tail_score(w_st, 16000)
        f_v, w_v = se35._extract_198_and_ort(w_st, fe, sess, dereverb=dereverb)
        X198[i] = f_v
        Xw6[i] = w_v

    np.savez_compressed(CACHE_DIR / f"rir_ev_{cond_name}_{mode}.npz", X198=X198, Xw6=Xw6, vad_ok=vad_ok, tail_scores=tail_scores)
    print(f"    Eval part {cond_name}/{mode} saved.", flush=True)


def _prepare_and_train():
    print("[V3.5 RIR-Iso 1/2] Running chunked RIR train extraction (<=200 clips/subprocess)...", flush=True)
    for st, en in [(0, 200), (200, 400), (400, 600), (600, 704)]:
        cp = CACHE_DIR / f"rir_tr_chunk_{st}_{en}.npz"
        if not cp.is_file():
            subprocess.run([sys.executable, __file__, "--train-chunk", str(st), str(en)], check=True, cwd=str(AI_DIR))

    rz33 = np.load(V33_DIR / "cache" / "ravdess_v3_3_198_and_int8.npz", allow_pickle=False)
    onz = np.load(CACHE_DIR / "ravdess_onnx_int8_6l_embeddings.npz", allow_pickle=False)
    y_all = rz33["y"]
    spk_all = rz33["speakers"]
    Xw6_ort = onz["X_w2v_6L_onnx_int8"]

    rav_5c = [r for r in dp.load_ravdess_clean_records() if r["label_5c"] is not None]
    X198_fused = np.zeros((len(rav_5c), 198), dtype=np.float32)
    for i, rec in enumerate(rav_5c):
        s, sr, _ = audio_analyzer._decode_audio_bytes(Path(rec["full_path"]).read_bytes())
        w16 = ra.polyphase_reference_downsample(s, sr, 16000) if sr != 16000 else s.astype(np.float64)
        res = ff34.extract_features_198_fused(w16, 16000)
        X198_fused[i] = res[0].astype(np.float32) if res is not None else np.zeros(198, dtype=np.float32)

    m_tr = np.isin(spk_all, [f"RAV_{i:02d}" for i in range(1, 17)])
    m_val = np.isin(spk_all, [f"RAV_{i:02d}" for i in range(17, 21)])
    val_records = [r for i, r in enumerate(rav_5c) if m_val[i]]

    dry_scores, rev_scores = [], []
    for idx_v, rec in enumerate(val_records[:60]):
        s, sr, _ = audio_analyzer._decode_audio_bytes(Path(rec["full_path"]).read_bytes())
        w16 = ra.polyphase_reference_downsample(s, sr, 16000) if sr != 16000 else s.astype(np.float64)
        dry_scores.append(se35._reverb_tail_score(w16, 16000))
        w_rv = ff34.apply_rir_and_noise(w16, 0.42, (4.8, 5.2, 2.9), 1.8, 24.0, 3200.0, -10.0, seed=5000 + idx_v)
        rev_scores.append(se35._reverb_tail_score(w_rv, 16000))
    gate_thresh = round(float(0.5 * (np.median(dry_scores) + np.median(rev_scores))), 5)
    print(f"    Val-only blind gate threshold={gate_thresh} (dry={np.median(dry_scores):.4f}, rev={np.median(rev_scores):.4f})", flush=True)

    c_198, c_w6 = [], []
    for st, en in [(0, 200), (200, 400), (400, 600), (600, 704)]:
        d = np.load(CACHE_DIR / f"rir_tr_chunk_{st}_{en}.npz", allow_pickle=False)
        c_198.append(d["X198"])
        c_w6.append(d["Xw6"])
    X198_aug_only = np.vstack(c_198)
    Xw6_aug_only = np.vstack(c_w6)

    Xtr198_aug = np.vstack([X198_fused[m_tr], X198_aug_only])
    XtrM3_aug = np.hstack([Xtr198_aug, np.vstack([Xw6_ort[m_tr], Xw6_aug_only])])
    ytr_aug = np.concatenate([y_all[m_tr], y_all[m_tr]])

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

    joblib.dump({
        "gate_thresh": gate_thresh,
        "m1_clean": m1_clean, "t_m1_c": t_m1_c,
        "m1_rir": m1_rir, "t_m1_r": t_m1_r,
        "m3_clean": m3_clean, "t_m3_c": t_m3_c,
        "m3_rir": m3_rir, "t_m3_r": t_m3_r,
    }, CACHE_DIR / "rir_models_v3_5.joblib")
    print("[V3.5 RIR-Iso 1/2] Cached trained RIR & clean models.", flush=True)


def main():
    if len(sys.argv) >= 4 and sys.argv[1] == "--train-chunk":
        _extract_train_chunk(int(sys.argv[2]), int(sys.argv[3]))
        return
    if len(sys.argv) >= 4 and sys.argv[1] == "--eval-part":
        _extract_test_part(sys.argv[2], sys.argv[3])
        return

    t0 = time.perf_counter()
    if not (CACHE_DIR / "rir_models_v3_5.joblib").is_file():
        _prepare_and_train()

    bundle = joblib.load(CACHE_DIR / "rir_models_v3_5.joblib")
    gate_thresh = float(bundle["gate_thresh"])
    rav_5c = [r for r in dp.load_ravdess_clean_records() if r["label_5c"] is not None]
    y_ev = np.asarray([r["label_5c"] for r in rav_5c if r["speaker_id"] in {f"RAV_{i:02d}" for i in range(21, 25)}])

    rir_results: Dict[str, Any] = {"val_gate_threshold": gate_thresh, "conditions": {}}
    print("[V3.5 RIR-Iso 2/2] Extracting & evaluating 6 stress conditions (176 clips/subprocess)...", flush=True)
    for cond_name in TEST_STRESS_PROFILES:
        for mode in ("raw", "derev"):
            ep = CACHE_DIR / f"rir_ev_{cond_name}_{mode}.npz"
            if not ep.is_file():
                subprocess.run([sys.executable, __file__, "--eval-part", cond_name, mode], check=True, cwd=str(AI_DIR))

        d_raw = np.load(CACHE_DIR / f"rir_ev_{cond_name}_raw.npz", allow_pickle=False)
        d_dr = np.load(CACHE_DIR / f"rir_ev_{cond_name}_derev.npz", allow_pickle=False)
        X198_raw, Xw_raw = d_raw["X198"], d_raw["Xw6"]
        X198_dr, Xw_dr = d_dr["X198"], d_dr["Xw6"]
        vad_ok = d_raw["vad_ok"].astype(bool)
        gate_mask = d_raw["tail_scores"] >= gate_thresh

        X198_gt = np.where(gate_mask[:, None], X198_dr, X198_raw)
        Xw_gt = np.where(gate_mask[:, None], Xw_dr, Xw_raw)

        def _eval_arm(mdl, X_in, t_s):
            probs = v32.apply_temperature(mdl.predict_proba(X_in), float(t_s))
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

        c_r = {
            "p2_vad_pass_rate": round(float(np.mean(vad_ok)), 4),
            "dereverb_gate_trigger_rate": round(float(np.mean(gate_mask)), 4),
            "M1_clean_base": _eval_arm(bundle["m1_clean"], X198_raw, bundle["t_m1_c"]),
            "M1_rir_uncond_derev": _eval_arm(bundle["m1_rir"], X198_dr, bundle["t_m1_r"]),
            "M1_rir_gated_derev": _eval_arm(bundle["m1_rir"], X198_gt, bundle["t_m1_r"]),
            "M3_ONNX_clean_base": _eval_arm(bundle["m3_clean"], np.hstack([X198_raw, Xw_raw]), bundle["t_m3_c"]),
            "M3_ONNX_rir_uncond_derev": _eval_arm(bundle["m3_rir"], np.hstack([X198_dr, Xw_dr]), bundle["t_m3_r"]),
            "M3_ONNX_rir_gated_derev": _eval_arm(bundle["m3_rir"], np.hstack([X198_gt, Xw_gt]), bundle["t_m3_r"]),
        }
        rir_results["conditions"][cond_name] = c_r
        print(
            f"  [RIR {cond_name}] gate={c_r['dereverb_gate_trigger_rate']*100:.0f}% | "
            f"M1: {c_r['M1_clean_base']['all_submitted_acc']*100:.1f}% -> {c_r['M1_rir_uncond_derev']['all_submitted_acc']*100:.1f}% / Gate={c_r['M1_rir_gated_derev']['all_submitted_acc']*100:.1f}% | "
            f"M3_ONNX: {c_r['M3_ONNX_clean_base']['all_submitted_acc']*100:.1f}% -> {c_r['M3_ONNX_rir_uncond_derev']['all_submitted_acc']*100:.1f}% / Gate={c_r['M3_ONNX_rir_gated_derev']['all_submitted_acc']*100:.1f}%",
            flush=True,
        )

    gkf_j = json.loads((OUTPUTS_DIR / "phase_v3_5_gkf24.json").read_text(encoding="utf-8"))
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

    full_out = {
        "phase": "CAREVORA Phase V3.5",
        "dataset_scope": "RAVDESS (n=1,056, 24 speakers, zero speaker overlap) — strictly segregated from CREMA-D and Sinhala",
        "speaker_independent_gkf24": gkf_j["speaker_independent_gkf24"],
        "paired_speaker_wilcoxon_tests": gkf_j["paired_speaker_wilcoxon_tests"],
        "rir_validation_actors_21_24": rir_results,
        "sinhala_research_prep": {
            "real_sinhala_elderly_human_clips": 0,
            "irb_erc_approval_status": "PENDING_SUBMISSION",
            "v34_draft_files_verified": len(draft_hashes),
            "v34_draft_files_expected": len(expected_drafts),
            "v34_draft_sha256": draft_hashes,
            "xlsr_300m_cached_locally": xlsr_present,
            "v34_empirical_acoustic_shift": v34_df["cross_language_acoustic_shift"],
            "sinhala_validation_claim_prohibited": True,
        },
        "elapsed_sec": round(time.perf_counter() - t0, 2),
    }
    (OUTPUTS_DIR / "phase_v3_5_eval_and_rir.json").write_text(json.dumps(full_out, indent=2), encoding="utf-8")
    print(f"[V3.5 RIR-Iso] Saved outputs/phase_v3_5_eval_and_rir.json cleanly in {full_out['elapsed_sec']}s.", flush=True)


if __name__ == "__main__":
    main()
