# CAREVORA — Phase V3.1 Stage 2.1: Verification & Targeted Remediation Report

**Status:** Stage 2.1 Verification & Targeted Remediation Complete — Global Defaults Remain on `legacy` (`pilot_enabled: false`)  
**Scope Rule Compliance:** Production defaults preserved (`DEFAULT_VOICE_PIPELINE = "legacy"`, `pilot_enabled: false`); zero model weights retrained, overwritten, or deleted; Phase V3.2 / Wav2Vec2 not introduced; Sinhala model remains quarantined inside `v3_1_p2`.

---

## 1. Files Inspected and Modified

### Modified in Stage 2.1 (Targeted Remediation Only)
| File Path | Root Cause Addressed | Exact Change |
| :--- | :--- | :--- |
| `web/audio_worklets/carevora_16k_resampler.js` | Missing left/right FIR boundary padding (`-21` / `-22` samples deficit), floating-point phase accumulation drift over long recordings, and `flush`/`stop` not draining buffered FIR tail samples. | Pre-padded `halfTaps` zeros on left edge; switched phase indexing to exact rational integer math `(outIndex * inputSr) / targetSr`; added lossless `droppedInputSamples` sliding-window tracking; implemented zero-padded `_flushTail()` draining up to `Math.round(totalInputSamples * targetSr / inputSr)` on `flush`/`stop` with `flushId` ACK metadata. |
| `lib/core/services/live_voice_capture_service.dart` | Interface lacked async buffer flush hook prior to WAV export. | Added `Future<void> flush();` to `LiveVoiceCaptureService`. |
| `lib/core/services/live_voice_capture_stub.dart` | Required interface conformance for non-web targets without changing mobile/desktop capture behavior. | Added 1-line no-op `@override Future<void> flush() async {}`. |
| `lib/core/services/live_voice_capture_web.dart` | Synchronous `stop()` nulled `_workletPort.onmessage` and `_isRecording` immediately after posting `stop`, dropping asynchronous `'flushed'` tail chunks from the AudioWorklet thread; no awaitable pre-export flush existed. | Added `Completer<void>? _flushCompleter`, `Future<void> flush()`, and flush-aware `_onWorkletMessageHandler` so `'flushed'` chunks are appended cleanly before `exportRecordedWavBytes()` runs. |
| `lib/features/assessment/application/vocal_emotion_ai_service.dart` | Under `useTrustedVoiceBackendProxy = true`, HTTP `401`/`403` consent/access rejections from Spring Boot fell through to offline/JSON fallbacks instead of enforcing denial; added `@visibleForTesting` toggle `forceUseTrustedProxy`. | Returned non-reliable `VocalEmotionResult` with `status: 'consent_denied'` when trusted proxy returns `401` or `403` in `evaluateAcousticFeatures` and `evaluateRecordedAudio` (without affecting `legacy` direct mode). |
| `lib/features/assessment/presentation/emotional_wellness_page.dart` | `EmotionalWellnessPage` omitted `residentId` and `authToken` on all 3 voice service calls (causing `USE_TRUSTED_VOICE_PROXY=true` to bypass Spring Boot in UI) and exported WAV before flushing AudioWorklet tail buffers. | Wired `residentId: int.tryParse(_currentResident.id)` and `authToken: ref.read(authProvider).state.token` into `enrollElderVoiceBaseline` and both `analyzeRecordedAudio` calls; added `await LiveVoiceCaptureService.instance.flush();` before `exportRecordedWavBytes()` on enrollment stop and recording stop. |
| `test/features/assessment/voice_acoustic_analyzer_test.dart` | Lacked unit test exercising `VocalEmotionAiService` trusted proxy routing, Bearer auth header, and `403` non-fallback behavior. | Added targeted unit test verifying `/api/ai/enroll-voice` Bearer routing and `/api/ai/analyze-audio` `403` `consent_denied` blocking. |

