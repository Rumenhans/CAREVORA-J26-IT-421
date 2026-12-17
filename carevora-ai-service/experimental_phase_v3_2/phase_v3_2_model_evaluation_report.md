# CAREVORA — Phase V3.2 Model Evaluation & Calibration Report

**Experiment ID:** `carevora_phase_v3_2_eval_cal_v1` (Seed `42`, CPU-Only, Offline HuggingFace Mode)  
**Production Safety Lock:** `DEFAULT_VOICE_PIPELINE = "legacy"`, `pilot_enabled = false`, zero production files or model checkpoints modified, zero clinical claims made.  
**Artifacts Generated:**
- Report: `carevora-ai-service/experimental_phase_v3_2/phase_v3_2_model_evaluation_report.md` (mirrored at repo root `phase_v3_2_model_evaluation_report.md`)
- Full Raw Metrics JSON: `carevora-ai-service/experimental_phase_v3_2/phase_v3_2_metrics.json` (mirrored at repo root `phase_v3_2_metrics.json`)
- Reproducible Config & Runner: `carevora-ai-service/experimental_phase_v3_2/v3_2_config.json`, `run_phase_v3_2_evaluation.py`
- Visualizations: `carevora-ai-service/experimental_phase_v3_2/outputs/phase_v3_2_confusion_matrices.png`, `carevora-ai-service/experimental_phase_v3_2/outputs/phase_v3_2_reliability_and_coverage.png`

---

## 1. Executive Four-Model Comparison

| Model / Pipeline | Evaluation Protocol | Coverage (Acc. Samples) | Accuracy (All / Acc.) | Macro-F1 (All / Acc.) | UAR (Acc.) | ECE (10-bin) | Brier Score | Median / P95 CPU Latency | Peak RSS (MB) |
| :--- | :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **1. Production `legacy`** | Fixed Eval Actors 21–24 (`5C`, `n=176`) | 79.55% (140/176) | 43.18% / 54.29% | 47.24% / 53.56% | 53.27% | 0.1781 | 0.6890 | 255.32 / 290.88 ms | 211.05 |
| **2. V3.1 Combined (Quarantined `RAVDESS 6C`)** | Fixed Eval Actors 21–24 (`5C`, `n=176`) | 90.91% (160/176; 16 `DIS`) | 53.41% / 58.75% | 55.57% / 58.53% | 58.80% | 0.2767 | 0.6561 | **44.62 / 51.41 ms** | 213.17 |
| **3. Exp 4: Wav2Vec2 Probe (Uncalibrated)** | 6-Fold `GroupKFold` 24 Speakers (`5C`, `n=1,056`) | 100.0% | 67.05% / 67.05% | 65.21% / 65.21% | 65.38% | 0.0892 | 0.4805 | 623.38 / 692.67 ms | 963.28 |
| **3b. Exp 4: Wav2Vec2 Probe (Nested Temp-Scaled, mean `T=0.813`)** | 6-Fold `GroupKFold` 24 Speakers (`5C`, `n=1,056`) | 100.0% | 67.05% / 67.05% | 65.21% / 65.21% | 65.38% | **0.0353** | 0.4713 | ~623 ms | 963.28 |
| **4. Exp 5: Wav2Vec2 + Prosody (Uncalibrated)** | 6-Fold `GroupKFold` 24 Speakers (`5C`, `n=1,056`) | 100.0% | 69.13% / 69.13% | 66.74% / 66.74% | 67.12% | 0.1540 | 0.4632 | 626.04 / 707.28 ms | 1041.30 |
| **4b. Exp 5: Wav2Vec2 + Prosody (Nested Temp-Scaled, mean `T=0.628`)** | 6-Fold `GroupKFold` 24 Speakers (`5C`, `n=1,056`) | 100.0% | **69.13% / 69.13%** | **66.74% / 66.74%** | **67.12%** | **0.0529** | **0.4261** | ~626 ms | 1041.30 |

