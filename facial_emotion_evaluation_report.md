# CAREVORA – Facial Emotion Recognition Model Evaluation & Performance Audit

**Audit Date:** 2026-12-15  
**Scope:** Evaluation-only performance audit of the active Facial Emotion Recognition (FER) subsystem (`carevora-ai-service/vision_analyzer.py`, `/api/ml/analyze-photo`, and Flutter client capture pipeline)  
**Integrity Guarantee:** Zero models were retrained, modified, overwritten, or deleted during this evaluation. All model weights, configuration files, and camera integration code remain bit-for-bit identical to their pre-audit state (verified via SHA-256 backup manifest).

**Companion Artifacts:**
- Structured JSON Metrics: [`facial_emotion_evaluation_results.json`](facial_emotion_evaluation_results.json)
- Confusion Matrix Visualization: [`facial_emotion_confusion_matrices.png`](facial_emotion_confusion_matrices.png)
- Pre-Audit SHA-256 Backup Directory: [`carevora-ai-service/backups/fer_eval_backup_20261215/`](carevora-ai-service/backups/fer_eval_backup_20261215/backup_manifest_sha256.json)

---

## 1. Executive Summary

This audit evaluates the entire active CAREVORA Facial Emotion Recognition (FER) pipeline across official FER-2013 benchmarks, existing internal portrait validation splits, an external non-FER RGB generalization cohort, simulated elderly-care environmental stressors, and live camera / streaming telemetry.

### Headline Findings
1. **Saved Repo Metrics vs. Actual Deployed Pipeline:** The repository's persisted [`carevora-ai-service/model_metrics.json`](carevora-ai-service/model_metrics.json) (and `/api/ml/model-metrics`) reflects only the legacy October 2026 7-class baseline CNN (`emotion_model.pth`: **50.05%** test accuracy on `N = 7,177`; **50.91%** sampled train accuracy) and contains **no validation split metrics**. The **live camera system** actually runs a **5-model hybrid ensemble** (`emotion_model.pth`, `emotion_model_synthetic.pth`, `emotion_synthetic_calibrator.joblib`, `resnet18_emotion_synthetic.pth`, and `clean_seed_emotion.pth`) projecting outputs onto 5 canonical elderly-care classes (`happy`, `sad`, `angry`, `fear`, `calm`).
2. **FER-2013 Test Performance (5-Class Aligned, `N = 6,235`):**
   - Best single model on FER-2013: **`resnet18_emotion_synthetic.pth`** at **63.40% accuracy** (**61.20%** Macro F1, **63.74%** Weighted F1; only **6.26%** predictions below the `0.35` reliability gate).
   - **Active Live 5-Model Ensemble:** **63.00% accuracy** (`3,928 / 6,235`), **60.28%** Macro F1, **62.79%** Weighted F1. Ensemble probability averaging lowers mean confidence (`0.5076` vs. `0.6268` for ResNet18 alone) and raises the proportion of frames rejected as unreliable (`< 0.35` confidence) from **6.26% to 22.50%**.
3. **Validation Data Integrity & Leakage Findings:**
   - **No independent FER-2013 validation split exists.** All FER-2013 trainers select best checkpoints or evaluate directly on FER-2013 `test`, and `524` exact MD5 duplicate images exist between FER-2013 `train` and `test`.
   - The clean-portrait validation split in `train_multi_domain_synthetic.py` contains only **`n = 5` held-out images** (`1` per class), scoring **40.00% (2/5)** for both `clean_seed_emotion.pth` and the Live 5-Model Ensemble against **100.00% (14/14)** on training seeds — demonstrating severe small-sample overfitting and confirming that `n = 5` is **insufficient to demonstrate generalization**.
   - On a **zero-overlap external 96x96 RGB test (`N = 1,000`, 4 classes: `happy`, `sad`, `angry`, `calm`)**, the **Live 5-Model Ensemble achieves 64.50% accuracy** (**65.02%** 4-class Macro F1), outperforming the FER-only baseline CNN (**40.40%**) by **+24.10 percentage points**, showing that the multi-domain components help out-of-domain RGB generalization, though still far below clinical reliability thresholds.
   - **Real Elderly-Care Validation Gap:** Zero real elderly-care clinical facial ground-truth assessments exist in the project (`0` geriatric care-home subjects).
4. **Live Camera & Elderly Environment Suitability:**
   - On `15` consecutive frames (`1 Hz`) from the local hardware webcam (`HP True Vision HD Camera`, unoccupied room background), the pipeline safely rejected **15/15 (100%)** frames as `no_face` (`0` false positives, mean latency `65.35 ms`).
   - On a controlled `1 Hz` webcam-jitter probe across `5` senior stock portrait fixtures (`60` frames via `POST /api/ml/analyze-photo`), `happy`, `confused/angry`, and `calm` were `100%` temporally stable (`0%` flips), whereas `senior_fear_face.jpg` flipped on **40.00%** of transitions (including a hard threshold jump from `0.32` `sad` to `0.602` `fear` triggered by `_apply_open_mouth_fear_calibration`) and `senior_sad_face.jpg` flipped on **27.27%** of transitions (83.33% misclassified as `angry`, 75% below `0.35` confidence).
   - Under environmental stress perturbations, OpenCV Haar detection dropped sharply under **low lighting (`0.22x` brightness: `1.0%` detection)**, **`15°` head tilt (`4.5%` detection)**, and **simulated eyeglasses (`13.0%` detection, conditional accuracy dropping from `72.06%` to `57.69%`)**.