### Key Files Inspected (Read-Only in Stage 2.1)
- `carevora-ai-service/pilot_voice_config.json`, `audio_analyzer.py`, `main.py`, `voice_pipeline_v3_1.py`, `train_vocal_model.py`, `train_ravdess_model.py`, `train_sinhala_hybrid_model.py`, `experimental_voice_pipeline/resampling_ablation.py`, `experimental_voice_pipeline/worklet_resampler_spec.js`, `tests/test_vocal_emotion_analysis.py`, `tests/test_voice_pipeline_v3_1.py`
- `carevora-ai-service/models/carevora_vocal_sinhala_model.joblib`, `carevora_vocal_ravdess_model.joblib`, `carevora_vocal_model.joblib`
- `carevora-backend/build.gradle`, `src/main/resources/application.properties`, `config/DataInitializer.java`, `config/HttpClientConfig.java`, `controller/AiMlController.java`, `controller/AuthController.java`, `controller/ConsentAndErasureController.java`, `controller/ResidentController.java`, `service/AiMlService.java`, `service/ConsentAndErasureService.java`, `src/test/java/com/carevora/controller/VoiceConsentProxyIntegrationTest.java`
- `lib/core/config/app_config.dart`, `lib/core/router/app_router.dart`, `lib/features/auth/application/auth_controller.dart`, `analysis_options.yaml`

---

## 2. AudioWorklet Sample Count Investigation & Remediation

### Root Causes Found
1. **Boundary Group-Delay Sample Loss (`-21` at 48 kHz, `-22` at 44.1 kHz):**  
   `web/audio_worklets/carevora_16k_resampler.js` originally initialized `this.readCursor = this.halfTaps` (`31`) and stopped at `this.readCursor + this.halfTaps + 1 < this.histLen`, skipping `31` leading input samples and `32` trailing input samples (`63` total input samples -> `63 / 3 = 21` missing output samples at 48 kHz; `63 / 2.75625 = 22.86 -> 22` at 44.1 kHz).
2. **`flush`/`stop` Tail Omission & Phase Accumulation:**  
   `flush` and `stop` previously called `_emitBatch('flushed')` without zero-padded FIR right-edge draining, and `readCursor += this.ratio` risked IEEE-754 drift on non-dyadic ratios (such as `44100 / 16000 = 2.75625`) across `>30 s` streams.
3. **Dart/Web Stop Synchronization Bug:**  
   `WebLiveVoiceCaptureService.stop()` cleared `_isRecording = false` and nulled `_workletPort.onmessage` synchronously after `postMessage({type: 'stop'})`, discarding asynchronous `'flushed'` messages from the Web Audio thread; UI callers also exported WAV bytes prior to calling `stop()`.

### Before vs. After Measured Sample Counts (Node.js v24.14.1, 63-Tap Hamming FIR, Batch 800)

| Sample Rate | Duration | Input Samples | Expected Output | BEFORE Out (Diff) | AFTER Out (Diff) | Seq Monotonic & Flush ACK |
| :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| 48,000 Hz | 0.50 s | 24,000 | 8,000 | 7,979 (-21) | **8,000 (0)** | `seqOk=true, ack=true` |
| 48,000 Hz | 1.00 s | 48,000 | 16,000 | 15,979 (-21) | **16,000 (0)** | `seqOk=true, ack=true` |
| 48,000 Hz | 3.25 s | 156,000 | 52,000 | 51,979 (-21) | **52,000 (0)** | `seqOk=true, ack=true` |
| 48,000 Hz | 15.00 s | 720,000 | 240,000 | 239,979 (-21) | **240,000 (0)** | `seqOk=true, ack=true` |
| 48,000 Hz | **32.50 s** | 1,560,000 | 520,000 | 519,979 (-21) | **520,000 (0)** | `seqOk=true, ack=true` |
| 48,000 Hz | **45.00 s** | 2,160,000 | 720,000 | 719,979 (-21) | **720,000 (0)** | `seqOk=true, ack=true` |
| 44,100 Hz | 0.50 s | 22,050 | 8,000 | 7,978 (-22) | **8,000 (0)** | `seqOk=true, ack=true` |
| 44,100 Hz | 1.00 s | 44,100 | 16,000 | 15,978 (-22) | **16,000 (0)** | `seqOk=true, ack=true` |
| 44,100 Hz | 3.25 s | 143,325 | 52,000 | 51,978 (-22) | **52,000 (0)** | `seqOk=true, ack=true` |
| 44,100 Hz | 15.00 s | 661,500 | 240,000 | 239,978 (-22) | **240,000 (0)** | `seqOk=true, ack=true` |
| 44,100 Hz | **32.50 s** | 1,433,250 | 520,000 | 519,978 (-22) | **520,000 (0)** | `seqOk=true, ack=true` |
| 44,100 Hz | **45.00 s** | 1,984,500 | 720,000 | 719,978 (-22) | **720,000 (0)** | `seqOk=true, ack=true` |
| 32,000 Hz | 0.50 s – 45.00 s | 16,000 – 1,440,000 | 8,000 – 720,000 | Not Tested | **All exact (0)** | `seqOk=true, ack=true` |