*Fixed Actors 21–24 (`n=176`) head-to-head reference for Exp 4 & Exp 5 (ValCal fit strictly on Actors 17–20):*  
- `Exp 4 (TempScaled, T=0.816)`: **71.02% Acc**, **69.89% MF1**, **70.00% UAR**, `ECE=0.1307`, `Brier=0.4210`.  
- `Exp 5 (TempScaled, T=0.653)`: **71.59% Acc**, **69.91% MF1**, **70.00% UAR**, `ECE=0.0955`, `Brier=0.4025`.  
- *(Note: `V3.1 unquarantined` with `carevora_vocal_sinhala_model.joblib` scores 60.80% / ECE=0.0703 on Actors 21–24, but remains excluded/quarantined for safety due to single-speaker + synthetic TTS contamination.)*

---

## 2. Dataset Integrity & Provenance Audit

| Corpus / Asset | Clips / Vectors | Speakers / Voices | Provenance Category | Class Distribution | Evaluation Status in Phase V3.2 |
| :--- | :---: | :---: | :--- | :--- | :--- |
| **`data/ravdess/audio_speech` (5C)** | **1,056** | **24 real human actors** (`RAV_01`–`RAV_24`, 12M/12F) | **Real Human Acted** (Young-adult English) | `ANG=192, FEA=192, HAP=192, NEU=288, SAD=192` | Primary 6-fold `GroupKFold` (4 speakers/fold, 0 speaker overlap) & fixed split (`01–16` train / `17–20` val-cal / `21–24` eval, disclosing V1 exposure on `21–24`). |
| **`data/ravdess/audio_speech` (6C)** | **1,248** | **24 real human actors** | **Real Human Acted** | `ANG=192, DIS=192, FEA=192, HAP=192, NEU=288, SAD=192` | Used for 5C-vs-6C (`DIS`) compatibility audit (`Actors 21–24`, `n=208`). `08 surprised` (192 clips) excluded. |
| **Cached `CREMA-D` HF Snapshot** | 10 total / **8 in 5C** | **2 unexposed actors** (`CREMA_1077`, `CREMA_1078`) | **Real Human Acted** (Underpowered cache; NOT full CREMA-D) | 5C: `8` clips (+ `2` DIS) | Exploratory unexposed sanity check ONLY (`Exp 4 = 25.00%`, `Exp 5 = 37.50%`); non-generalizable (`n=8`). |
| **`data/sinhala_emotional` (`jithara`)** | 499 | **1 human speaker** (`SIN_01`) | Single-speaker human (leakage across clip splits) | 5 classes (`ANG, FEA, HAP, NEU, SAD`) | Excluded from cross-speaker claims due to 100% speaker overlap in historical 80/20 splits. |
| **`data/sinhala_multispeaker`** | 540 | **2 synthetic TTS voices** (`si-LK-SameeraNeural`, `ThiliniNeural`) | **Synthetic Edge Neural TTS** + DSP gain/tremor | 5 classes | Explicitly classified synthetic TTS — **NOT** genuine human speech. |
| **`data/vocal` (30-dim PCA)** | 36,000 vectors | 0 (synthetic vectors) | **Synthetic Gaussian PCA** around CREMA-D centroids | 6 classes | Excluded from waveform benchmarks. |
| **Real Sinhala Elderly Speech** | **0** | **0** | Consented Real Elderly Human | None | **0 real Sinhala elderly clips exist locally — no Sinhala or elderly validation is claimed.** |

---

## 3. Per-Class Performance & Confusion Matrices

### A. GroupKFold-24 Speaker Out-of-Fold (`Exp 4` & `Exp 5`, Temp-Scaled, `n = 1,056`)

