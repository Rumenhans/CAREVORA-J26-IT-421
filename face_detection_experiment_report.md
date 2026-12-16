# CAREVORA – Phase 2: Robust Facial Detection & 5-Point Alignment Experiment Report

**Experiment Date:** 2026-12-16  
**Workstream:** Workstream #1 — Low-Light, Head-Tilt, and Occlusion-Resilient Face Detection  
**Experimental Module:** [`carevora-ai-service/experimental_face_detection/`](carevora-ai-service/experimental_face_detection/)  
**Companion JSON Results:** [`face_detection_experiment_results.json`](face_detection_experiment_results.json)  
**Comparison Visualization:** [`face_detection_comparison.png`](face_detection_comparison.png)

> **Non-Deployment & Integrity Guarantee:**  
> All experiments ran inside the isolated `experimental_face_detection` module. **Zero emotion models were retrained, zero weights were modified, the production Haar Cascade pipeline in `vision_analyzer.py` and live camera integration remain untouched, and all prior evaluation reports and datasets are preserved verbatim.**

---

## 1. Executive Summary & Recommendation

1. **Both Modern Detectors Dramatically Outperform Haar Cascades Under Elderly-Care Stressors:**  
   On the controlled `N = 200` RGB scene benchmark across 7 environmental stressors (`normal`, `dim`, `low-light 0.22x`, `overexposed glare`, `15° tilt`, `25° tilt`, and `eyeglasses`), production `Haar Baseline` collapsed under **`low_lighting` (`2.0%`)**, **`15° tilt` (`6.0%`)**, **`25° tilt` (`0.5%`)**, and **`eyeglasses` (`16.0%`)**. Both **`OpenCV YuNet + Gamma + CLAHE`** and **`MediaPipe BlazeFace + Gamma + CLAHE`** raised detection to **`90.0%–99.5%`** across every stressor and achieved **`100.0%` detection across all 18 full-head portraits (`senior_*` + `clean_faces`) under all 6 stress conditions**.
2. **Safety Comparison (`0%` Blank-Wall Target, `N = 100` Non-Face Negatives):**
   - **`OpenCV YuNet (Raw)`** and **`OpenCV YuNet + Adaptive Gamma + LAB CLAHE`** achieved **`0.0%` Blank-Wall FPR (`0/25`) AND `0.0%` Overall FPR (`0/100`)** across blank walls, skin-colored non-face patches, indoor textures/checkerboards, and dark/glare empty frames (**`100.0%` Precision** across all conditions).
   - **`MediaPipe BlazeFace`** achieved `0.0%` Blank-Wall FPR (`0/25`), **but triggered false positives on synthetic indoor textures/patterns (`5/100` raw = `5.0%` FPR; `2/100` with Gamma+CLAHE = `2.0%` FPR)** and introduces TensorFlow/Keras runtime overhead.
3. **Critical Finding on Photometric Enhancement & 5-Point Alignment:**
   - **CLAHE vs. Adaptive Gamma on Haar:** Applying LAB-CLAHE directly to Haar hurt `normal` (`46.5% -> 31.5%`) and `eyeglasses` (`16.0% -> 10.0%`), whereas Adaptive Gamma preserved `normal` (`47.5%`). When paired with **YuNet or BlazeFace**, two-stage **Adaptive Gamma + LAB CLAHE** boosted `low_lighting` (`0.22x`) detection from `55.0% -> 98.0%` (YuNet) and `48.5% -> 99.5%` (BlazeFace).
   - **Unaligned Cropping vs. 5-Point Alignment on *Unchanged* Emotion Models:** Using `YuNet + Gamma+CLAHE` (unaligned square crop) nearly **doubled end-to-end unchanged emotion accuracy** vs. Haar in normal light (`31.0% -> 60.5%`), jumped **`3.0% -> 51.5%` at `15° tilt`**, and **`1.5% -> 58.5%` in low light**. Conversely, forcing tight **5-point affine eye alignment (`desired_ipd = 0.32 * S`)** into the **un-retrained** emotion ensemble dropped accuracy (`60.5% -> 43.0%` normal, `51.5% -> 30.5%` 15° tilt) due to crop-scale mismatch against FER-2013/AffectNet bounding-box framing.
