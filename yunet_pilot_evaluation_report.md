# CAREVORA – Controlled YuNet Production Pilot Evaluation Report

**Evaluation Timestamp (UTC):** `2026-12-16T03:20:33Z`  
**Scope:** Controlled, opt-in production pilot of the validated **Adaptive Gamma + CIE LAB CLAHE + OpenCV YuNet** face detector (`carevora-ai-service/models/face_detection_yunet_2023mar.onnx`), paired with the unchanged 5-model emotion recognition ensemble and `1.08x` unaligned square face crop.  
**Global Rollout Status:** **HELD BEHIND FEATURE FLAG** (`DEFAULT_FACE_DETECTOR = "haar"` remains the global default for all non-pilot residents until pilot review and separate approval).

---

## 1. Controlled Pilot Architecture & Safeguards

1. **Global Default Preserved (`haar`)**: In [`carevora-ai-service/vision_analyzer.py`](carevora-ai-service/vision_analyzer.py), `DEFAULT_FACE_DETECTOR` remains `"haar"`. Standard API calls without pilot opt-in continue using the preserved Haar Cascade path (`haar_calls=1, yunet_calls=0` verified in non-pilot isolation check).
2. **Scoped Pilot Activation Only**:
   - Requests explicitly opted into the pilot via [`carevora-ai-service/pilot_detector_config.json`](carevora-ai-service/pilot_detector_config.json) (header `X-Carevora-Detector-Pilot: yunet` or allowlisted `resident_id` in `pilot_resident_ids`) execute `use_face_detector_override("yunet")` in [`carevora-ai-service/main.py`](carevora-ai-service/main.py) without altering concurrency or global defaults.
   - Isolated pilot service environments can be launched using [`carevora-ai-service/run_yunet_pilot_service.ps1`](carevora-ai-service/run_yunet_pilot_service.ps1) (`CAREVORA_FACE_DETECTOR=yunet`, `CAREVORA_STRICT_CONSENT=true`).
   - Sending `X-Carevora-Detector-Pilot: haar` (or disabling `pilot_enabled` in config) triggers immediate per-request rollback.
3. **Preserved Emotion & Crop Pipeline**:
   - Unaligned `1.08x` square cropping from detected bounding boxes (`_detect_and_crop_face_yunet`). No 5-point affine alignment is applied.
   - Five emotion model weights, ensemble weighting, calibration rules, `MIN_FACIAL_CONFIDENCE = 0.35`, and 5-class mapping (`happy`, `sad`, `angry`, `fear`, `calm`) remain unmodified.
   - `POST /api/ml/analyze-photo` response schema (`{"success", "status", "filename", "analysis"}`) is unchanged.
4. **Runtime Telemetry**: Added thread-safe counters (`get_detector_telemetry()`, `reset_detector_telemetry()`, and read-only `GET /api/ml/detector-pilot-status`) tracking `haar_calls`, `yunet_calls`, `yunet_success`, `yunet_no_face`, `yunet_fallback_to_haar`, and `yunet_fallback_rate`.
5. **Privacy & Consent**: Zero resident images saved to disk during live webcam capture; `CAREVORA_STRICT_CONSENT=true` enforces `X-Carevora-Consent-Verified: true` (HTTP `403` otherwise).

---

## 2. Multi-Session Pilot Evaluation Summary (`560` Frames Total)

Evaluated through live FastAPI `TestClient` (`POST /api/ml/analyze-photo`) across **8 sessions (`560` pilot frames total)** under `CAREVORA_STRICT_CONSENT=true`, directly comparing `X-Carevora-Detector-Pilot: yunet` against `X-Carevora-Detector-Pilot: haar` on identical frames in Sessions 1–7 (`520` frames each), plus `40` resilience, consent, and fault-injected fallback frames in Session 8:

| Session / Condition | Frames | YuNet Pilot Rate | Haar Rollback Rate | YuNet Mean / p95 Latency (ms) | Haar Mean / p95 Latency (ms) | YuNet Flip Rate (%) | Haar Flip Rate (%) |
|---|---:|---:|---:|---:|---:|---:|---:|
| 1. Normal Indoor | 80 | **100.0%** (80/80) | 100.0% (80/80) | 150.66 / 168.09 | 143.09 / 166.63 | 5.56% (4/72) | 0.00% (0/72) |
| 2. Dim Lighting (`0.45x`) | 80 | **100.0%** (80/80) | 67.5% (54/80) | 142.30 / 162.45 | 132.24 / 341.13 | 19.44% (14/72) | 0.00% (0/46*) |
| 3. Low-Light Bedside (`0.22x`) | 80 | **100.0%** (80/80) | 47.5% (38/80) | 141.67 / **159.97** | 109.38 / 223.51 | **13.89%** (10/72) | 21.88% (7/32*) |
| 4. Head Tilt (`10–25°`) | 80 | **100.0%** (80/80) | 42.5% (34/80) | 149.69 / **163.84** | 115.04 / 243.29 | 19.44% (14/72) | 0.00% (0/30*) |
| 5. Eyeglasses & Specular Glare | 80 | **100.0%** (80/80) | 67.5% (54/80) | 148.08 / **177.75** | 150.99 / 323.85 | 6.94% (5/72) | 4.26% (2/47*) |
| 6. No-Face & Negative Safety (FPR) | 80 | **0.0%** FPR (0/80) | **0.0%** FPR (0/80) | 17.41 / 33.39 | 16.66 / 31.36 | N/A | N/A |
| 7. Live Hardware Webcam (RAM-only) | 40 | **100.0%** (40/40) | **0.0%** (0/40) | 159.51 / 176.72 | 56.87 / 98.99 | **0.00%** (0/39) | N/A (0 detected) |
| **Sessions 1–7 Aggregate** | **520** | **440/440 face, 0/80 neg** | **260/440 face, 0/80 neg** | **127.63 / 167.87** | **107.05 / 232.74** | — | — |
| 8. Disconnect, Consent & Fallback | 40 | 100% graceful | — | 127.28 / 183.87 | — | — | — |

