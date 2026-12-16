# CAREVORA – Workstream #6: Independent Train / Validation / Locked-Test FER-2013 Protocol

**Protocol ID:** `CAREVORA_FER2013_INDEPENDENT_V1` (`seed = 42`)  
**Status:** Dataset & protocol constructed. **No models have been retrained or evaluated on these splits yet; awaiting user approval.**  
**Original Dataset Preserved:** `C:\Users\HP\Downloads\archive (1).zip` (SHA-256 `86c6796dc768cfe75820232cb5d5c7b68837217e339783b55b0978d7bd6ed2ef` verified unchanged before and after extraction).

---

## 1. Existing FER-2013 Duplicate & Near-Duplicate Inspection Summary

Inspection of `C:\Users\HP\Downloads\archive (1).zip` (`35,221` total images: `28,044` `train`, `7,177` `test`) identified substantial redundancy and cross-split leakage:

| Inspection Tier | Multi-Image Groups | Redundant Copies | Within `train` | Within `test` | Cross `train` ↔ `test` | Label-Conflicted Groups (Cross-Split) |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: |
| **Exact File MD5** | 1,491 | 1,814 | 917 | 50 | **524** | 57 (25) |
| **Exact Pixel SHA-256** | 1,491 | 1,814 | 917 | 50 | **524** | 57 (25) |
| **Exact + Mirrored Pixel SHA-256** | 1,491 | 1,814 | 917 | 50 | **524** | 57 (25) |
| **Connected Exact + Near-Duplicate Clusters** (`977` verified pairs: `corr >= 0.95` or `MAD <= 8.0`) | **1,858** | **2,576** | **1,100** | **64** | **694** | **142 (64)** |

* **Total Connected Clusters:** `32,645` unique clusters (`2,576` redundant copies removed).
* **Quarantined Ambiguous Clusters:** `142` clusters with conflicting emotion labels across duplicate/near-duplicate members (e.g., `test/angry/PrivateTest_20953901.jpg` vs. `train/sad/Training_1389634.jpg`, `corr = 0.9883`, `MAD = 6.81`) are quarantined in [`manifests/quarantined_label_conflicts.csv`](manifests/quarantined_label_conflicts.csv) and excluded from `train`, `val`, and `locked_test`.
* **Usable Unambiguous Clusters:** **`32,503`** (`25,541` pure `train`-only, `630` cross-split same-label, and `6,332` pure `test`-only clusters).

---

## 2. Historical Data & Checkpoint-Selection Leakage Audit

Recorded verbatim in [`leakage_audit.json`](leakage_audit.json):
1. **`train_emotion_model.py` & `fast_train_model.py` (`emotion_model.pth`):** Trained on raw FER-2013 `train` (`28,044`) containing `694` duplicate/near-duplicate clusters shared with `test`, with zero validation split.
2. **`train_synthetic_cnn.py` (`emotion_model_synthetic.pth`):** Warm-started on raw FER-2013 `train` and **selected saved weights directly against `test`** (`line 271`: `if fer_acc > best_fer:`).
3. **`train_synthetic_resnet.py` (`resnet18_emotion_synthetic.pth`):** Trained on raw FER-2013 `train` and **selected saved weights directly against `test`** (`line 223`: `if fer_acc > best_fer:`).
4. **`train_synthetic_ensemble.py` (`emotion_synthetic_calibrator.joblib`):** Trained on un-deduplicated FER-2013 `train` without a persisted independent validation report.
5. **`train_clean_seed_synthetic.py` & `train_multi_domain_synthetic.py` (`clean_seed_emotion.pth`):** `train_multi_domain_synthetic.py` combined `14` portrait seeds with `500/class` raw FER `train` + `archive.zip` replay and **selected saved weights using `best_score = 0.5 * unseen_acc + 0.5 * fer_acc` directly against `n=5` portraits and `1,250` FER `test` images every epoch** (`lines 254–262`).

---

## 3. Strict Subject/Image-Independent Split Design & Proposed Sizes

