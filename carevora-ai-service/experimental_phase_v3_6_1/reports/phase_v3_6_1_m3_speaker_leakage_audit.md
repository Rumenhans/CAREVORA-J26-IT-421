# CAREVORA — Phase V3.6.1: M3 Speaker Leakage & Evaluation Integrity Audit

**Audit Type:** Isolated Read-Only Forensic Audit (`experimental_phase_v3_6_1/`)  
**Target Models Audited:**
- `experimental_phase_v3_5/artifacts/m3_w2v_6l_int8.onnx` (SHA-256: `a3926a5e8be0036c38fbc6bf30bdebeeaf0c522d03801534716a1039ec112472`)
- `experimental_phase_v3_4/artifacts/m3_w2v_6l_int8_state.pt` (SHA-256: `8300a63114825ded7a1cb7c35959f492fc641fea2104139bb419d44176c2a233`)
- `experimental_phase_v3_4/artifacts/m3_head_6l.joblib` (SHA-256: `423c5dcc5b90174d503c99f6c1df863df6989220e0d1bdd5f9fc8a31e6c8dc6d`)
- `experimental_phase_v3_3/checkpoints/v3_3_int8_6l_pruned.joblib` (SHA-256: `f2f1176b96d4b05a68179218fbfa0522dd98bcccfd7ee48d011c6f8a00a0365b`)
- `experimental_phase_v3_5/cache/rir_models_v3_5.joblib` (supplementary RIR check)

**Source Evidence JSON:** `carevora-ai-service/experimental_phase_v3_6_1/outputs/phase_v3_6_1_audit_results.json`

---

## 1. Executive Integrity Verdict

| Audit Dimension (RAVDESS Actors 21–24: `RAV_21`, `RAV_22`, `RAV_23`, `RAV_24`) | Direct Overlap in Serialized `m3_head_6l.joblib` / `m3_w2v_6l_int8.onnx`? | Indirect / Historical / Selection Exposure? | Forensic Status |
| :--- | :---: | :---: | :--- |
| **1. Backbone Model Training (`superb/wav2vec2-base-superb-er`, layers 0–5)** | **NO (0/4 speakers)** | No (LibriSpeech + IEMOCAP pretraining only; zero RAVDESS fine-tuning) | **VERIFIED — ZERO OVERLAP** |
| **2. Classification Head Training (`m3_head_6l.joblib` VotingClassifier)** | **NO (0/4 speakers, 0/176 clips)** | No (fit strictly on Actors 01–16, `n = 704`) | **VERIFIED — ZERO DIRECT OVERLAP** |
| **3. Feature Normalization (`StandardScaler` + `PCA` inside `ColumnTransformer`)** | **NO (0/4 speakers, 0/176 clips)** | No (fit strictly on Actors 01–16, `n = 704`; per-clip extraction only) | **VERIFIED — ZERO DIRECT OVERLAP** |
| **4. Probability Calibration (`temperature = 0.9475489568779993`)** | **NO (0/4 speakers, 0/176 clips)** | No (fit strictly on Actors 17–20, `n = 176`; recomputed diff `= 0.0`) | **VERIFIED — ZERO DIRECT OVERLAP** |
| **5. Threshold Selection (`rir_models_v3_5.joblib` gate `0.21524`; confidence sweep)** | **NO (0/4 speakers)** | **PARTIAL / INDIRECT** (RIR gate used Actors 17–20 only; however `voice_engine_v3_5_live.py` `target_active_rms = 0.038` was inspected on 6 `Actor_21` clips prior to implementation) | **PARTIALLY EXPOSED (NEW ENGINE ONLY)** |
| **6. Hyperparameter Tuning & Architecture Selection (`M0..M6` selection)** | **NO direct weight leakage** | **YES — INDIRECT SELECTION EXPOSURE** (Actors 21–24 were part of 24-speaker `GroupKFold-24` used to select M3 over M0–M6 in Phase V3.3, tagged `DEVELOPMENT_EXPOSED_IN_V1_SELECTION` in V1, and repeatedly evaluated in V3.3/V3.4/V3.5) | **DEVELOPMENT-EXPOSED (NOT A VIRGIN LOCKED TEST SET)** |