**Result:** `±1 sample` requirement is achieved (`0` sample discrepancy across all durations up to 45 s).

---

## 3. Real Chrome AudioWorklet E2E Verification

Executed against the compiled Flutter Web bundle (`build/web` compiled with `--dart-define=ENABLE_VOICE_AUDIOWORKLET=true --dart-define=USE_TRUSTED_VOICE_PROXY=true --dart-define=ENABLE_VOICE_PIPELINE_PILOT=true`), live **Spring Boot (`127.0.0.1:8081`, H2 in-memory DB)**, and live **FastAPI (`127.0.0.1:8000`, `CAREVORA_AI_API_KEY` + `CAREVORA_STRICT_VOICE_CONSENT=true`, `pilot_enabled: false` / `legacy` default)** inside real Chrome (`--headless=new`, `--use-fake-ui-for-media-stream`, `--use-fake-device-for-media-stream`, `--use-file-for-fake-audio-capture` playing 48 kHz mono `RAVDESS Actor_21/03-01-03-01-01-01-21.wav`):

| Check | Measured Chrome / Runtime Evidence | Status |
| :--- | :--- | :---: |
| Microphone permission | `micGranted: true` via `getUserMedia` | PASS |
| AudioWorklet loading | `audio_worklets/carevora_16k_resampler.js` loaded; `AudioWorkletNode('carevora-antialiased-16k-processor', {inputSampleRate: 48000, targetSampleRate: 16000, numTaps: 63, batchSize: 800})` | PASS |
| 48 kHz -> 16 kHz resampling & PCM16 | Live Chrome `AudioContext.sampleRate = 48000`; `83` chunks captured with `seqMonotonic: true`; FastAPI decoded uploaded WAV as `duration_sec = 4.421` (`content-length: 141807` multipart) | PASS |
| Recording start, flush, and stop | Observed Worklet port posts `[{"type": "flush", "flushId": 1}, {"type": "stop"}]` and `flushedCount: 2` prior to tear-down | PASS |
| Authenticated Spring Boot proxy upload | Outgoing `fetch` went directly to `POST http://localhost:8081/api/ai/analyze-audio?residentId=1&pilot_opt_in=true` with `Authorization: Bearer <JWT>`, returned `HTTP 200`, and contained **zero** internal keys | PASS |
| Response parsing in Flutter UI | AXTree updated from `Awaiting Voice (0%)` to `Elder Voice Emotion:` `Happy (78%)` (`Duration : 00:04`) | PASS |

*Note on active server mode during E2E:* Because `pilot_voice_config.json` remained at `pilot_enabled: false` (`global_default: "legacy"`), FastAPI ran its `legacy` path (`E2E_FASTAPI_STATUS: {"global_default": "legacy", "pilot_enabled": false}`), which incidentally reproduced the legacy false-laughter bypass (`Happy (Laughter Detected)`, `HAP`) on the final `4.421 s` spoken utterance.

---

## 4. Spring Boot Proxy, Consent & Secret-Isolation Verification