---

## 2. Existing Model Architecture

Inspection of [`carevora-ai-service/vision_analyzer.py`](carevora-ai-service/vision_analyzer.py) confirms that **five distinct trained ML/DL artifacts** participate in live facial emotion inference (separate from `carevora-ai-service/face_auth.py`, which performs login identity verification via `InceptionResnetV1`/`MTCNN` or `HOG+LBP+DCT` and does not compute emotions):

| Artifact File | Model Architecture | Input Spec | Output Classes | Size (Bytes) | Role in `vision_analyzer.py` |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `emotion_model.pth` | `LightweightEmotionCNN` (3x Conv2D+BN+ReLU+MaxPool `32->64->128` -> `Linear(4608,128)` -> `Linear(128,7)`, Dropout `0.3`) | `48x48` RGB, `[-1, 1]` norm | 7 FER classes (mapped 7→5 via `_probs7_to_5`) | 2,748,754 | Required base model (`0.10` ensemble weight; also supplies `128-d` embedding + `7-d` probs to calibrator) |
| `emotion_model_synthetic.pth` | `LightweightEmotionCNN` (same 3-stage CNN architecture, warm-started from `emotion_model.pth` with synthetic webcam domain augmentation) | `48x48` RGB, `[-1, 1]` norm | 7 FER classes (mapped 7→5 via `_probs7_to_5`) | 2,749,128 | Synthetic-augmented CNN branch (`0.20` ensemble weight) |
| `emotion_synthetic_calibrator.joblib` | `StandardScaler` + `0.65 * MLPClassifier(192, 64)` + `0.35 * LogisticRegression(C=0.2)` on **653-d** hybrid vector (`7` CNN probs + `128` CNN emb + `512` L2-norm `ResNet18(ImageNet, fc=Identity)` @ `96x96` + `6` AU cues) | Multi-scale (`48x48` CNN + `96x96` ImageNet ResNet18 + AU heuristics) | 5 classes (`happy, sad, angry, fear, calm`) | 1,710,634 | Hybrid feature calibrator (`0.10` ensemble weight; also gates open-mouth `fear` rule via `p5_cal[3]`) |
| `resnet18_emotion_synthetic.pth` | `ResNet18` (`layer3`, `layer4`, `fc=Dropout(0.35)+Linear(512,5)` fine-tuned; early layers frozen) | `80x80` autocontrasted grayscale→RGB, ImageNet norm | 5 classes | 44,796,363 | Grayscale domain-aligned ResNet branch (`0.30` ensemble weight) |
| `clean_seed_emotion.pth` | `ResNet18` (`layer3`, `layer4`, `fc=Dropout(0.30)+Linear(512,5)` fine-tuned; early layers frozen) | `96x96` full RGB, ImageNet norm | 5 classes | 44,795,275 | Multi-domain RGB ResNet branch (`0.30` ensemble weight) |

**Auxiliary & Supporting Files Audited:**
- `emotion_model_checkpoint.pth` (`2,749,991` bytes): Metadata-wrapped copy of October 2026 baseline (`{'test_accuracy': 50.05, 'train_accuracy': 50.91, 'dataset': 'FER-2013', 'timestamp': '2026-10-14 09:51:15'}`), **not loaded** at runtime.
- **Face Detection & Preprocessing (`detect_and_crop_face`):** Uses OpenCV `cv2.CascadeClassifier` (`haarcascade_frontalface_alt2.xml` followed by `haarcascade_frontalface_default.xml`) on histogram-equalized grayscale frames (`max_dim=640`, `scaleFactor=1.1`, `minNeighbors=6`, `minSize=(44, 44)`), filtered by YCrCb skin-ratio `>= 0.18` and luminance `std >= 12.0`, with global guards (`std >= 11.0`, `18.0 <= mean_lum <= 248.0`) and crop gradient check (`>= 5.5`). Falls back to a bilateral eye-pair + YCrCb geometric detector only if OpenCV `CascadeClassifier` is unavailable. Note: small crops `max(w, h) <= 64` (such as `48x48` FER-2013 faces) bypass detection directly.

---

## 3. Active Camera Model Configuration

Live capture runs end-to-end across three integrated layers:

1. **Flutter Client Capture ([`automatic_facial_capture_service.dart`](lib/features/assessment/application/automatic_facial_capture_service.dart)):**
   - `DefaultFacialCameraAdapter`: Front-facing camera preferred, `ResolutionPreset.medium`, audio disabled, JPEG encoding.
   - `AutomaticFacialCaptureService`: Consent-gated single-flight capture every **`1 second`** (`captureInterval = const Duration(seconds: 1)`), recording per-frame `FacialEmotionResult` and aggregating session probabilities via confidence-weighted soft probability sum + frame frequency (`hasSufficientInferences: valid.length >= 2`).
   - `FacialEmotionAiService` ([`facial_emotion_ai_service.dart`](lib/features/assessment/application/facial_emotion_ai_service.dart)): Multipart `POST /api/ml/analyze-photo` (`6s` timeout). Applies `minReliableConfidence = 0.35`.