4. **Recommended Candidate (Awaiting Approval):**  
   **Primary Candidate: `OpenCV YuNet + Adaptive Gamma + LAB CLAHE` (detecting enhanced frame, then cropping the unaligned `1.08x` face box from the clean frame for the unchanged emotion ensemble)** — delivers **`0.0%` total FPR (`0/100`)**, **`96.5%–98.5%` detection (`normal`/`dim`/`low_light`/`15° tilt`), `95.5%` with eyeglasses, `100.0%` on all 18 full-head portraits, `8.15–10.57 ms` latency**, and zero new framework dependencies (`cv2.FaceDetectorYN` is built into existing `opencv 5.1.0`, `face_detection_yunet_2023mar.onnx` is `232.6 KB`).

---

## 2. Experimental Setup & Module Architecture

Created inside [`carevora-ai-service/experimental_face_detection/`](carevora-ai-service/experimental_face_detection/):
* [`enhancements.py`](carevora-ai-service/experimental_face_detection/enhancements.py):
  - `apply_clahe_lab`: CIE `LAB` `L*` channel CLAHE (`clipLimit=2.4`, `tileGridSize=(8,8)`), preserving skin hue.
  - `apply_adaptive_gamma`: Scene-mean adaptive gamma (`target_mean=115.0`, clamped `[0.32, 1.85]`; bypasses flat uniform blank walls `std < 3.5` and normal band `[95, 165]`).
  - `apply_gamma_then_clahe`: Two-stage low-light normalization.
* [`detectors.py`](carevora-ai-service/experimental_face_detection/detectors.py):
  - `detect_haar_baseline`: Read-only wrapper around production `vision_analyzer.detect_and_crop_face`.
  - `detect_yunet`: `cv2.FaceDetectorYN` (`face_detection_yunet_2023mar.onnx`, `score_threshold=0.60`, `nms_threshold=0.30`, blank/low-contrast guards, 5 landmarks).
  - `detect_blazeface`: `mp.tasks.vision.FaceDetector` (`blaze_face_short_range.tflite`, `min_detection_confidence=0.55`, 6 keypoints).
* [`alignment.py`](carevora-ai-service/experimental_face_detection/alignment.py): `align_face_5point` (inter-ocular roll angle + canonical affine eye placement).
* [`run_face_detection_experiments.py`](carevora-ai-service/experimental_face_detection/run_face_detection_experiments.py): Reproducible harness evaluating:
  - **Positive Scene Suite (`N = 200` unseen RGB adult faces × 7 conditions)** embedded at known ground-truth box `[95/320, 45/240, 130/320, 130/240]` inside `320x240` indoor frames.
  - **Full-Head Portrait Suite (`N = 18`: 5 `assets/images/landing/senior_*face.jpg` + 13 `clean_faces`)** across 6 stress conditions.
  - **Negative Safety Suite (`N = 100`)**: `25` blank walls (solid/gradient), `25` skin-toned cushion/hand blocks (`test_09`), `25` indoor textures/checkerboards/noise, `25` extreme dark/overexposed empty frames.

---

## 3. Safety & False-Positive Rate (`N = 100` Non-Face Negatives)

| Candidate Pipeline | Blank Walls (`n=25`) FP / FPR | Skin Patches (`n=25`) FP | Textures/Noise (`n=25`) FP | Dark/Glare (`n=25`) FP | Total FPR (`n=100`) | Mean Latency (Neg) |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: |
| `Haar Baseline (Production)` | **0 / 25 (0.0%)** | 0 | 0 | 0 | **0.0%** | 4.77 ms |
| `Haar + LAB CLAHE` | **0 / 25 (0.0%)** | 0 | 0 | 0 | **0.0%** | 10.05 ms |
| `Haar + Adaptive Gamma` | **0 / 25 (0.0%)** | 0 | 0 | 0 | **0.0%** | 7.09 ms |
| `Haar + Gamma + CLAHE` | **0 / 25 (0.0%)** | 0 | 0 | 0 | **0.0%** | 10.26 ms |
| **`OpenCV YuNet (Raw)`** | **0 / 25 (0.0%)** | **0** | **0** | **0** | **0.0%** | **2.87 ms** |
| **`OpenCV YuNet + Gamma + CLAHE`** | **0 / 25 (0.0%)** | **0** | **0** | **0** | **0.0%** | **5.99 ms** |
| `MediaPipe BlazeFace (Raw)` | 0 / 25 (0.0%) | 0 | **5** | 0 | **5.0%** | 1.99 ms |
| `MediaPipe BlazeFace + Gamma + CLAHE` | 0 / 25 (0.0%) | 0 | **2** | 0 | **2.0%** | 4.06 ms |

---

## 4. Environmental Stress Benchmark (`N = 200` RGB Scenes × 7 Conditions)

