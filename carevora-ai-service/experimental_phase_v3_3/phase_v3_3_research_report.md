# CAREVORA — Phase V3.3 Voice Recognition Improvement & Reliability Enhancement Report

**Experiment ID:** `carevora_phase_v3_3_reliability_enhancement_v1` (`Seed = 42`, CPU-only, Offline HF Mode)  
**Production Safety Lock:** `DEFAULT_VOICE_PIPELINE = "legacy"`, `pilot_enabled = false`, **0 production files modified**, **0 protected model weights altered (`protected_artifacts_sha256_unchanged: true`)**, **0 clinical validation claims made**.  
**Deliverables & Scripts:**
- Isolated Module Directory: `carevora-ai-service/experimental_phase_v3_3/`
- Config: `phase_v3_3_config.json` & `carevora-ai-service/experimental_phase_v3_3/phase_v3_3_config.json`
- Full Metrics JSON: `phase_v3_3_metrics.json` & `carevora-ai-service/experimental_phase_v3_3/phase_v3_3_metrics.json`
- Visualizations: `phase_v3_3_confusion_matrices.png`, `phase_v3_3_model_comparison.png` (and `carevora-ai-service/experimental_phase_v3_3/outputs/`)
- Safety & Regression Report: `phase_v3_3_safety_verification_report.md`
- Reproducible Scripts: `features_v3_3.py`, `prepare_v3_3_cache.py`, `prepare_stress_cache.py`, `update_unclipped_6l_stress_and_ext.py`, `run_phase_v3_3_experiments.py`

---

## 1. Executive Comparison Across Phases V3.2 and V3.3 (24-Speaker Independent `GroupKFold`, `n = 1,056`)

All candidate models below were trained and evaluated under strict 6-fold speaker-independent `GroupKFold` (`4` unseen speakers per test fold, **zero speaker overlap**, `n = 1,056` real human English clips from 24 RAVDESS actors), with 1-parameter Temperature Scaling fit exclusively on nested inner-4-fold training validation splits.

| Model / Architecture | Features & Precision | Accuracy `[95% CI]` | Macro-F1 `[95% CI]` | UAR | SAD Recall / F1 | NEU F1 | ECE (Raw -> TempCal) | Brier | CPU Median / P95 Latency | Peak RSS (MB) |
| :--- | :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **`M0_Exp5_V3_2_FP32`** *(V3.2 Baseline)* | 177 prosody + 12L FP32 W2V (`PCA64/96`) | 69.13% `[65.15, 72.63]` | 66.74% `[62.72, 70.37]` | 67.12% | 38.54% / 0.4852 | 0.7741 | 0.1540 -> 0.0529 | 0.4261 | 635.33 / 766.53 ms | 1,042.81 |
| **`M1_V3_3_Fast_Acoustic_5C`** *(Zero-W2V Light)* | 198 prosody/pause/shimmer/tilt (native 5C) | 64.20% `[59.85, 68.56]` | 63.35% `[58.95, 67.64]` | 63.61% | 45.83% / 0.4467 | 0.7306 | 0.0539 -> **0.0279** | 0.4798 | **53.67 / 58.41 ms** | **206.80** |
| **`M2_V3_3_INT8_12L_Uniform`** *(Quant. Ablation)* | 177 prosody + 12L INT8 W2V (uniform) | 65.72% `[61.46, 69.41]` | 61.89% `[57.21, 65.78]` | 63.02% | 25.00% / 0.3416 | 0.7695 | 0.1354 -> 0.0427 | 0.4538 | — | — |
| **`M3_V3_3_INT8_6L_Pruned`** *(Primary Neural)* | **198 prosody + 6-Layer INT8 W2V** | **77.18%** `[72.25, 81.25]` | **77.22%** `[72.32, 81.31]` | **77.26%** | **65.62% / 0.6161** | 0.7871 | 0.0463 -> 0.0422 | **0.3306** | **350.27 / 427.62 ms** | 1,141.94 |
| **`M4_V3_3_INT8_8L_Pruned`** | 198 prosody + 8-Layer INT8 W2V | 76.80% `[71.40, 81.25]` | 76.71% `[71.59, 81.07]` | 76.91% | 64.06% / 0.6119 | 0.7856 | 0.0489 -> **0.0284** | 0.3385 | — | — |
| **`M5_V3_3_INT8_12L_Masked`** | 198 prosody + 12L INT8 Active-Masked | 67.71% `[62.59, 72.25]` | 67.11% `[62.28, 71.41]` | 67.47% | 52.60% / 0.5233 | 0.7386 | 0.0212 -> **0.0194** | 0.4369 | 562.50 / 731.08 ms | 1,605.21 |
| **`M6_V3_3_INT8_Multi9_12_Masked`** | 198 prosody + Layers 9–12 Active-Masked | 73.01% `[67.71, 77.65]` | 72.39% `[67.05, 76.94]` | 72.53% | 57.29% / 0.5670 | **0.8043** | 0.0146 -> 0.0242 | 0.3830 | — | — |