| Emotion | `Exp 4` Prec / Rec / F1 (`n=1,056`) | `Exp 5` Prec / Rec / F1 (`n=1,056`) | `Prod Legacy` (Accepted `n=140`) F1 | `V3.1 Pilot` (Accepted `n=160`) F1 |
| :--- | :---: | :---: | :---: | :---: |
| **`ANG`** (`192`) | 0.6853 / 0.8281 / 0.7500 | **0.7692 / 0.8333 / 0.8000** | 0.7333 | 0.8000 |
| **`FEA`** (`192`) | 0.7232 / 0.6667 / 0.6938 | **0.6897 / 0.7292 / 0.7089** | 0.4255 | 0.5667 |
| **`HAP`** (`192`) | 0.6351 / 0.4896 / 0.5529 | **0.6346 / 0.5156 / 0.5690** | 0.5111 | 0.4304 |
| **`NEU`** (`288`) | 0.6676 / 0.8368 / 0.7427 | **0.6835 / 0.8924 / 0.7741** | 0.5581 | 0.6176 |
| **`SAD`** (`192`) | 0.6232 / 0.4479 / **0.5212** | 0.6549 / 0.3854 / 0.4852 | 0.4500 | 0.5116 |

*Key Diagnostic Confusion Pattern:* Both `Exp 4` and `Exp 5` achieve strong `ANG`, `NEU`, and `FEA` discrimination, but **`SAD` recall drops to `38.54%` (`Exp 5`) and `44.79%` (`Exp 4`)** because quiet low-energy `SAD` clips are heavily confused with `NEU` (`79/192` in `Exp 5`, `68/192` in `Exp 4`). Confusion matrices for all 4 systems are rendered in [`outputs/phase_v3_2_confusion_matrices.png`](carevora-ai-service/experimental_phase_v3_2/outputs/phase_v3_2_confusion_matrices.png).

---

## 4. Per-Speaker Generalization & Nested Fold Results (`GroupKFold`, 24 Speakers)

### Outer Fold Breakdown (`Exp 5` vs `Exp 4`, Nested Inner-4-Fold Calibration)

| Fold | Held-Out Test Speakers (`n=176`) | `Exp 4` Acc | `Exp 4` ECE Raw -> Temp | `Exp 5` Acc | `Exp 5` ECE Raw -> Temp | Fitted $T$ (`Exp 5`) |
| :---: | :--- | :---: | :---: | :---: | :---: | :---: |
| 0 | `RAV_06, RAV_12, RAV_18, RAV_24` | 71.02% | 0.1128 -> 0.0910 | 71.02% | 0.1690 -> 0.0865 | 0.6205 |
| 1 | `RAV_05, RAV_11, RAV_17, RAV_23` | 59.66% | 0.0862 -> 0.1053 | 63.07% | 0.1171 -> 0.0932 | 0.6015 |
| 2 | `RAV_04, RAV_10, RAV_16, RAV_22` | 65.34% | 0.0869 -> 0.0669 | 71.02% | 0.1855 -> 0.1050 | 0.6457 |
| 3 | `RAV_03, RAV_09, RAV_15, RAV_21` | 68.18% | 0.1118 -> 0.0819 | 66.48% | 0.1500 -> 0.0879 | 0.6375 |
| 4 | `RAV_02, RAV_08, RAV_14, RAV_20` | 69.89% | 0.1203 -> 0.0639 | 71.59% | 0.1731 -> 0.0687 | 0.6292 |
| 5 | `RAV_01, RAV_07, RAV_13, RAV_19` | 68.18% | 0.0893 -> 0.0581 | 71.59% | 0.1769 -> 0.0633 | 0.6310 |
| **Overall OOF** | **24 Speakers (`n=1,056`)** | **67.05%** (`CI [63.16, 70.74]`) | **0.0892 -> 0.0353** | **69.13%** (`CI [65.15, 72.63]`) | **0.1540 -> 0.0529** | **`0.6276 ± 0.0140`** |

- **Per-Speaker Accuracy Variance (`44` clips/speaker):**  
  - `Exp 4`: `mean = 67.05%, std = 9.91%`, range `47.73%` (`RAV_10, RAV_23`) to `81.82%` (`RAV_15, RAV_21`).  
  - `Exp 5`: `mean = 69.13%, std = 9.48%`, range `47.73%` (`RAV_10`) / `50.00%` (`RAV_09`) to `86.36%` (`RAV_22`) / `81.82%` (`RAV_24`).

