# CAREVORA – Production Face Detector Integration Report (Feature-Flagged)

**Integration Date:** 2026-12-16  
**Approved Pipeline:** OpenCV YuNet (`face_detection_yunet_2023mar.onnx`) + Adaptive Gamma + LAB CLAHE + Preserved Haar Cascade Fallback  
**Deployment State:** **DEPLOYED BEHIND FEATURE FLAG ONLY** (`DEFAULT_FACE_DETECTOR = "haar"` preserved; awaiting final approval before enabling YuNet by default for all residents)  
**Companion JSON:** [`face_detector_production_test_results.json`](face_detector_production_test_results.json)  
**Comparison Chart:** [`face_detector_before_after_comparison.png`](face_detector_before_after_comparison.png)

---

## 1. Architecture & Safeguards Implemented

1. **Pre-Integration Backup:** Production files and all 6 emotion model weights were backed up with SHA-256 checksums in [`carevora-ai-service/backups/phase2_prod_integration_20261216/pre_integration_manifest_sha256.json`](carevora-ai-service/backups/phase2_prod_integration_20261216/pre_integration_manifest_sha256.json).
2. **Feature Flag & Immediate Rollback ([`carevora-ai-service/vision_analyzer.py`](carevora-ai-service/vision_analyzer.py)):**
   - `DEFAULT_FACE_DETECTOR = "haar"` preserves the exact legacy Haar Cascade pipeline by default.
   - Setting environment variable `CAREVORA_FACE_DETECTOR=yunet` (or `CAREVORA_ENABLE_YUNET_DETECTOR=true`) activates the new pipeline dynamically at runtime; removing it or setting `CAREVORA_FACE_DETECTOR=haar` rolls back immediately without code changes.
3. **Production Pipeline (`_detect_and_crop_face_yunet`):**
   - Preserves camera safety checks before enhancement (`std < 3.5` / `mean < 2.0` blank rejection and `mean > 248.0` overexposed glare rejection) and post-enhancement contrast/detail guards (`std >= 8.0`, crop `std >= 10.0`, edge energy `>= 4.5`).
   - Runs **Adaptive Gamma correction** (`_apply_adaptive_gamma`) -> **CIE LAB L\* CLAHE** (`_apply_clahe_lab`) -> thread-safe **OpenCV `FaceDetectorYN` (YuNet)** (`carevora-ai-service/models/face_detection_yunet_2023mar.onnx`, `232,589` bytes).
   - Extracts **unaligned `1.08x` square face crops** for the **untouched 5-model emotion ensemble** (no 5-point affine alignment, no model retraining, no weight/calibration/mapping changes).
4. **Automatic Haar Cascade Fallback (`_detect_and_crop_face_haar`):**
   - If YuNet ONNX is missing, `cv2.FaceDetectorYN` raises an inference exception, or YuNet returns an invalid/degenerate bounding box or low-detail crop (`outcome == "fallback_required"`), `detect_and_crop_face` fails over seamlessly to `_detect_and_crop_face_haar`.
   - If neither detector finds a valid face (`no_face`), `analyze_facial_affect` returns `status: "no_face"` and `confidence: 0.0`, **never generating emotion predictions from invalid or missing crops**.

---

## 2. Before vs. After Production Comparison (`CAREVORA_FACE_DETECTOR=haar` vs. `yunet`)

### 2A. Environmental Stress Benchmark (`N = 200` RGB Scenes × 7 Conditions)
| Condition | Haar Baseline Det. / F1 | **YuNet + G + CLAHE (Flag) Det. / F1** | Gain (Det. Rate) | Haar / YuNet Precision | Haar / YuNet Mean IoU | Haar / YuNet Mean Lat. |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: |
| **`normal_lighting`** | 46.5% / 63.5% | **98.0% / 99.0%** | **+51.5 pp** | 100.0% / **100.0%** | 0.7590 / 0.6015 | 7.38 / 14.44 ms |
| **`dim_lighting` (`0.45x`)** | 44.5% / 61.6% | **98.5% / 99.2%** | **+54.0 pp** | 100.0% / **100.0%** | 0.7625 / 0.6071 | 6.32 / 11.13 ms |
| **`low_lighting` (`0.22x`)** | **2.0%** / 3.9% | **98.0% / 99.0%** | **+96.0 pp** | 100.0% / **100.0%** | 0.8771 / 0.6070 | 1.92 / 9.84 ms |
| **`overexposed_glare`** | 35.5% / 52.4% | **78.5% / 88.0%** | **+43.0 pp** | 100.0% / **100.0%** | 0.7638 / 0.5929 | 5.61 / 8.19 ms |
| **`head_tilt_15deg`** | **6.0%** / 11.3% | **96.5% / 98.2%** | **+90.5 pp** | 100.0% / **100.0%** | 0.7803 / 0.6394 | 6.57 / 9.28 ms |
| **`head_tilt_25deg`** | **0.5%** / 1.0% | **90.0% / 94.7%** | **+89.5 pp** | 100.0% / **100.0%** | 0.1803 / 0.6654 | 6.21 / 9.81 ms |
| **`eyeglasses`** | **16.0%** / 27.6% | **95.5% / 97.7%** | **+79.5 pp** | 100.0% / **100.0%** | 0.7796 / 0.6171 | 6.93 / 8.97 ms |

