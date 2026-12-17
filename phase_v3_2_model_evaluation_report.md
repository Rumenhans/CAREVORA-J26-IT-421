# CAREVORA — Phase V3.2 Model Evaluation & Calibration Report

> Root mirror of [carevora-ai-service/experimental_phase_v3_2/phase_v3_2_model_evaluation_report.md](carevora-ai-service/experimental_phase_v3_2/phase_v3_2_model_evaluation_report.md). All isolated scripts, configs, JSON metrics, and visualizations reside inside `carevora-ai-service/experimental_phase_v3_2/`.

**Experiment ID:** `carevora_phase_v3_2_eval_cal_v1` (Seed `42`, CPU-Only, Offline HuggingFace Mode)  
**Production Safety Lock:** `DEFAULT_VOICE_PIPELINE = "legacy"`, `pilot_enabled = false`, zero production files or model checkpoints modified, zero clinical claims made.  
**Artifacts Generated:**
- Isolated Experiment Directory: `carevora-ai-service/experimental_phase_v3_2/`
- Reproducible Config & Runner: `carevora-ai-service/experimental_phase_v3_2/v3_2_config.json`, `run_phase_v3_2_evaluation.py`
- Full Raw Metrics JSON: `phase_v3_2_metrics.json` & `carevora-ai-service/experimental_phase_v3_2/phase_v3_2_metrics.json`
- Confusion Matrices: `carevora-ai-service/experimental_phase_v3_2/outputs/phase_v3_2_confusion_matrices.png`
- Reliability Diagrams & Coverage-vs-Accuracy: `carevora-ai-service/experimental_phase_v3_2/outputs/phase_v3_2_reliability_and_coverage.png`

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

## 3. Per-Class Performance & Confusion Matrices (`GroupKFold-24`, `n = 1,056`)

| Emotion | `Exp 4` Prec / Rec / F1 (`n=1,056`) | `Exp 5` Prec / Rec / F1 (`n=1,056`) | `Prod Legacy` (Accepted `n=140`) F1 | `V3.1 Pilot` (Accepted `n=160`) F1 |
| :--- | :---: | :---: | :---: | :---: |
| **`ANG`** (`192`) | 0.6853 / 0.8281 / 0.7500 | **0.7692 / 0.8333 / 0.8000** | 0.7333 | 0.8000 |
| **`FEA`** (`192`) | 0.7232 / 0.6667 / 0.6938 | **0.6897 / 0.7292 / 0.7089** | 0.4255 | 0.5667 |
| **`HAP`** (`192`) | 0.6351 / 0.4896 / 0.5529 | **0.6346 / 0.5156 / 0.5690** | 0.5111 | 0.4304 |
| **`NEU`** (`288`) | 0.6676 / 0.8368 / 0.7427 | **0.6835 / 0.8924 / 0.7741** | 0.5581 | 0.6176 |
| **`SAD`** (`192`) | 0.6232 / 0.4479 / **0.5212** | 0.6549 / 0.3854 / 0.4852 | 0.4500 | 0.5116 |

---

## 4. Per-Speaker Generalization (`GroupKFold`, 24 Speakers, 44 clips/speaker)

- **`Exp 4` (`mean = 67.05%, std = 9.91%`, 95% cluster CI `[63.16%, 70.74%]`):** Range `47.73%` (`RAV_10, RAV_23`) to `81.82%` (`RAV_15, RAV_21`).  
- **`Exp 5` (`mean = 69.13%, std = 9.48%`, 95% cluster CI `[65.15%, 72.63%]`):** Range `47.73%` (`RAV_10`) / `50.00%` (`RAV_09`) to `86.36%` (`RAV_22`) / `81.82%` (`RAV_24`).

---

## 5. Calibration Comparison & Selective Coverage-vs-Accuracy