---

## 5. Calibration Comparison & Selective Coverage-vs-Accuracy

### Calibration Method Comparison (`GroupKFold`, `n = 1,056`)

| Model | Calibration Method | Accuracy | Macro-F1 | ECE | MCE | Brier | NLL | Overconf. Gap |
| :--- | :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **`Exp 4`** | Uncalibrated | 67.05% | 65.21% | 0.0892 | 0.2210 | 0.4805 | 0.9083 | -0.0892 (underconfident) |
| **`Exp 4`** | **Temperature Scaling** (`T=0.813`) | **67.05%** | **65.21%** | **0.0353** | 0.1101 | **0.4713** | **0.8985** | -0.0353 |
| **`Exp 4`** | Sigmoid Platt OvR | 65.44% | 62.85% | 0.0437 | **0.0836** | 0.4801 | 0.9300 | -0.0400 |
| **`Exp 4`** | Isotonic OvR | 65.81% | 64.54% | 0.0227 | 0.2193 | 0.4769 | 0.9767 | +0.0010 |
| **`Exp 5`** | Uncalibrated | 69.13% | 66.74% | 0.1540 | 0.7271 | 0.4632 | 0.8744 | -0.1540 (soft-vote averaging flattens peaks) |
| **`Exp 5`** | **Temperature Scaling** (`T=0.628`) | **69.13%** | 66.74% | **0.0529** | 0.7254 | **0.4261** | **0.8027** | -0.0253 |
| **`Exp 5`** | Sigmoid Platt OvR | 69.32% | 67.13% | 0.0684 | 0.7149 | 0.4348 | 0.8257 | -0.0611 |
| **`Exp 5`** | Isotonic OvR | 69.51% | **68.51%** | 0.0407 | **0.1026** | 0.4314 | 0.8643 | -0.0173 |

*Why Temperature Scaling wins for `Exp 5`:* `Exp 5` averages probabilities across three branches (`[1.0, 1.3, 1.5]`), making raw probabilities overly diffuse (`-0.1540` underconfidence gap; at threshold `0.70`, raw uncalibrated `Exp 5` rejects `96.12%` of samples!). Single-parameter Temperature Scaling ($T \approx 0.63$) preserves rank order (`0` accuracy distortion), cuts **ECE by 65.6% (`0.1540 -> 0.0529`)**, minimizes **Brier (`0.4261`) and NLL (`0.8027`)**, whereas Isotonic OvR degrades NLL both in GroupKFold (`0.8643`) and fixed validation (`1.5502`) due to small-bin step overfitting. See [`outputs/phase_v3_2_reliability_and_coverage.png`](carevora-ai-service/experimental_phase_v3_2/outputs/phase_v3_2_reliability_and_coverage.png).

### Coverage vs. Accuracy Trade-Off (`Exp 5` Temp-Scaled vs `V3.1`)

| Confidence Threshold | `Exp 5` (Temp-Scaled) Coverage | `Exp 5` Accepted Acc / MF1 | `V3.1 Quarantined` Coverage | `V3.1` Accepted Acc / MF1 |
| :---: | :---: | :---: | :---: | :---: |
| `0.00` (No gate) | 100.0% (`1,056/1,056`) | 69.13% / 66.74% | 90.91% (`160/176` non-`DIS`) | 58.75% / 58.53% |
| `0.40` | 96.31% (`3.69%` rej.) | 70.01% / 67.34% | 90.91% | 58.75% / 58.53% |
| **`0.50`** | **82.67%** (`17.33%` rej.) | **74.11% / 69.99%** | 89.77% | 58.86% / 58.89% |
| **`0.60`** | **65.72%** (`34.28%` rej.) | **80.98% / 74.14%** | 87.50% | 59.74% / 59.95% |
| `0.70` | 46.88% (`53.12%` rej.) | 85.86% / 68.53% | 84.66% | 59.73% / 60.08% |
| `0.80` | 23.30% (`76.70%` rej.) | 93.50% / 60.06% | 73.86% | 64.62% / 63.93% |

