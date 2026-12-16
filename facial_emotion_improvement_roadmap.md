# CAREVORA – Facial Emotion Recognition Research-Oriented Improvement Roadmap

**Date:** 2026-12-15  
**Source Audit:** [`facial_emotion_evaluation_report.md`](facial_emotion_evaluation_report.md) & [`facial_emotion_evaluation_results.json`](facial_emotion_evaluation_results.json)  
**Governance Status:** **PROPOSAL ONLY — NO CODE, MODELS, WEIGHTS, OR PIPELINES HAVE BEEN MODIFIED.** All work below awaits explicit user review and approval prior to implementation.

---

## Executive Priority Ranking (Research Importance & Practical Impact)

The 8 audit findings are ranked below by combined **Research Importance** (scientific validity, zero-leakage rigor, and IEEE publication defensibility) and **Practical Impact** (live camera reliability, geriatric care safety, and runtime latency):

| Priority Rank | Improvement Workstream (Audit Focus #) | Research Importance | Practical Impact | Implementation Complexity | Primary Dependency |
| :---: | :--- | :---: | :---: | :---: | :--- |
| **1** | **Independent Train / Validation / Test Evaluation Strategy** (Focus #6) | **Critical (5/5)** | High (4/5) | Low–Medium | None (Foundational prerequisite) |
| **2** | **Elderly-Specific External Validation Protocol with Consent & Privacy Safeguards** (Focus #7) | **Critical (5/5)** | **Critical (5/5)** | High (IRB/Clinical) | Rank 1 split protocol |
| **3** | **Low-Light, Head-Tilt & Occlusion-Resilient Face Detection** (Focus #1) | High (4/5) | **Critical (5/5)** | Medium | None (Independent frontend/preprocessing) |
| **4** | **Investigation & Replacement of Hard-Threshold Open-Mouth Fear Calibration** (Focus #3) | High (4/5) | **Critical (5/5)** | Low–Medium | Rank 1 validation set |
| **5** | **Controlled ResNet18 vs. 5-Model Ensemble Ablation & Calibration** (Focus #8) | **Critical (5/5)** | High (4/5) | Medium | Rank 1 zero-leakage benchmark |
| **6** | **Temporal Smoothing & Hysteresis for Consecutive Camera Frames** (Focus #4) | Medium–High (3.5/5) | **Critical (5/5)** | Low | None (Stateless/session wrapper) |
| **7** | **Targeted Remediation of Poor `Fear` and `Sad` Classification** (Focus #2) | **Critical (5/5)** | High (4/5) | Medium–High | Ranks 1, 2, and 8 |
| **8** | **Class Imbalance & Dataset Quality Remediation** (Focus #5) | High (4/5) | Medium–High (3.5/5) | Medium | Rank 1 deduplication pipeline |

---

## Detailed Improvement Specifications (Ranked Order)

---

### Rank 1 (Focus #6): Proper Independent Train / Validation / Test Evaluation Strategy

#### Current Problem & Supporting Audit Evidence
* **Zero Dedicated Validation Split in FER-2013 Trainers:** [`train_emotion_model.py`](carevora-ai-service/train_emotion_model.py), [`train_synthetic_cnn.py`](carevora-ai-service/train_synthetic_cnn.py), [`train_synthetic_resnet.py`](carevora-ai-service/train_synthetic_resnet.py), and [`train_synthetic_ensemble.py`](carevora-ai-service/train_synthetic_ensemble.py) load only FER-2013 `train` (`28,044`) and `test` (`7,177`). Both `train_synthetic_cnn.py` (line 271) and `train_synthetic_resnet.py` (line 223) select saved checkpoints directly using `if fer_acc > best_fer:` on the FER-2013 `test` split — introducing **test-set leakage into model selection**.
* **Multi-Domain Selection Leakage & Invalid `n=5` Validation:** [`train_multi_domain_synthetic.py`](carevora-ai-service/train_multi_domain_synthetic.py) computes `best_score = 0.5 * unseen_acc + 0.5 * fer_acc` against both `fer_test` (`250/class` from FER-2013 `test`) and a `5`-image portrait holdout (`te_clean`, `1/class`), yielding **100.00% (14/14)** on train seeds vs. **40.00% (2/5)** on held-out portraits.
* **Exact Train/Test Duplication:** Hashing `archive (1).zip` revealed **`524` exact MD5 duplicate images** shared between FER-2013 `train` and `test`.
* **Inconsistent Label-Space Reporting:** [`model_metrics.json`](carevora-ai-service/model_metrics.json) reports 7-class accuracy (`50.05%`), whereas live inference projects to 5 classes (`63.00%`).

#### Proposed Technical Solution
1. **Hash & Perceptual Deduplication:** Compute MD5 and perceptual hashes (`dHash`/`pHash`) across FER-2013 (`archive (1).zip`) and AffectNet-style RGB (`archive.zip`) before splitting, stripping exact and near-duplicate cross-split images so zero identical or mirrored faces span splits.
2. **Strict Stratified 60 / 20 / 20 (or Official `test` Locked) Protocol:**
   - Partition deduplicated FER-2013 `train` (`28,044`) via deterministic stratified split into **`train_inner` (80%, ~22,400)** and **`val_fer` (20%, ~5,600)**; lock official FER-2013 `test` (`7,177` 7-class / `6,235` 5-class minus duplicates) as a **write-once, never-tuned evaluation holdout**.
   - Maintain a matching **`val_ext_rgb`** and locked **`test_ext_rgb`** partition from MD5-disjoint `archive.zip` RGB color images.
3. **Unified Evaluation Harness:** Standardize one evaluation script computing identical 5-class and 7-class metrics (`Overall Accuracy`, `Macro F1`, `Weighted F1`, per-class `Precision/Recall`, `ECE`, and `Confusion Matrix`) across every checkpoint and ensemble without inspecting `test` during hyperparameter/epoch selection.

#### Expected Benefits
* Eliminates optimistic test-set bias (`best_fer` leakage) and cross-split memorization (`524` MD5 overlaps).
* Enables scientifically valid ablation tables suitable for peer-reviewed IEEE submission.
* Separates 7-class vs. 5-class benchmarks cleanly so future accuracy gains are strictly comparable.

#### Potential Risks
* Locked unseen `test` scores may initially drop `1–3 percentage points` compared to test-selected checkpoints (`63.40%` on `resnet18_emotion_synthetic.pth`), requiring transparent baseline recalibration in docs.
* Smaller `train_inner` (`80%`) reduces raw sample count per epoch unless offset by proper augmentation.

#### Evaluation Metrics
* Cross-split MD5 & perceptual-hash overlap rate (target: `0`).
* `val_fer` vs. locked `test_fer` generalization gap (Macro F1 and Accuracy delta).
* Expected Calibration Error (`ECE`) and Brier Score on `val` vs. `test`.

#### Required Datasets
* Deduplicated `archive (1).zip` (FER-2013) + `archive.zip` (non-augmented, `mean |R-G| > 3.5` color subset) + `clean_faces` (relegated to domain-probe / fine-tuning only once expanded).

#### Implementation Complexity
* **Low–Medium** (pure data-splitting, hashing, and evaluation harness engineering; zero changes to production runtime APIs).

---

### Rank 2 (Focus #7): Elderly-Specific External Validation Protocol with Consent & Privacy Safeguards

#### Current Problem & Supporting Audit Evidence
* **Zero Real Elderly Clinical Validation:** CAREVORA currently has **`0` real elderly-care ground-truth facial assessments** (`IEEE_PUBLICATION_READINESS_REPORT.md` confirms `real_data_samples = 0`).
* **Severe Age-Domain Misclassification:** On the repository's 5 stock senior portraits under 1 Hz webcam jitter, `senior_sad_face.jpg` was misclassified as **`angry` in 83.33% (10/12)** of frames (and `calm` in 16.67%), while `senior_fear_face.jpg` was classified as **`sad` in 81.82% (9/11)** of frames with `75%–91%` of frames falling below `MIN_FACIAL_CONFIDENCE = 0.35`.
* **Tiny Stock Portrait Holdout:** `clean_faces` (`13` images) + `senior_*` (`5` images) yielded only `n=5` held-out images (`40.00%` ensemble accuracy), providing zero statistical power across age `65+`, skin tones, or clinical geriatric affect baselines.

#### Proposed Technical Solution
1. **ERC/IRB-Approved Multi-Site Geriatric Validation Study Design:**
   - Recruit consented elderly care-home residents (`N >= 60–100` residents across multiple longitudinal sessions, stratified by age bands `65–74`, `75–84`, `85+`, biological sex, Fitzpatrick skin-tone groups, and corrective eyewear usage).
   - Pair short captured assessment clips/frames with dual **blinded clinician/psychologist Affect Ratings** (`happy`, `sad`, `angry`, `fear`, `calm` + intensity) and validated clinical instruments already supported in CAREVORA (`GDS-15` and `UCLA-3` via `/api/residents/{id}/clinical-references`).
2. **Privacy-by-Design Edge Processing & Ephemeral Capture Safeguards:**
   - Enforce CAREVORA's explicit opt-in consent gate (`_ensureFacialObservationConsent` + `X-Carevora-Consent-Verified: true` strict header in [`main.py`](carevora-ai-service/main.py#L44-L84)) before any frame leaves the client.
   - **Zero Raw Image Persistence for Clinical Deployment:** Store only pseudonymized numeric emotion vectors (`5-class probabilities`, `confidence`, `affect_score`, environmental lighting/angle metadata, and clinician reference ID) — never raw JPEG/video — unless a separate explicit research-biometric consent form authorizes ephemeral encrypted validation storage purged immediately post-scoring.
3. **Subject-Disjoint Evaluation:** Ensure zero subject overlap between any future adaptation cohort and the geriatric validation cohort (`Leave-Subjects-Out` or strict subject-level `test` split).

#### Expected Benefits
* Establishes the **first true geriatric sensitivity/specificity benchmark** against `GDS-15` / `UCLA-3` and clinician affect ratings.
* Quantifies demographic bias (age `65+`, South Asian facial morphology, wrinkles, ptosis, eyewear) to elevate IEEE conference/journal readiness from synthetic-only to clinical validation.

#### Potential Risks
* Institutional Ethics Review Committee (ERC/IRB) approval timelines and caregiver workflow burden.
* Elderly residents with cognitive impairment (`MMSE`/`ACRF` deficits) require legally authorized representative / proxy consent protocols.
* Potential Hawthorne effect (residents altering expressions when aware of camera recording).

#### Evaluation Metrics
* Subject-level **Macro F1**, **Balanced Accuracy**, and **Per-Class Recall** (`sad`, `fear`, `angry`, `calm`, `happy`) against clinician consensus labels.
* Demographic fairness parity (accuracy & `no_face` rate gap across eyewear vs. non-eyewear, age `80+` vs. `65–79`, and skin-tone subgroups).
* Pearson/Spearman correlation between aggregated facial `affect_score` and `GDS-15` / `UCLA-3` clinician scores.

#### Required Datasets
* Newly collected, ERC/IRB-approved, consented multi-resident geriatric validation cohort (minimum target `60+` residents × multiple sessions; zero unconsented resident images).

#### Implementation Complexity
* **High** (requires ethics approval, care-home coordination, dual clinician annotation protocol, and strict privacy compliance, though backend consent/export endpoints already exist).

---

### Rank 3 (Focus #1): Improve Haar Cascade Face Detection Under Low-Light Conditions and Head Tilts

#### Current Problem & Supporting Audit Evidence
* **`detect_and_crop_face` Environmental Fragility ([`vision_analyzer.py`](carevora-ai-service/vision_analyzer.py#L452-L534)):** Relies sequentially on `haarcascade_frontalface_alt2.xml` and `haarcascade_frontalface_default.xml` (`scaleFactor=1.1, minNeighbors=6, minSize=(44, 44)`) over global `cv2.equalizeHist`, gated by YCrCb skin-ratio `sk >= 0.18` and luminance `std >= 12.0` (`mean_lum < 18.0` rejected outright).
* **Measured Stress-Probe Failure Rates (`N = 200` indoor RGB scenes):**
  - `baseline_clean` (tight-cropped RGB faces pasted onto `320x240`): `34.0%` detection (`68/200`), conditional accuracy `72.06%`.
  - **`low_light_dark` (`0.22x` brightness):** Detection collapses to **`1.0%` (`2/200`)** — a **97% relative drop** (`0.50%` end-to-end accuracy).
  - **`dim_indoor` (`0.45x` brightness):** Conditional accuracy drops **`-13.49 pp`** (`72.06% -> 58.57%`).
  - **`tilt_15deg` (`15°` head tilt):** Detection collapses to **`4.5%` (`9/200`)** — an **87% relative drop** (`3.00%` end-to-end accuracy).
  - **`eyeglasses_bar` (frames + lens glare):** Detection drops to **`13.0%` (`26/200`)** (`-62%` relative), and conditional accuracy drops **`-14.37 pp`** (`72.06% -> 57.69%`).

#### Proposed Technical Solution
1. **Replace/Augment Haar Cascades with Lightweight Landmark-Aware CNN Detector:**
   - Evaluate **MediaPipe Face Detection (`BlazeFace` + 6 facial landmarks)** or **OpenCV `FaceDetectorYN` (`YuNet`)** — note `mediapipe` and `cv2 5.1.0` are already present in Python 3.13! Both handle `±15°–30°` yaw/roll head tilts, eyeglasses, and tight head framing far better than rigid Haar templates.
   - Use **5-point affine eye/nose alignment** (rotating the frame cleanly so inter-ocular line is horizontal before emotion cropping) to normalize head tilt prior to ResNet18 inference.
2. **Low-Light Photometric Normalization (Detector + Classifier Safe):**
   - Replace raw global `cv2.equalizeHist` (which blows out background noise) with **Contrast Limited Adaptive Histogram Equalization (`CLAHE` on the `L` channel of `LAB` color space)** + **adaptive gamma correction (`gamma < 1.0` when `mean_lum < 75`)** prior to detection and emotion crop normalization.
   - Tune `sk` YCrCb verification threshold dynamically under very warm/dim tungsten lighting (where `R > B + 3.0` and `Cr/Cb` shifts) while keeping strict face-confidence / landmark geometry checks so blank walls remain `100%` rejected (`test_09_no_face_wall_and_background_rejected`).

#### Expected Benefits
* Recovers face detection under realistic care-home tablet/bedside tilts (`15°` downward gaze) and evening indoor lighting (`0.22x–0.45x`).
* Eye-aligned upright crops eliminate tilt-induced distortion in CNN/ResNet feature maps.
* Reduces false `no_face` interruptions during elderly speech sessions (`senior_fear_face` lost `1/12` frames).

#### Potential Risks
* More sensitive CNN face detectors can admit false-positive background textures (curtains, cushions, framed wall photos) unless paired with a minimum detector confidence (`>= 0.65`), face-size bounds, and landmark plausibility checks.
* `CLAHE`/gamma brightening in near-darkness amplifies webcam sensor grain, potentially shifting neutral textures toward `sad`/`angry`.
* Slightly higher CPU per frame if heavy alignment/preprocessing is added on edge devices (must stay `< 150 ms`).

#### Evaluation Metrics
* **Face Detection Recall** across `baseline`, `dim_indoor`, `low_light_dark`, `tilt_15deg`, `tilt_30deg`, and `eyeglasses` probes.
* **False Positive Face Rate** on non-face indoor wall/furniture/hand benchmarks (`test_09` + negative room dataset, target `0%`).
* **End-to-End Emotion Accuracy** (`detection_rate * conditional_acc`) and per-frame latency (`ms`).

#### Required Datasets
* Existing `archive.zip` + `senior_*` stress-probe scenes; WIDER FACE / AFLW2000-3D (or MAFA/eyeglasses subset) for head-tilt and occlusion detector benchmarking; empty-room negative frames from `HP True Vision HD Camera` / public indoor non-face images.

#### Implementation Complexity
* **Medium** (detector replacement + `CLAHE`/affine alignment are self-contained inside `detect_and_crop_face` once approved, requiring regression testing against wall/blank rejection).

---

### Rank 4 (Focus #3): Investigate Open-Mouth Fear Calibration Rule & Its Impact on Prediction Instability

#### Current Problem & Supporting Audit Evidence
* **Binary Step-Function Discontinuity in [`_apply_open_mouth_fear_calibration`](carevora-ai-service/vision_analyzer.py#L359-L389):** Fires only when `min(cw, ch) >= 96`, `p5_cal[3] >= 0.46`, `p5_cal[3] > p5_cal[4] * 1.30`, `open_dark_px >= 0.14`, `open_rows >= 0.35`, `mouth_to_cheek < 0.88`, and `out[0] < 0.38`. When triggered, it adds a flat **`+0.42` spike to `fear`** and scales **`calm` by `0.62`**.
* **Measured Instability in Live-Endpoint Fixture Stream (`senior_fear_face.jpg`):**
  - Across `12` consecutive jittered frames (`±4%` scale, `±2.5°` rotation), frames 1–7, 9, and 11 predicted **`sad` (`0.2944–0.3410`)** (`is_reliable = False`), frame 8 flipped to **`fear` (`0.3374`)**, and **frame 10 abruptly spiked to `fear` at `0.6020` confidence (`affect_score: 42.1`)** — driving a **40.00% consecutive-frame flip rate** (`4/10` transitions).
* **Elderly Care Anatomical Confounder:** Because `open_dark_px` checks dark pixel ratio (`mouth < cheek_m * 0.62`) without distinguishing **jaw-drop fear** from **speech articulation during concurrent voice recording**, **denture displacement**, **open-mouth breathing**, or **deepened mouth-corner shadows**, any concurrent speaking frame risks abrupt `fear` spikes whenever `p5_cal[3]` crosses `0.46`.

#### Proposed Technical Solution
1. **Ablation Audit of `_apply_open_mouth_fear_calibration`:** Benchmark the live ensemble *with* vs. *without* `_apply_open_mouth_fear_calibration` and `[1.0, 1.0, 1.05, 1.08, 0.95]` multipliers across `>96 px` portraits (`archive.zip` `val_ext_rgb` + `senior_*` jitter streams), quantifying exact impact on `fear` Recall/Precision, `ECE`, and flip rate.
2. **Replace Hard Binary Rules with Smooth Logit Calibration (Temperature Scaling / Vector Scaling):**
   - Remove discontinuous `if/else` `+0.42` probability injections.
   - Learn smooth per-class **temperature/bias calibration parameters `(T, b)`** on the held-out `val` split (`NLL` minimization) so probability ratios vary smoothly with micro-jitter rather than jumping `0.32 -> 0.602`.
3. **Speech-Gated Mouth Heuristic Guard (If Any Mouth Cue Is Retained):** Since CAREVORA captures facial frames *during active voice recording* (`startCaptureForVoiceRecording`), open mouths during speech are normal; instead of raw pixel darkness, use landmark **Mouth Aspect Ratio (`MAR`) + Eye Aspect Ratio (`EAR` / upper-lid raise)** or remove pixel-brightness mouth rules entirely in favor of calibrated ResNet logits.

#### Expected Benefits
* Eliminates `0.32 -> 0.602` confidence discontinuities on consecutive frames.
* Prevents false `fear` alerts when elderly residents speak, breathe through their mouths, or have dental/shadow differences.
* Produces well-calibrated probabilities compatible with the `0.35` reliability threshold and continuous `affect_score` formula.

#### Potential Risks
* Removing the `+0.42` `fear` boost without retraining the underlying `fear` classifier may reduce raw `fear` recall on dramatic wide-mouth expressions until Focus #2 is addressed.

#### Evaluation Metrics
* **Consecutive-Frame Flip Rate (%)** and **Max Frame-to-Frame Confidence Delta (`max |c_t - c_{t-1}|`)** on jittered portrait streams.
* **Expected Calibration Error (`ECE`)**, **Brier Score**, and `fear` **Precision / Recall / F1** on `>= 96 px` validation portraits (`val_ext_rgb` + speaking vs. silent frame negative controls).

#### Required Datasets
* `val_ext_rgb` (`>= 96 px` subset of `archive.zip`) + `senior_*` jitter sequence + neutral speaking-face frames (e.g., RAVDESS video neutral speech frames, if available, as false-positive `open-mouth` controls).

#### Implementation Complexity
* **Low–Medium** (ablation + removing/replacing a 30-line function and fitting 5-parameter temperature/bias scaling on `val`).

---

### Rank 5 (Focus #8): Compare ResNet18 vs. Five-Model Ensemble Under Consistent Evaluation Conditions

#### Current Problem & Supporting Audit Evidence
* **Mixed & Contradictory Ensemble Impact Across Domains:**
  - On **FER-2013 5-Class Test (`N = 6,235`)**, [`resnet18_emotion_synthetic.pth`](carevora-ai-service/resnet18_emotion_synthetic.pth) (`0.30` weight) **beats the active 5-model ensemble** on every aggregate metric: Accuracy **63.40% vs. 63.00%**, Macro F1 **61.20% vs. 60.28%**, Weighted F1 **63.74% vs. 62.79%**, Mean Confidence **0.6268 vs. 0.5076**, and low-confidence rejections (`< 0.35`) **6.26% vs. 22.50%** (`3.6x` fewer wasted frames!).
  - Yet on **Strict Unseen External 4-Class RGB (`N = 1,000`)**, the **5-Model Ensemble outperforms `resnet18_emotion_synthetic.pth`** (**64.50% vs. 64.00%** Acc; `sad` recall jumps **60.4% -> 69.2%**), largely because `clean_seed_emotion.pth` (`0.30` weight) injects RGB color cues (improving `sad` to `70.4%` on RGB) even though it scores poorly on grayscale FER (`52.73%`).
  - Meanwhile, the three legacy/lightweight components (`emotion_model.pth` `51.64%`, `emotion_model_synthetic.pth` `52.96%`, `calibrator` `55.11%`) consume `40%` of ensemble weight and run two extra CNNs + a second ImageNet `ResNet18` feature extractor every frame, increasing fixture latency to **161.0 ms mean (`max 571.4 ms`)** and diluting probabilities toward `< 0.35`.

#### Proposed Technical Solution
1. **Fair Apples-to-Apples Multi-Backbone Benchmark on Unified Splits:**
   - Evaluate under identical **96x96 RGB + grayscale-normalized inputs**, identical **face-aligned crops**, and identical **deduplicated `val` / `test` splits** (both FER-2013 and strict unseen RGB):
     - Single `ResNet18` (trained jointly on grayscale FER + RGB color portraits with balanced domain sampling)
     - Current 5-model ensemble (`[0.10, 0.20, 0.10, 0.30, 0.30]`)
     - Pruned 2-model ResNet ensemble (`resnet18_emotion_synthetic` + `clean_seed_emotion` stacked with learned **Dirichlet/Logistic meta-learner** on `val`)
     - Modern lightweight single-backbone baseline (`EfficientNet-B0` / `MobileNetV3-Large` / `ConvNeXt-Tiny`).
2. **Paired Statistical Significance Testing:** Apply **McNemar's test** (per-sample exact test) and **1,000-sample bootstrap 95% CIs** on `Macro F1` and `Accuracy` to prove whether any ensemble outperforms a single unified `ResNet18` significantly (`p < 0.05`).
3. **Stacking Over Linear Probability Averaging:** Replace ad-hoc hand-picked weights (`0.10, 0.20, 0.10, 0.30, 0.30`) with `val`-fitted **temperature-calibrated stacking**, preventing confident/accurate predictions from being dragged below `0.35` by weaker branches.

#### Expected Benefits
* Potentially eliminates 3 redundant inference backbones (`LightweightEmotionCNN` x2 + ImageNet feature extractor `ResNet18`), cutting CPU inference time and RAM (`~1.7–2x` faster) while slashing `< 0.35` reliability dropouts (`22.50% -> ~6%–10%`).
* Clarifies definitively whether a unified RGB+Grayscale `ResNet18` renders the 5-model ensemble obsolete.

#### Potential Risks
* Dropping `clean_seed_emotion.pth` without retraining `resnet18_emotion_synthetic.pth` on RGB color data risks losing `sad` generalization on color webcams (`80x80` grayscale ResNet18 scored `60.4%` vs ensemble `69.2%` on RGB `sad`).
* Dropping `calibrator` requires modifying or removing `_apply_open_mouth_fear_calibration` (which reads `p5_cal[3]`).

#### Evaluation Metrics
* **Accuracy**, **Macro F1**, **Weighted F1**, **Per-Class Recall**, **`< 0.35` Unreliable Frame Rate (%)**, **ECE**, **McNemar `p`-value**, **Inference Latency (ms/frame)**, and **RAM footprint (MB)**.

#### Required Datasets
* Unified `val_fer` / `test_fer` (`archive (1).zip`, deduplicated) + `val_ext_rgb` / `test_ext_rgb` (`archive.zip`, strictly unseen color subset) + elderly validation cohort (Rank 2).

#### Implementation Complexity
* **Medium** (pure experimental benchmarking + statistical testing first; production deployment only if approved after proving superiority).

---

### Rank 6 (Focus #4): Temporal Smoothing for Consecutive Camera Predictions

#### Current Problem & Supporting Audit Evidence
* **Frame-Independent Prediction Chatter:** `POST /api/ml/analyze-photo` is stateless, and [`emotional_wellness_page.dart`](lib/features/assessment/presentation/emotional_wellness_page.dart#L1990-L2008) updates `_latestFrameResult` and `_applyCameraSessionResult` immediately on every `1 Hz` callback from [`AutomaticFacialCaptureService`](lib/features/assessment/application/automatic_facial_capture_service.dart#L358).
* **Measured Instability in `1 Hz` Fixture Stream (`60` frames):**
  - Overall consecutive-frame flip rate across valid detections was **`17.24%` (`10/58` transitions)**, peaking at **`40.00%` (`4/10`)** on `senior_fear_face.jpg` and **`27.27%` (`3/11`)** on `senior_sad_face.jpg`.
  - In `senior_sad_face.jpg`, `9/12` frames fell just below `0.35` (`0.3274–0.3480`) and `3/12` barely crossed above (`0.3552–0.3585`), causing erratic toggling between `is_reliable = True` and `False`.

#### Proposed Technical Solution
1. **Exponential Moving Average (EMA) Over 5-Class Probability Vectors:**
   - Maintain a short rolling probability buffer `p_smooth(t) = alpha * p(t) + (1 - alpha) * p_smooth(t-1)` (with `alpha = 0.40–0.50`, equivalent to a ~3–5 second window at `1 Hz` capture) inside `AutomaticFacialCaptureService` (or an optional `session_id`-keyed backend smoother).
2. **Label Hysteresis & Minimum Hold Margin:**
   - Only switch the displayed `dominant_emotion` from `e_prev` to `e_new` when `p_smooth[e_new] > p_smooth[e_prev] + margin` (e.g., `margin = 0.05–0.08`) OR after `2` consecutive frames favoring `e_new`.
3. **Strict `no_face` & Low-Confidence Reset Rules:**
   - Immediately reset `p_smooth` and clear the UI overlay on `>= 2` consecutive `no_face` frames (preserving existing immediate clear guarantees) so background frames never inherit stale facial predictions.
   - Retain raw unsmoothed `p(t)` in telemetry alongside `p_smooth(t)` so genuine rapid emotional transitions (e.g., sudden smile or distress during speech) remain observable within 2–3 seconds.

#### Expected Benefits
* Suppresses single-frame webcam jitter flips (`40%` / `27%` chatter reduced toward `< 5%`) and stabilizes `affect_score` near the `0.35` threshold.
* Zero neural network retraining required; works identically across all platforms (Web, Android, iOS).

#### Potential Risks
* Over-smoothing (`alpha < 0.25`) introduces **lag (`> 5–8 s`)**, blunting brief genuine emotional micro-expressions (e.g., a 2-second burst of sadness or surprise while answering a sensitive question).
* Must ensure `no_face` states never bleed stale emotion probabilities from prior frames.

#### Evaluation Metrics
* **Consecutive-Frame Flip Rate (%)** and **Time-to-Switch Latency (seconds)** on synthetic/recorded emotion-transition video streams (e.g., `calm -> happy -> sad -> calm` sequences).
* **Session-Level Dominant Emotion Accuracy** and **`affect_score` Variance** across noisy webcam clips.

#### Required Datasets
* Existing `senior_*` jitter sequences + concatenated multi-emotion synthetic transition streams + longitudinal video sequences (e.g., RAVDESS / CREMA-D / elder consented video sessions with `1 Hz` frame sampling).

#### Implementation Complexity
* **Low** (clean state buffer + hysteresis rule in Flutter `AutomaticFacialCaptureService` and/or optional FastAPI session parameter; zero model changes).

---

### Rank 7 (Focus #2): Investigate Poor `Fear` and `Sad` Emotion Classification

#### Current Problem & Supporting Audit Evidence
* **`Fear` Collapse Across Every Model:**
  - On FER-2013 (`N = 6,235`), `fear` (`n = 1,024`) achieves only **`43.95%` recall (`50.51%` F1)** in the live ensemble (`56.05%` error rate: `202` misclassified as `sad` [19.7%], `164` as `angry` [16.0%], `156` as `calm` [15.2%]). `clean_seed_emotion.pth` gets **`21.68%` recall** on FER `fear`.
  - On External 5-Class RGB (`N = 840`), FER-trained models completely collapse on `fear`: `emotion_model.pth` **`0.60%`**, `emotion_model_synthetic.pth` **`1.19%`**, `resnet18_emotion_synthetic.pth` **`8.33%`**!
* **`Sad` Weakness & Anger/Calm Confusion:**
  - Ensemble `sad` (`n = 1,247`) gets **`49.72%` recall (`51.09%` F1)** on FER-2013 (`255` misclassified as `calm` [20.4%], `179` as `angry` [14.4%]).
  - On `senior_sad_face.jpg`, **83.33% (10/12)** of frames predicted `angry`, and **75% (9/12)** fell below `0.35` confidence. Because CAREVORA detects **loneliness and emotional distress**, `sad` and `fear` are clinically the most critical negative affect classes!

#### Proposed Technical Solution
1. **Error-Mode & Grad-CAM Saliency Audit:** Generate Grad-CAM heatmaps on misclassified `fear` (`-> sad/angry`) and `sad` (`-> calm/angry`) samples across FER-2013, `archive.zip`, and `senior_*` fixtures to diagnose whether `80x80`/`48x48` resolution destroys subtle **AU1/AU4 (inner brow raise vs. lowerer)**, **AU15 (lip corner depressor)**, and **sclera exposure** signals.
2. **Higher Input Resolution + Multi-Dataset Facial Alignment:** Upgrade `ResNet18` (or `ConvNeXt-Tiny` / `EfficientNet-B0`) input from `48x48`/`80x80` to **`112x112` or `224x224` landmark-aligned RGB**, preserving fine brow, eyelid, and lip-corner curvature critical for `sad` vs. `angry` vs. `fear`.
3. **Class-Balanced Focal Loss + Label-Smoothing Calibration & Pretrained Affect Backbones:**
   - Apply **Class-Balanced Focal Loss** (`gamma = 1.5–2.0`) or **Cost-Sensitive Asymmetric Penalties** to penalize `sad -> calm` and `fear -> sad` confusion.
   - Explore transfer learning from facial-expression-pretrained encoders (e.g., RAF-DB / AffectNet / VGGFace2-pretrained backbones) rather than pure generic ImageNet weights with frozen early `layer1`/`layer2` layers (currently `train_synthetic_resnet.py` freezes `conv1`, `layer1`, `layer2`, limiting low-level wrinkle/brow edge adaptation!).

#### Expected Benefits
* Substantially lifts `fear` (`43.95% -> target >= 60–65%`) and `sad` (`49.72% -> target >= 65%`) recall while reducing dangerous `sad -> calm` false reassurance (`20.4%`) and `sad -> angry` mislabeling (`14.4%` FER / `83.3%` senior fixture).

#### Potential Risks
* Over-boosting `sad`/`fear` recall via loss weighting can drop `calm` precision, creating excessive caregiver anxiety/false alarms in everyday neutral elder monitoring.
* Increasing resolution (`80x80 -> 224x224`) increases CPU latency (`~2–3x` FLOPs per ResNet18), requiring pruning of the 5-model ensemble (Rank 5) to stay within real-time `1 Hz` budgets.

#### Evaluation Metrics
* **Per-Class Recall, Precision, F1** for `fear` and `sad`.
* Specific **Confusion Pair Rates** (`sad -> calm`, `sad -> angry`, `fear -> sad`, `fear -> angry`).
* **Macro F1** (preventing `happy`/`calm` majority classes from masking distress-class errors).

#### Required Datasets
* Deduplicated FER-2013 + AffectNet-RGB (`archive.zip`) + higher-resolution expression corpora with strong `fear`/`sad` coverage (e.g., RAF-DB, AffectNet-full, or CK+/elderly-adapted consented data).

#### Implementation Complexity
* **Medium–High** (requires Grad-CAM diagnostics, unfreezing early ResNet blocks / testing higher-res pretrained facial backbones, and hyperparameter tuning on `val`).

---

### Rank 8 (Focus #5): Investigate Class Imbalance and Dataset Limitations

#### Current Problem & Supporting Audit Evidence
* **Severe Class Skew in Both Training Corpora:**
  - **FER-2013 (`train`, `28,044`):** `happy` (`6,979`) is **16.0x larger** than `disgust` (`436`) and **1.75x larger** than `fear` (`3,995`) / `angry` (`3,891`). In `emotion_model.pth`, `disgust` suffered **0.00% recall (`0/111`)** and `fear` **8.89% recall**; in `emotion_model_synthetic.pth`, `disgust` stayed at **0.00% (`0/111`)**.
  - **AffectNet-Style `archive.zip` (`processed_data`, non-aug color `mean |R-G| > 3.5`):** `happy` has **`4,918`** color images vs. **`596` `angry`** and only **`168` `fear`** (**29.3x imbalance!**). `train_multi_domain_synthetic.py` exhausted 100% (`168/168`) of color `fear` images during replay while `happy` only used `4.5%` (`220/4,918`). Meanwhile, `disgust` in `archive.zip` contains **`4,765` pre-augmented `_aug` files** vs. only `1,155` originals.
* **Noisy Labels & Domain Mismatch:** FER-2013 (`48x48` 2013 web scrape) is known in literature (and seen in our `524` MD5 overlap check) to contain noisy labels, cartoons/non-faces, watermarks, grayscale compression artifacts, and minimal older-adult representation. `clean_faces` (`13` images) is orders of magnitude too small for neural representation learning without extreme memorization (`100%` train vs. `40%` val).

#### Proposed Technical Solution
1. **Formalize Target 5-Class Taxonomy Cleanly During Training:**
   - Stop training 7-class CNNs with `disgust` (`0.0%` F1) and `surprise` only to blend them afterward via heuristic weights (`_probs7_to_5`: `0.35*disgust`, `0.55*surprise`, etc.). Instead, curate clean 5-class training labels directly (discarding ambiguous `disgust`/`surprise` or mapping verified subsets cleanly via label audit).
2. **Dataset Hygiene & Automated Noise Filtering:**
   - Strip all `_aug` pre-augmented files (already done in `train_multi_domain_synthetic.py`), deduplicate MD5/pHash across `archive (1).zip` and `archive.zip`, and run face-detector confidence filtering + clean-label noise detection (e.g., Confident Learning / Cleanlab OOF probability filtering) to remove mislabeled/non-face FER-2013 samples.
3. **Stratified Replay & Domain-Balanced Sampling:**
   - Balance per-class sampling across **both** emotion class (`happy, sad, angry, fear, calm`) and **image source domain** (grayscale FER vs. RGB AffectNet/RAF-DB vs. high-res portraits) so `fear` RGB scarcity (`168` samples) is supplemented from clean high-res datasets (e.g., RAF-DB / AffectNet / consented cohorts) rather than repeating 13 `clean_faces` images 250 times/epoch.

#### Expected Benefits
* Eliminates `0%`-recall dead classes (`disgust`), removes `524` train/test duplicates, and resolves the `29x` RGB `fear` vs. `happy` scarcity gap that crippled `clean_seed_emotion.pth` (`21.68%` FER `fear` recall).
* Curbs memorization of tiny portrait seed sets (`100% -> 40%` gap).

#### Potential Risks
* Aggressive Confident Learning filtering may accidentally prune genuine *subtle/ambiguous* expressions (especially mild `sad` or elderly flat affect), biasing the training set toward exaggerated theatrical faces!
* Adding external datasets (e.g., RAF-DB / AffectNet) requires strict license verification for academic/research use.

#### Evaluation Metrics
* **Per-Class Dataset Counts**, **Color vs. Grayscale Balance**, **Cross-Split Duplicate Count (`0`)**, and **Imbalance Ratio (`max_class / min_class -> ~1.0–1.5x`)**.
* Downstream **Macro F1** and **Worst-Class Recall (`min_c Recall_c`)** on locked validation/test splits.

#### Required Datasets
* Cleaned/deduplicated `archive (1).zip` (FER-2013) + `archive.zip` + supplemental RGB expression datasets with verified `fear`/`sad` annotations (e.g., RAF-DB / AffectNet) + future consented geriatric dataset (Rank 2).

#### Implementation Complexity
* **Medium** (automated deduplication, label noise auditing, and stratified dataset manifest generation).

---

## Governance & Next-Step Gate

* **Unmodified Verification:** Existing models (`emotion_model.pth`, `emotion_model_synthetic.pth`, `emotion_synthetic_calibrator.joblib`, `resnet18_emotion_synthetic.pth`, `clean_seed_emotion.pth`), camera pipeline ([`vision_analyzer.py`](carevora-ai-service/vision_analyzer.py), [`main.py`](carevora-ai-service/main.py), [`automatic_facial_capture_service.dart`](lib/features/assessment/application/automatic_facial_capture_service.dart)), and evaluation reports ([`facial_emotion_evaluation_report.md`](facial_emotion_evaluation_report.md), [`facial_emotion_evaluation_results.json`](facial_emotion_evaluation_results.json), [`facial_emotion_confusion_matrices.png`](facial_emotion_confusion_matrices.png)) remain untouched.
* **Approval Required:** Please specify which ranked workstream(s) (e.g., **Rank 1 + Rank 5** offline benchmark/ablation, **Rank 3** face detector evaluation, or **Rank 4 + Rank 6** temporal smoothing & calibration experiments) you approve before any code or model modifications begin.
