# CAREVORA – Retrospective Leakage-Controlled Evaluation on `fer2013_independent_v1`

**Evaluation Date:** 2026-12-16  
**Benchmark Dataset:** [`carevora-ai-service/evaluation_datasets/fer2013_independent_v1/`](carevora-ai-service/evaluation_datasets/fer2013_independent_v1/EVALUATION_PROTOCOL.md) (`CAREVORA_FER2013_INDEPENDENT_V1`)  
**Companion JSON Results:** [`fer2013_independent_v1_evaluation_results.json`](fer2013_independent_v1_evaluation_results.json)  
**Runner Script:** [`evaluate_independent_v1.py`](carevora-ai-service/evaluation_datasets/fer2013_independent_v1/evaluate_independent_v1.py)

> ### Important Methodological Classification & Limitation Notice
> **Classification: RETROSPECTIVE LEAKAGE-CONTROLLED EVALUATION**  
> Although `fer2013_independent_v1` removes all `694` cross-split exact/near-duplicate clusters between `train` and `val`/`locked_test` as well as `142` label-conflicted clusters, **these results must NOT be claimed as an unbiased independent locked-test evaluation of the existing models**. Historical checkpoint selection for `emotion_model_synthetic.pth` (`train_synthetic_cnn.py:271`), `resnet18_emotion_synthetic.pth` (`train_synthetic_resnet.py:223`), and `clean_seed_emotion.pth` (`train_multi_domain_synthetic.py:254–262`) previously inspected the un-deduplicated original FER-2013 `test` split during epoch selection.  
> No model weights were retrained, fine-tuned, calibrated, or selected using `val` or `locked_test` in this evaluation. All original models, camera code, source datasets, and prior reports remain untouched.

---

## 1. Executive Summary & Comparison vs. Legacy Un-Deduplicated FER-2013

1. **Impact of Removing Cross-Split Duplicate Leakage:**  
   Stripping the `694` duplicate/near-duplicate clusters shared between raw FER-2013 `train` and `test` reduces measured 5-class accuracy across the top models on `locked_test` (`N = 2,862`):
   - **ResNet18 (`resnet18_emotion_synthetic.pth`):** Drops from `63.40%` (legacy un-deduplicated FER `test`, `N=6,235`) to **62.12%** on `locked_test` (`62.89%` on `val`).
   - **Active 5-Model Ensemble (`vision_analyzer.py`):** Drops from `63.00%` (legacy `N=6,235`) to **61.43%** on `locked_test` (**-1.57 percentage points**, `57.90%` Macro F1; `63.07%` on `val`).
2. **ResNet18 Outperforms the Active 5-Model Ensemble on Both Splits:**  
   Under consistent 5-class TTA evaluation on `fer2013_independent_v1`:
   - On **`locked_test` (`N = 2,862`)**, **`ResNet18`** beats the **Active 5-Model Ensemble** across **every aggregate metric**: Accuracy (**62.12% vs. 61.43%**), Macro Precision (**60.25% vs. 58.81%**), Macro Recall (**59.22% vs. 57.94%**), Macro F1 (**59.24% vs. 57.90%**), Weighted F1 (**62.49% vs. 61.13%**), Expected Calibration Error (**0.0247 vs. 0.1115**), and low-confidence rejections (`< 0.35`) (**6.92% vs. 23.48%**, **3.39x fewer rejected frames**).
   - Even on **`val` (`N = 2,862`)**, while the ensemble edges accuracy by `+0.18 pp` (`63.07% vs. 62.89%`), `ResNet18` still achieves higher Macro F1 (**59.89% vs. 59.57%**), Weighted F1 (**63.20% vs. 62.88%**), and far better calibration (`ECE = 0.0166` vs. `0.1209`, rejections `6.29%` vs. `22.96%`).
3. **Confidence Calibration & Low-Confidence Gate (`MIN_FACIAL_CONFIDENCE = 0.35`):**
   - `LightweightEmotionCNN` rejects **50.52%** of `locked_test` frames below `0.35`; `Synthetic CNN` rejects **39.83%**; `Active 5-Model Ensemble` rejects **23.48%** (due to probability dilution across disagreeing branches, giving `ECE = 0.1115` under-confidence).
   - `Calibrator` (`emotion_synthetic_calibrator.joblib`) is severely **overconfident** (`mean = 0.6915`, `ECE = 0.1635`, only `2.03%` rejected `< 0.35`, yielding just `53.39%` accuracy on accepted frames).
   - `ResNet18` is well-calibrated (`ECE = 0.0247` on `locked_test`, `0.0166` on `val`) with only `6.92%` rejected frames.

