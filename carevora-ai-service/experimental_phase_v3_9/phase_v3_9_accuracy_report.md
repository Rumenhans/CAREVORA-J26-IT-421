# CAREVORA — Phase V3.9: Controlled Speaker-Disjoint Accuracy & Error Analysis Report

**Dataset & Split Protocol:** Nested 6-fold Speaker-Disjoint GroupKFold across all 24 RAVDESS speakers (`n = 1,056` utterances: `192 ANG`, `192 FEA`, `192 HAP`, `288 NEU`, `192 SAD`; zero speaker overlap across outer train/test or inner train/val folds).  
**Important Scope Notice:**
- Actors 21–24 are **NOT** treated as a virgin locked test set (they were development-exposed in earlier phases).
- Genuine Sinhala elderly voice data currently available: **`n = 0` -> `INSUFFICIENT_DATA`**. All accuracy figures below strictly reflect acted English RAVDESS speech.
- Denominators are explicitly separated: forced 5-class models (`A, B, C, D`) are evaluated on `n = 1,056` (`100%` coverage), while confidence-gated Configuration `E` reports **both** its accepted subset (`n = 921`, `87.22%` coverage) **and** its all-submitted exact accuracy (`n = 1,056`).

---

## 1. Headline Metrics with Speaker-Clustered 95% Confidence Intervals (`n_boot = 2,000`)

| Configuration | Denominator | Accuracy (95% CI) | Macro-F1 (95% CI) | UAR (95% CI) | Wrong Predictions (out of 1,056) |
| :--- | :---: | :---: | :---: | :---: | :---: |
| **A / C — M3 Forced (100% cov.)** | `n = 1,056` | `77.46%` (`[72.63%, 81.91%]`) | `77.36%` (`[72.66%, 81.81%]`) | `77.50%` (`[72.78%, 81.95%]`) | `238` (`22.54%`) |
| **B / D — M1 Forced (100% cov.)** | `n = 1,056` | `64.20%` (`[59.94%, 68.56%]`) | `63.35%` (`[58.97%, 67.77%]`) | `63.61%` (`[59.41%, 68.06%]`) | `378` (`35.80%`) |
| **E — Selected M3 Conf.-Aware (Accepted)** | `n = 921` (`87.22%`) | **`81.87%`** (`[77.50%, 85.71%]`) | **`81.39%`** (`[76.85%, 85.25%]`) | **`81.49%`** (`[77.08%, 85.22%]`) | **`167`** (`15.81%` of 1,056; `135` `UNCERTAIN`) |
| **E — All-Submitted Exact Match** | `n = 1,056` (`100%`) | `71.40%` (`754 / 1,056`) | *(see 5×6 matrix below)* | — | `167` wrong + `135` abstained |

---

## 2. Per-Class Precision, Recall & F1

### 2.1 Configuration C — Optimized M3 Forced (`n = 1,056`, 100% Coverage)
| Class | Precision | Recall | F1-Score | Support |
| :---: | :---: | :---: | :---: | :---: |
| **ANG** | `86.07%` | `90.10%` | `88.04%` | `192` |
| **FEA** | `80.71%` | `82.81%` | `81.75%` | `192` |
| **HAP** | `79.10%` | `72.92%` | `75.88%` | `192` |
| **NEU** | `81.62%` | `77.08%` | `79.29%` | `288` |
| **SAD** | `59.33%` | `64.58%` | `61.85%` | `192` |

### 2.2 Configuration D — Optimized M1 Forced (`n = 1,056`, 100% Coverage)
| Class | Precision | Recall | F1-Score | Support |
| :---: | :---: | :---: | :---: | :---: |
| **ANG** | `75.24%` | `80.73%` | `77.89%` | `192` |
| **FEA** | `61.90%` | `67.71%` | `64.68%` | `192` |
| **HAP** | `59.54%` | `53.65%` | `56.44%` | `192` |
| **NEU** | `76.23%` | `70.14%` | `73.06%` | `288` |
| **SAD** | `43.56%` | `45.83%` | `44.67%` | `192` |