| Verification Scenario | Endpoint / Mechanism | Measured Result |
| :--- | :--- | :---: |
| Valid authenticated caller + active DB `VOCAL` consent | Resident 1 (`sarah.jenkins@carevora.com`) & Caregiver 1 (`eleanor.vance@carevora.com`) via `POST /api/ai/analyze-audio?residentId=1` | **HTTP 200 OK** (Chrome E2E + `VoiceConsentProxyIntegrationTest`) |
| Voice enrollment with active DB `VOCAL` consent | `POST /api/ai/enroll-voice?residentId=1` | **HTTP 200 (`enrolled=True`)** |
| Missing DB `VOCAL` consent (even with forged `X-Carevora-Consent-Verified: true`) | `POST /api/ai/analyze-audio?residentId=1` before granting consent | **HTTP 403 Forbidden** |
| Revoked DB `VOCAL` consent | After `POST /api/residents/1/consents/1/withdraw`: `POST /api/ai/analyze-audio?residentId=1` & `POST /api/ai/enroll-voice?residentId=1` | **HTTP 403 Forbidden** on both |
| Cross-resident / cross-home access (IDOR) | Elder 1 -> Resident 2 (`HTTP 403`); Golden Sunset Caregiver (`david.silva@carevora.com`) -> Serene Valley Resident 1 (`HTTP 403`) | **HTTP 403 Forbidden** |
| Direct untrusted FastAPI call | `POST http://127.0.0.1:8000/api/ml/analyze-audio` with spoofed `X-Carevora-Consent-Verified: true` and no `X-Carevora-Internal-Key` | **HTTP 401 Unauthorized** |
| Flutter `consent_denied` non-fallback | `VocalEmotionAiService` receiving `HTTP 403` under `useTrustedVoiceBackendProxy` | Returns `status='consent_denied'`, `isReliable=false` (unit test pass) |
| Zero internal secrets in Flutter build | Search of `build/web/main.dart.js` for `X-Carevora-Internal-Key` / `CAREVORA_AI_API_KEY` | **0 matches** |
| No raw audio persistence | `Path.rglob('*.wav')` before vs. after full live Chrome + Spring Boot + FastAPI E2E | **0 new `.wav` files written** |

---

## 5. Sinhala Model Quarantine Investigation (`Arm 6` vs `Arm 7`)

Read-only inspection of `carevora-ai-service/models/carevora_vocal_sinhala_model.joblib`, `carevora_vocal_ravdess_model.joblib`, `train_sinhala_hybrid_model.py`, and `train_ravdess_model.py`, plus diagnostic evaluation on the 176-clip held-out RAVDESS Actors 21–24 5-class set, identified the exact technical reasons why `Arm 7` (quarantined) differs from `Arm 6` (unquarantined):

1. **Five-Class vs. Six-Class Incompatibility (`DIS` Leakage/Mismatch):**  
   - `carevora_vocal_sinhala_model.joblib` is a **5-class** classifier (`['ANG', 'FEA', 'HAP', 'NEU', 'SAD']`), matching the 5-class benchmark.  
   - `carevora_vocal_ravdess_model.joblib` is a **6-class** classifier (`['ANG', 'DIS', 'FEA', 'HAP', 'NEU', 'SAD']`, including Disgust `DIS`, mapped in `ACOUSTIC_PROFILES['DIS']` to `'Confused'`).  
   - Because the 5-class RAVDESS Actors 21–24 benchmark (`n = 176`) contains zero `DIS` ground-truth clips, `carevora_vocal_ravdess_model.joblib` predicts `DIS` as top-1 on **24/176 (13.64%)** raw clips (**22/176** on 48 kHz WAVs; **16/176 = 9.09%** on FIR-resampled clips in `Arm 7`). In the 5-class benchmark evaluator, those out-of-set `DIS` predictions accounted for `Arm 7`'s `9.09%` rejection rate (`0` clips were actually rejected by the `v3_1_p2` quality gate in standalone replay). Dropping `DIS` and renormalizing probabilities over the 5 classes diagnostically raises raw RAVDESS 5C accuracy from **49.43% -> 55.68%** without retraining.
2. **Class Ordering & Label Mapping:**  
   Both artifacts sort `classes` alphabetically matching `pipe.classes_` (`['ANG', 'FEA', 'HAP', 'NEU', 'SAD']` vs `['ANG', 'DIS', 'FEA', 'HAP', 'NEU', 'SAD']`), and `audio_analyzer.py` maps them consistently via `zip(classes, probs)`. There is no label-order mismatch bug.
3. **Preprocessing Consistency:**  
   Both models consume identical 177-element acoustic vectors (`vocal_feature_extractor.FEATURE_NAMES`); `list(s_m['feature_names']) == list(r_m['feature_names'])` is `True`.
4. **Architecture & Training Scope Difference:**  
   `carevora_vocal_sinhala_model.joblib` is a weighted soft-voting ensemble (`VotingClassifier(weights=[2.5, 1.4, 1.5])` of calibrated `SVC`, `MLPClassifier`, and `HistGradientBoostingClassifier`) trained on **4,741** augmented clips (combining `RAVDESS` Actors 01–20 + `jithara` single-speaker TTS + Carevora persona-augmented Sinhala corpus). `carevora_vocal_ravdess_model.joblib` is a single `StandardScaler -> CalibratedClassifierCV(SVC, method='sigmoid')` trained solely on **2,080** `RAVDESS` Actors 01–20 clips (`6` classes).