Note that above `0.70`, Macro-F1 drops for `Exp 5` (`68.53% -> 60.06%`) because harder minority classes (`SAD`, `HAP`) are disproportionately abstained while `NEU`/`ANG` dominate high-confidence predictions — reinforcing why `0.45–0.55` (post-Temp-Scaling) is the balanced operating band.

---

## 6. Class Mapping & `DIS` (5-Class vs. 6-Class) Investigation

- **Source -> Target Mapping:**  
  - `RAVDESS`: `01 neutral` & `02 calm -> NEU` ("Calm"), `03 happy -> HAP` ("Happy"), `04 sad -> SAD` ("Sad"), `05 angry -> ANG` ("Angry"), `06 fearful -> FEA` ("Fear"), `07 disgust -> DIS` ("Confused", present ONLY in legacy 30-PCA and 6-class `carevora_vocal_ravdess_model.joblib`), `08 surprised` excluded (`192` clips).  
  - `Exp 4` / `Exp 5` & `carevora_vocal_sinhala_model.joblib` operate strictly in **5 classes** (`ANG, FEA, HAP, NEU, SAD`), omitting `DIS`.
- **Empirical Impact of `DIS` on `V3.1` (`carevora_vocal_ravdess_model.joblib`):**  
  - On **native 6-class `Actors 21–24` (`n=208`)**: Accuracy = **50.00%**, Macro-F1 = **49.16%**, `ECE = 0.3244`; `DIS` per-class metrics are poor (`Precision = 0.3846`, `Recall = 0.3125`, `F1 = 0.3448`, `26` predicted `DIS` across 208 clips).  
  - On **5-class `Actors 21–24` (`n=176`, zero `DIS` ground truth)**: `carevora_vocal_ravdess_model.joblib` predicts `DIS` as top-1 on **`16/176` (`9.09%`)** clips (`53.41%` all-submitted / `58.75%` accepted-only).  
  - **Explicit 5C Renormalization Diagnostic (`drop DIS -> renormalize 5C`):** Accuracy shifts to `56.25%` (`55.81%` MF1) and `ECE` worsens to `0.3029`. Silently discarding or remapping `DIS` without explicit documentation is rejected because it misstates out-of-distribution errors and still leaves severe overconfidence.

---

## 7. CPU-Only Latency & Memory Report

Measured in isolated fresh Python processes on **Windows 11 (`Intel64 Family 6 Model 154 Stepping 4, GenuineIntel`, 12 logical CPU cores, CUDA `False`, `torch 2.14.0+cpu`, `transformers 5.17.0`, `sklearn 1.6.1`, `scipy 1.18.1`, `numpy 2.5.0`)** across `25` clean 48 kHz RAVDESS clips after `3` warmup runs (`torch.set_num_threads(4)` for Wav2Vec2):

| Model | Cold Load (ms) | Mean / Median / P95 E2E Latency (ms) | Feature Extraction vs. Head | RSS Before -> After Load -> Peak (MB) |
| :--- | :---: | :---: | :---: | :---: |
| **`Prod_Legacy`** | 86.96 | 251.97 / 255.32 / 290.88 | 251.97 / ~0 ms (combined) | 181.27 -> 195.95 -> **211.05** |
| **`V3_1_Pilot_Quarantined`** | **3.88** | **45.14 / 44.62 / 51.41** | 45.14 / ~0 ms (combined) | 181.15 -> 183.82 -> **213.17** |
| **`Exp 4: Wav2Vec2 Probe`** | 12,154.53 | 617.95 / 623.38 / 692.67 | 616.13 ms W2V / 1.82 ms head | 181.22 -> 499.18 -> **963.28** |
| **`Exp 5: Wav2Vec2 + Prosody`** | 8,558.82 | 640.80 / 626.04 / 707.28 | 628.28 ms W2V+177 / 12.52 ms head | 181.68 -> 500.00 -> **1,041.30** |