### Bottom-Line Epistemic Classification
- **Direct parameter/scaler/calibration leakage into `m3_head_6l.joblib` and `m3_w2v_6l_int8.onnx`:** **NONE (0/4 Actors 21–24 speakers; 0/176 clips)** — mathematically proven from serialized `StandardScaler.mean_`, `n_samples_seen_`, `PCA.n_samples_`, and exact temperature recomputation.
- **Independent locked-test status of Actors 21–24:** **NOT A VIRGIN LOCKED EXTERNAL TEST SET.** Because Actors 21–24 were historically exposed during Phase V1 evaluation (`DEVELOPMENT_EXPOSED_IN_V1_SELECTION` in `evaluation_datasets/voice_locked_protocol_v2.json`), participated in Phase V3.3 `GroupKFold-24` aggregate architecture selection (6 folds across all 24 actors; zero within-fold overlap, but all 24 speakers influenced choosing 6-layer pruned M3 over M0–M6), and were repeatedly scored across Phases V3.3–V3.5, any Actors 21–24 metric MUST be classified as **development-exposed / retrospective speaker-disjoint evaluation**, NOT an independent external locked-test benchmark.

---

## 2. Binary Checkpoint Forensics (Direct Weight & Parameter Verification)

Inspected actual serialized estimator attributes inside `experimental_phase_v3_4/artifacts/m3_head_6l.joblib` (exported directly from `experimental_phase_v3_3/checkpoints/v3_3_int8_6l_pruned.joblib` via `workstream_a_b_c_eval.py:237–239`) and cross-checked against `experimental_phase_v3_3/cache/ravdess_v3_3_198_and_int8.npz` (`n = 1,056`, 24 actors × 44 5-class clips):

| Forensic Check | Observed Value in Serialized `m3_head_6l.joblib` | Exact Comparison Against Partition | Conclusion |
| :--- | :--- | :--- | :--- |
| `pros_198_svm` `StandardScaler.n_samples_seen_` | **`704`** | `Actors 01–16 = 704`; `01–20 = 880`; `01–24 = 1,056` | Exact match to Actors 01–16 only |
| `pros_198_svm` `PCA.n_samples_` | **`704`** | `Actors 01–16 = 704` | Exact match to Actors 01–16 only |
| `w2v_160_lr` `StandardScaler.n_samples_seen_` | **`704`** | `Actors 01–16 = 704` | Exact match to Actors 01–16 only |
| `w2v_160_lr` `PCA.n_samples_` | **`704`** | `Actors 01–16 = 704` | Exact match to Actors 01–16 only |
| `joint_svm` `StandardScaler.n_samples_seen_` (both branches) | **`704`** | `Actors 01–16 = 704` | Exact match to Actors 01–16 only |
| `pros_198` `StandardScaler.mean_` max abs diff vs `Actors 01–16` | **`5.73 × 10⁻⁴`** | vs `01–20`: `7.6284`; vs `01–24`: `14.6780` | Confirms Actors 01–16 exclusively (float32/float64 rounding only) |
| `w2v_1536` `StandardScaler.mean_` max abs diff vs `Actors 01–16` | **`1.19 × 10⁻⁶`** | vs `01–20`: `0.0186`; vs `01–24`: `0.0287` | Confirms Actors 01–16 exclusively |
| Serialized `temperature` | **`0.9475489568779993`** | Recomputed on `Actors 17–20` (`n = 176`): **`0.9475489569`** (abs diff **`0.0`**) | Confirms temperature scaler fit strictly on Actors 17–20 |
| `m3_head_6l.joblib` classes | `['ANG', 'FEA', 'HAP', 'NEU', 'SAD']` | 5-class only (`DIS` excluded) | Identical to `v3_3_int8_6l_pruned.joblib` |
| `rir_models_v3_5.joblib` (`m3_clean` / `m3_rir`) | `n_samples_seen_ = 704` / `1,408` | `704` clean + `704` synthetic RIR from Actors 01–16; `gate_thresh = 0.21524` from Actors 17–20 (`val_records[:60]`) | Zero Actors 21–24 weight or gate overlap |