---

## 2. Model Compatibility & Evaluation Scope

| Model Artifact | Architecture & Role | 7-Class Benchmark (`N = 3,166` each) | 5-Class Benchmark (`N = 2,862` each) |
| :--- | :--- | :---: | :---: |
| **`LightweightEmotionCNN`** (`emotion_model.pth`) | 3-stage Conv2D CNN (7 FER classes) | **Evaluated (Native)** | **Evaluated (`_probs7_to_5`)** |
| **`Synthetic CNN`** (`emotion_model_synthetic.pth`) | 3-stage Conv2D CNN, synthetic aug (7 FER classes) | **Evaluated (Native)** | **Evaluated (`_probs7_to_5`)** |
| **`ResNet18`** (`resnet18_emotion_synthetic.pth`) | Fine-tuned ResNet18 (`80x80` grayscale, 5 classes) | **Incompatible** (no `disgust`/`surprise` heads) | **Evaluated (Native)** |
| **`Clean Seed ResNet`** (`clean_seed_emotion.pth`) | Fine-tuned ResNet18 (`96x96` RGB, 5 classes) | **Incompatible** (no `disgust`/`surprise` heads) | **Evaluated (Native)** |
| **`Calibrator`** (`emotion_synthetic_calibrator.joblib`) | `StandardScaler + MLP + LogReg` on 653-d features (5 classes) | **Incompatible** (5-class output only) | **Evaluated (Native)** |
| **`Active 5-Model Ensemble`** (`vision_analyzer.py`) | Weighted blend `[0.10, 0.20, 0.10, 0.30, 0.30]` + `[1.0, 1.0, 1.05, 1.08, 0.95]` | **Incompatible** (canonical 5-class output) | **Evaluated (Native)** |

**Runtime Scope Limitation:** `_apply_open_mouth_fear_calibration` in `vision_analyzer.py` requires `min(cw, ch) >= 96`, and `_apply_highres_au_calibration` is bypassed whenever `clean_seed_emotion.pth` is loaded. Because `fer2013_independent_v1` stores native `48x48` images, neither high-resolution heuristic modifies the ensemble scores in this benchmark.

---

## 3. Native 7-Class Benchmark (`val: N = 3,166` | `locked_test: N = 3,166`)

> Random chance baseline = **14.29%**. Do **not** compare directly with 5-class accuracy numbers in Section 4.

### 3A. Overall 7-Class Performance
| Model (Eval Mode) | Split | Accuracy | Macro Prec | Macro Rec | Macro F1 | Weighted F1 | Mean Conf | ECE | Rej `< 0.35` | Acc @ Accepted |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **`LightweightEmotionCNN`** (single) | `val` | 50.19% | 39.53% | 39.59% | 38.22% | 47.27% | 0.4394* | 0.0637 | 53.16% | 67.70% |
| **`LightweightEmotionCNN`** (TTA) | `val` | 50.06% | 39.15% | 39.33% | 37.83% | 46.89% | — | 0.0644 | 53.57% | 68.30% |
| **`Synthetic CNN`** (single) | `val` | **50.44%** | **42.78%** | **40.23%** | **40.76%** | **50.72%** | — | **0.0524** | **46.53%** | 65.86% |
| **`Synthetic CNN`** (TTA) | `val` | 50.38% | 42.34% | 40.11% | 40.53% | 50.53% | — | 0.0544 | 46.97% | 65.93% |
| **`LightweightEmotionCNN`** (single) | `locked_test` | 49.49% | 39.19% | 38.94% | 37.85% | 46.65% | — | 0.0590 | 54.23% | 66.74% |
| **`LightweightEmotionCNN`** (TTA) | `locked_test` | 49.91% | 39.38% | 39.26% | 37.95% | 46.76% | — | 0.0652 | 54.45% | 66.37% |
| **`Synthetic CNN`** (single) | `locked_test` | 49.62% | 42.49% | 39.57% | 40.21% | 49.91% | — | **0.0482** | **46.18%** | 64.50% |
| **`Synthetic CNN`** (TTA) | `locked_test` | **50.54%** | **43.37%** | **40.29%** | **40.98%** | **50.80%** | — | 0.0594 | 47.38% | 65.97% |

