# CAREVORA — Phase V3.3 Independent Technical Audit & Final Decision Report

**Audit Scope:** Strictly read-only verification of Phase V3.3 models `M0..M6` (primary focus: `M3_V3_3_INT8_6L_Pruned` vs. lightweight `M1_V3_3_Fast_Acoustic_5C`), statistical rigor, `M3 vs M4` calibration, RAM/quantization physics, degraded audio stress suites, `SAD vs NEU` consistency, and production safety.  
**Production Status:** `DEFAULT_VOICE_PIPELINE = "legacy"`, `pilot_enabled = false`, **16/16 protected SHA-256 hashes unchanged**, **33/33 safety regression tests passed (`14.572s`)**.

---

## 1. Executive Summary of 10 Audit Questions & Classifications

| # | Audit Question | Verdict | Summary Evidence |
| :---: | :--- | :---: | :--- |
| **1** | **Is M3's 77.18% accuracy independently reproducible?** | **`VERIFIED`** | Re-running `M0..M6` in-memory (`seed=42`, `GroupKFold-24`) matched `phase_v3_3_metrics.json` with **`0.0` abs diff** across every model (`M3 = 77.18% Acc, 77.22% MF1, 0.0422 ECE`), `0` speaker overlap across all outer/inner folds, and `0.0` spot-check feature diff. |
| **2** | **Are the confidence intervals statistically appropriate?** | **`VERIFIED`** | `speaker_bootstrap_ci` genuinely resamples by speaker cluster (`24` units), yielding honest `1.36x–1.83x` wider 95% CIs (`M3: [72.44%, 81.34%]` vs naive clip-level `[74.62%, 79.73%]`). `M3 vs M0` (`Holm p_adj = 0.00141`) and `M3 vs M1` (`p_adj = 0.000204`) remain highly significant. |
| **3** | **Is M3 genuinely better than M4?** | **`PARTIALLY VERIFIED`** | On 24 speakers, `M3` (`77.18%`) and `M4` (`76.80%`) are **statistically tied** (`delta = +0.38%`, `Wilcoxon p = 0.713`, `13` better / `3` tied / `8` worse). `M4` has lower binned `ECE` (`0.0284` vs `0.0422`), whereas `M3` wins on proper scoring (`Brier = 0.3306 < 0.3385`, `NLL = 0.6311 < 0.6414`), `MCE` (`0.1021 < 0.7004`), and runs `2` transformer blocks faster. |
| **4** | **Is M3's RAM consumption acceptable?** | **`FAILED`** *(Eager PyTorch)* / **`PARTIALLY VERIFIED`** *(Pre-Serialized Future)* | Eager `Quantize` hits **`1,117.54–1,141.94 MB` Peak RSS** (`1,031.95 MB` steady) due to `+274 MB` `torch+transformers` import plus `+449.5 MB` oneDNN heap repacking of resident FP32 weights. Pre-serialized 6L INT8 (`75.22 MB` state vs `360.83 MB` FP32) cuts steady RSS to `665.71 MB` (`988.19 MB` Peak); `ONNX Runtime` is not yet installed. |
| **5** | **Is M1 a better lightweight alternative?** | **`VERIFIED`** *(For Low-RAM / Low-Latency Tiers)* | `M1` requires only **`204.27 MB` Peak RSS (`191.88 MB` steady)**, **`1.98 MB` disk size**, **`54.92 ms` init**, **`55.78 ms` median CPU**, `ECE = 0.0279`, eliminates `DIS` 6C mismatch, and beats `M3` under `RT60=0.40s` reverberation (`46.59%` vs `41.48%`), at a `-12.97%` clean accuracy trade-off (`p_adj = 0.000204`). |
| **6** | **Are quiet speech and noise robustness improvements reproducible?** | **`PARTIALLY VERIFIED`** | Re-running all 7 stress suites and **60/60 live negative rejections (`0` FAR)** reproduced identically (`-18 dB: 68.18%` vs `9.09%` Legacy; `10 dB Pink: 48.30%` vs `1.14%`), but stresses are **synthetic transforms on acted English speech**, and `RT60=0.40s` still degrades `M3` (`41.48%`). |
| **7** | **Is SAD recognition genuinely improved?** | **`VERIFIED`** | `M3` lifts `SAD` recall `38.54% -> 65.62%` across **6/6 folds** and **22/24 speakers** (`delta = +27.08%`, `dz = 1.3969`, `p = 7.8e-5`), halving `SAD->NEU` misses (`79 -> 37`), while trading `SAD` precision (`0.6549 -> 0.5806`, `NEU->SAD` `9 -> 50`; `SAD` F1 still rises `0.4852 -> 0.6161`). |
| **8** | **Is the existing production pipeline completely unchanged?** | **`VERIFIED`** | `DEFAULT_VOICE_PIPELINE = "legacy"`, `pilot_enabled = False`, `16/16` protected SHA-256 hashes unchanged, and `33/33` tests pass in `14.572s` (`0` failures, `0` skips). |
| **9** | **What limitations remain before testing real Sinhala elderly voices?** | **`NOT VERIFIED`** *(n = 0 Elderly Clips)* | `0` real Sinhala elderly clips exist; English `M3` fails zero-shot (`18.04%` on `SIN_01`, `25.93%` on TTS); IRB/ERC approval, informed consent, `>= 25–40` Sinhala elderly speakers, blinded double annotation, and acoustic/RIR adaptation are prerequisites. |
| **10** | **Is CAREVORA ready for Phase V3.4?** | **`VERIFIED`** *(Isolated R&D Only)* | Ready strictly for **isolated Phase V3.4 engineering** (`ONNX Runtime INT8` memory reduction, RIR augmentation, full CREMA-D 91-speaker validation, and IRB data protocol prep) — **NOT** ready for production or elderly clinical claims. |