### Source Code Lineage Verified
- **Feature Extraction (`experimental_phase_v3_3/prepare_v3_3_cache.py:80–122`):** Per-clip extraction only (`use_agc_w2v = False` for RAVDESS); no cross-clip or corpus-level scaling occurs before cache creation.
- **Fixed-Split Training & Calibration (`experimental_phase_v3_3/run_phase_v3_3_experiments.py:685–700`):**
  - `m_tr = splits == "v2_train"` (`RAV_01..RAV_16`, `n = 704`) -> `m_v.fit(X_full[m_tr], y[m_tr])`
  - `m_val = splits == "v2_dev"` (`RAV_17..RAV_20`, `n = 176`) -> `t_val = v32.fit_temperature_scaler(m_v.predict_proba(X_full[m_val]), y[m_val], CLASSES_5)`
  - `m_ev = splits == "v2_quarantined_eval"` (`RAV_21..RAV_24`, `n = 176`) -> excluded from `fit` and `fit_temperature_scaler`.
- **ONNX Export (`experimental_phase_v3_4/scripts/workstream_a_b_c_eval.py:227–240` & `experimental_phase_v3_5/scripts/onnx_m3_verify.py`):** Prunes pretrained `superb/wav2vec2-base-superb-er` to 6 encoder layers and applies post-training dynamic INT8 quantization (`MatMul`/`Gemm`), without weight fine-tuning on RAVDESS.

---

## 3. Complete 24-Speaker Overlap & Exposure Table