*(\*Full confidence summary values including correct vs. incorrect means are stored in [`fer2013_independent_v1_evaluation_results.json`](fer2013_independent_v1_evaluation_results.json); e.g., on `locked_test` TTA, `LightweightEmotionCNN` mean conf is `0.5282` correct vs `0.3398` incorrect, and `Synthetic CNN` is `0.5398` correct vs `0.3502` incorrect.)*

### 3B. 7-Class Per-Class Precision / Recall / F1 (`locked_test`, TTA, `N = 3,166`)
| Class (`support`) | `LightweightEmotionCNN` (P / R / F1) | `Synthetic CNN` (P / R / F1) |
| :--- | :---: | :---: |
| **`angry`** (`428`) | 37.62% / 28.04% / 32.13% | 35.48% / **47.66%** / **40.68%** |
| **`disgust`** (`37`) | **0.00% / 0.00% / 0.00%** | **0.00% / 0.00% / 0.00%** |
| **`fear`** (`424`) | 31.53% / 8.25% / 13.08% | 29.32% / **25.24%** / **27.12%** |
| **`happy`** (`850`) | 63.97% / **82.71%** / 72.14% | **81.27%** / 75.53% / **78.29%** |
| **`neutral`** (`579`) | 42.61% / **54.75%** / 47.92% | **50.36%** / 48.19% / **49.25%** |
| **`sad`** (`581`) | **39.18%** / 43.03% / **41.02%** | 35.48% / **44.58%** / 39.51% |
| **`surprise`** (`267`) | 60.78% / **58.05%** / **59.39%** | **71.71%** / 40.82% / 52.03% |

*(Both 7-class CNNs exhibit `0.00%` recall and `0.00%` precision on `disgust`.)*

---

## 4. Standardized 5-Class Benchmark (`val: N = 2,862` | `locked_test: N = 2,862`)

> Target classes: `happy` (`851 val / 850 test`), `sad` (`582 / 581`), `angry` (`427 / 428`), `fear` (`424 / 424`), `calm` (`578 / 579`). Random chance = **20.00%**. All models evaluated with identical TTA (`orig + mirror`).

### 4A. Overall Model Comparison (`val` and `locked_test`)
| Model | Split | Accuracy | Macro Prec | Macro Rec | Macro F1 | Weighted Prec | Weighted F1 | ECE | Rej `< 0.35` | Acc @ Accepted |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| `LightweightEmotionCNN` (7→5) | `val` | 52.55% | 48.30% | 47.41% | 47.11% | 50.95% | 51.08% | 0.0776 | 48.85% (`1,398`) | 68.24% |
| `Synthetic CNN` (7→5) | `val` | 52.97% | 50.51% | 49.74% | 49.66% | 55.23% | 53.68% | 0.0551 | 39.66% (`1,135`) | 64.91% |
| `Calibrator` | `val` | 54.96% | 52.56% | 52.51% | 52.24% | 57.02% | 55.71% | 0.1422 | **1.47%** (`42`) | 55.32% |
| **`ResNet18`** | `val` | 62.89% | **60.60%** | **59.97%** | **59.89%** | **64.33%** | **63.20%** | 0.0166 | 6.29% (`180`) | 64.80% |
| `Clean Seed ResNet` | `val` | 53.88% | 50.94% | 48.68% | 47.85% | 53.37% | 52.01% | **0.0148** | 18.80% (`538`) | 58.65% |
| `Ensemble (raw blend)` | `val` | 62.86% | 59.99% | 59.20% | 59.08% | 63.06% | 62.52% | 0.1157 | 21.98% (`629`) | 70.26% |
| **`Active 5-Model Ensemble`** | `val` | **63.07%** | 60.00% | 59.73% | 59.57% | 63.21% | 62.88% | 0.1209 | 22.96% (`657`) | **70.61%** |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| `LightweightEmotionCNN` (7→5) | `locked_test` | 51.64% | 47.34% | 46.45% | 46.18% | 49.94% | 50.14% | 0.0716 | 50.52% (`1,446`) | 66.03% |
| `Synthetic CNN` (7→5) | `locked_test` | 52.24% | 49.87% | 48.97% | 48.96% | 54.35% | 52.89% | 0.0533 | 39.83% (`1,140`) | 65.10% |
| `Calibrator` | `locked_test` | 52.80% | 50.33% | 50.11% | 50.02% | 54.49% | 53.45% | 0.1635 | **2.03%** (`58`) | 53.39% |
| **`ResNet18`** | `locked_test` | **62.12%** | **60.25%** | **59.22%** | **59.24%** | **63.86%** | **62.49%** | 0.0247 | 6.92% (`198`) | 64.41% |
| `Clean Seed ResNet` | `locked_test` | 51.96% | 49.21% | 46.62% | 45.91% | 51.42% | 50.03% | **0.0213** | 19.67% (`563`) | 56.63% |
| `Ensemble (raw blend)` | `locked_test` | 61.25% | 59.04% | 57.49% | 57.49% | 61.70% | 60.85% | 0.1064 | 22.68% (`649`) | 68.59% |
| **`Active 5-Model Ensemble`** | `locked_test` | **61.43%** | 58.81% | 57.94% | 57.90% | 61.60% | 61.13% | 0.1115 | 23.48% (`672`) | **68.72%** |