---

## 2. Independent Reproducibility (`Task A`) & Statistical Audit (`Task B`)

All 7 models were independently re-fit from scratch across 6 outer `GroupKFold` folds (each nesting 4 inner validation folds for Temperature Scaling) with `seed=42`. **Zero speaker overlap** occurred across any outer or inner partition, and `12`-clip live feature spot-checks produced `0.0` max absolute deviation from `X_198`.

| Model | Reproduced Acc. (`Orig.`) | Exact Match | Speaker-Cluster 95% CI | Naive Clip 95% CI | Cluster / Clip Width Ratio | `M3 - X` Acc Delta (`p_adj`) |
| :--- | :---: | :---: | :---: | :---: | :---: | :--- |
| `M0_Exp5_V3_2_FP32` | 69.13% (`69.13%`) | `True` | `[65.25%, 72.73%]` | `[66.38%, 71.88%]` | `1.360x` | `+8.05%` (`p_adj = 0.00141`, `20/24` spk) |
| `M1_V3_3_Fast_Acoustic_5C` | 64.20% (`64.20%`) | `True` | `[59.85%, 68.75%]` | `[61.36%, 67.14%]` | `1.540x` | `+12.97%` (`p_adj = 0.000204`, `22/24` spk) |
| `M3_V3_3_INT8_6L_Pruned` | **77.18%** (`77.18%`) | `True` | `[72.44%, 81.34%]` | `[74.62%, 79.73%]` | `1.742x` | Baseline candidate |
| `M4_V3_3_INT8_8L_Pruned` | 76.80% (`76.80%`) | `True` | `[71.78%, 81.16%]` | `[74.24%, 79.36%]` | `1.832x` | `+0.38%` (`p_adj = 0.7134`, `13/3/8` parity) |

Also reproduced identically (`diff = 0.0`): `M2_V3_3_INT8_12L_Uniform` (`65.72%`), `M5_V3_3_INT8_12L_Masked` (`67.71%`), and `M6_V3_3_INT8_Multi9_12_Masked` (`73.01%`).

---

## 3. `M3` vs. `M4` Calibration Deep Dive (`Task C`)