| Speaker ID | Gender | 5C Clips | DIS Clips | Fixed Split (`m3_head_6l.joblib`) | In M3 Head Weights? | In M3 Scaler / PCA? | In Temp Calibration? | In RIR Gate Threshold? | In Phase V3.3 `GroupKFold-24` Arch Selection? | Historical Phase V1 Exposure (`dataset_protocol.py`) |
| :--- | :---: | :---: | :---: | :--- | :---: | :---: | :---: | :---: | :---: | :--- |
| `RAV_01` | Male | 44 | 8 | `v2_train` | **Yes** | **Yes** | No | No | Yes (Fold 5 test / Folds 0–4 train) | `V1_MODEL_2_AND_3_TRAIN_CV` |
| `RAV_02` | Female | 44 | 8 | `v2_train` | **Yes** | **Yes** | No | No | Yes (Fold 4 test / others train) | `V1_MODEL_2_AND_3_TRAIN_CV` |
| `RAV_03` | Male | 44 | 8 | `v2_train` | **Yes** | **Yes** | No | No | Yes (Fold 3 test / others train) | `V1_MODEL_2_AND_3_TRAIN_CV` |
| `RAV_04` | Female | 44 | 8 | `v2_train` | **Yes** | **Yes** | No | No | Yes (Fold 2 test / others train) | `V1_MODEL_2_AND_3_TRAIN_CV` |
| `RAV_05` | Male | 44 | 8 | `v2_train` | **Yes** | **Yes** | No | No | Yes (Fold 1 test / others train) | `V1_MODEL_2_AND_3_TRAIN_CV` |
| `RAV_06` | Female | 44 | 8 | `v2_train` | **Yes** | **Yes** | No | No | Yes (Fold 0 test / others train) | `V1_MODEL_2_AND_3_TRAIN_CV` |
| `RAV_07` | Male | 44 | 8 | `v2_train` | **Yes** | **Yes** | No | No | Yes (Fold 5 test / others train) | `V1_MODEL_2_AND_3_TRAIN_CV` |
| `RAV_08` | Female | 44 | 8 | `v2_train` | **Yes** | **Yes** | No | No | Yes (Fold 4 test / others train) | `V1_MODEL_2_AND_3_TRAIN_CV` |
| `RAV_09` | Male | 44 | 8 | `v2_train` | **Yes** | **Yes** | No | No | Yes (Fold 3 test / others train) | `V1_MODEL_2_AND_3_TRAIN_CV` |
| `RAV_10` | Female | 44 | 8 | `v2_train` | **Yes** | **Yes** | No | No | Yes (Fold 2 test / others train) | `V1_MODEL_2_AND_3_TRAIN_CV` |
| `RAV_11` | Male | 44 | 8 | `v2_train` | **Yes** | **Yes** | No | No | Yes (Fold 1 test / others train) | `V1_MODEL_2_AND_3_TRAIN_CV` |
| `RAV_12` | Female | 44 | 8 | `v2_train` | **Yes** | **Yes** | No | No | Yes (Fold 0 test / others train) | `V1_MODEL_2_AND_3_TRAIN_CV` |
| `RAV_13` | Male | 44 | 8 | `v2_train` | **Yes** | **Yes** | No | No | Yes (Fold 5 test / others train) | `V1_MODEL_2_AND_3_TRAIN_CV` |
| `RAV_14` | Female | 44 | 8 | `v2_train` | **Yes** | **Yes** | No | No | Yes (Fold 4 test / others train) | `V1_MODEL_2_AND_3_TRAIN_CV` |
| `RAV_15` | Male | 44 | 8 | `v2_train` | **Yes** | **Yes** | No | No | Yes (Fold 3 test / others train) | `V1_MODEL_2_AND_3_TRAIN_CV` |
| `RAV_16` | Female | 44 | 8 | `v2_train` | **Yes** | **Yes** | No | No | Yes (Fold 2 test / others train) | `V1_MODEL_2_AND_3_TRAIN_CV` |
| `RAV_17` | Male | 44 | 8 | `v2_dev` | No | No | **Yes** | **Yes** | Yes (Fold 1 test / others train) | `V1_MODEL_2_AND_3_TRAIN_CV` |
| `RAV_18` | Female | 44 | 8 | `v2_dev` | No | No | **Yes** | **Yes** | Yes (Fold 0 test / others train) | `V1_MODEL_2_AND_3_TRAIN_CV` |
| `RAV_19` | Male | 44 | 8 | `v2_dev` | No | No | **Yes** | **Yes** | Yes (Fold 5 test / others train) | `V1_MODEL_2_AND_3_TRAIN_CV` |
| `RAV_20` | Female | 44 | 8 | `v2_dev` | No | No | **Yes** | **Yes** | Yes (Fold 4 test / others train) | `V1_MODEL_2_AND_3_TRAIN_CV` |
| **`RAV_21`** | Male | 44 | 8 | **`v2_quarantined_eval`** | **No** | **No** | **No** | **No** | **Yes (Fold 3 test / Folds 0,1,2,4,5 train)** | **`DEVELOPMENT_EXPOSED_IN_V1_SELECTION`** *(+ 6 clips inspected prior to `voice_engine_v3_5_live.py`)* |
| **`RAV_22`** | Female | 44 | 8 | **`v2_quarantined_eval`** | **No** | **No** | **No** | **No** | **Yes (Fold 2 test / Folds 0,1,3,4,5 train)** | **`DEVELOPMENT_EXPOSED_IN_V1_SELECTION`** |
| **`RAV_23`** | Male | 44 | 8 | **`v2_quarantined_eval`** | **No** | **No** | **No** | **No** | **Yes (Fold 1 test / Folds 0,2,3,4,5 train)** | **`DEVELOPMENT_EXPOSED_IN_V1_SELECTION`** |
| **`RAV_24`** | Female | 44 | 8 | **`v2_quarantined_eval`** | **No** | **No** | **No** | **No** | **Yes (Fold 0 test / Folds 1,2,3,4,5 train)** | **`DEVELOPMENT_EXPOSED_IN_V1_SELECTION`** |

### GroupKFold-24 Fold Integrity Check
Across all 6 folds of `GroupKFold(n_splits=6)` (`n_train = 880`, `n_test = 176` per fold), `train_test_speaker_overlap` is **`[]` (strictly empty)**. However, because `RAV_21..RAV_24` were evaluated inside the aggregate 24-speaker OOF score used to pick M3 over M0–M6, and were previously exposed in V1, they represent **development-exposed speakers** — true external generalization requires unseen speakers from external corpora (full 91-speaker CREMA-D) and IRB-approved real Sinhala elderly speech (`n = 0` currently available).
