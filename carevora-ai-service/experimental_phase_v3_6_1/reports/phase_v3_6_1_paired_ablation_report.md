# CAREVORA — Phase V3.6.1: Controlled Paired Ablation & Audio Processing Audit

**Audit Scope:** Fixed 40-clip controlled paired ablation (`n = 40`, strictly 8 clips per class: `ANG=8, FEA=8, HAP=8, NEU=8, SAD=8`; 2 clips per emotion × 4 actors `Actor_21..Actor_24`), plus identical paired replication at `-21.94 dB` (`0.08x` quiet laptop-mic attenuation) and quantitative Section 4 audio-processing distribution-shift audit.  
**Source Evidence JSON:** `carevora-ai-service/experimental_phase_v3_6_1/outputs/phase_v3_6_1_audit_results.json`  
**Denominator Discipline:** Every 5-class metric in Tables 1 and 2 uses the **exact same `n = 40` clips and labels**. The 8 `DIS` clips are excluded from this table and audited separately in `phase_v3_6_1_dis_class_audit.md`. Supplementary `n = 176` Actors 21–24 figures are segregated in Section 3 and never compared against `n = 40` as if identical.

---

## 1. Primary Controlled Paired Ablation — Original Studio Audio (`1.0x`, `0 dB`, `n = 40`)

All four M3 arms (A–D) run identical `m3_w2v_6l_int8.onnx` + `m3_head_6l.joblib` (`temperature = 0.9475489569`) with zero new filters or thresholds. Arm E (`voice_engine_v3_5_live.analyze_vocal_v3_5_live`) is evaluated separately on the exact same 40 clips.

| Arm | Pipeline Description | Accuracy (`n = 40`) | Macro-F1 | UAR | Rejected Clips | Out-of-Set `DIS` | Paired Flips vs Arm A (`Degraded / Improved`) |
| :--- | :--- | :---: | :---: | :---: | :---: | :---: | :---: |
| **A** | **M3 — Original Audio (`16 kHz` resample + DC removal only)** | **77.50% (31/40)** | **78.14%** | **77.50%** | 0 | 0 | Baseline |
| **B** | **M3 + Gain Matching ONLY (`target_active_rms = 0.038`)** | 65.00% (26/40) | 65.72% | 65.00% | 0 | 0 | **7 degraded / 2 improved (`-5` net)** |
| **C** | **M3 + 65 Hz High-Pass Filter ONLY** | 72.50% (29/40) | 73.10% | 72.50% | 0 | 0 | **2 degraded / 0 improved (`-2` net)** |
| **D** | **M3 + Gain Matching + 65 Hz High-Pass Filter** | 65.00% (26/40) | 65.72% | 65.00% | 0 | 0 | **7 degraded / 2 improved (`-5` net)** |
| **E (Separate)** | **New Engine (`voice_engine_v3_5_live`, gain + HP + VAD + prosody rules + DIS gate)** | 70.00% (28/40) | 70.80% | 70.00% | 0 | 0 | **6 degraded / 3 improved (`-3` net)** |

### Per-Class Precision & Recall (`1.0x`, `n = 40`, Support = 8/class)

| Arm | `ANG` (P / R / F1) | `FEA` (P / R / F1) | `HAP` (P / R / F1) | `NEU` (P / R / F1) | `SAD` (P / R / F1) |
| :--- | :---: | :---: | :---: | :---: | :---: |
| **A. M3 Original** | `1.000 / 0.875 / 0.933` | `1.000 / 0.750 / 0.857` | `0.750 / 0.750 / 0.750` | `0.714 / 0.625 / 0.667` | `0.583 / 0.875 / 0.700` |
| **B. M3 + Gain Match** | `1.000 / 0.750 / 0.857` | `0.800 / 0.500 / 0.615` | `0.500 / 0.750 / 0.600` | `0.556 / 0.625 / 0.588` | `0.625 / 0.625 / 0.625` |
| **C. M3 + High-Pass** | `1.000 / 0.750 / 0.857` | `0.833 / 0.625 / 0.714` | `0.750 / 0.750 / 0.750` | `0.714 / 0.625 / 0.667` | `0.539 / 0.875 / 0.667` |
| **D. M3 + Gain + HP** | `1.000 / 0.750 / 0.857` | `0.800 / 0.500 / 0.615` | `0.500 / 0.750 / 0.600` | `0.556 / 0.625 / 0.588` | `0.625 / 0.625 / 0.625` |
| **E. New Engine (Separate)** | `1.000 / 0.875 / 0.933` | `1.000 / 0.625 / 0.769` | `0.667 / 0.750 / 0.706` | `0.546 / 0.750 / 0.632` | **`0.500 / 0.500 / 0.500`** |