| Metric (`GroupKFold-24`, Temp-Scaled) | `M1 (Fast 5C)` | `M3 (INT8 6L)` | `M4 (INT8 8L)` | Audit Interpretation |
| :--- | :---: | :---: | :---: | :--- |
| Accuracy / Macro-F1 | 64.20% / 63.35% | **77.18% / 77.22%** | 76.80% / 76.71% | Statistically tied (`p = 0.713`), slight edge to `M3`. |
| **10-Bin ECE** (Raw → Calibrated) | 0.0539 → **0.0279** | 0.0463 → 0.0422 | 0.0489 → **0.0284** | `M4` has tighter `0.6–0.7` (`0.0428`) and `0.9–1.0` (`0.0002`) bin gaps; `M3` is slightly *underconfident* in `0.6–0.7` (`mean_conf 0.6525` vs `acc 0.7438`). |
| 15-Bin ECE / **MCE** | 0.0349 / **0.0467** | 0.0459 / **0.1021** | **0.0290** / 0.7004 | `M4` hits a singleton bin (`n=1`, `0.2–0.3`) producing `MCE = 0.7004`. |
| **Brier Score / NLL Log-Loss** | 0.4798 / 0.9027 | **0.3306 / 0.6311** | 0.3385 / 0.6414 | **`M3` beats `M4` on both strictly proper scoring rules.** |
| OvR Calibration (`ANG/FEA/HAP/NEU/SAD` ECE) | `.032/.030/.033/.050/.030` | `.024/.030/.029/.040/.030` | `.026/.031/.020/.042/.029` | Per-class OvR calibration is virtually identical except `HAP` (`M4` `0.0196` vs `M3` `0.0289`). |

---

## 4. Memory Physics, Stress Robustness, `SAD vs NEU`, & Final `M1 vs M3` Decision

- **Memory Audit (`Task D`):** Measuring step-by-step Windows process RSS in isolated subprocesses showed `M3` allocates `452.87 MB` after importing `torch + transformers` alone, jumps to `925.99 MB` (`Peak 945.38 MB`) during eager `quantize_dynamic(onednn)` repacking, and reaches `1,031.95 MB` steady / `1,117.54 MB` peak RSS during inference. Serializing the quantized 6L `state_dict` shrinks weights **4.8×** (`360.83 MB FP32 -> 75.22 MB INT8`) and cuts steady RSS in our empty-skeleton test to `665.71 MB` (`988.19 MB` Peak). `onnxruntime` is currently absent and strongly recommended for future Phase V3.4 RAM minimization, whereas `M1 Fast 5C` requires only `204.27 MB` Peak RSS (`55.78 ms` median latency, `1.98 MB` artifact).
- **Robustness Audit (`Task E`):** Re-verification confirms `60/60` (`0% FAR`) rejection on non-speech fixtures and clear recovery over `Prod Legacy` in `-18 dB` (`68.18%` vs `9.09%`), `-24 dB` (`41.48%` vs `2.84%`), and `10 dB` pink noise (`48.30%` vs `1.14%`), while flagging `RT60=0.40s` reverberation (`M3 = 41.48%` vs `M1 = 46.59%`) as a genuine neural sensitivity gap.
- **`SAD vs NEU` Audit (`Task F`):** `M3` improved `SAD` recall in **all 6 folds** (`Fold 0..5`) and **22/24 speakers**, cutting `SAD -> NEU` confusions `79 -> 37` (`p = 7.8e-5`), supported by verified feature separability (`shimmer_apq3` `rho = 0.3238`, `spectral_flux_mean` `rho = 0.3211`, `spectral_tilt_slope` `rho = 0.2817`, all `p < 1e-9`), with disclosed `NEU -> SAD` trade-off (`9 -> 50`).
- **Comparative Verdict (`M1` vs. `M3`):** Keep **`M1_V3_3_Fast_Acoustic_5C`** as the `< 250 MB` RAM / `< 60 ms` CPU staging candidate, and advance **`M3_V3_3_INT8_6L_Pruned`** **only inside isolated Phase V3.4 engineering** once pre-serialized INT8/`ONNX Runtime` memory optimization, RIR reverberation augmentation, and IRB/ERC Sinhala elderly data collection are in place.