5. **Calibration & Rejection Threshold Interactions (`ECE = 0.2830` vs `0.0762`):**  
   `carevora_vocal_ravdess_model.joblib` stores single-fold sigmoid calibrators (`cv_folds = 1`) with steep slopes and large offsets (`a_ = -2.56 to -4.17`, `b_ = 11.83 to 19.89`), yielding a **mean top-1 confidence of `0.8112`** against `0.4943` raw accuracy (**`+0.3169` overconfidence gap**, `ECE = 0.2830–0.3163` in `Arm 7`). By contrast, `carevora_vocal_sinhala_model.joblib` has milder SVM sigmoid offsets (`a_ = -1.46 to -2.39`, `b_ = 5.32 to 8.82`) averaged with MLP/HGB (`mean_conf = 0.6800` vs `0.6307` accuracy, `+0.0494` gap, `ECE = 0.0762`). Consequently, overconfident probabilities from `carevora_vocal_ravdess_model.joblib` pass `audio_analyzer.py`'s `top_prob < 0.34` uncertainty gate even on misclassified clips.

**Decision Maintained:** `carevora_vocal_sinhala_model.joblib` remains **quarantined** inside `v3_1_p2` because it lacks genuine multi-speaker elderly Sinhala validation and relies on synthetic/persona/single-speaker training data. Neither active model is validated for real Sinhala elderly speech (**n = 0 real elderly participants**).

---

## 6. Regression Test Suites & Integrity Verification

| Suite / Tool | Command & Scope | Measured Result | Honest Failure / Caveat Disclosure |
| :--- | :--- | :---: | :--- |
| **AudioWorklet Multi-Duration DSP** | Node `v24.14.1` against `web/audio_worklets/carevora_16k_resampler.js` (`0.5s` to `45s`, `48k/44.1k/32k`) | **PASS (all `diff = 0`)** | Zero phase drift across >30 s (`32.5s`, `45s`), monotonic `seq`, `flush`/`stop` tail drain verified. |
| **Python Voice + V3.1 + Phase 4** | `unittest tests.test_vocal_emotion_analysis tests.test_voice_pipeline_v3_1 tests.test_phase4_reliability -v` (`OPENBLAS_NUM_THREADS=1`) | **33/33 OK (`13.323s`)** | `0` failures, `0` skipped. Covers all 18 legacy vocal tests, 9 V3.1 unit/security/concurrency tests, and 6 Phase 4 tests. |
| **Flutter Analyze (`lib test`)** | `flutter analyze lib test --no-pub` | **0 errors** (`116` warnings/infos) | Note: running bare `flutter analyze` at repo root fails with 50 errors inside pre-existing `carevora-ai-service/backups/fer_eval_backup_20261215/*.dart` because `backups/` is not excluded in `analysis_options.yaml`. |
| **Flutter Voice Unit Tests** | `flutter test test\features\assessment\voice_acoustic_analyzer_test.dart --no-pub` | **16/16 Passed** | Includes new Spring Boot proxy Bearer routing and `403` `consent_denied` non-fallback test. |
| **Full Flutter Test Suite** | `flutter test -j 1 --no-pub` | **162 passed, 86 failed** (`7m 54s`) | Parallel default `flutter test` crashed with Dart VM JIT OOM; `-j 1` completed cleanly. All 86 failures are pre-existing non-voice tests (e.g., `ai_behaviour_analysis_test.dart` HTTP 400 under binding, `emotional_wellness_test.dart` stale FER labels, `care_plans_page_test.dart`, `widget_test.dart`). **Zero** failures in voice tests. |
| **Spring Boot Consent Proxy Security** | `gradlew.bat test --tests VoiceConsentProxyIntegrationTest --tests Phase4BSecurityAndConsentIntegrationTest --tests Phase4DFinalSecurityIntegrationTest --no-daemon` | **BUILD SUCCESSFUL (`44s`)** | Verified `401`, `403` IDOR, missing/revoked consent blocking, spoofed header rejection, and `200` proxy forwarding. |
| **Full Spring Boot Suite** | `JAVA_TOOL_OPTIONS='-Djdk.attach.allowAttachSelf=true' gradlew.bat test --rerun-tasks --no-daemon` | **144/145 passed (1 failed)** | Without `-Djdk.attach.allowAttachSelf=true`, 131 tests fail due to Java 17 ByteBuddy Mockito agent attach restriction. The 1 remaining failure (`CognitiveAssessmentRepeatableSessionIntegrationTest.java:170`) is pre-existing and unrelated to Voice AI. |
| **Real Chrome E2E** | Headless Chrome + fake 48 kHz WAV mic + live Spring Boot + live FastAPI | **PASS** | All checks verified in real Chromium (`AudioWorklet`, 16 kHz WAV upload, proxy `200`, `403` revoke, `401` untrusted FastAPI, 0 disk WAVs). |

