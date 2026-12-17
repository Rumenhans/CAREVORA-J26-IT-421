# CAREVORA Phase V3.5 — Full Speaker-Independent Evaluation Report

**Dataset Scope & Strict Segregation:**
- **Primary Evaluated Real-Human Corpus (`RAVDESS`):** `n = 1,056` utterances across `24` actors (`RAV_01..RAV_24`), 5-class mapping (`ANG, FEA, HAP, NEU, SAD`). Evaluated via zero-overlap 6-fold `GroupKFold-24` (`4` unseen test speakers per fold; temperature scaling fitted strictly inside each training fold's inner 4-fold `GroupKFold`).
- **Full `CREMA-D` Corpus (`7,442` clips / `91` speakers):** **`BLOCKED`** due to measured `14.5–21.9 KB/s` WAN transfer constraints on the `606.16 MB` dataset (`7,432` clips absent). The `10` cached local clips (`2` young actors) are NOT substituted for full validation.
- **Sinhala Elderly Corpus:** **`n = 0` genuine elderly human clips**; results below must NOT be extrapolated to Sinhala elderly speech.

---

## 1. Overall Speaker-Independent Performance (`RAVDESS`, `n = 1,056`, `24` Speakers)

| Model | Accuracy | 95% Speaker-Clustered CI (5,000 boot) | Macro-F1 | MF1 Speaker CI95 | UAR | Uncal. ECE | Cal. ECE | Brier | NLL |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **`M1_V3_4_FusedFast`** | 64.87% | `[0.6042, 0.6960]` | 64.06% | `[0.5950, 0.6880]` | 64.38% | 0.0393 | 0.0406 | 0.4793 | 0.9031 |
| **`M3_PreSerialized_INT8_6L`** | 77.08% | `[0.7225, 0.8134]` | 77.18% | `[0.7257, 0.8132]` | 77.22% | 0.0422 | 0.0396 | **0.3315** | **0.6321** |
| **`M3_ONNX_INT8_6L`** *(CPU ORT)* | **77.37%** | **`[0.7254, 0.8182]`** | **77.25%** | **`[0.7248, 0.8175]`** | **77.40%** | 0.0414 | **0.0308** | 0.3324 | 0.6343 |
| **`M4_V3_3_INT8_8L_Ref`** *(8L)* | 76.70% | `[0.7188, 0.8106]` | 76.60% | `[0.7186, 0.8083]` | 76.81% | 0.0447 | **0.0276** | 0.3390 | 0.6425 |

### Paired Speaker-Level Wilcoxon Signed-Rank Tests (`n = 24` Speakers)

| Comparison | Mean Speaker Acc Delta | Median Delta | Wilcoxon `p`-value | Nonzero Speakers | Interpretation |
| :--- | :---: | :---: | :---: | :---: | :--- |
| `M3_ONNX_INT8` vs `M3_PyTorch_INT8` | `+0.28%` (`+0.0028`) | `0.00%` | `0.7490` | `20` | Full statistical parity across speakers |
| `M3_ONNX_INT8` vs `M1_FusedFast` | **`+12.50%`** (`+0.1250`) | `+13.64%` | **`0.000088`** | `24` | Highly significant neural fusion advantage |
| `M3_ONNX_INT8` vs `M4_INT8_8L` | `+0.66%` (`+0.0066`) | `+2.27%` | `0.6836` | `22` | 6L ONNX preserves accuracy vs heavier 8L |
| `M3_PyTorch_INT8` vs `M4_INT8_8L` | `+0.38%` (`+0.0038`) | `+2.27%` | `0.7271` | `21` | Statistically equivalent |

---

## 2. Per-Class Metrics & SAD vs. NEU Clinical Confusion Analysis

| Class (Support) | `M1_FusedFast` P / R / F1 | `M3_PyTorch_INT8_6L` P / R / F1 | `M3_ONNX_INT8_6L` P / R / F1 | `M4_INT8_8L_Ref` P / R / F1 |
| :--- | :---: | :---: | :---: | :---: |
| **`ANG` (`192`)** | 0.757 / 0.813 / 0.784 | **0.881** / 0.885 / **0.883** | 0.861 / **0.901** / 0.880 | 0.864 / 0.896 / 0.880 |
| **`FEA` (`192`)** | 0.622 / 0.693 / 0.655 | 0.819 / 0.823 / 0.821 | 0.807 / 0.828 / 0.818 | **0.833 / 0.854 / 0.843** |
| **`HAP` (`192`)** | 0.593 / 0.531 / 0.560 | 0.780 / **0.740 / 0.759** | **0.787** / 0.729 / 0.757 | 0.728 / 0.698 / 0.713 |
| **`NEU` (`288`)** | 0.779 / 0.698 / 0.736 | 0.813 / 0.757 / 0.784 | **0.816 / 0.771 / 0.793** | 0.810 / 0.757 / 0.783 |
| **`SAD` (`192`)** | 0.452 / 0.484 / 0.467 | 0.573 / **0.656** / 0.612 | **0.591** / 0.641 / **0.615** | 0.589 / 0.635 / 0.612 |

### SAD vs. NEU Pairwise Confusion Summary (`SAD = 192`, `NEU = 288`)

- **`M1_V3_4_FusedFast`:** `SAD Recall = 48.44%`, `SAD F1 = 0.4673`, `SAD → NEU = 42`, `NEU → SAD = 56`.
- **`M3_PreSerialized_INT8_6L`:** `SAD Recall = 65.62%`, `SAD F1 = 0.6117`, `SAD → NEU = 36`, `NEU → SAD = 52`.
- **`M3_ONNX_INT8_6L`:** `SAD Recall = 64.06%`, **`SAD F1 = 0.6150`** (`highest SAD precision 0.5913`), `SAD → NEU = 39`, **`NEU → SAD = 44`** (`fewest false sadness alarms`).
- **`M4_V3_3_INT8_8L_Ref`:** `SAD Recall = 63.54%`, `SAD F1 = 0.6115`, `SAD → NEU = 37`, `NEU → SAD = 47`.

### `M3_ONNX_INT8_6L` Confusion Matrix (Rows=True, Cols=Predicted `[ANG, FEA, HAP, NEU, SAD]`)

| True \ Pred | `ANG` | `FEA` | `HAP` | `NEU` | `SAD` |
| :---: | :---: | :---: | :---: | :---: | :---: |
| **`ANG`** | **173** | 3 | 8 | 2 | 6 |
| **`FEA`** | 6 | **159** | 3 | 1 | 23 |
| **`HAP`** | 17 | 15 | **140** | 8 | 12 |
| **`NEU`** | 5 | 3 | 14 | **222** | 44 |
| **`SAD`** | 0 | 17 | 13 | 39 | **123** |

---

## 3. Per-Speaker Performance Across All `24` Speakers (`n = 44` Clips/Speaker)

| Model | Mean Acc | Std Acc | Min Speaker Acc | Max Speaker Acc |
| :--- | :---: | :---: | :---: | :---: |
| `M1_V3_4_FusedFast` | 64.87% | 11.61% | 47.73% (`RAV_09`, `RAV_23`) | 86.36% (`RAV_22`) |
| `M3_PreSerialized_INT8_6L` | 77.08% | 11.32% | 50.00% (`RAV_09`) | 93.18% (`RAV_02`, `RAV_22`) |
| **`M3_ONNX_INT8_6L`** | **77.37%** | 11.78% | **54.55%** (`RAV_09`) | **95.45%** (`RAV_02`, `RAV_08`) |
| `M4_V3_3_INT8_8L_Ref` | 76.70% | 11.52% | 47.73% (`RAV_09`) | 93.18% (`RAV_15`) |

| Speaker | `M1 Fast` | `M3 PT INT8` | `M3 ONNX INT8` | `M4 PT 8L` | Speaker | `M1 Fast` | `M3 PT INT8` | `M3 ONNX INT8` | `M4 PT 8L` |
| :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| `RAV_01` | 68.18% | **86.36%** | 79.55% | 77.27% | `RAV_13` | 50.00% | 54.55% | 56.82% | **61.36%** |
| `RAV_02` | 81.82% | 93.18% | **95.45%** | 88.64% | `RAV_14` | 72.73% | 88.64% | **90.91%** | 88.64% |
| `RAV_03` | 63.64% | **81.82%** | 77.27% | 72.73% | `RAV_15` | 77.27% | 86.36% | 88.64% | **93.18%** |
| `RAV_04` | 59.09% | **68.18%** | 65.91% | 63.64% | `RAV_16` | 61.36% | **72.73%** | 65.91% | 70.45% |
| `RAV_05` | 56.82% | **75.00%** | 72.73% | 72.73% | `RAV_17` | 54.55% | **63.64%** | **63.64%** | 61.36% |
| `RAV_06` | 52.27% | **86.36%** | 84.09% | 81.82% | `RAV_18` | 59.09% | 70.45% | 75.00% | **86.36%** |
| `RAV_07` | 79.55% | 84.09% | 86.36% | **88.64%** | `RAV_19` | 59.09% | 75.00% | 75.00% | **84.09%** |
| `RAV_08` | 81.82% | 86.36% | **95.45%** | 86.36% | `RAV_20` | **72.73%** | 65.91% | 59.09% | 65.91% |
| `RAV_09` | 47.73% | 50.00% | **54.55%** | 47.73% | `RAV_21` | 63.64% | 84.09% | 84.09% | **90.91%** |
| `RAV_10` | 50.00% | 63.64% | **70.45%** | **70.45%** | `RAV_22` | 86.36% | **93.18%** | **93.18%** | 88.64% |
| `RAV_11` | 61.36% | 75.00% | **77.27%** | 65.91% | `RAV_23` | 47.73% | **79.55%** | 77.27% | 72.73% |
| `RAV_12` | 75.00% | **84.09%** | 79.55% | 81.82% | `RAV_24` | 75.00% | 81.82% | **88.64%** | 79.55% |