*(CPU baseline references measured in isolated fresh subprocesses on the same hardware: `Prod_Legacy` = `243.45 / 533.27 ms` median/P95, `210.53 MB` Peak RSS; `V3_1_Pilot_Quarantined` = `49.00 / 71.21 ms`, `213.63 MB` Peak RSS.)*

### Key Architectural Discovery
Truncating `superb/wav2vec2-base-superb-er` at **Layer 6 with INT8 dynamic quantization (`M3_V3_3_INT8_6L_Pruned`)** + 198-dim SAD-NEU prosody achieved the highest generalization across all metrics (`+8.05` percentage points Accuracy, `+10.48` points Macro-F1, `+27.08` points `SAD` recall, `-0.0955` Brier Score, and **44.9% lower median CPU latency** than `Exp5_FP32_12L`).  
**Why 6 layers outperformed 12 layers:** The public `superb-er` checkpoint was fine-tuned on 4-class IEMOCAP, specializing transformer layers 9–12 toward rigid 4-class prototypes (`happy, angry, sad, neutral`). Layer 6 preserves richer paralinguistic affect timbre (boosting `FEA` F1 to `0.8208` and `SAD` recall from `38.54%` to `65.62%`). Paired speaker-level testing across the 24 actors confirms `M3_V3_3_INT8_6L_Pruned` improved accuracy on **20/24 speakers** (`2` tied, `2` lower; `mean delta = +8.05%`, `95% CI [+4.92%, +11.17%]`, Wilcoxon `p = 0.00047`) and improved `SAD` recall (`mean delta = +27.08%`, `95% CI [+19.27%, +34.38%]`, Wilcoxon `p = 0.00008`).

---

## 2. SAD vs. NEU Confusion Root-Cause Analysis

In V3.2 `Exp 5`, `79/192` (`41.15%`) `SAD` utterances were misclassified as `NEU`, leaving `SAD` recall at `38.54%` (`74/192`). Feature-level comparison between missed `SAD` (`SAD_FN_as_NEU`, `n=79`), correctly detected `SAD` (`SAD_TP`, `n=74`), and `NEU_TN` (`n=257`) demonstrates why:

1. **Acoustic Convergence of Subtle `SAD` onto `NEU`:** Missed `SAD` clips lacked the heightened pause rate (`0.2678 Hz` vs `0.6534 Hz` in `SAD_TP`; Cohen's $d = -0.9512$), longer internal pauses (`v33_max_pause_ms`: `54.56 ms` vs `203.65 ms`, $d = -0.8576$), higher pitch (`170.3 Hz` vs `212.6 Hz`, $d = -0.8882$), and lower active RMS (`v33_log_raw_active_rms`: `-2.2854` vs `-1.9997`, $d = -1.2039$, nearly identical to `NEU_TN`'s `-2.2556`). Their low-frequency ratio (`v33_subband_100_300_ratio = 0.3301`) was identical to `NEU_TN` (`0.3301`).
2. **Ground-Truth Separators (`SAD` vs `NEU`):** The strongest positive acoustic cues separating all `SAD` from all `NEU` were amplitude perturbation shimmer (`v33_shimmer_apq3`, Cohen's $d = +0.7765$), frame spectral flux (`spectral_flux_mean`, $d = +0.6944$), and spectral tilt (`v33_spectral_tilt_slope`, $d = +0.6943$).
3. **Prior Imbalance + Inner Sigmoid Bias + Silent-Frame Dilution:** Because `RAVDESS 5C` combines `01 neutral + 02 calm` into `NEU` (`288` clips vs `192` `SAD`), V3.2's nested `CalibratedClassifierCV(method='sigmoid')` inside `VotingClassifier` skewed borderline clips toward `NEU`. Removing redundant inner Platt distortion and replacing Layer 12 uniform pooling with **Layer 6 INT8** (or **Active-Energy-Masked Pooling**, which raised `SAD` recall in 12L INT8 from `25.00%` uniform to `52.60%`) cut `SAD -> NEU` confusions in confusion matrices from **79 (`41%`) down to 37 (`19%`)**.

| Model (`GroupKFold-24`, `n=1,056`) | `ANG` F1 | `FEA` F1 | `HAP` F1 | `NEU` F1 | `SAD` Prec / Rec / F1 |
| :--- | :---: | :---: | :---: | :---: | :---: |
| `M0_Exp5_V3_2_FP32` | 0.8000 | 0.7089 | 0.5690 | 0.7741 | 0.6549 / 0.3854 / 0.4852 |
| `M1_V3_3_Fast_Acoustic_5C` | 0.7789 | 0.6468 | 0.5644 | 0.7306 | 0.4356 / 0.4583 / 0.4467 |
| **`M3_V3_3_INT8_6L_Pruned`** | **0.8831** | **0.8208** | **0.7540** | **0.7871** | **0.5806 / 0.6562 / 0.6161** |
| `M6_V3_3_INT8_Multi9_12_Masked` | 0.8623 | 0.7259 | 0.6598 | **0.8043** | 0.5612 / 0.5729 / 0.5670 |

---

## 3. Quiet, Far-Field, Background Noise & Safety Evaluation (`Actors 21–24`, `n = 176 × 7 + 60 Negatives`)

All models evaluated under degraded acoustics were fit strictly on `Actors 01–16` and Temperature-Scaled strictly on `Actors 17–20` (**zero overlap with `Actors 21–24`**). Non-neural gating used the noise-adaptive **P2 VAD/SNR Gate** (without hardcoded RMS floors).

| Stress Condition (`n = 176`) | P2 VAD Pass | `Prod Legacy` All-Acc (`Rej%`) | `V3.1 Quar.` All-Acc (`ECE`) | `V3.3 Fast 5C + P2` All-Acc (`ECE`) | `V3.3 INT8 6L + P2` All-Acc / Acc-Only (`ECE`) | `V3.3 6L @ Conf>=0.45` Cov. / Acc |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: |
| **`clean_0db`** | 100.0% | 40.91% (`21.6%`) | 50.00% (`0.2983`) | 59.66% (`0.0864`) | **81.82%** / 81.82% (`0.1007`) | 90.91% / **84.38%** |
| **`quiet_-18db`** | 93.75% | 9.09% (`88.6%`) | 50.00% (`0.2783`) | 50.00% (`0.0920`) | **68.18%** / 72.73% (`0.0927`) | 82.95% / **76.03%** |
| **`quiet_-24db`** | 72.16% | 2.84% (`96.0%`) | 40.91% (`0.2558`) | 36.36% (`0.1362`) | **41.48%** / 57.48% (`0.0814`) | 56.25% / **65.66%** |
| **`far_field_room_rt60_15db`** | 98.86% | 7.95% (`79.5%`) | 33.52% (`0.4592`) | **46.59%** (`0.0405`) | 41.48% / 41.95% (`0.1622`) | 76.14% / 50.00% |
| **`pink_noise_20db_snr`** | 100.0% | 33.52% (`18.8%`) | 51.14% (`0.3048`) | 37.50% (`0.2966`) | **64.20%** / 64.20% (`0.1366`) | 81.82% / **68.75%** |
| **`pink_noise_10db_snr`** | 100.0% | 1.14% (`93.2%`) | 27.27% (`0.5859`) | 47.73% (`0.1054`) | **48.30%** / 48.30% (`0.0834`) | 46.02% / **60.49%** |
| **`pink_noise_5db_snr`** | 22.16% | 0.00% (`100%`) | 7.95% (`0.5161`) | 3.98% (`0.2261`) | 9.09% / **41.03%** (`0.1076`) | 14.20% / **52.00%** |

* **Negative Non-Speech Safety Suite (`n = 60`):** `15/15` digital silence, `15/15` broadband white noise, `15/15` 50/60 Hz AC hum, and `15/15` impulsive clicks (**60/60 = 100.0% rejection**) were blocked safely by `V3.3` (`P2 VAD`), preventing non-speech emotion hallucinations.
* **Key Experimental Catch (Waveform Clipping):** Earlier stress testing using `np.clip(y * gain, -1, 1)` inside active-AGC dropped Wav2Vec2 clean-speech cosine similarity to `0.937` and degraded accuracy from `~68–82%` to `~51%`. Removing hard clipping and relying natively on Wav2Vec2 float32 zero-mean unit-variance feature scaling restored `81.82%` clean and `68.18%` quiet `-18 dB` performance.
* **Honest Far-Field Reverberation Gap:** Under synthetic `RT60 = 0.40s` room reverberation (`far_field_room_rt60_15db`), `V3.3 Fast Acoustic 5C` (`46.59%`, `ECE = 0.0405`) outperformed `V3.3 INT8 6L` (`41.48%`, `ECE = 0.1622`), proving that simulated RIR/dereverberation training will be needed for true far-field neural robustness.

---

## 4. Calibration, Confidence-Aware Selective Prediction & CPU Footprint

### Selective Coverage vs. Accuracy (`M3_V3_3_INT8_6L_Pruned` vs `M1_V3_3_Fast_Acoustic_5C`, `GroupKFold-24`, `n = 1,056`)

| Confidence Threshold | `V3.3 INT8 6L` Coverage | `V3.3 INT8 6L` Acc / MF1 | `V3.3 Fast 5C` Coverage | `V3.3 Fast 5C` Acc / MF1 |
| :---: | :---: | :---: | :---: | :---: |
| `0.00` (P2 gate only) | 100.0% | 77.18% / 77.22% | 100.0% | 64.20% / 63.35% |
| `0.45` | **94.79%** | **79.72% / 79.62%** | 79.36% | 71.00% / 69.23% |
| `0.50` | **90.34%** | **81.45% / 81.32%** | 68.47% | 74.55% / 72.44% |
| `0.60` | 77.75% | 84.90% / 84.48% | 48.48% | 81.05% / 77.38% |
| `0.80` | 48.96% | 89.75% / 88.01% | 21.59% | 89.91% / 83.22% |

### CPU Efficiency Summary (Intel64 Family 6 Model 154, 12 cores, Windows 11, CPU-Only)
1. **`V3_3_Fast_Acoustic_5C`** runs at **`53.67 ms` median (`58.41 ms` P95)** and **`206.80 MB` Peak RSS** (lightweight; fixes `V3.1`'s `DIS` mismatch and `0.2767` ECE down to `0.0279`).
2. **`V3_3_INT8_6L_Pruned`** runs at **`350.27 ms` median (`427.62 ms` P95)** vs `Exp5_FP32_12L`'s `635.33 ms` median (`766.53 ms` P95) — a **44.9% CPU speedup**. However, eager dynamic quantization at startup temporarily allocates FP32 weights before quantization (`1,141.94 MB` Peak RSS and `30.4 s` cold load+quantize), motivating saved quantized weights or ONNX INT8 export in a future phase before container deployment.

---

## 5. Sinhala Elderly Voice Feasibility & Provenance-Separated Cross-Lingual Audit

| Corpus | Clips / Speakers | Provenance Tier | `V3.3 INT8 6L` Zero-Shot Acc / MF1 | W2V-6L Cosine to RAVDESS | Mean F0 (Hz) |
| :--- | :---: | :--- | :---: | :---: | :---: |
| **`RAVDESS 5C` (Baseline)** | 1,056 / 24 | Real human young-adult English | `77.18% / 77.22%` (GKF) | `1.000` | — |
| **Cached `CREMA-D` Sample** | 8 / 2 | Real human English (underpowered `n=8`) | `50.00% / 43.33%` | `0.9244` | `207.8` |
| **`sinhala_emotional` (`SIN_01`)** | 499 / 1 | **Single human speaker** (`100%` overlap if split) | **`18.04% / 10.36%`** (`ECE=0.4041`) | `0.9740` | `238.6` |
| **`sinhala_multispeaker`** | 540 / 2 voices | **Synthetic Edge Neural TTS** + DSP tremor | **`25.93% / 22.18%`** (`ECE=0.1782`) | `0.9323` | `162.5` |
| **Real Sinhala Elderly Human** | **0 / 0** | Consented elderly Sinhala speech | **Not Available (`n = 0`)** | — | — |

**Conclusion on Sinhala Feasibility:** Even with `77.18%` speaker-independent accuracy on English `RAVDESS` and `0.974` embedding centroid proximity, the English-trained `V3.3 INT8 6L` model **fails zero-shot on Sinhala speech (`18.04%` on `SIN_01`, `25.93%` on synthetic TTS)** due to cross-lingual pitch (`238.6 Hz` mean F0), prosodic phrasing, and segmental differences. Because **`n = 0` real Sinhala elderly recordings exist locally**, no Sinhala or elderly emotional performance can be claimed until an IRB/ERC-approved multi-speaker Sinhala elderly dataset (`>= 25–40` independent speakers stratified across `60–74`, `75–84`, `85+` years, dual care-home mics, blinded double annotation, strictly separated from clinical depression/loneliness scales) is collected under formal consent.

---

## 6. Final Decision & Phase V3.4 Readiness Recommendation

- **Production Defaults Retained:** `DEFAULT_VOICE_PIPELINE = "legacy"`, `pilot_enabled = false`, zero automatic deployment or production file modifications.
- **Recommended Dual-Tier Staging Architecture for Future Phase V3.4 Engineering:**
  1. **Edge / Low-RAM Tier (`< 250 MB` RSS):** Replace `V3.1`'s mismatched 6C model in future staging tests with **`V3_3_Fast_Acoustic_5C + P2 VAD + Temperature Calibration`** (`64.20%` GKF Acc, `0.0279` ECE, zero `DIS` mismatch, `53.67 ms` CPU median).
  2. **High-Accuracy Tier (`~350 ms` CPU budget):** Package **`V3_3_INT8_6L_Pruned + P2 VAD + Temperature Calibration (Conf >= 0.45 gate)`** (`77.18%` GKF Acc / `79.72%` at `94.79%` coverage, `65.62%` `SAD` recall) with pre-serialized INT8/ONNX weights + RIR far-field augmentation — and **wait for IRB/ERC-approved Sinhala elderly data before any Sinhala clinical or care-home pilot**.
