# CAREVORA — Phase V3.7: Participant-Disjoint Evaluation Protocol

**Implementation Backed By:** `experimental_phase_v3_7/framework/` (`audio_conditions.py`, `dataset_validator.py`, `metrics_and_calibration.py`, `model_registry.py`)  
**Self-Verification Status:** `6 / 6` automated framework integrity tests PASSED (`experimental_phase_v3_7/outputs/phase_v3_7_framework_verification.json`)

---

## 1. Anti-Leakage Split Architecture (`train` / `val` / `locked_test`)

Every Sinhala elderly dataset ingested into V3.7 MUST pass through `framework/dataset_validator.py` before any training, feature scaling, or model comparison occurs:

| Leakage Vector | Technical Prevention Mechanism Enforced in Code | Verification Check |
| :--- | :--- | :--- |
| **1. Speaker Leakage** | `build_disjoint_splits()` groups all utterances strictly by `speaker_id` (stratified by `age_band` and `sex`) before allocating speakers `60% train / 20% val / 20% locked_test`. | `assert sa.isdisjoint(sb)` across `(train, val)`, `(train, locked_test)`, `(val, locked_test)`. |
| **2. Recording / Session Leakage** | Every recording session carries a unique `session_id` bound to exactly one `speaker_id`. All sessions of a participant land in the same split; shared cross-speaker `session_id` raises `ValueError`. | `assert sessa.isdisjoint(sessb)` across all split pairs. |
| **3. Duplicate & Near-Duplicate Clip Leakage** | `validate_manifest_records()` computes exact raw-file `audio_sha256` AND coarse waveform `perceptual_hash` (`compute_waveform_perceptual_hash`) across the entire corpus and drops duplicates before splitting. | `assert shaa.isdisjoint(shab)` + zero duplicate pairs across splits. |
| **4. Normalization & Calibration Leakage** | All feature scalers (`StandardScaler`), `PCA`, and feature selectors fit **exclusively inside `train`**. Post-hoc 1-parameter Temperature Scaling (`fit_temperature_scaler_val_only`) fits **exclusively inside `val`**. | Frozen scaler/PCA `n_samples_seen_` audited to match `len(train)` exactly; `temperature` verified strictly on `val`. |
| **5. Test-Set-Informed Model Selection** | `LockedTestSeal` blocks all access to `locked_test` (`RuntimeError: LOCKED_TEST_VIOLATION`) until `freeze_model_selection(config_payload)` hashes and locks the final model, hyperparameters, threshold, and temperature. Single-use unseal (`unsealed_count <= 1`) prohibits repeated tuning on `locked_test`. | Logged immutable `locked_test_manifest_sha256` and `frozen_model_config_sha256`. |

### Provenance Quarantine Rules
- **Strictly excluded from genuine Sinhala elderly evaluation:**
  - `data/sinhala_emotional` (`SIN_01`, 1 single speaker — 100% identity leakage).
  - `data/sinhala_multispeaker` (2 synthetic Edge Neural TTS voices — not human speech).
  - `data/vocal` (synthetic 30-dim Gaussian PCA — no waveforms).
  - `data/ravdess/audio_speech` Actors 21–24 (North American English young adults; development-exposed in V1 & V3.3 `GroupKFold-24`).
  - Any clip labeled `DIS` / RAVDESS code `07` mapped as elderly `Confusion` (`PROHIBITED_DIS_MAPPING`).

---

## 2. Primary Reference Audio Condition & Model Comparison Design

1. **Primary Reference Audio Condition (`audio_conditions.py`):**
   - `original_16k_mono_dc_removed_only`: NaN sanitization, DC offset removal, and linear-phase polyphase resampling to `16,000 Hz` mono ONLY.
   - **Prohibited on primary path:** Arbitrary fixed-target gain matching and arbitrary high-pass filtering (enforced via runtime `ValueError` in `prepare_primary_reference_audio`).
   - Any future gain-robustness evaluation (e.g., far-field `Channel B` vs near-field `Channel A`) is evaluated as a **separate secondary condition** with identical clip IDs and denominators, never substituted for the primary reference condition.