### 4A. Detection Rate / Recall (%) Across All Conditions
| Candidate Pipeline | Normal | Dim (`0.45x`) | Low-Light (`0.22x`) | Glare (`1.35x+45`) | `15°` Tilt | `25°` Tilt | Eyeglasses |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| `Haar Baseline (Production)` | 46.5% | 44.5% | **2.0%** | 35.5% | **6.0%** | **0.5%** | **16.0%** |
| `Haar + LAB CLAHE` | 31.5% | 49.0% | 43.0% | 34.5% | 5.5% | 0.0% | 10.0% |
| `Haar + Adaptive Gamma` | 47.5% | 44.5% | 37.0% | 36.0% | 5.0% | 0.0% | 16.0% |
| `Haar + Gamma + CLAHE` | 36.5% | 40.5% | 42.5% | 34.0% | 7.0% | 0.0% | 14.0% |
| `OpenCV YuNet (Raw)` | 98.5% | 98.5% | 55.0% | 87.5% | 98.0% | 92.5% | 94.5% |
| **`OpenCV YuNet + Gamma + CLAHE`** | **98.0%** | **98.5%** | **98.0%** | **90.0%** | **96.5%** | **90.0%** | **95.5%** |
| `MediaPipe BlazeFace (Raw)` | **99.5%** | **99.0%** | 48.5% | 90.0% | **99.0%** | **99.5%** | **99.5%** |
| **`MediaPipe BlazeFace + Gamma + CLAHE`** | 98.0% | **99.0%** | **99.5%** | **96.0%** | 98.0% | **99.0%** | **99.0%** |

### 4B. Precision, F1, Localization IoU, and Inference Latency (Selected Key Conditions)
| Candidate Pipeline | Normal Prec / F1 | Low-Light Prec / F1 | `15°` Tilt Prec / F1 | Normal Mean IoU (`>=0.50`) | Low-Light Mean IoU | Mean Latency (Normal / Low) |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: |
| `Haar Baseline` | 100.0% / 63.5% | 100.0% / **3.9%** | 100.0% / **11.3%** | 0.7590 (97.9%) | 0.8771 (4 hits) | 7.33 / 2.45 ms |
| `Haar + Gamma` | 100.0% / 64.4% | 100.0% / 54.0% | 100.0% / 9.5% | 0.7563 (97.9%) | 0.7701 (100%) | 13.34 / 6.57 ms |
| `OpenCV YuNet (Raw)` | **100.0% / 99.2%** | 100.0% / 71.0% | **100.0% / 99.0%** | 0.6069 (95.4%) | 0.5983 (93.6%) | 7.88 / 3.39 ms |
| **`OpenCV YuNet + G+CLAHE`** | **100.0% / 99.0%** | **100.0% / 99.0%** | **100.0% / 98.2%** | 0.6015 (91.8%) | 0.6070 (91.3%) | 10.57 / 8.44 ms |
| `MediaPipe BlazeFace (Raw)` | 97.5% / 98.5% | 95.1% / 64.2% | 97.5% / 98.3% | **0.7894 (100%)** | **0.7928 (100%)** | 6.21 / 2.05 ms |
| **`MediaPipe BlazeFace + G+CLAHE`** | 99.0% / 98.5% | **99.0% / 99.2%** | 99.0% / 98.5% | **0.7716 (100%)** | **0.7747 (100%)** | 9.48 / 6.62 ms |

*(Note: YuNet crops are slightly wider/looser than `GT_NORM_BOX` around tight headshots (`Mean IoU ~0.60`, `91%–96%` `IoU >= 0.50`), whereas BlazeFace closely tracks `GT_NORM_BOX` (`Mean IoU 0.77–0.80`, `100%` `IoU >= 0.50`).)*

### 4C. Full-Head Portraits Validation (`N = 18`: 5 `senior_*face.jpg` + 13 `clean_faces`)
| Candidate Pipeline | Normal | Dim (`0.45x`) | Low-Light (`0.22x`) | `15°` Tilt | `25°` Tilt | Eyeglasses |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: |
| `Haar Baseline (Production)` | 100.0% | 100.0% | **61.11%** | 94.44% | **27.78%** | 94.44% |
| `Haar + Adaptive Gamma` | 100.0% | 100.0% | 100.0% | 94.44% | 27.78% | 94.44% |
| **`OpenCV YuNet + Gamma + CLAHE`** | **100.0%** | **100.0%** | **100.0%** | **100.0%** | **100.0%** | **100.0%** |
| **`MediaPipe BlazeFace + Gamma + CLAHE`** | **100.0%** | **100.0%** | **100.0%** | **100.0%** | **100.0%** | **100.0%** |