### Confusion Matrices (`1.0x`, `n = 40`, rows = True, cols = Predicted)

**Arm A — M3 Original (`31/40 = 77.50%`):**
| True \ Pred | `ANG` | `FEA` | `HAP` | `NEU` | `SAD` | `REJECTED` |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: |
| **`ANG`** | **7** | 0 | 1 | 0 | 0 | 0 |
| **`FEA`** | 0 | **6** | 0 | 0 | 2 | 0 |
| **`HAP`** | 0 | 0 | **6** | 1 | 1 | 0 |
| **`NEU`** | 0 | 0 | 1 | **5** | 2 | 0 |
| **`SAD`** | 0 | 0 | 0 | 1 | **7** | 0 |

**Arm B — M3 + Gain Matching (`26/40 = 65.00%`)** *(identical matrix to Arm D)*:
| True \ Pred | `ANG` | `FEA` | `HAP` | `NEU` | `SAD` | `REJECTED` |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: |
| **`ANG`** | **6** | 1 | 1 | 0 | 0 | 0 |
| **`FEA`** | 0 | **4** | 2 | 0 | 2 | 0 |
| **`HAP`** | 0 | 0 | **6** | 1 | 1 | 0 |
| **`NEU`** | 0 | 0 | 3 | **5** | 0 | 0 |
| **`SAD`** | 0 | 0 | 0 | 3 | **5** | 0 |

**Arm C — M3 + 65 Hz High-Pass (`29/40 = 72.50%`):**
| True \ Pred | `ANG` | `FEA` | `HAP` | `NEU` | `SAD` | `REJECTED` |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: |
| **`ANG`** | **6** | 1 | 1 | 0 | 0 | 0 |
| **`FEA`** | 0 | **5** | 0 | 0 | 3 | 0 |
| **`HAP`** | 0 | 0 | **6** | 1 | 1 | 0 |
| **`NEU`** | 0 | 0 | 1 | **5** | 2 | 0 |
| **`SAD`** | 0 | 0 | 0 | 1 | **7** | 0 |

**Arm E — New Engine Evaluated Separately (`28/40 = 70.00%`):**
| True \ Pred | `ANG` | `FEA` | `HAP` | `NEU` | `SAD` | `DIS` | `REJECTED` |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **`ANG`** | **7** | 0 | 1 | 0 | 0 | 0 | 0 |
| **`FEA`** | 0 | **5** | 0 | 0 | 3 | 0 | 0 |
| **`HAP`** | 0 | 0 | **6** | 1 | 1 | 0 | 0 |
| **`NEU`** | 0 | 0 | 2 | **6** | 0 | 0 | 0 |
| **`SAD`** | 0 | 0 | 0 | **4** | **4** | 0 | 0 |

---

## 2. Secondary Paired Replication — Attenuated Quiet Audio (`0.08x` = `-21.94 dB`, Exact Same `n = 40` Clips)

To diagnose the prior `0.08x` quiet-mic test without mixing denominators, all 5 arms were also run on the exact same 40 clips scaled by `0.08x`:

| Arm (`0.08x` / `-21.94 dB`) | Accuracy (`n = 40`) | Macro-F1 | UAR | Rejected Clips | Out-of-Set `DIS` | Paired Flips vs Arm A (`0.08x`) |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: |
| **A. M3 Original (`0.08x`, no gain match)** | 35.00% (14/40) | 31.91% | 35.00% | **3** (`2 NEU, 1 SAD`) | 0 | Baseline (`0.08x`) |
| **B. M3 + Gain Matching (`0.038`)** | **65.00% (26/40)** | **65.72%** | **65.00%** | **0** | 0 | 4 degraded / 16 improved (`+12` net) |
| **C. M3 + 65 Hz High-Pass (`0.08x`)** | 30.00% (12/40) | 25.64% | 30.00% | **3** (`2 NEU, 1 SAD`) | 0 | 2 degraded / 0 improved (`-2` net) |
| **D. M3 + Gain Matching + High-Pass** | **65.00% (26/40)** | 65.61% | **65.00%** | **0** | 0 | 4 degraded / 16 improved (`+12` net) |
| **E. New Engine (Separate, `0.08x`)** | **55.00% (22/40)** | **54.80%** | **55.00%** | **0** | 0 | **-10.00 pp below Arm D (`65.00%`)** |

### Per-Class Precision & Recall (`0.08x`, `n = 40`, Support = 8/class)

| Arm (`0.08x`) | `ANG` (P / R / F1) | `FEA` (P / R / F1) | `HAP` (P / R / F1) | `NEU` (P / R / F1) | `SAD` (P / R / F1) |
| :--- | :---: | :---: | :---: | :---: | :---: |
| **A. M3 Original (`0.08x`)** | `1.000 / 0.375 / 0.546` | `1.000 / 0.125 / 0.222` | `0.000 / 0.000 / 0.000` | `0.353 / 0.750 / 0.480` | `0.267 / 0.500 / 0.348` |
| **B. M3 + Gain Match** | `1.000 / 0.750 / 0.857` | `0.800 / 0.500 / 0.615` | `0.500 / 0.750 / 0.600` | `0.556 / 0.625 / 0.588` | `0.625 / 0.625 / 0.625` |
| **C. M3 + High-Pass (`0.08x`)** | `1.000 / 0.375 / 0.546` | `0.000 / 0.000 / 0.000` | `0.000 / 0.000 / 0.000` | `0.313 / 0.625 / 0.417` | `0.235 / 0.500 / 0.320` |
| **D. M3 + Gain + HP** | `1.000 / 0.750 / 0.857` | `0.800 / 0.500 / 0.615` | `0.546 / 0.750 / 0.632` | `0.556 / 0.625 / 0.588` | `0.556 / 0.625 / 0.588` |
| **E. New Engine (Separate)** | `1.000 / 0.750 / 0.857` | `0.600 / 0.375 / 0.462` | `0.667 / 0.500 / 0.571` | `0.438 / 0.875 / 0.583` | **`0.286 / 0.250 / 0.267`** |

### Confusion Matrix — Arm E (`0.08x`, `22/40 = 55.00%`) vs Arm D (`0.08x`, `26/40 = 65.00%`)

**Arm D (`0.08x`, `26/40 = 65.00%`):**
| True \ Pred | `ANG` | `FEA` | `HAP` | `NEU` | `SAD` | `REJECTED` |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: |
| **`ANG`** | **6** | 1 | 1 | 0 | 0 | 0 |
| **`FEA`** | 0 | **4** | 2 | 0 | 2 | 0 |
| **`HAP`** | 0 | 0 | **6** | 1 | 1 | 0 |
| **`NEU`** | 0 | 0 | 2 | **5** | 1 | 0 |
| **`SAD`** | 0 | 0 | 0 | 3 | **5** | 0 |

**Arm E (`0.08x`, `22/40 = 55.00%` — prosody rules degrade Arm D by `-10.00 pp`):**
| True \ Pred | `ANG` | `FEA` | `HAP` | `NEU` | `SAD` | `DIS` | `REJECTED` |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **`ANG`** | **6** | 2 | 0 | 0 | 0 | 0 | 0 |
| **`FEA`** | 0 | **3** | 0 | 1 | 4 | 0 | 0 |
| **`HAP`** | 0 | 0 | **4** | 4 | 0 | 0 | 0 |
| **`NEU`** | 0 | 0 | 0 | **7** | 1 | 0 | 0 |
| **`SAD`** | 0 | 0 | 2 | **4** | **2** | 0 | 0 |