### 2.3 Configuration E — Selected M3 Confidence-Aware (`n = 921` Accepted, `135` `UNCERTAIN`)
| Class | Precision (Accepted) | Recall (Accepted) | F1-Score (Accepted) | Accepted Support | Abstained (`UNCERTAIN`) |
| :---: | :---: | :---: | :---: | :---: | :---: |
| **ANG** | `88.65%` | `94.80%` | `91.62%` | `173` | `19` (`9.9%`) |
| **FEA** | `85.96%` | `85.00%` | `85.47%` | `180` | `12` (`6.2%`) |
| **HAP** | `85.16%` | `77.65%` | `81.23%` | `170` | `22` (`11.5%`) |
| **NEU** | `84.81%` | `82.04%` | `83.40%` | `245` | `43` (`14.9%`) |
| **SAD** | `62.65%` | `67.97%` | `65.20%` | `153` | `39` (`20.3%`) |

---

## 3. Confusion Matrices

### 3.1 Configuration C — Optimized M3 Forced (`n = 1,056`)
| True \ Pred | ANG | FEA | HAP | NEU | SAD |
| :---: | :---: | :---: | :---: | :---: | :---: |
| **ANG** | **173** | 3 | 8 | 2 | 6 |
| **FEA** | 6 | **159** | 3 | 1 | 23 |
| **HAP** | 17 | 15 | **140** | 8 | 12 |
| **NEU** | 5 | 3 | 14 | **222** | 44 |
| **SAD** | 0 | 17 | 12 | 39 | **124** |

### 3.2 Configuration E — Selected M3 Confidence-Aware (`5 × 6` All-Submitted Matrix, `n = 1,056`)
| True \ Pred | ANG | FEA | HAP | NEU | SAD | `UNCERTAIN` |
| :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **ANG** | **164** | 2 | 5 | 0 | 2 | 19 |
| **FEA** | 5 | **153** | 3 | 0 | 19 | 12 |
| **HAP** | 13 | 11 | **132** | 6 | 8 | 22 |
| **NEU** | 3 | 1 | 7 | **201** | 33 | 43 |
| **SAD** | 0 | 11 | 8 | 30 | **104** | 39 |

---

## 4. V3.6.1 Accuracy Safeguards & Amplitude Variability Audit

1. **Exact V3.4/V3.5 Feature & Model Parity Verified (30 Real Clips):**
   - `198D` acoustic feature max abs diff vs. V3.4 reference: **`5e-07`** (mean `7e-08`).
   - `Wav2Vec2` raw float32 input max abs diff vs. `AutoFeatureExtractor` (`do_normalize=False`): **`0.0`**.
   - `M1` prediction agreement vs. V3.4 baseline: **`100.0%`** (max prob diff `5e-05`).
2. **Removed Destructive V3.6.1 Operations:** No fixed-RMS gain matching before Wav2Vec2, no 65 Hz high-pass filter, no hand-crafted prosody overrides, and zero `DIS -> Confusion` mapping.
3. **Amplitude Variability Diagnostic (`20` balanced clips from development-exposed Actors 21–24, out of `m3_head_6l` fit — relative diagnostic only, NOT virgin test):**
   - `0 dB` (Original): `20 / 20` usable, `75.0%` acc, `75.0%` SAD recall.
   - `-12 dB` (Quiet): **`20 / 20` usable** (0 false quiet rejections), `55.0%` acc, **`75.0%` SAD recall preserved**.
   - `-18 dB` (Far-field quiet): **`20 / 20` usable**, `55.0%` acc, **`75.0%` SAD recall preserved**.
   - *Takeaway:* Because `superb/wav2vec2-base-superb-er` (`do_normalize=False`) uses raw waveform amplitude, high-arousal classes lose accuracy at `-12/-18 dB`, while SAD recall remains intact and zero clips are falsely rejected. Proper future remediation is **training-time amplitude/far-field augmentation on real elderly data**, NOT test-time fixed-RMS gain matching (which V3.6.1 proved degrades clean speech by `-12.5 pp`).
4. **Dominant Remaining Error Pattern:** Mutual `SAD <-> NEU` confusion (`30` SAD -> NEU and `33` NEU -> SAD in Config E; `39` + `44` in Config C). Confidence gating cleanly redirects `43` ambiguous `NEU` and `39` ambiguous `SAD` utterances into `UNCERTAIN` rather than emitting misleading false alarms.