| Model | Calibration Method | Accuracy | Macro-F1 | ECE | MCE | Brier | NLL | Overconf. Gap |
| :--- | :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **`Exp 4`** | Uncalibrated | 67.05% | 65.21% | 0.0892 | 0.2210 | 0.4805 | 0.9083 | -0.0892 |
| **`Exp 4`** | **Temperature Scaling** (`T=0.813`) | **67.05%** | **65.21%** | **0.0353** | 0.1101 | **0.4713** | **0.8985** | -0.0353 |
| **`Exp 4`** | Sigmoid Platt OvR | 65.44% | 62.85% | 0.0437 | **0.0836** | 0.4801 | 0.9300 | -0.0400 |
| **`Exp 4`** | Isotonic OvR | 65.81% | 64.54% | 0.0227 | 0.2193 | 0.4769 | 0.9767 | +0.0010 |
| **`Exp 5`** | Uncalibrated | 69.13% | 66.74% | 0.1540 | 0.7271 | 0.4632 | 0.8744 | -0.1540 |
| **`Exp 5`** | **Temperature Scaling** (`T=0.628`) | **69.13%** | 66.74% | **0.0529** | 0.7254 | **0.4261** | **0.8027** | -0.0253 |
| **`Exp 5`** | Sigmoid Platt OvR | 69.32% | 67.13% | 0.0684 | 0.7149 | 0.4348 | 0.8257 | -0.0611 |
| **`Exp 5`** | Isotonic OvR | 69.51% | **68.51%** | 0.0407 | **0.1026** | 0.4314 | 0.8643 | -0.0173 |

### Coverage vs. Accuracy (`Exp 5` Temp-Scaled vs `V3.1`)

| Threshold | `Exp 5` Coverage | `Exp 5` Accepted Acc / MF1 | `V3.1` Coverage | `V3.1` Accepted Acc / MF1 |
| :---: | :---: | :---: | :---: | :---: |
| `0.00` | 100.0% | 69.13% / 66.74% | 90.91% | 58.75% / 58.53% |
| `0.50` | **82.67%** | **74.11% / 69.99%** | 89.77% | 58.86% / 58.89% |
| `0.60` | **65.72%** | **80.98% / 74.14%** | 87.50% | 59.74% / 59.95% |
| `0.80` | 23.30% | 93.50% / 60.06% | 73.86% | 64.62% / 63.93% |

---

## 6. Class Mapping (`5C` vs `6C`), CPU Latency & Final Decision

- **Class Mapping (`DIS`):** `carevora_vocal_ravdess_model.joblib` (6C) achieves **50.00% Acc (`ECE=0.3244`)** on native 6-class `n=208` (`DIS` F1=`0.3448`), and produces **`16/176` (`9.09%`) false `DIS` top-1 predictions** on 5-class clips (`n=176`). Dropping `DIS` + 5C renormalization shifts accuracy to `56.25%` (`ECE=0.3029`) and cannot substitute for native 5C calibration.
- **CPU Performance (Intel64 Family 6 Model 154, 12 cores, CPU-only):** `V3_1_Pilot_Quarantined` (`44.62 ms` median, `213.17 MB` Peak RSS) vs `Prod_Legacy` (`255.32 ms` median, `211.05 MB` Peak RSS) vs `Exp 4` (`623.38 ms` median, `963.28 MB` Peak RSS) vs `Exp 5` (`626.04 ms` median, `1,041.30 MB` Peak RSS, `8.56 s` load).
- **Decisions:**
  - `Prod_Legacy`: **Not recommended** (high quiet/far-field rejection, false laughter bypasses, Sinhala TTS/single-speaker contamination).
  - `V3_1_Pilot_Quarantined`: **Staging fallback/reliability baseline ONLY (`44.6 ms`); not recommended long-term** (`ECE = 0.2767`, `DIS` mismatch).
  - `Exp 4 (Wav2Vec2 Probe)`: **Research-only** (dominated by `Exp 5`).
  - `Exp 5 (Wav2Vec2 + Prosody + Temperature Scaling)`: **Technically eligible for future controlled benchmark expansion (full 91-speaker CREMA-D) & resource-budgeted pilot evaluation — NOT yet recommended for production and NOT clinically validated.**

Production defaults remain pinned to `legacy` (`pilot_enabled: false`). All protected model SHA-256 hashes verified unchanged (`protected_artifacts_sha256_unchanged: True`).