*(Note: In `overexposed_glare`, the preserved `raw_mean > 248.0` safety floor intentionally rejected washed-out glare frames, keeping `78.5%` valid detections with `100.0%` precision.)*

### 2B. Full-Head Portraits (`N = 18`: 5 `senior_*face.jpg` + 13 `clean_faces`)
| Condition | Haar Baseline (Default) | **YuNet + Gamma + CLAHE (Flag)** |
| :--- | :---: | :---: |
| `normal_lighting` | 100.0% | **100.0%** |
| `dim_lighting` (`0.45x`) | 100.0% | **100.0%** |
| `low_lighting` (`0.22x`) | **61.11%** | **100.0%** |
| `head_tilt_15deg` | 94.44% | **100.0%** |
| `head_tilt_25deg` | **27.78%** | **100.0%** |
| `eyeglasses` | 94.44% | **100.0%** |

### 2C. Blank-Wall & Non-Face Negative Safety (`N = 100`)
* **Blank Walls (`n = 25`):** Haar = **0.0% FPR (`0/25`)** | YuNet = **0.0% FPR (`0/25`)**
* **Skin Cushion/Hand Patches (`n = 25`), Indoor Textures/Noise (`n = 25`), Dark/Glare Empty (`n = 25`):** Haar = **0/75** | YuNet = **0/75**
* **Overall Non-Face FPR (`N = 100`):** **0.0%** (`0/100`) in **both** modes (`mean latency: 5.26 ms Haar vs. 10.84 ms YuNet`).

---

### 2D. End-to-End Camera API (`/api/ml/analyze-photo`), Latency & Memory
* **Senior Portrait API Suite (`20` calls: 5 portraits × {`normal`, `low_0.22x`, `tilt_15deg`, `tilt_25deg`}):**
  - `haar` mode: **`14 / 20` (`70.0%`)** detected; failed on `senior_confused_face` & `senior_neutral_calm_face` in `low_0.22x`, and `senior_fear/happy/neutral` at `tilt_25deg`. Mean latency = **`153.76 ms`** (`p95 = 225.91 ms`).
  - `yunet` mode: **`20 / 20` (`100.0%`)** detected across all conditions! Mean latency = **`156.11 ms`** (`+2.35 ms` mean overhead; **`p95 = 191.43 ms`**, faster p95 due to full model inference predictability).
* **Live Hardware Webcam Probe (`HP True Vision HD Camera`, `10` volatile-RAM frames under `yunet`):** `0` images saved; `8` `no_face`, `2` `success`; mean API latency = **`95.9 ms`**.
* **Python Peak Memory (`tracemalloc` across 200 frames):** Haar = **`3,015.02 KB`** vs. YuNet = **`3,241.98 KB`** (`+226.96 KB` delta).

### 2E. Visual Comparison

![CAREVORA Before/After Production Face Detector Comparison](face_detector_before_after_comparison.png)

---

## 3. Unit Tests & Protected Weights Integrity Verification
* **Test Suites Executed:**
  - `carevora-ai-service/tests/test_ai_service.py`: **9 / 9 passed**
  - [`carevora-ai-service/tests/test_face_detector_integration.py`](carevora-ai-service/tests/test_face_detector_integration.py): **5 / 5 passed** (verifying default `"haar"` rollback, YuNet under low-light/tilt/glasses, Haar fallback on missing ONNX / inference exception / invalid box, `0%` negative false positives, and `/api/ml/analyze-photo` compatibility)
  - **Combined Result:** **14 / 14 passed (`OK`)**.
* **SHA-256 Model Integrity:** All 6 emotion model weights (`emotion_model.pth`, `emotion_model_checkpoint.pth`, `emotion_model_synthetic.pth`, `emotion_synthetic_calibrator.joblib`, `resnet18_emotion_synthetic.pth`, `clean_seed_emotion.pth`), `main.py`, Flutter capture services, datasets, and prior evaluation reports remain **100% unchanged** (`0` modified protected model files).

---

## 4. Awaiting Final Approval
The new YuNet + Adaptive Gamma + LAB CLAHE pipeline is live **only behind the feature flag** (`CAREVORA_FACE_DETECTOR=yunet` or `CAREVORA_ENABLE_YUNET_DETECTOR=true`), while **`DEFAULT_FACE_DETECTOR = "haar"`** keeps the legacy detector active by default. Please confirm when you approve switching the default flag to `"yunet"` for all residents.