**Operational Engineering Constraint:** Moving from `V3.1` (`44.6 ms`, `213 MB`) to `Exp 5` adds **~581 ms per utterance (`~14x` slower)** and **~828 MB Peak RSS** (`1.04 GB` total for the worker process alone), plus `8.6–12.2 s` cold model initialization. Because the FastAPI service also hosts FER PyTorch models and LightGBM/RALPA pipelines, deploying `Exp 5` in future would require pre-loading at startup and auditing container RAM + client timeout budgets (`vocal_emotion_ai_service.dart` live sync uses a 6 s timeout / 1.6 s cadence).

---

## 8. Recommendations for Future Real Sinhala Elderly Data Collection

1. **IRB/ERC Ethics & Informed Consent:** Obtain institutional ethics approval and written/recorded resident + legal-guardian `VOCAL` consent prior to collecting any elderly audio.
2. **Speaker & Demographic Stratification:** Collect at least **25–40 independent Sinhala speakers** stratified across age bands (`60–74`, `75–84`, `85+`), sex, regional dialect, and presbyphonia / mild dysarthria characteristics.
3. **Device & Acoustic Diversity:** Record with the actual Carevora laptop/tablet/browser WebRTC microphone setup at realistic care-home distances (near-field ~0.5 m and far-field ~1.5–2 m) while measuring ambient noise SNR rather than relying on TTS or synthetic pitch warping.
4. **Blinded Double Annotation:** Use at least two independent fluent Sinhala raters blinded to clinical chart status to label audible vocal expression (with `Uncertain / Ambiguous` allowed), measuring Cohen's / Fleiss' $\kappa$, kept distinct from clinical depression/loneliness scales (e.g., GDS-15, UCLA-3).
5. **Privacy & Data Minimization:** Extract non-reconstructible acoustic embeddings (`177`-dim / Wav2Vec2 pooled vectors) or strictly pseudonymized encrypted research archives with enforced right-to-erasure workflows.

---

## 9. Final Decision per Experimental Model

- **Production `legacy`:** **Not recommended.** Exhibits high quiet/far-field rejection (`20.45%`), false laughter overrides, and relies on single-speaker/synthetic-TTS-trained `carevora_vocal_sinhala_model.joblib`.
- **`V3_1_Combined_Quarantined` (`carevora_vocal_ravdess_model.joblib`):** **Suitable as a fast CPU fallback (`44.6 ms` median, `213 MB` RSS) in controlled staging reliability testing ONLY; NOT recommended as a long-term emotion model** due to `DIS` 6C/5C mismatch (`9.09%` out-of-set predictions) and severe uncalibrated overconfidence (`ECE = 0.2767–0.3244`).
- **`Exp 4 (Wav2Vec2 Probe)`:** **Research-only.** Dominated by `Exp 5` across GroupKFold Accuracy (`67.05%` vs `69.13%`), Macro-F1 (`65.21%` vs `66.74%`), and calibrated Brier score (`0.4713` vs `0.4261`) at virtually identical ~625 ms CPU latency and ~1 GB RAM.
- **`Exp 5 (Wav2Vec2 + Prosody + Nested Temperature Scaling)`:** **Technically eligible for further controlled offline benchmark expansion (full 91-speaker CREMA-D) and a future resource-budgeted shadow/pilot assessment — NOT yet recommended for production rollout and NOT clinically validated** (`n = 0` real elderly Sinhala data; `SAD` recall `38.54%`; `CREMA-D` `n = 8` exploratory accuracy `37.50%`; ~1.04 GB Peak RSS / ~626 ms CPU latency).

Production defaults remain pinned to `legacy` (`pilot_enabled: false`). All protected model SHA-256 digests remained 100% identical before and after Phase V3.2 evaluation (`protected_artifacts_sha256_unchanged: True`).