> **Explanation of Prior Mixed-Denominator Number (`47.9%`):** The earlier ad-hoc check combined `22/40` (`55.00%`) on the 5-class clips with `1/8` (`12.50%`) on the 8 `DIS` clips into `23/48 = 47.9%`. Separating denominators cleanly shows that at `0.08x`, Arm E loses `-10.00 pp` relative to Arm D strictly due to its hand-crafted prosody/DIS rules (dropping `SAD` recall from `62.5%` to `25.0%` and `HAP` recall from `75.0%` to `50.0%`).

---

## 3. Supplementary Full-Partition Check (`Actors 21–24`, `1.0x`, `n = 176` — Separate Denominator)

| Arm (`n = 176`, `1.0x`) | Accuracy | Macro-F1 | UAR | Rejected |
| :--- | :---: | :---: | :---: | :---: |
| **A. M3 Original** | **81.25%** | **81.58%** | **82.08%** | 0 |
| **B. M3 + Gain Matching (`0.038`)** | 77.27% (`-3.98 pp`) | 77.82% | 77.71% | 0 |
| **C. M3 + 65 Hz High-Pass** | 81.25% (`0.00 pp`) | 81.37% | 81.67% | 0 |
| **D. M3 + Gain Matching + High-Pass** | 78.41% (`-2.84 pp`) | 78.99% | 78.75% | 0 |

*(Note: Never directly compare `n = 176` percentages against `n = 40` percentages; `n = 176` confirms the exact same directional finding: unconditional gain matching degrades clean M3 performance.)*

---

## 4. Audio Processing Audit (Gain Matching & 65 Hz High-Pass Filtering)

### 4.1 M3 Training Amplitude Structure (`Actors 01–16`, `n = 704`)
Because `superb/wav2vec2-base-superb-er` has `do_normalize = false` and `X_198` index `195` (`raw_act_rms_log10_v33`) explicitly encodes raw active RMS, M3 relies heavily on **natural inter-class loudness separation**:

| Training Class (`Actors 01–16`) | `n` | Mean Active RMS | Median Active RMS | P10 Active RMS | P90 Active RMS |
| :--- | :---: | :---: | :---: | :---: | :---: |
| **`ANG`** | 128 | **0.07301** | **0.05091** | 0.01507 | 0.15504 |
| **`FEA`** | 128 | 0.04264 | 0.02677 | 0.00795 | 0.09458 |
| **`HAP`** | 128 | 0.03441 | 0.02518 | 0.00969 | 0.06635 |
| **`SAD`** | 128 | **0.01320** | **0.00898** | 0.00305 | 0.02909 |
| **`NEU`** | 192 | **0.00749** | **0.00643** | 0.00269 | 0.01309 |

`ANG` is **7.9× louder (median)** than `NEU` and **5.7× louder** than `SAD` in M3's training distribution.

### 4.2 Quantitative Distortion & Distribution Shift Measurements (`n = 40`)