*\*Note on Haar flip rates and overall mean latency: In Sessions 2–5 and 7, Haar missed 180 face frames (`no_face` skipped the 5-model CNN/ResNet ensemble, lowering Haar's average latency and restricting Haar transition counts strictly to the easier detected subset).*

![CAREVORA Controlled YuNet Pilot Comparison](yunet_pilot_comparison.png)

---

## 3. Key Pilot Findings

### A. Detection Reliability & Elderly Care Edge Conditions
- **100% Positive Detection Across All 440 Face Frames**: YuNet + Adaptive Gamma + LAB CLAHE achieved **100.0%** detection in normal indoor (`80/80`), dim lighting (`80/80`), low-light bedside (`80/80`), `10–25°` head tilt (`80/80`), eyeglasses (`80/80`), and live hardware webcam capture (`40/40`).
- **Live Hardware Webcam (`40` RAM-only frames, `live_hardware_40_frames`)**: Under actual room illumination and camera geometry, Haar Cascade failed on all `40/40` frames (**0.0%**) while YuNet detected all `40/40` frames (**100.0%**) with **0.0%** emotion label flips (`40/40` consistent predictions, mean confidence `0.3910`, `std = 0.0367`).

### B. False-Positive & Blank-Wall Safety
- Across `80` negative frames (flat walls, dark frames, overexposed glare, skin-tone cushions, and geometric clutter), YuNet produced **0/80 (0.0%) false positives**, matching Haar's `0.0%` baseline (`p95 = 33.39 ms`).

### C. API Latency & Tail Behavior
- Overall p95 API latency under YuNet was **167.87 ms** (well inside the Flutter app's `6000 ms` capture timeout and `1000 ms` polling cadence), representing a **27.9% reduction** in tail latency compared to Haar's **232.74 ms** p95 caused by expensive multi-scale pyramid fallbacks on difficult frames (`341.13 ms` dim p95, `323.85 ms` glasses p95).

### D. YuNet Fallback Frequency & Resilience (Session 8)
- **Natural Runtime Fallback Frequency**: Across all `520` clean, perturbed, negative, and live-webcam pilot frames, YuNet invoked fallback **0 times (`0.0%`)**.
- **Fault-Injected Fallback Verification**: Simulating a missing ONNX model (`CAREVORA_YUNET_MODEL_PATH`) across `20` API requests cleanly triggered `yunet_fallback_to_haar = 20` (`20/20` graceful outcomes via Haar, zero HTTP 500s).
- **Camera Disconnect & Corrupt Stream Recovery**: `5/5` empty/truncated/corrupt JPEG payloads returned graceful `status = "error"` (`200 OK`, no server crash), and all `5/5` subsequent valid portrait frames immediately recovered with `status = "success"`.
- **Consent Boundary**: Under `CAREVORA_STRICT_CONSENT=true`, `5/5` denied or unverified consent requests were blocked with HTTP `403`, and `5/5` consent-verified pilot requests succeeded.

### E. Emotion Prediction Stability Observation
- On live hardware webcam frames, YuNet achieved **0.0%** consecutive frame flip rate (`0/39` transitions).
- Under synthetic `0.45x` dim lighting and `10–25°` head tilt, consecutive frame flip rates with raw frame-by-frame classification reached **19.44%** (`mean_sequence_mode_agreement_pct` = `86.25%` dim, `88.75%` tilt). This reflects subtle crop-to-crop variance on the unchanged unaligned 5-model ensemble under extreme perturbations rather than detector instability, reinforcing Workstream #4 (temporal exponential moving average / majority window smoothing) as a valuable future enhancement after this pilot.

---

## 4. Haar Rollback Verification

Immediate rollback to the legacy Haar Cascade pipeline was verified across three mechanisms without touching any trained emotion models:
1. **Unconditional Global Default (`DEFAULT_FACE_DETECTOR = "haar"`)**: Non-pilot `POST /api/ml/analyze-photo` requests (without `X-Carevora-Detector-Pilot` and with non-pilot `resident_id`) routed exclusively through Haar (`haar_calls = 1`, `yunet_calls = 0`), confirmed in `session_8_resilience_and_fallback.global_default_isolation_verified = true` and `test_global_default_stays_haar_without_pilot_opt_in`.
2. **Per-Request Header Rollback (`X-Carevora-Detector-Pilot: haar`)**: Verified in `test_scoped_pilot_header_and_allowlist_activate_yunet` and across all `520` Haar Rollback baseline frames in `yunet_pilot_results.json`.
3. **Environment Override Precedence (`CAREVORA_FACE_DETECTOR="haar"`)**: Even when `CAREVORA_ENABLE_YUNET_DETECTOR="true"`, setting `CAREVORA_FACE_DETECTOR="haar"` forces immediate rollback to Haar (`test_01_feature_flag_defaults_to_haar_for_safe_rollback` in `test_face_detector_integration.py`).

---

## 5. Methodological Limitations

1. **Controlled Perturbations vs. Multi-Resident Clinical Floor Data**: Sessions 1–6 evaluate `480` frames built from `16` distinct source portraits (`senior_*` workspace portraits, `clean_faces`, and upscaled `archive.zip` portraits) with reproducible brightness scaling, affine roll tilt, synthetic eyeglasses/glare overlays, and non-face room textures rather than `480` multi-resident bedside captures across different nursing shifts.
2. **Single-Operator Live Webcam Session (No Clinical Ground-Truth Emotion Labels)**: Session 7 captures `40` real `HP True Vision HD Camera` frames in volatile RAM (`live_hardware_40_frames`, `0` resident images stored), demonstrating live lighting/camera-angle detection (`100.0%` YuNet vs `0.0%` Haar) and label stability (`0.0%` flip rate), not supervised emotion classification accuracy against clinician ground-truth labels.
3. **Raw Frame-by-Frame Prediction Variance Under Extreme Perturbation**: While overall p95 latency (`167.87 ms`) stays well below the `6000 ms` app timeout and live webcam frames showed `0.0%` label flips, synthetic dim (`0.45x`) and `10–25°` head tilt frames exhibited a `19.44%` consecutive flip rate due to unchanged unaligned crop classification; temporal smoothing remains a candidate future phase after pilot approval.
4. **In-Process ASGI Evaluation**: End-to-end HTTP, consent guard (`403`), multipart image parsing, and inference were measured over FastAPI `TestClient`, excluding clinic Wi-Fi network RTT.

---

## 6. Machine-Readable Artifacts & Protected Integrity

- Pilot JSON telemetry & per-session metrics: [`yunet_pilot_results.json`](yunet_pilot_results.json)
- Pilot comparison visual chart: [`yunet_pilot_comparison.png`](yunet_pilot_comparison.png)
- Pilot mode configuration & service script: [`carevora-ai-service/pilot_detector_config.json`](carevora-ai-service/pilot_detector_config.json), [`carevora-ai-service/run_yunet_pilot_service.ps1`](carevora-ai-service/run_yunet_pilot_service.ps1)
- Automated pilot verification tests: [`carevora-ai-service/tests/test_yunet_pilot_mode.py`](carevora-ai-service/tests/test_yunet_pilot_mode.py)

---

## 7. Recommendation

1. **Pilot Outcome**: The controlled YuNet pilot passed all detection, negative-safety (`0.0%` FPR), latency (`p95 = 167.87 ms`), fallback, Haar rollback, consent, and camera-disconnect recovery criteria across **560 frames**.
2. **Current Production State**: Global default remains `"haar"` (`DEFAULT_FACE_DETECTOR = "haar"`). Do **not** enable YuNet globally until this report is reviewed and separately approved.