2. **FastAPI Inference Endpoint ([`main.py`](carevora-ai-service/main.py#L317-L333)):**
   - `POST /api/ml/analyze-photo` executes `analyze_facial_affect(image_bytes=contents)` in `run_in_threadpool` (protected by optional `X-Carevora-Internal-Key` and `X-Carevora-Consent-Verified` middleware).

3. **Live Runtime Fusion & Post-Processing (`vision_analyzer.py` lines 862–964):**
   - **All 5 models are active at runtime** on this system (`base=True, synth=True, res=True, clean=True, cal=True`).
   - **Test-Time Augmentation (TTA):** Every model averages softmax predictions across `[face_crop, horizontal_mirror(face_crop)]`.
   - **7-to-5 Probability Mapping (`_probs7_to_5`):** Maps base and synthetic 7-class CNN outputs via:
     - `happy = p[happy]`
     - `sad = p[sad] + 0.35 * p[disgust]`
     - `angry = p[angry] + 0.65 * p[disgust]`
     - `fear = p[fear] + 0.55 * p[surprise]`
     - `calm = p[neutral] + 0.25 * p[surprise]` (renormalized to sum to `1.0`).
   - **Ensemble Blend (`ens5`):** `0.10 * p5_base + 0.20 * p5_synth + 0.10 * p5_cal + 0.30 * p5_res + 0.30 * p5_clean`.
   - **Class Calibration Multipliers:** `[happy: 1.00, sad: 1.00, angry: 1.05, fear: 1.08, calm: 0.95]`, renormalized.
   - **Heuristic Gates:** `_apply_highres_au_calibration` is **explicitly bypassed** whenever `clean_seed_emotion.pth` is loaded (`if p5_clean is None:`). `_apply_open_mouth_fear_calibration` **remains active** on face crops `>= 96 px` (`p5_cal[3] >= 0.46`, `p5_cal[3] > 1.30 * p5_cal[4]`, `open_dark_px >= 0.14`, `open_rows >= 0.35`, `mouth_to_cheek < 0.88`, `ens5[0] < 0.38`), adding `+0.42` to `fear` and multiplying `calm` by `0.62`.
   - **Affect Score & Reliability Gate:** `compute_facial_affect_score` uses weights `{happy: 95, calm: 75, fear: 35, sad: 25, angry: 20}` via `clamp(50 + conf * (expected_valence - 50), 0, 100)`, returning `(None, False)` whenever `confidence < 0.35` (`MIN_FACIAL_CONFIDENCE`).

---

## 4. Dataset Description

Three local datasets/archives and one in-repo stock portrait collection were identified across the training scripts:

| Dataset | Location | Format & Resolution | Split Breakdown & Counts | Notes / Provenance |
| :--- | :--- | :--- | :--- | :--- |
| **FER-2013** | `C:\Users\HP\Downloads\archive (1).zip` | Grayscale-sourced `48x48` JPEG/PNG | **`train`:** `28,044` (`happy: 6,979`, `neutral: 4,844`, `sad: 4,826`, `fear: 3,995`, `angry: 3,891`, `surprise: 3,073`, `disgust: 436`) <br>**`test`:** `7,177` (`happy: 1,774`, `sad: 1,247`, `neutral: 1,233`, `fear: 1,024`, `angry: 957`, `surprise: 831`, `disgust: 111`) | Web-scraped adult/mixed facial expressions. **`524` exact MD5 duplicate images exist between `train` and `test`**. Zero elderly-care demographics metadata. |
| **AffectNet-Style RGB Archive** | `C:\Users\HP\Downloads\archive.zip` | `96x96` JPEG (`processed_data/<emo>/`) | Non-augmented (`40,024` total): `happy: 11,398`, `neutral: 8,166`, `sad: 6,535`, `angry: 4,656`, `surprise: 4,139`, `fear: 3,975`, `disgust: 1,155`. <br>Color (`mean |R-G| > 3.5`): `happy: 4,918`, `neutral: 2,414`, `sad: 1,623`, `angry: 596`, **`fear: 168`** | `0` MD5 overlap with FER-2013 zip bytes, but non-color entries (`mean |R-G| <= 3.5`) may include upscaled grayscale facial corpora. `clean_seed_emotion.pth` sampled up to `220/class` color images (exhausting all `168` color `fear` images). |
| **Clean Faces Portrait Seeds** | `C:\Users\HP\Downloads\clean_faces` | High-res RGB JPEG | **`13` images total** (`angry: 2`, `calm: 2`, `fear: 3`, `happy: 3`, `sad: 3`) | Curated seed portraits (South Asian & adult portraits). |
| **Repo Senior Portraits** | `assets/images/landing/senior_*face.jpg` | High-res RGB JPEG | **`5` images** (`happy`, `sad`, `confused`, `fear`, `neutral_calm`) | UI stock fixtures also ingested by `train_multi_domain_synthetic.py` and used for regression checks (`RawSeniors=X/5`). |

*Note on `USER_CALM_WEBCAM.jpg`:* `train_multi_domain_synthetic.py` references an external user photo (`C:\Users\HP\.gemini\antigravity\brain\d696310c-123e-47dc-b861-8ad41fde4c29\.user_uploaded\media_1796436099395_76fe7f16.jpg`) which is **no longer present on disk** (`os.path.exists == False`).

---

## 5. Training / Validation / Test Split Information

Auditing every training script in `carevora-ai-service/` exposes critical split hygiene weaknesses:

| Training Script | Output Checkpoint | Train Data | Validation Split Used | Test / Model Selection Target | Data Overlap & Leakage Audit |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `train_emotion_model.py` | `emotion_model.pth` | FER-2013 `train` (`28,044`) | **None** | FER-2013 `test` (`7,177`) | `524` exact MD5 duplicates between FER `train` & `test`. |
| `train_synthetic_cnn.py` | `emotion_model_synthetic.pth` | FER-2013 `train` balanced quotas + synthetic webcam aug (10 epochs) | **None** | **`test` set checkpoint selection (`if fer_acc > best_fer:`)** on `2,000` FER `test` + `5` `senior_*` portraits | **Test-set leakage into model selection** (`best_fer` uses FER `test` split directly). |
| `train_synthetic_ensemble.py` | `emotion_synthetic_calibrator.joblib` | FER-2013 `train` (`1,600/class` x 3 synthetic views = `24,000`) | Sklearn `MLPClassifier(early_stopping=True)` internal 10% fraction only (unlogged) | Evaluated on `2,000` FER `test` (`400/class`) + `5` `senior_*` portraits | No persisted validation metrics; no overlap-free external benchmark. |
| `train_synthetic_resnet.py` | `resnet18_emotion_synthetic.pth` | FER-2013 `train` (`1,500/class/epoch` balanced 5-cls, 7 epochs) | **None** | **`test` set checkpoint selection (`if fer_acc > best_fer:`)** on `2,000` FER `test` + `5` `senior_*` | **Test-set leakage into model selection** (`best_fer` optimizes checkpoint epoch directly on FER `test`). |
| `train_multi_domain_synthetic.py` | `clean_seed_emotion.pth` | `14` train portrait seeds (`250/cls/ep` aug) + replay (`500/cls` FER `train` + up to `220/cls` `archive.zip` color) | `5` held-out portrait seeds (`te_clean`, 1/class) | **Checkpoint selection (`best_score`) uses `0.5 * unseen_acc + 0.5 * fer_acc`** (`fer_test` = `250/class` from FER `test`) | **`n=5` validation set is statistically invalid.** Moreover, `best_score` directly used `fer_test` + `te_clean` every epoch, causing selection bias. |

---

## 6. Overall Accuracy Comparison

> **Methodological Distinction — 7-Class vs. 5-Class Metrics:**  
> Native 7-class FER-2013 (`N = 7,177`, random chance = **14.29%**) includes `disgust` (`111` samples, **0.0% recall** in both CNNs) and `surprise` (`831` samples). The 5-class evaluation restricts evaluation to the 5 canonical Carevora target classes present in FER-2013 (`happy`, `sad`, `angry`, `fear`, `neutral -> calm`; **`N = 6,235`**, random chance = **20.00%**) and maps 7-class CNN probability vectors via `_probs7_to_5`. **Direct numerical comparisons must only be drawn within the same label space.**

### 6A. Native 7-Class FER-2013 Official Test Split (`N = 7,177`)
| Model | Eval Mode | Correct / Total | Overall Accuracy | Macro Precision | Macro Recall | Macro F1 | Weighted F1 | Mean Conf | Conf `< 0.35` Rate |
| :--- | :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| `emotion_model.pth` | Single-crop | 3,592 / 7,177 | **50.05%** | 40.13% | 40.59% | 39.00% | 47.02% | 0.4431 | 52.38% |
| `emotion_model.pth` | TTA (orig+flip) | 3,595 / 7,177 | **50.09%** | 39.93% | 40.53% | 38.79% | 46.81% | 0.4408 | 52.70% |
| `emotion_model_synthetic.pth` | Single-crop | 3,634 / 7,177 | **50.63%** | 44.04% | 41.89% | 42.26% | 50.97% | 0.4532 | 44.49% |
| `emotion_model_synthetic.pth` | TTA (orig+flip) | 3,657 / 7,177 | **50.95%** | 44.15% | 42.09% | 42.44% | 51.23% | 0.4505 | 45.37% |

*(Note: `50.05%` on single-crop `emotion_model.pth` reproduces `model_metrics.json` down to the exact sample count `3,592 / 7,177`.)*

### 6B. Aligned 5-Class Comparison Across All Active Models
Evaluating all models under identical **TTA (original + mirror)** and consistent 5-class labeling:

| Model / Pipeline | Ensemble Weight | FER-2013 5-Cls (`N=6,235`) Acc | FER-2013 Balanced (`N=2,000`) Acc | Held-Out Portrait Val (`n=5`) Acc | Train Seed Portraits (`n=14`) Acc | External RGB 5-Cls (`N=840`) Acc | Strict Unseen RGB 4-Cls (`N=1,000`) Acc |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| `emotion_model.pth` (7→5) | 0.10 | 51.64% | 47.70% | 60.00% (3/5) | 57.14% (8/14) | 33.10% | 40.40% |
| `emotion_model_synthetic.pth` (7→5) | 0.20 | 52.96% | 51.00% | 60.00% (3/5) | 57.14% (8/14) | 36.07% | 43.90% |
| `emotion_synthetic_calibrator.joblib` | 0.10 | 55.11% | 54.70% | 40.00% (2/5) | 50.00% (7/14) | 35.83% | 40.50% |
| `resnet18_emotion_synthetic.pth` | 0.30 | **63.40%** | **63.05%** | 60.00% (3/5) | 57.14% (8/14) | 53.21% | 64.00% |
| `clean_seed_emotion.pth` | 0.30 | 52.73% | 50.00% | 40.00% (2/5) | **100.00% (14/14)** | **61.31%**\* | 57.90% |
| `live_5_model_ensemble_raw` (no mult.) | — | 62.79% | 61.10% | — | — | — | — |
| **Live 5-Model Ensemble (`vision_analyzer.py`)** | **1.00** | **63.00%** | **61.80%** | **40.00% (2/5)** | **100.00% (14/14)** | **60.48%** | **64.50%** |

\* *Note: In the `N=840` 5-class external RGB split, `clean_seed_emotion.pth` overlapped `archive.zip` replay samples (including all `168` color `fear` images). In the `N=1,000` 4-class strict unseen RGB benchmark (`happy`, `sad`, `angry`, `calm`), all possible `clean_seed_emotion.pth` replay filenames were excluded (`0` overlap for all 5 models).*

**Key Takeaway on Ensemble Value:**
- On **48x48 grayscale FER-2013 (`N=6,235`)**, blending `clean_seed_emotion.pth` (52.73%) and the two lightweight CNNs (51.64%–52.96%) with `resnet18_emotion_synthetic.pth` (63.40%) yields **63.00%** (`-0.40%` vs. ResNet18 alone).
- On **unseen 96x96 RGB color portraits (`N=1,000`)**, however, the **Live 5-Model Ensemble (`64.50%`) beats every individual branch**, notably rescuing `sad` recall from `22.4%` (baseline CNN) and `60.4%` (ResNet80 Gray) to **`69.2%`**.

---

## 7. Per-Class Performance (FER-2013 5-Class Test Split, `N = 6,235`)

Class supports: `happy = 1,774`, `sad = 1,247`, `neutral/calm = 1,233`, `fear = 1,024`, `angry = 957`.

### Per-Class Accuracy (= Recall %) Across All Models
| Model | `happy` (n=1,774) | `sad` (n=1,247) | `angry` (n=957) | `fear` (n=1,024) | `calm` (n=1,233) |
| :--- | :---: | :---: | :---: | :---: | :---: |
| `emotion_model.pth` (7→5) | 81.40% | 38.17% | 30.62% | 28.32% | 58.15% |
| `emotion_model_synthetic.pth` (7→5) | 73.96% | 42.66% | 51.62% | 33.50% | 50.36% |
| `emotion_synthetic_calibrator.joblib` | 72.77% | 42.50% | 51.83% | **47.36%** | 51.42% |
| `resnet18_emotion_synthetic.pth` | 78.75% | **53.33%** | **58.41%** | 45.80% | **69.99%** |
| `clean_seed_emotion.pth` | 81.23% | 38.41% | 37.30% | 21.68% | 63.99% |
| **Live 5-Model Ensemble (Active)** | **82.53%** | **49.72%** | **57.78%** | **43.95%** | **68.21%** |

**Per-Class Observations:**
- **`happy`** is consistently strong (`82.53%` ensemble recall, `83.51%` precision), benefiting from distinctive high-contrast zygomatic/mouth cues.
- **`fear`** is the weakest class across every model (**43.95%** ensemble recall; collapses to **21.68%** in `clean_seed_emotion.pth` on FER-2013 and **8.33%** in `resnet18_emotion_synthetic.pth` on external RGB!).
- **`sad`** barely crosses chance in ensemble recall (**49.72%** on FER-2013), frequently confused with `calm` (`255` samples = `20.4%`) and `angry` (`179` samples = `14.4%`).

---

## 8. Precision, Recall, and F1-Score

### 8A. Summary Metrics Across Models (`FER-2013 5-Class Test, N = 6,235`)
| Model | Accuracy | Macro Precision | Macro Recall | Macro F1 | Weighted Precision | Weighted F1 | Mean Max Conf | `< 0.35` Unreliable Rate |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| `emotion_model.pth` | 51.64% | 47.96% | 47.33% | 46.82% | 50.09% | 50.09% | 0.4454 | **49.16%** |
| `emotion_model_synthetic.pth` | 52.96% | 51.24% | 50.42% | 50.37% | 54.98% | 53.56% | 0.4724 | 38.73% |
| `emotion_synthetic_calibrator.joblib` | 55.11% | 53.25% | 53.18% | 52.99% | 56.61% | 55.65% | **0.6953** | **1.65%** |
| `resnet18_emotion_synthetic.pth` | **63.40%** | **62.06%** | **61.26%** | **61.20%** | **64.99%** | **63.74%** | 0.6268 | **6.26%** |
| `clean_seed_emotion.pth` | 52.73% | 50.94% | 48.52% | 47.63% | 52.73% | 50.88% | 0.5305 | 19.25% |
| `live_5_model_ensemble_raw` | 62.79% | 61.03% | 60.03% | 59.90% | 63.27% | 62.48% | 0.5104 | 21.72% |
| **Live 5-Model Ensemble (Active)** | **63.00%** | **60.88%** | **60.44%** | **60.28%** | **63.24%** | **62.79%** | 0.5076 | **22.50%** |

*(All values directly verified from [`facial_emotion_evaluation_results.json`](facial_emotion_evaluation_results.json).)*

### 8B. Per-Class Precision, Recall, and F1-Score — Active Live 5-Model Ensemble (`N = 6,235`) vs. Best Single Model (`resnet18_emotion_synthetic.pth`)
| Class | Support | Live Ensemble Precision | Live Ensemble Recall | Live Ensemble F1 | ResNet18 80px Precision | ResNet18 80px Recall | ResNet18 80px F1 |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **`happy`** | 1,774 | 83.51% | 82.53% | **83.02%** | **91.19%** | 78.75% | **84.51%** |
| **`sad`** | 1,247 | **52.54%** | 49.72% | 51.09% | 51.23% | **53.33%** | **52.26%** |
| **`angry`** | 957 | 52.77% | 57.78% | 55.16% | **55.13%** | **58.41%** | **56.72%** |
| **`fear`** | 1,024 | **59.37%** | 43.95% | 50.51% | 58.41% | **45.80%** | **51.34%** |
| **`calm`** | 1,233 | **56.22%** | 68.21% | **61.63%** | 54.35% | **69.99%** | 61.18% |
| **Macro Avg** | 6,235 | 60.88% | 60.44% | **60.28%** | 62.06% | 61.26% | **61.20%** |
| **Weighted Avg** | 6,235 | 63.24% | 63.00% | **62.79%** | 64.99% | 63.40% | **63.74%** |

*(Also notable on External Strictly Unseen 4-Class RGB `N = 1,000`: Live Ensemble reaches **64.50%** Acc / **65.02%** 4-class Macro F1 with `happy`: 83.6% recall, `sad`: 69.2% recall, `calm`: 56.0% recall, `angry`: 49.2% recall.)*

---

## 9. Confusion Matrices

Full visual comparison across all 6 model configurations on FER-2013 (`N = 6,235`):

![CAREVORA FER-2013 5-Class Confusion Matrices](facial_emotion_confusion_matrices.png)

### Raw Confusion Matrix — Active Live 5-Model Ensemble (`N = 6,235`, Acc = 63.00%)
Rows = True Labels, Columns = Predicted Labels:

| True \ Pred | `happy` | `sad` | `angry` | `fear` | `calm` | Total |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: |
| **`happy`** | **1,464** (82.5%) | 70 (3.9%) | 76 (4.3%) | 55 (3.1%) | 109 (6.1%) | 1,774 |
| **`sad`** | 87 (7.0%) | **620** (49.7%) | 179 (14.4%) | 106 (8.5%) | 255 (20.4%) | 1,247 |
| **`angry`** | 62 (6.5%) | 119 (12.4%) | **553** (57.8%) | 88 (9.2%) | 135 (14.1%) | 957 |
| **`fear`** | 52 (5.1%) | 202 (19.7%) | 164 (16.0%) | **450** (43.9%) | 156 (15.2%) | 1,024 |
| **`calm`** | 88 (7.1%) | 169 (13.7%) | 76 (6.2%) | 59 (4.8%) | **841** (68.2%) | 1,233 |

**Dominant Error Clusters:**
1. **`sad -> calm` (`255` images, `20.4%`)** and **`calm -> sad` (`169` images, `13.7%`)**: Low-arousal sadness and calm neutrality exhibit heavy bidirectional confusion.
2. **`fear -> sad` (`202`, `19.7%`)**, **`fear -> angry` (`164`, `16.0%`)**, **`fear -> calm` (`156`, `15.2%`)**: Over 56% of `fear` faces are misclassified into other negative or neutral emotions.
3. **`sad -> angry` (`179`, `14.4%`)**: Furrowed brows during distress trigger `angry` predictions (further amplified by the `1.05x` angry multiplier and reflected in `senior_sad_face.jpg` below).

*(Exact integer confusion matrices for all 5 individual models and 7-class baseline are stored in [`facial_emotion_evaluation_results.json`](facial_emotion_evaluation_results.json).)*

---

## 10. Live Camera Evaluation

The existing live camera pipeline (`POST /api/ml/analyze-photo`) was evaluated without modifying any code across two complementary streams:

### 10A. Live Hardware Webcam Stream (`HP True Vision HD Camera`, Volatile Memory Only)
* **Setup:** `15` consecutive frames captured at `1.0 s` cadence (`640x480`), encoded as JPEG (`quality=85`) in volatile RAM (`0` images saved), submitted to `POST /api/ml/analyze-photo` (`2026-12-15T16:00:30Z` to `16:00:44Z`). Ambient room scene without a face centered before the lens (`mean_luminance = 122.71–137.4`, `grayscale_std = 59.09–65.24`).
* **Ground-Truth Disclaimer:** **Zero ground-truth emotion labels exist for live webcam captures; no accuracy claim is made.**
* **Measured Telemetry:**
  - `face_detection_rate`: **0.00%** (`0 / 15` false face detections; `15 / 15` returned `HTTP 200`, `status: "no_face"`, `confidence: 0.0`).
  - **Timeline Stability:** `0 / 14` (`0.0%`) flips — confirms the OpenCV Haar + skin/contrast gate cleanly prevents background emotion hallucination.
  - **End-to-End Inference Latency:** Mean **65.35 ms**, p95 **122.68 ms**, max **201.16 ms** (well within the `1,000 ms` capture cadence and `6,000 ms` Flutter HTTP timeout).

### 10B. Consecutive 1Hz Stream Consistency Probe (Repository Elder Portrait Fixtures)
To measure consecutive-frame stability when human faces ARE actively framed under realistic webcam jitter (`±4%` scale, `±2.5°` rotation, `±6%` brightness flicker, `±6px` shift, JPEG noise at `640x480`), `12` consecutive frames per fixture (`60` total frames) were streamed through `POST /api/ml/analyze-photo`:

| Stock Portrait Fixture | Face Det. Rate | Emotion Distribution (`12` frames) | Mode Emotion (Consistency) | Consecutive Valid Flips | Mean Conf (Std / Min–Max) | Frames `< 0.35` Unreliable | Mean Latency |
| :--- | :---: | :--- | :--- | :---: | :---: | :---: | :---: |
| `senior_happy_face.jpg` | 100.0% (12/12) | `happy: 12` | `happy` (**100.0%**) | **0** (0.0%) | 0.7923 (0.0343 / 0.7409–0.8429) | 0 / 12 | 147.2 ms |
| `senior_neutral_calm_face.jpg` | 100.0% (12/12) | `calm: 12` | `calm` (**100.0%**) | **0** (0.0%) | 0.5130 (0.0133 / 0.4992–0.5473) | 0 / 12 | 149.5 ms |
| `senior_confused_face.jpg` | 100.0% (12/12) | `angry: 12` | `angry` (**100.0%**) | **0** (0.0%) | 0.4515 (0.0147 / 0.4330–0.4761) | 0 / 12 | 194.4 ms |
| **`senior_fear_face.jpg`** | **91.67%** (11/12) | `sad: 9`, `fear: 2`, `no_face: 1` | `sad` (81.82%) | **4** (**40.00%**) | **0.3447** (0.0825 / 0.2944–**0.6020**) | **10 / 11** | 149.0 ms |
| **`senior_sad_face.jpg`** | 100.0% (12/12) | `angry: 10`, `calm: 2` | `angry` (83.33%) | **3** (**27.27%**) | **0.3436** (0.0101 / 0.3274–0.3585) | **9 / 12** | 164.7 ms |
| **Overall (`60` frames)** | **98.33%** (59/60) | `angry: 22, calm: 14, happy: 12, sad: 9, fear: 2` | `angry` (37.29%) | **10** (**17.24%**) | 0.4915 (0.1700 / 0.2944–0.8429) | **19 / 59 (32.2%)** | 161.0 ms |

**Instability & Diagnostic Findings:**
1. **`_apply_open_mouth_fear_calibration` Discontinuity:** In `senior_fear_face.jpg`, frames 1–7, 9, and 11 predicted `sad` (`0.2944–0.3410`), frame 8 flipped to `fear` (`0.3374`), and frame 10 spiked abruptly to **`fear` with `0.6020` confidence** (`affect_score: 42.1`) because slight pixel jitter crossed the hard binary step thresholds inside `_apply_open_mouth_fear_calibration`.
2. **Boundary Chatter Around `0.35`:** In `senior_sad_face.jpg`, confidence hovered tightly across the `0.35` cutoff (`0.3274–0.3585`), flipping between `calm` (`Frames 1, 7`) and `angry` (`Frames 2–6, 8–12`) while failing reliability in `9/12` frames (`75%`) and collapsing `sad` into `angry`.
3. **Zero Cross-Frame Temporal Smoothing in Live Display:** Although `FacialSessionAggregate` aggregates a session at completion, per-frame `/api/ml/analyze-photo` predictions operate independently with no exponential moving average (EMA) or hysteresis, exposing UI overlays directly to single-frame flips.

---

## 11. Limitations and Potential Biases

### 11A. Elderly-Care Environmental Stress Probes (Empirical Simulation, `N = 200` RGB Portraits)
We embedded `200` unseen RGB adult faces (`happy, sad, angry, calm`; `50/class`) into `320x240` indoor frames and tested real `analyze_facial_affect` behavior across 7 environmental conditions (`face_detection_rate` measures OpenCV Haar + skin-gate acceptance; `cond_acc` measures 5-class accuracy on detected faces):

| Condition | Face Detected | Detection Rate | Cond. Acc (Detected) | End-to-End Acc (incl. Misses) | Mean Conf (Detected) | Key Impact Observed |
| :--- | :---: | :---: | :---: | :---: | :---: | :--- |
| `baseline_clean`\* | 68 / 200 | 34.0%\* | **72.06%** | 24.50% | 0.4647 | Baseline reference on pasted `96x96` crops |
| `dim_indoor` (`0.45x` lum) | 70 / 200 | 35.0% | **58.57%** (`-13.49%`) | 20.50% | 0.4506 | Sharp `-13.5 pp` accuracy drop; `calm` shifts upward (`22/70`) |
| `low_light_dark` (`0.22x` lum) | **2 / 200** | **1.0%** (`-97% rel.`) | 50.00% | **0.50%** | 0.4940 | Near-total face-detector blackout before dark frame floor triggers |
| `overexposed_glare` (`1.35x+45`) | 53 / 200 | 26.5% | 69.81% | 18.50% | 0.5037 | Detection drop (`-22% rel.`), `sad` recall collapses (`5/53` predictions) |
| `motion_defocus_blur` (`r=2.2`) | 78 / 200 | 39.0% | 75.64% | 29.50% | 0.4482 | High tolerance to mild blur; confidence lowers (`0.4482`) |
| **`tilt_15deg` (`15°` head tilt)** | **9 / 200** | **4.5%** (`-87% rel.`) | 66.67% | **3.00%** | 0.4136 | OpenCV Haar `alt2`/`default` fails severely on modest head tilt |
| **`eyeglasses_bar`** (frames+glare) | **26 / 200** | **13.0%** (`-62% rel.`) | **57.69%** (`-14.37%`) | **7.50%** | 0.4121 | Severe Haar dropout + upper-face distortion (`15/26` predicted `calm`) |

\* *Methodology note: `archive.zip` images are already tight facial headshots lacking outer forehead/chin context, causing Haar `minNeighbors=6` baseline detection to start at `34.0%` (`98.33%` was observed on full-head `senior_*` portraits). The relative deterioration across conditions (`low_light_dark`, `tilt_15deg`, `eyeglasses_bar`, `dim_indoor`) cleanly isolates detector and classifier vulnerabilities.*

### 11B. Structural Limitations for Elderly-Care Deployment
1. **Lighting & Glare Sensitivity:** Indoor evening room lighting (`dim_indoor`) cuts conditional emotion accuracy by `13.5 percentage points`, while dim bedside conditions (`0.22x`) cause **99% face rejection**. Conversely, window glare suppresses `sad` predictions (`5/53`).
2. **Camera Angle & Posture (`tilt_15deg`):** Elderly residents frequently look downward toward tablets/laps or tilt their heads due to kyphosis/posture; `haarcascade_frontalface_alt2.xml` loses **87%** of detections at just `15°` tilt (`34.0% -> 4.5%`).
3. **Glasses & Facial Occlusion (`eyeglasses_bar`):** Reading glasses/bifocals are pervasive among elderly residents. Simulated eyeglass frames + lens specular highlights cut face detection by **62%** (`34.0% -> 13.0%`) and degraded accuracy by **14.4 percentage points** (`72.06% -> 57.69%`), biasing outputs toward `calm`. Surgical masks, oxygen cannulas, or hands near mouth would further invalidate both CNN crops and `_apply_open_mouth_fear_calibration`.
4. **Age & Demographic Shift (FER-2013 vs. Elderly South Asian Residents):**
   - FER-2013 (`48x48` 2013 internet portraits) under-represents older adults (`65+`) and South Asian care-home populations.
   - Deepened **glabella frown lines, nasolabial folds, ptosis (drooping eyelids), reduced facial muscle excursion (hypomimia/flat affect), and dentures/relaxed open mouths** in elderly residents structurally resemble adult anger/sadness/open-mouth cues — directly explaining why `senior_sad_face.jpg` predicted **`angry` in 83.3% of frames** and why open-mouth rules trigger false `fear` jumps.
5. **Architectural & Versioning Technical Debt:**
   - **Ensemble Dilution vs. ResNet18:** Including weaker models (`emotion_model.pth`, `clean_seed_emotion.pth`) drops FER-2013 5-class accuracy slightly (`63.40% -> 63.00%`) while tripling low-confidence rejections `< 0.35` (`6.26% -> 22.50%`), forcing `22.5%` of FER frames out of RALPA facial fusion.
   - **Test-Set Contamination:** `train_synthetic_cnn.py`, `train_synthetic_resnet.py`, and `train_multi_domain_synthetic.py` all optimized checkpoint selection directly against FER-2013 `test`.
   - **Zero Clinical Ground Truth:** No IRB/ERC-approved elderly facial dataset exists yet to establish real-world sensitivity/specificity against geriatric scales (`GDS-15`, `UCLA-3`, or clinician Affect Rating).

---

## 12. Research Recommendations (Proposed Only — Requires Approval)

No changes have been applied; the following prioritized roadmap is proposed for future approved work:

1. **Establish a Proper Leak-Free Dataset & Benchmark Split:**
   - Carve a deterministic **subject/MD5-deduplicated 60/20/20 (`train/val/test`) split** from FER-2013 + non-FER RGB corpora before any checkpoint selection (`val` only for tuning, untouched `test` only for final reporting).
   - Remove the `524` FER-2013 `train/test` MD5 duplicates prior to future training.
2. **Collect Ethically Approved Elderly-Care Validation Data (ERC/IRB):**
   - Replace the invalid `n=5` clean-seed validation set with a consented multi-resident geriatric facial benchmark (explicitly balanced across **age `65+`, skin tones, eyeglasses/no-glasses, and natural indoor lighting**, paired with `GDS-15` / clinician labels via CAREVORA's existing consent gate).
3. **Modernize Face Detection & Alignment:**
   - Evaluate replacing OpenCV Haar cascades (`alt2`/`default`) with a lightweight landmark/CNN detector (e.g., MediaPipe Face Detection / BlazeFace or YuNet — MediaPipe is already installed in Python 3.13!) with **5-point affine eye alignment**, directly addressing the `15°` tilt (`4.5%` det) and eyeglasses (`13.0%` det) drop-offs.
4. **Prune/Rebalance the Ensemble & Replace Hard Heuristic Steps:**
   - Run ablation tests dropping or down-weighting weaker branches (`emotion_model.pth`, `clean_seed_emotion.pth`) vs. fine-tuned higher-resolution `ResNet18`/`ConvNeXt-Tiny`/`EfficientNet` backbones trained cleanly on de-duplicated data.
   - Replace `_apply_open_mouth_fear_calibration`'s hard step thresholds (`+0.42` spike) with **smooth temperature scaling** calibrated on held-out validation NLL/ECE (`Expected Calibration Error`), eliminating frame-to-frame confidence jumps (`0.32 -> 0.602`).
5. **Add Temporal Hysteresis & Smoothing on the Live Stream:**
   - Apply a short sliding-window **Exponential Moving Average (EMA)** over 3–5 consecutive `1 Hz` frames in `AutomaticFacialCaptureService` / stateful session inference to suppress `17%–40%` consecutive-frame label chatter (`senior_fear_face`, `senior_sad_face`) while still resetting immediately on `no_face`.
6. **Transparent IEEE Reporting:**
   - Frame CAREVORA's vision module honestly in academic manuscripts as a **low-weight (`0.20`) auxiliary decision-support signal gated at `confidence >= 0.35`** (current 5-class accuracy **63.00% FER-2013 / 64.50% unseen RGB**), never as a standalone diagnostic classifier.