| Condition / Arm | Mean Active RMS (`ANG / FEA / HAP / NEU / SAD`) | `pros_198` Mean \|Z\| from Train | `w2v_1536` Mean \|Z\| from Train | W2V Cosine Sim vs Arm A | W2V L2 Dist vs Arm A | Largest Per-Feature \|Z\| Shifts vs Arm A |
| :--- | :--- | :---: | :---: | :---: | :---: | :--- |
| **`1.0x` Arm A (Orig)** | `0.0433 / 0.0210 / 0.0153 / 0.0108 / 0.0071` | 0.6579 | **0.7870** | `1.00000` | `0.0000` | Baseline |
| **`1.0x` Arm B (Gain `0.038`)** | **`0.0380 / 0.0380 / 0.0380 / 0.0380 / 0.0380`** | 0.6590 | 0.8010 *(worse)* | `0.98971` | `1.0067` | **`raw_act_rms_log10_v33`: `+0.916 z`** (`+0.399 log10`), `rms_log10_mean`: `0.179 z`; `f0_*`: `0.000 z` |
| **`1.0x` Arm C (65 Hz HP)** | `0.0433 / 0.0210 / 0.0153 / 0.0108 / 0.0071` | 0.6591 | 0.7942 *(worse)* | `0.99891` | `0.3675` | `crest_factor`: `0.193 z` (`+0.264`), `f0_jitter`: `0.100 z`, `f0_cv`: `0.066 z`, `f0_slope`: `0.037 z` |
| **`1.0x` Arm D (Gain + HP)** | **`0.0380 / 0.0380 / 0.0380 / 0.0380 / 0.0380`** | 0.6602 | 0.8038 *(worse)* | `0.98913` | `1.0586` | `raw_act_rms_log10_v33`: `0.916 z`, `crest_factor`: `0.193 z`, `rms_log10_mean`: `0.192 z`, `f0_jitter`: `0.100 z` |
| **`0.08x` Arm A (Orig quiet)** | `0.0035 / 0.0017 / 0.0013 / 0.0009 / 0.0006` | 0.6997 | **1.0602** *(severe shift)* | `1.00000` | `0.0000` | 3 clips fail `raw_rms > 0.0012` extraction floor |
| **`0.08x` Arm B (Gain `0.038`)** | `0.0373 / 0.0372 / 0.0363 / 0.0339 / 0.0324` | **0.6586** | **0.7988** *(recovered)* | `0.93198` | `2.9333` | Restores `rms_log10_mean` (`+5.415 z`) & `raw_act_rms_log10_v33` (`+3.040 z`) into training range |
| **`0.08x` Arm C (65 Hz HP)** | `0.0035 / 0.0017 / 0.0013 / 0.0009 / 0.0006` | 0.7016 | **1.0640** *(worst)* | `0.99899` | `0.3624` | `crest_factor`: `0.195 z`, `f0_jitter`: `0.099 z`, `f0_cv`: `0.066 z` |

### 4.3 Mechanistic Conclusions on Audio Processing
1. **Gain Matching (`target_active_rms = 0.038`) removes useful inter-class vocal loudness information on normal-level audio:**
   - Gain applied at `1.0x`: min `0.492×`, median `2.493×`, max `9.575×` (`0/40` clips hit the `0.85` tanh limiter).
   - It preserves F0 pitch features (`0.000 z` shift at `1.0x`), **but** forces every class's active RMS to `0.038` — shifting `raw_act_rms_log10_v33` by `+0.916 z`, moving W2V embeddings further from training (`0.7870 -> 0.8010`), and directly causing `NEU -> HAP` (2 clips), `SAD -> NEU` (2 clips), `FEA -> HAP` (2 clips), and `ANG -> FEA` (1 clip) errors (`-12.50 pp` on `n = 40`; `-3.98 pp` on `n = 176`).
   - Paradoxically, on severely attenuated `-21.94 dB` audio (`0.08x`), unnormalized M3 collapses to `35.00%` (`w2v_z = 1.0602`) and gain matching rescues it to `65.00%` (`w2v_z = 0.7988`) — proving **fixed-target per-clip gain matching is a flawed Band-Aid** for an amplitude-sensitive model; genuine microphone-gain invariance requires **retraining with random gain augmentation / speaker-level calibration**, not post-hoc fixed-RMS flattening.
2. **Causal 65 Hz Butterworth High-Pass Filtering (`sosfilt`) introduces phase-dispersion crest and F0 jitter distortion:**
   - Although amplitude RMS changes negligibly (`0.04332 -> 0.04329`), causal IIR phase distortion shifts `crest_factor` (`+0.264`, `0.193 z`), `f0_jitter` (`0.100 z`), `f0_cv` (`0.066 z`), and W2V embeddings (`L2 = 0.3675`, `w2v_z = 0.7870 -> 0.7942`), degrading 2 clips (`0` improved) at both `1.0x` (`77.50% -> 72.50%`) and `0.08x` (`35.00% -> 30.00%`).