### Protected Model SHA-256 Hashes (Identical Pre- & Post-Stage 2.1)
- `models/carevora_vocal_model.joblib`: `5DE3753C81F247858B1A4250A20FAF8CB19BF747A8682449AF66D0A22659B5BD`
- `models/carevora_vocal_ravdess_model.joblib`: `5CFCE6932ECEF4D3866FCA4D5BA0A4A5AAEC83F72C6371679B5BB9DE44A4BB79`
- `models/carevora_vocal_sinhala_model.joblib`: `DA77FD7B2A05710B4E668E0D15C48E49E5E046DEDA9188FE3773AEBD2D457CEA`
- `models/carevora_high_risk_model.joblib`: `3FBB37673EFEB61C24A3A0BF896F2B1008EE56BA5C0A7E1D206BFF060B0D383C`
- `models/carevora_trajectory_model.joblib`: `3258CB263CC51C2C5B05538DAF1DCA3042E462C9DED6610EC9A026344CCF56BB`
- `models/carevora_cognitive_model.joblib`: `CD844046D7953594AA3476D71F2F9791E0A1CBC18BCA0B53C42AAD5C3E807236`
- `models/face_detection_yunet_2023mar.onnx`: `8F2383E4DD3CFBB4553EA8718107FC0423210DC964F9F4280604804ED2552FA4`
- `clean_seed_emotion.pth`: `9CA95CD5CDC25BCA58786590BC93A18383419B1EC87B13A3EE162BBE1E9A8573`
- `emotion_model.pth`: `5B320E3A5ABA0390C0D2FF758167297EED1C1C99D4488C4FAC553B295B90012A`
- `emotion_model_checkpoint.pth`: `0A494AD1AF12F834151560E121C9CE62E6D34CC742ABCEA773D05296CB279CB3`
- `emotion_model_synthetic.pth`: `C0B414C97ADCB3915E4C14DA73CB59D388A9E59C68267E2F5A2722F7970A1EF7`
- `emotion_synthetic_calibrator.joblib`: `F4AC4557F9E470930C888BD20AD2DB4B661AE33A03E001F6A7575A253E3C43B6`
- `resnet18_emotion_synthetic.pth`: `E08186942310BF704730C938F802B711E3CCFB43B25F4B27C74E3F377B023D95`
- `models/retrained_candidate/candidate_high_risk_model.joblib`: `9BC103F10AD37FBF5625BE01CEF15BF61A5D308FE0C7F54EAE8A479C13E61121`
- `models/retrained_candidate/candidate_trajectory_model.joblib`: `DCB1775E2862A2DE99802931CC8BEEC43C4489B9B60696B01DA410689DFB7D8B`

---

## 7. Remaining Limitations & Approval Gate

1. **Legacy Remains Active Globally:** `pilot_enabled` is `false` and `DEFAULT_VOICE_PIPELINE` is `"legacy"`.
2. **Quarantined Accuracy/Calibration Trade-off Remains:** Under `Arm 7` (quarantined Sinhala model), active fallback `carevora_vocal_ravdess_model.joblib` has `52.84%` clean accuracy and `ECE = 0.2830` because retraining was out of scope; resolving this requires Phase V3.2 model evaluation/calibration (`Wav2Vec2 + Prosody` / CREMA-D) and consented real elderly Sinhala data collection (`n = 0` currently).
3. **Pre-existing Repo Test Failures Outside Voice AI:** Root `flutter analyze` scans `carevora-ai-service/backups/`, `flutter test` has `86` pre-existing non-voice failures, and Spring Boot has `1` pre-existing `CognitiveAssessmentRepeatableSessionIntegrationTest` failure under `-Djdk.attach.allowAttachSelf=true`.
