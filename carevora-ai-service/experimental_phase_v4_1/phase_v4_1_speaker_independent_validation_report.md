# CAREVORA — Phase V4.1: Speaker-Independent Validation Report (All 15 Mandatory Metrics)

**Evaluation Results JSON:** [phase_v4_1_evaluation_results.json](file:///c:/Users/HP/Downloads/CAREVORA-J26-IT-421-main%20(1)/CAREVORA-J26-IT-421-main/carevora-ai-service/experimental_phase_v4_1/outputs/phase_v4_1_evaluation_results.json)  
**Confusion Matrices JSON:** [phase_v4_1_confusion_matrices.json](file:///c:/Users/HP/Downloads/CAREVORA-J26-IT-421-main%20(1)/CAREVORA-J26-IT-421-main/carevora-ai-service/experimental_phase_v4_1/outputs/phase_v4_1_confusion_matrices.json)

> ### **MANDATORY LANGUAGE & PROVENANCE SEPARATION**
> 1. **Genuine Multi-Speaker Sinhala Elderly Validation (`n = 0`):** **`INSUFFICIENT_DATA_FOR_SINHALA_EMOTION_ACCURACY_VALIDATION`**. Zero multi-speaker labelled Sinhala datasets (`>= 20` speakers) exist locally; single-speaker Sinhala (`n = 499`, `1` speaker) and synthetic Edge-TTS (`n = 540`) are strictly quarantined out of accuracy evaluation.
> 2. **English Offline Engineering Benchmark (`RAVDESS`, `n = 1,056`, `24` Young Adult Actors):** Validated via strict **6-fold nested speaker-disjoint GroupKFold (`GKF-24`, zero speaker overlap, zero cross-speaker exact duplicates, zero test-fold leakage)**. Disclosed as **development-exposed** across V3.3–V3.9 — **NOT** a virgin external test set and **NOT** Sinhala elderly validation.

---

## 1. Complete 15-Metric Summary Table (`GKF-24`, `n = 1,056`, `24` Unseen Speakers Out-of-Fold)

*(Reports **both** Accepted-Subset Accuracy AND All-Submitted Exact Accuracy = `correct / 1,056` without ever conflating denominators.)*

| Metric (Phase V4.1 Section 6) | Arch 1: V3.9 M3 Baseline (`198D`) | Arch 2: V4.1 Lightweight (`216D`) | Arch 3: V4.1 Compact CNN-BiLSTM | Arch 4: V4.1 Enhanced `216D+M3` | Arch 5 (Gated): V4.1 Confidence+OOD |
| :--- | :---: | :---: | :---: | :---: | :---: |
| **1. Overall All-Submitted Exact Accuracy** (`correct / 1,056`) | **`77.37%`** (`817/1,056`) | `65.44%` (`691/1,056`) | `56.72%` (`599/1,056`) | `76.14%` (`804/1,056`) | **`70.27%`** (`742/1,056`) |
| **2. Accepted-Subset Accuracy** (`correct / n_accepted`) | `77.37%` (`817/1,056`) | `65.44%` (`691/1,056`) | `56.72%` (`599/1,056`) | `76.14%` (`804/1,056`) | **`82.35%`** (`742/901`) |
| **3. Macro-F1** (on accepted predictions) | `0.7725` | `0.6425` | `0.5515` | `0.7625` | **`0.8201`** |
| **4. UAR / Balanced Accuracy** (on accepted predictions) | `0.7740` | `0.6438` | `0.5604` | `0.7642` | **`0.8222`** |
| **5–7. Per-Class Precision / Recall / F1** | See Table 2 below | See Table 2 below | See Table 2 below | See Table 2 below | See Table 2 below |
| **8. Confusion Matrix (`5×5` & `5×7` w/ `UNC` & `OOD`)** | See Section 3 | Stored in JSON | Stored in JSON | See Section 3 | See Section 3 |
| **9. 10-bin ECE** (all `1,056` calibrated probs) | `0.0308` | **`0.0197`** | `0.0480` | `0.0397` | `0.0397` |
| **10. Multiclass Brier Score** (all `1,056`) | **`0.3324`** | `0.4734` | `0.5646` | `0.3398` | `0.3398` |
| **11. Negative Log-Likelihood (`NLL`)** (all `1,056`) | **`0.6343`** | `0.8882` | `1.0883` | `0.6401` | `0.6401` |
| **12. Accepted Coverage Rate (`%`)** | `100.00%` (`1,056`) | `100.00%` (`1,056`) | `100.00%` (`1,056`) | `100.00%` (`1,056`) | **`85.32%`** (`901`) |
| **13. `UNCERTAIN` Abstention Rate (`%`)** | `0.00%` (`0`) | `0.00%` (`0`) | `0.00%` (`0`) | `0.00%` (`0`) | **`14.02%`** (`148`) |
| **14. In-Domain `OUT_OF_DOMAIN` Rejection Rate (`%`)** | `0.00%` (`0`) | `0.00%` (`0`) | `0.00%` (`0`) | `0.00%` (`0`) | **`0.66%`** (`7`) |
| **15a. Speaker-Clustered 95% CI — Accuracy** (`2,000` boots, `24` spk) | `[72.54%, 81.82%]` | `[60.70%, 70.08%]` | `[51.99%, 61.46%]` | `[71.21%, 80.87%]` | `[77.81%, 86.42%]` *(acc.)* |
| **15b. Speaker-Clustered 95% CI — Macro-F1** (`2,000` boots) | `[0.7255, 0.8177]` | `[0.5935, 0.6904]` | `[0.5057, 0.5969]` | `[0.7138, 0.8072]` | `[0.7758, 0.8583]` *(acc.)* |
| **15c. Speaker-Clustered 95% CI — UAR** (`2,000` boots) | `[0.7274, 0.8188]` | `[0.5930, 0.6913]` | `[0.5163, 0.6035]` | `[0.7177, 0.8080]` | `[0.7791, 0.8587]` *(acc.)* |
| **Wrong Forced Predictions** (`count` / `% of all 1,056`) | `239` (`22.63%`) | `365` (`34.56%`) | `457` (`43.28%`) | `252` (`23.86%`) | **`159` (`15.06%`)** (`-33.5%` rel.) |

---

## 2. Per-Class Precision, Recall, F1 & Abstention Support (`ANG`, `FEA`, `HAP`, `NEU`, `SAD`)

| Model | Class | Precision | Recall | F1-Score | Support (Accepted) | Abstained (`UNCERTAIN`) | Rejected (`OOD`) |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **Arch 1: V3.9 M3 Baseline (`198D`)** | `ANG` | `0.8607` | `0.9010` | `0.8804` | `192` | `0` | `0` |
| | `FEA` | `0.8071` | `0.8281` | `0.8175` | `192` | `0` | `0` |
| | `HAP` | `0.7865` | `0.7292` | `0.7568` | `192` | `0` | `0` |
| | `NEU` | `0.8162` | `0.7708` | `0.7929` | `288` | `0` | `0` |
| | `SAD` | `0.5913` | `0.6406` | `0.6150` | `192` | `0` | `0` |
| **Arch 2: V4.1 Lightweight (`216D`)** | `ANG` | `0.7537` | `0.7969` | `0.7747` | `192` | `0` | `0` |
| | `FEA` | `0.6173` | `0.6302` | `0.6237` | `192` | `0` | `0` |
| | `HAP` | `0.5989` | `0.5677` | `0.5829` | `192` | `0` | `0` |
| | `NEU` | `0.7878` | `0.7604` | `0.7739` | `288` | `0` | `0` |
| | `SAD` | `0.4518` | `0.4635` | `0.4576` | `192` | `0` | `0` |
| **Arch 3: V4.1 Compact CNN-BiLSTM** | `ANG` | `0.6681` | `0.7969` | `0.7268` | `192` | `0` | `0` |
| | `FEA` | `0.5281` | `0.6354` | `0.5768` | `192` | `0` | `0` |
| | `HAP` | `0.4789` | `0.3542` | `0.4072` | `192` | `0` | `0` |
| | `NEU` | `0.7121` | `0.6354` | `0.6716` | `288` | `0` | `0` |
| | `SAD` | `0.3706` | `0.3802` | `0.3753` | `192` | `0` | `0` |
| **Arch 4: V4.1 Enhanced `216D+M3`** | `ANG` | `0.8866` | `0.8958` | **`0.8912`** | `192` | `0` | `0` |
| | `FEA` | `0.8201` | `0.8073` | `0.8136` | `192` | `0` | `0` |
| | `HAP` | `0.7128` | `0.7240` | `0.7183` | `192` | `0` | `0` |
| | `NEU` | `0.8340` | `0.7326` | `0.7800` | `288` | `0` | `0` |
| | `SAD` | `0.5644` | **`0.6615`** | `0.6091` | `192` | `0` | `0` |
| **Arch 5 (Gated): V4.1 Conf.+OOD** | `ANG` | **`0.9111`** | **`0.9591`** | **`0.9345`** | `171` | `18` | `3` |
| | `FEA` | **`0.8659`** | **`0.8503`** | **`0.8580`** | `167` | `22` | `3` |
| | `HAP` | **`0.8302`** | **`0.7719`** | **`0.8000`** | `171` | `21` | `0` |
| | `NEU` | **`0.8711`** | **`0.8099`** | **`0.8394`** | `242` | `45` | `1` |
| | `SAD` | **`0.6243`** | **`0.7200`** | **`0.6687`** | `150` | `42` | `0` |

---

## 3. Confusion Matrices (`GKF-24`, `n = 1,056`)

### 3.1 Arch 1 — Frozen V3.9 M3 Baseline (`100%` coverage, `n = 1,056`)
| True \ Pred | `ANG` | `FEA` | `HAP` | `NEU` | `SAD` | Total |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: |
| **`ANG`** | **173** | 3 | 8 | 2 | 6 | 192 |
| **`FEA`** | 6 | **159** | 3 | 1 | 23 | 192 |
| **`HAP`** | 17 | 15 | **140** | 8 | 12 | 192 |
| **`NEU`** | 5 | 3 | 14 | **222** | 44 | 288 |
| **`SAD`** | 0 | 17 | 13 | 39 | **123** | 192 |

### 3.2 Arch 4 — V4.1 Enhanced `216D + M3` Fusion (`100%` coverage, `n = 1,056`)
| True \ Pred | `ANG` | `FEA` | `HAP` | `NEU` | `SAD` | Total |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: |
| **`ANG`** | **172** | 2 | 9 | 1 | 8 | 192 |
| **`FEA`** | 3 | **155** | 9 | 1 | 24 | 192 |
| **`HAP`** | 17 | 17 | **139** | 8 | 11 | 192 |
| **`NEU`** | 2 | 1 | 19 | **211** | 55 | 288 |
| **`SAD`** | 0 | 14 | 19 | **32** | **127** | 192 |

### 3.3 Arch 5 (Gated) — V4.1 Confidence + OOD Ensemble (`5 × 7` All-Submitted Matrix, `n = 1,056`)
| True \ Pred | `ANG` | `FEA` | `HAP` | `NEU` | `SAD` | `UNCERTAIN` | `OUT_OF_DOMAIN` | Total |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **`ANG`** | **164** | 2 | 3 | 0 | 2 | 18 | 3 | 192 |
| **`FEA`** | 2 | **142** | 4 | 0 | 19 | 22 | 3 | 192 |
| **`HAP`** | 14 | 10 | **132** | 7 | 8 | 21 | 0 | 192 |
| **`NEU`** | 0 | 0 | 10 | **196** | 36 | 45 | 1 | 288 |
| **`SAD`** | 0 | 10 | 10 | **22** | **108** | 42 | 0 | 192 |

---

## 4. Key Validation Findings

1. **`SAD <-> NEU` Remains the Primary Residual Confusion Pair:** Even after cutting `SAD -> NEU` misses from `39 -> 32` (`Arch 4`) and `22` (`Arch 5` accepted, with `42` ambiguous `SAD` and `45` ambiguous `NEU` clips routed safely to `UNCERTAIN`), `NEU -> SAD` (`36` accepted) and `SAD -> NEU` (`22` accepted) account for `58 / 159` (`36.5%`) of all remaining errors in `Arch 5`.
2. **Error Reduction Without Fabricating Accuracy:** `Arch 5` lowers wrong forced predictions from `239` (`22.63%`) to `159` (`15.06%`), raising accepted precision/recall across all 5 classes (`ANG` F1 `0.9345`, `FEA` F1 `0.8580`, `NEU` F1 `0.8394`, `HAP` F1 `0.8000`, `SAD` F1 `0.6687`), while honestly disclosing `70.27%` all-submitted exact accuracy at `85.32%` coverage.
3. **Sinhala Generalization Remains Unvalidated (`n = 0`):** None of the English numbers above transfer to Sri Lankan Sinhala elderly speech; external Sinhala validation remains formally `INSUFFICIENT_DATA_FOR_SINHALA_EMOTION_ACCURACY_VALIDATION`.