### 4B. Per-Class Precision / Recall / F1 on `locked_test` (`N = 2,862`)
| Model | `happy` (`850`) P / R / F1 | `sad` (`581`) P / R / F1 | `angry` (`428`) P / R / F1 | `fear` (`424`) P / R / F1 | `calm` (`579`) P / R / F1 |
| :--- | :---: | :---: | :---: | :---: | :---: |
| `LightweightEmotionCNN` | 67.62 / 81.06 / 73.73 | 42.06 / 38.73 / 40.32 | 38.60 / 29.67 / 33.55 | 43.28 / 27.36 / 33.53 | 45.15 / 55.44 / 49.77 |
| `Synthetic CNN` | 83.95 / 74.47 / 78.93 | 36.42 / 41.31 / 38.71 | 35.89 / 50.23 / 41.87 | 40.18 / 31.84 / 35.53 | 52.92 / 46.98 / 49.77 |
| `Calibrator` | 80.59 / 71.29 / 75.66 | 42.63 / 41.82 / 42.22 | 35.74 / 46.26 / 40.33 | 40.51 / **41.27** / 40.89 | 52.17 / 49.91 / 51.02 |
| **`ResNet18`** | **91.03** / 77.65 / **83.81** | 49.52 / **53.01** / **51.21** | **52.65** / **55.61** / **54.09** | 54.52 / **41.27** / **46.98** | 53.50 / **68.57** / **60.11** |
| `Clean Seed ResNet` | 68.73 / 81.18 / 74.43 | 43.56 / 36.66 / 39.81 | 39.53 / 35.28 / 37.28 | 51.90 / 19.34 / 28.18 | 42.34 / 60.62 / 49.86 |
| **`Active 5-Model Ensemble`** | 82.19 / **82.00** / 82.10 | **50.45** / 48.54 / 49.47 | 49.57 / 54.44 / 51.89 | **57.09** / 38.92 / 46.28 | **54.74** / 65.80 / 59.76 |

*(Per-class `val` metrics are preserved in [`fer2013_independent_v1_evaluation_results.json`](fer2013_independent_v1_evaluation_results.json); e.g., on `val`, `ResNet18` achieves `84.31%` `happy` F1, `52.97%` `sad` F1, `54.75%` `angry` F1, `46.63%` `fear` F1, and `60.80%` `calm` F1.)*

---

## 5. Confidence Distribution & Low-Confidence Rejection Analysis (`locked_test`, `N = 2,862`)