---

## 5. Five-Point Facial Landmark Alignment Impact on Unchanged Emotion Models

Using the **untouched live 5-model emotion ensemble** (`N = 200` faces per condition):

| Pipeline | Normal (Det / Cond Acc / **E2E Acc**) | `15°` Tilt (Det / Cond Acc / **E2E Acc**) | `25°` Tilt (Det / Cond Acc / **E2E Acc**) | Low-Light (Det / Cond Acc / **E2E Acc**) |
| :--- | :---: | :---: | :---: | :---: |
| `Haar (Unaligned)` | 46.5% / 66.7% / **31.0%** | 6.0% / 50.0% / **3.0%** | 0.5% / 0.0% / **0.0%** | 2.0% / 75.0% / **1.5%** |
| **`YuNet + G+C (Unaligned Crop)`** | **98.0%** / 61.7% / **60.5%** | **96.5%** / 53.4% / **51.5%** | **90.0%** / 41.1% / **37.0%** | **98.0%** / 59.7% / **58.5%** |
| `YuNet + G+C (5-Pt Aligned)` | 98.0% / 43.9% / **43.0%** | 96.5% / 31.6% / **30.5%** | 90.0% / 28.3% / **25.5%** | 98.0% / 45.9% / **45.0%** |
| **`BlazeFace + G+C (Unaligned Crop)`** | **98.0%** / 58.2% / **57.0%** | **98.0%** / 48.5% / **47.5%** | **99.0%** / 39.4% / **39.0%** | **99.5%** / 62.3% / **62.0%** |
| `BlazeFace + G+C (5-Pt Aligned)` | 98.0% / 49.5% / **48.5%** | 98.0% / 37.8% / **37.0%** | 99.0% / 33.3% / **33.0%** | 99.5% / 53.3% / **53.0%** |

**Why 5-Point Tight Alignment Reduced Accuracy on Existing Models:** Even at `~2.3°` normal-light roll, `align_face_5point` dropped unchanged emotion accuracy (`61.73% -> 43.88%`) because tightly re-zooming to `desired_ipd = 0.32 * S` alters chin/forehead framing relative to the unaligned FER-2013/AffectNet bounding boxes the frozen models were trained on. **Takeaway:** Do **not** deploy affine 5-point re-zooming with un-retrained emotion weights; use `YuNet + Gamma+CLAHE` strictly for robust bounding-box detection (`+29.5 pp` to `+57.0 pp` end-to-end gain!), and reserve 5-point alignment for future models trained on aligned crops.

---

## 6. Visual Comparison

![CAREVORA Face Detection & Alignment Comparison](face_detection_comparison.png)

---

## 7. Candidate Comparison & Final Recommendation

| Criterion | Haar + Gamma (Fallback) | **OpenCV YuNet + Gamma + CLAHE (Recommended)** | MediaPipe BlazeFace + Gamma + CLAHE |
| :--- | :---: | :---: | :---: |
| Blank-Wall Safety (`0%` target) | 0.0% | **0.0%** | 0.0% |
| All-Negatives FPR (`N=100`) | 0.0% | **0.0% (Zero FPs)** | 2.0% (`2/25` textures) |
| Low-Light (`0.22x`) Detection | 37.0% | **98.0%** | **99.5%** |
| `15°` / `25°` Tilt Detection | 5.0% / 0.0% | **96.5% / 90.0%** | **98.0% / 99.0%** |
| Eyeglasses Detection | 16.0% | **95.5%** | **99.0%** |
| Full-Head Portraits (`N=18`, All 6 Conds) | 27.8%–100% | **100.0% across all 6** | **100.0% across all 6** |
| Runtime Dependencies & Latency | OpenCV (`~7–13 ms`) | **Pure OpenCV `5.1.0`, `232 KB` ONNX (`8–11 ms`)** | MediaPipe + TF/Keras (`5–9 ms`) |

**Recommendation for Approval:** When ready to integrate into production `vision_analyzer.py`, adopt **`OpenCV YuNet + Adaptive Gamma + LAB CLAHE`** solely as the face-box detector (cropping the `1.08x` emotion ROI from the unenhanced/unaligned original frame, or testing gamma-normalized crop ablation on `val`), keeping Haar Cascade only as a fallback if the ONNX file is missing. **No production changes have been made; awaiting your approval.**