2. **Paired Model Comparison Matrix (Identical Splits, Identical Denominators):**
   - **Baseline 1 (`M3_Baseline_6L_ONNX_5C`):** Existing read-only English M3 baseline (measures exact zero-shot cross-lingual gap on Sinhala elderly speech).
   - **Baseline 2 (`Lightweight_Acoustic_Prosodic_Baseline`):** 198-dim acoustic/prosodic baseline (read-only baseline AND, once `SUFFICIENT` Sinhala data exist, leak-free `train`-only refit with `val`-only temperature scaling).
   - **Candidate 3 (`Sinhala_SSL_XLS_R_300M` [Apache-2.0] / `Sinhala_SSL_Whisper_Small_Encoder` [MIT] / academic-only `Sinhala_SSL_MMS_300M` [CC-BY-NC-4.0]):** Frozen-layer probes or parameter-efficient adaptation trained strictly on `train` (with speaker-disjoint inner GroupKFold inside `train` for regularization selection), calibrated strictly on `val`.
   - **Candidate 4 (`Multimodal_Voice_Feature_Fusion`):** Evaluated ONLY if verified independent Sinhala data satisfy sufficiency thresholds AND validated local Sinhala ASR exists; must outperform acoustic-only candidates on speaker-clustered paired tests before adoption.

---

## 3. Mandatory Reported Metrics (`metrics_and_calibration.py`)

For every model passing data sufficiency, report **all** of the following metrics on `val` (during selection) and once on `locked_test` (after freezing):

| Metric Group | Exact Metrics Reported | Methodological Safeguard |
| :--- | :--- | :--- |
| **Discrimination** | Overall **Accuracy**, **Macro-F1**, **UAR** (Balanced Accuracy / Macro Recall) | Reported over the **exact same clip denominator** across all compared models; never compare mismatched denominators. |
| **Per-Class Performance** | Per-class **Precision**, **Recall**, **F1**, **Support**, and **Predicted Count** for all 5 classes (`ANG, FEA, HAP, NEU, SAD`) | Highlights `SAD` vs `NEU` and `FEA` confusions explicitly rather than hiding behind overall accuracy. |
| **Error Structure** | Full `5×5` (or `5×6` with `ABSTAIN_UNCERTAIN`) **Confusion Matrix** | Shows exact directional misclassifications (e.g., `SAD -> NEU`, `FEA -> SAD`). |
| **Calibration** | **10-bin ECE**, **MCE**, **Multiclass Brier Score**, **NLL (Log-Loss)**, **Mean Confidence** | Reported both raw and after `val`-only Temperature Scaling; prevents overconfident mispredictions. |
| **Uncertainty / Abstention** | **Model Abstain Rejection Rate** (at pre-registered `val`-tuned threshold) AND **Human `UNCERTAIN`/`MIXED` Rate** | Explicitly distinguishes clips abstained by the model vs clips deemed ambiguous by blinded human raters. |
| **Statistical Uncertainty** | **Speaker-Clustered Bootstrap 95% Confidence Intervals** (`n_boot = 2,000`–`5,000`, resampling whole speakers with replacement) for Accuracy, Macro-F1, and UAR | Treats the **speaker**, not the clip, as the independent sampling unit; reports paired speaker-level Wilcoxon signed-rank tests for model comparisons. |
| **Subgroup Breakdown** | Stratified metrics by **age band (`60–74`, `75–84`, `85+`)**, **sex**, **mic distance (near vs far)**, and **presbyphonia/hearing-aid flag** | Surfaces demographic or vocal-aging bias before any clinical or pilot consideration. |

---

## 4. Mandatory `INSUFFICIENT_DATA` Stopping Rule

To prevent publishing or acting on noisy, misleading accuracy numbers from underpowered cohorts, `dataset_validator.check_data_sufficiency()` and `metrics_and_calibration.evaluate_predictions_v3_7()` automatically return **`status: "INSUFFICIENT_DATA"`** (suppressing headline accuracy) whenever ANY of the following holds:

1. Total independent genuine Sinhala elderly speakers `< 20`.
2. Any split has fewer independent speakers than required (`train < 10`, `val < 5`, `locked_test < 5`).
3. Any of the 5 core emotion classes (`ANG, FEA, HAP, NEU, SAD`) has `< 15` consensus clips in `val` or `< 15` consensus clips in `locked_test`.
4. Blinded double-annotation agreement falls below `Cohen's kappa < 0.65` (flags benchmark quality gate failure).

**Current Repository Audit Result (Verified by `run_v3_7_framework_verification.py`):**
- Genuine Sinhala elderly corpus (`n = 0` speakers, `n = 0` clips): **`INSUFFICIENT_DATA`**.
- Local CREMA-D cache (`n = 2` speakers, `n = 10` clips): **`INSUFFICIENT_DATA`**.
- Local `sinhala_emotional` (`n = 1` speaker `SIN_01`): **`QUARANTINED_SINGLE_SPEAKER` / `INSUFFICIENT_DATA`**.
- Local `sinhala_multispeaker` (`2` Edge Neural TTS voices): **`QUARANTINED_SYNTHETIC_TTS`**.