| Model | Min | p10 | p25 | Median | Mean (Std) | p75 | p90 | Max | Mean Conf (Correct / Wrong) | Bin `[0.20–0.35)` | Bin `[0.35–0.50)` | Bin `[0.50–0.70)` | Bin `[0.70–0.85)` | Bin `[0.85–1.00]` |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| `LightweightEmotionCNN` | 0.2156 | 0.2607 | 0.2920 | 0.3483 | 0.4448 (0.2172) | 0.5271 | 0.8604 | 0.9982 | 0.5320 / 0.3517 | **50.52%** | 22.29% | 12.02% | 4.93% | 10.24% |
| `Synthetic CNN` | 0.2247 | 0.2864 | 0.3170 | 0.3777 | 0.4690 (0.2131) | 0.5492 | 0.8717 | 0.9988 | 0.5611 / 0.3683 | **39.83%** | 30.78% | 12.86% | 5.63% | 10.90% |
| `Calibrator` | 0.2775 | 0.4257 | 0.5136 | 0.6963 | **0.6915** (0.1992) | 0.8671 | 0.9747 | 0.9998 | 0.7691 / 0.6047 | **2.03%** | 20.61% | 27.92% | 22.08% | **27.36%** |
| **`ResNet18`** | 0.2456 | 0.3699 | 0.4466 | 0.5843 | **0.6166** (0.2018) | 0.7765 | 0.9327 | 0.9976 | 0.6864 / 0.5022 | **6.92%** | 27.92% | 31.34% | 16.00% | 17.82% |
| `Clean Seed ResNet` | 0.2281 | 0.3152 | 0.3688 | 0.4728 | 0.5329 (0.2074) | 0.6553 | 0.9030 | 0.9977 | 0.6168 / 0.4421 | **19.67%** | 36.20% | 22.68% | 8.46% | 13.00% |
| **`Active 5-Model Ensemble`** | 0.2220 | 0.3098 | 0.3546 | 0.4379 | **0.5027** (0.1988) | 0.5962 | 0.8599 | 0.9956 | 0.5726 / 0.3915 | **23.48%** | **39.83%** | 19.39% | 6.60% | 10.69% |

* **Key Calibration Finding:** Notice `0.00%` of samples fall below `0.20` (uniform 5-class floor), and `Active 5-Model Ensemble` packs **63.31%** of all predictions below `0.50` (`23.48%` rejected `< 0.35` + `39.83%` in `[0.35, 0.50)`), resulting in `ECE = 0.1115` (`locked_test`) and `0.1209` (`val`). Conversely, **`ResNet18`** maintains `ECE = 0.0247` (`locked_test`) / `0.0166` (`val`) while rejecting only `6.92%` / `6.29%`.

---

## 6. Confusion Matrices (`locked_test`, 5-Class, `N = 2,862`)

### `ResNet18 (resnet18_emotion_synthetic.pth)` — Acc = 62.12%, Macro F1 = 59.24%
| True \ Pred | `happy` | `sad` | `angry` | `fear` | `calm` | Total |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: |
| **`happy`** | **660** (77.6%) | 45 | 42 | 19 | 84 | 850 |
| **`sad`** | 19 | **308** (53.0%) | 70 | 52 | 132 (22.7%) | 581 |
| **`angry`** | 14 | 63 | **238** (55.6%) | 44 | 69 | 428 |
| **`fear`** | 10 | 112 (26.4%) | 67 (15.8%) | **175** (41.3%) | 60 | 424 |
| **`calm`** | 22 | 94 (16.2%) | 35 | 31 | **397** (68.6%) | 579 |

### `Active 5-Model Ensemble (vision_analyzer.py)` — Acc = 61.43%, Macro F1 = 57.90%
| True \ Pred | `happy` | `sad` | `angry` | `fear` | `calm` | Total |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: |
| **`happy`** | **697** (82.0%) | 37 | 38 | 16 | 62 | 850 |
| **`sad`** | 45 | **282** (48.5%) | 91 (15.7%) | 48 | 115 (19.8%) | 581 |
| **`angry`** | 33 | 60 | **233** (54.4%) | 34 | 68 | 428 |
| **`fear`** | 30 | 91 (21.5%) | 68 (16.0%) | **165** (38.9%) | 70 (16.5%) | 424 |
| **`calm`** | 43 | 89 (15.4%) | 40 | 26 | **381** (65.8%) | 579 |

*(All individual confusion matrices for `val` and `locked_test` across both 7-class and 5-class benchmarks are stored in [`fer2013_independent_v1_evaluation_results.json`](fer2013_independent_v1_evaluation_results.json).)*

---

## 7. Next Step Gate
All existing checkpoints, source datasets, camera code, and previous evaluation reports remain unchanged. Please review these retrospective leakage-controlled results and advise which approved improvement phase (e.g., **Rank 3** face detector upgrades, **Rank 4 + Rank 6** calibration/temporal smoothing, or **Rank 5 + Rank 7** clean `ResNet18` retraining strictly on `train` with `val` selection) you would like to begin next.