To guarantee **zero pixel/near-duplicate leakage** *and* preserve compatibility for evaluating existing models trained on FER-2013 `train`:
* **`train` Split:** Absorbs all `25,541` pure `train`-only clusters **plus** all `630` cross-`train`/`test` same-label clusters (`26,171` total 7-class / `23,336` 5-class), ensuring **no `train` pixels ever appear in `val` or `locked_test`**.
* **`val` & `locked_test` Splits:** Derived strictly from the **`6,332` pure `test`-only clusters** via deterministic stratified `50% / 50%` cluster-level split (`seed = 42`):
  - **`val` (`3,166` 7-class / `2,862` 5-class):** Sole split authorized for checkpoint selection, hyperparameter tuning, ensemble stacking weights, and probability calibration.
  - **`locked_test` (`3,166` 7-class / `2,862` 5-class):** Strictly write-once locked evaluation benchmark; never inspected during model selection or calibration.

### Proposed Split Counts — 7-Class Full Taxonomy (`N = 32,503`)
| Split | `angry` | `disgust` | `fear` | `happy` | `neutral` | `sad` | `surprise` | **Total (7-Class)** |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **`train`** | 3,629 | 358 | 3,608 | 6,831 | 4,672 | 4,596 | 2,477 | **26,171** |
| **`val`** | 427 | 37 | 424 | 851 | 578 | 582 | 267 | **3,166** |
| **`locked_test`** | 428 | 37 | 424 | 850 | 579 | 581 | 267 | **3,166** |
| **Total** | 4,484 | 432 | 4,456 | 8,532 | 5,829 | 5,759 | 3,011 | **32,503** |

### Proposed Split Counts — Aligned 5-Class Carevora Taxonomy (`N = 29,060`)
| Split | `happy` | `sad` | `angry` | `fear` | `calm` (`neutral`) | **Total (5-Class)** |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: |
| **`train`** | 6,831 | 4,596 | 3,629 | 3,608 | 4,672 | **23,336** |
| **`val`** | 851 | 582 | 427 | 424 | 578 | **2,862** |
| **`locked_test`** | 850 | 581 | 428 | 424 | 579 | **2,862** |
| **Total** | 8,532 | 5,759 | 4,484 | 4,456 | 5,829 | **29,060** |

**Automated Zero-Leakage Proof (`leakage_audit.json`):**
* Cluster ID overlap (`train vs val`, `train vs locked_test`, `val vs locked_test`): **`0 / 0 / 0`**
* Canonical Pixel SHA-256 overlap: **`0 / 0 / 0`**
* File MD5 overlap: **`0 / 0 / 0`**
* Near-duplicate cross-split pairs (`corr >= 0.95` or `MAD <= 8.0`): **`0 / 0 / 0`**

---

## 4. Label Mapping & Evaluation Methodology (`eval_protocol_config.json`)

1. **Consistent Dual-Space Evaluation:**
   - **7-Class Native Table (`N = 3,166` `val` / `3,166` `locked_test`, chance `14.29%`):** Evaluates 7-class architectures (`emotion_model.pth`, `emotion_model_synthetic.pth`, future 7-class models).
   - **5-Class Aligned Table (`N = 2,862` `val` / `2,862` `locked_test`, chance `20.00%`):** Evaluates 5-class models (`resnet18_emotion_synthetic.pth`, `clean_seed_emotion.pth`, `emotion_synthetic_calibrator.joblib`, ensemble) alongside 7-class models projected via `_probs7_to_5` (`happy=p[happy]`, `sad=p[sad]+0.35*p[disgust]`, `angry=p[angry]+0.65*p[disgust]`, `fear=p[fear]+0.55*p[surprise]`, `calm=p[neutral]+0.25*p[surprise]`, renormalized).
   - **Strict Rule:** 7-class and 5-class accuracies must never be mixed in a single unannotated ranking column.
2. **Required Metrics:** Overall Accuracy, Per-Class Recall/Accuracy, Precision, F1-Score, Macro F1, Weighted F1, Confusion Matrix, Expected Calibration Error (`ECE`), and `< 0.35` Unreliable Prediction Rate.
3. **Directory Structure:**
   - `images/{train,val,locked_test}/{angry,disgust,fear,happy,neutral,sad,surprise}/*.png` (lossless 48×48 grayscale PNGs)
   - [`manifests/fer2013_7class_manifest.csv`](manifests/fer2013_7class_manifest.csv)
   - [`manifests/fer2013_5class_manifest.csv`](manifests/fer2013_5class_manifest.csv)
   - [`manifests/quarantined_label_conflicts.csv`](manifests/quarantined_label_conflicts.csv)
   - [`eval_protocol_config.json`](eval_protocol_config.json), [`duplicate_audit.json`](duplicate_audit.json), [`leakage_audit.json`](leakage_audit.json), [`build_independent_fer_dataset.py`](build_independent_fer_dataset.py)
