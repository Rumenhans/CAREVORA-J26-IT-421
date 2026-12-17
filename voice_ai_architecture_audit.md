# CAREVORA — Voice Emotion Recognition System Architecture Audit (Phase V1)

> **Audit Mode**: Evaluation-only technical audit. No production files, model weights, API schemas, or Flutter capture services were modified, retrained, or replaced.

## 1. Executive Verdict

The CAREVORA Voice Emotion Recognition production system is **not** a single trained machine learning model and **not** purely rule-based signal processing. It is a **four-path hybrid architecture** spanning:
1. A **Browser Web Audio capture layer** (plus an unimplemented stub on non-web targets) with **client-side pure-Dart DSP streaming inference**.
2. A **FastAPI backend inference router** (`audio_analyzer.py`) that switches dynamically across:
   - **Path A (Real Recorded Audio WAV/PCM)**: A **5-class soft-voting ML ensemble** (`carevora_vocal_sinhala_model.joblib`, preferred first) — or 6-class Calibrated RBF-SVM (`carevora_vocal_ravdess_model.joblib`) if the Sinhala model were absent — wrapped inside **rule-based DSP VAD/SNR/laughter gates**, an optional **14-dim MFCC speaker verification gate**, and an optional **rule-based bilingual Sinhala/Singlish/English keyword transcript soft-fusion layer**.
   - **Path B (`acoustic_features` JSON only)**: Pure **rule-based DSP prosody classification** (`classify_from_acoustic_features`).
   - **Path C (Legacy 30-dim PCA or explicit text cues)**: A **legacy Logistic Regression model** (`carevora_vocal_model.joblib`) or keyword lookup.
   - **Path D (Empty/unusable signal)**: Explicit `insufficient_audio` refusal without score fabrication.

---

## 2. Production Component Inventory

| Layer | File | Role | Inference Paradigm |
| :--- | :--- | :--- | :--- |
| Flutter Mic Capture (Web) | `lib/core/services/live_voice_capture_web.dart` | Captures live microphone audio (`AudioContext`, `ScriptProcessorNode`), emits live DSP frames every ~50–60 ms, exports rolling 16 kHz mono PCM16 WAV (up to 45 s) | Web Audio API + DSP |
| Flutter Mic Capture (Non-Web) | `lib/core/services/live_voice_capture_stub.dart` | Returned on Android, iOS, Windows, macOS (`StubLiveVoiceCaptureService`) | **Unimplemented stub** (`isRecording = false`) |
| Flutter Local Acoustic DSP | `lib/features/assessment/application/voice_acoustic_analyzer.dart` | Extracts time/spectral/F0 summary (`extractFrameFeatures`, `VoiceAcousticWindowAnalyzer`) and runs rule-based classifier (`classifyFeatures`) for live UI ticks and offline fallback | Pure rule-based DSP |
| Flutter API Client | `lib/features/assessment/application/vocal_emotion_ai_service.dart` | Calls backend `/api/ml/analyze-audio`, `/api/ml/enroll-voice`, `/api/ml/analyze-audio-json` (6 s WAV timeout, 30 s cooldown after backend failure), falls back to client `VoiceAcousticAnalyzer` | HTTP client + DSP/text fallback |
| FastAPI Gateway | `carevora-ai-service/main.py` | Exposes `POST /api/ml/enroll-voice` (L415–427), `POST /api/ml/analyze-audio` (L430–464), `POST /api/ml/analyze-audio-json` (L492–548), protected by `internal_service_api_key_guard` | REST API + consent/key middleware |
| Acoustic Feature Extractor | `carevora-ai-service/vocal_feature_extractor.py` | Computes 177-dim vector (MFCC statistics, $\Delta$, $\Delta^2$, log-Mel bands, spectral contrast, F0/prosody scalars) and 14-dim speaker voiceprint (`verify_speaker_against_profile`) | NumPy / SciPy DSP |
| Core Inference Engine | `carevora-ai-service/audio_analyzer.py` | Orchestrates Path A–D, loads all 3 `.joblib` models, executes DSP VAD/laughter gates, speaker lock, ML `predict_proba`, and transcript soft-fusion | Hybrid ML + DSP + Rule-based |
| Legacy 30-PCA Model | `carevora-ai-service/models/carevora_vocal_model.joblib` | `Pipeline(StandardScaler, LogisticRegression)` on synthetic 30-dim PCA clusters (`ANG, DIS, FEA, HAP, NEU, SAD`) | Linear ML (Path C only) |
| Secondary 6-Class Model | `carevora-ai-service/models/carevora_vocal_ravdess_model.joblib` | `Pipeline(StandardScaler, CalibratedClassifierCV(SVC RBF))` on 177 features (`ANG, DIS, FEA, HAP, NEU, SAD`) | Kernel SVM (Path A fallback only) |
| Primary 5-Class Model | `carevora-ai-service/models/carevora_vocal_sinhala_model.joblib` | `VotingClassifier` (`svm` w=2.5 + `mlp` w=1.4 + `hgb` w=1.5) on 177 features (`ANG, FEA, HAP, NEU, SAD`) | **Primary active Path A ML** |

---

## 3. End-to-End Runtime Data & Decision Flow

### 3.1 Live Recording & Session Lifecycle (`emotional_wellness_page.dart`)
1. **Optional Elder Voice Enrollment (`_enrollVoice` -> L2268)**: Captures ~3 s of clear speech (`voiced_duration_sec >= 0.45`, `usable_audio == True`), calls `POST /api/ml/enroll-voice` -> `enroll_speaker_voice()`, and stores a 14-dim L2-normalized weighted liftered MFCC baseline (`0.5 * (p25 + p75)` across `c2..c15`), `f0_median_hz`, and `rms_mean`.
2. **Real-Time Recording Stream (`WebLiveVoiceCaptureService.start`)**:
   - Requests `getUserMedia` with `echoCancellation: true`, `noiseSuppression: true`, `autoGainControl: false` (falling back to `{audio: true}` on constraint failure).
   - Creates `AnalyserNode` (`fftSize = 2048`, `smoothingTimeConstant = 0.25`) + `ScriptProcessorNode` (buffer 2048). Note: Chrome/Edge capture runs at the device `AudioContext.sampleRate` (typically 48 kHz) and downsamples to `_targetWavSampleRate = 16000` via **block box-averaging** (`sum / (endIdx - startIdx)` in `live_voice_capture_web.dart:192-200`) with **no anti-aliasing low-pass filter**.
   - Every timer tick emits a `VoiceAcousticFrame` computed by `VoiceAcousticAnalyzer.classifyFeatures` with **3-vote label hysteresis**.
   - During recording (`L2508`), `emotional_wellness_page.dart` periodically sends buffered recent WAV audio to `VocalEmotionAiService.analyzeRecordedAudio` and accumulates reliable results in `_voiceSessionAggregator`.
3. **Final Stop Analysis (`_stopRecordingSession` -> L2621–2668)**:
   - Exports `exportRecordedWavBytes()` (rolling PCM16 WAV up to 45 s) and `getSessionAcousticFeatures()`.
   - Calls `POST /api/ml/analyze-audio` (`multipart/form-data` with WAV, optional `speaker_profile` JSON, optional `spoken_text` from `speech_to_text`).

### 3.2 Backend Priority & Decision Routing (`audio_analyzer.py`)

```text
Incoming Request -> analyze_vocal_affect(audio_bytes, acoustic_features, simulated_cues, features, speaker_profile, spoken_text)
│
├── [Path A] len(audio_bytes) > 64:
│     1. _decode_audio_bytes() -> float64 [-1, 1], sr
│     2. extract_acoustic_summary_from_waveform() -> 24 summary DSP metrics + usable_audio flag
│     3. classify_from_acoustic_features() -> DSP baseline (sets is_laughing_pattern)
│     4. Speaker Lock (if speaker_profile != None & usable_audio):
│          - verify_speaker_against_profile() -> cosine sim >= 0.62, RMS ratio >= 0.20 (if base_rms>=0.02), F0 shift <= 10.5 semitones
│          - On fail: returns BACKGROUND_VOICE (ignored) immediately
│     5. Model Priority: active_speech_model_data = sinhala_data (if loaded) ELSE ravdess_data
│     6. ML Eligibility Gate (`can_run_speech_ml`):
│          - usable_audio == True
│          - (zcr_std >= 0.008 OR spectral_flatness_mean >= 0.004)
│          - NOT cls_res["is_laughing_pattern"]   <-- CRITICAL: Laughter heuristic overrides ML!
│     7. If speech_res extracted & passes gate:
│          - active_speech_model_data["model"].predict_proba(177-dim vector)
│          - Ambient Gate (`low_evidence_ambient`): rejects if (top_prob<0.42 & (snr<5.0|bursts<1|margin<0.08)) OR snr<4.5 OR rms<0.0085
│        Else (falls back to cls_res pure rule-based DSP: HAP/SAD/FEA/NEU/INSUFFICIENT)
│     8. Bilingual Transcript Soft Fusion (if spoken_text yields keyword stem matches with negation handling):
│          - Blends ML acoustic probs with lexicon prior (alpha = 0.58 if >=2 stem hits else 0.48)
│
├── [Path B] Else if acoustic_features dict supplied:
│     - Rejects if speaker_profile != None ("speaker_verification_unavailable")
│     - Runs pure rule-based classify_from_acoustic_features() (ANG is unreachable)
│
├── [Path C] Else if len(features) == 30 OR simulated_cues present:
│     - 30-PCA LogisticRegression (carevora_vocal_model.joblib) OR keyword/numeric cue heuristics
│
└── [Path D] Else:
      - Returns status="insufficient_audio", acoustic_profile="INSUFFICIENT"
```

---

## 4. Architectural Findings & Latent Bugs Discovered

1. **Telemetry Flag Aliasing (`audio_analyzer.py:906-907, 1225-1226` & `vocal_emotion_ai_service.dart:364`)**:
   - Whenever the active `carevora_vocal_sinhala_model.joblib` runs, `audio_analyzer.py` sets **both** `used_sinhala_hybrid_model = True` **and** `used_ravdess_model = True` (`L906-907`).
   - Meanwhile, Flutter (`vocal_emotion_ai_service.dart:364`) checks only `used_ravdess_model == true || used_synthetic_pca_model == true` to determine `isModelInference`. Thus `used_ravdess_model` is overloaded as a generic real-audio ML flag rather than identifying which model ran.
2. **Laughter Rule Override Hurts Live ML Accuracy & Calibration**:
   - `can_run_speech_ml` (`L849`) blocks ML inference whenever `classify_from_acoustic_features` flags `is_laughing_pattern == True`, substituting rule-based `HAP` with high confidence (~`0.98`). On 176 held-out RAVDESS test clips, this misfired on **11 clips**, all 11 receiving ~`0.977` confidence and **0% (`0/11`)** accuracy, pulling accepted live accuracy from **63.07%** (Model 3 raw) down to **54.29%** (`audio_analyzer.py` live).
3. **Aggressive `usable_audio` & `low_evidence_ambient` Gates Reject Clean Soft Speech**:
   - Requiring `rms_mean >= 0.0085` (unnormalized raw RMS before gain scaling!) alongside `snr >= 4.5` rejected **36 / 176 (20.5%)** clean studio RAVDESS test clips inside `analyze_vocal_affect` (RAVDESS `NEU` mean RMS is `0.0072`) and **158 / 176 (89.8%)** clips under quiet far-field mic attenuation.
4. **`scikit-learn` Serialization & Extractor Drift on Model 2**:
   - Loading `carevora_vocal_ravdess_model.joblib` emits `InconsistentVersionWarning: Trying to unpickle estimator StandardScaler/SVC/_SigmoidCalibration/CalibratedClassifierCV/Pipeline from version 1.9.1 when using version 1.6.1`, and `vocal_feature_extractor.py` was subsequently modified in commits `7d99f90`/`b795b0e` without retraining Model 2. Consequently, Model 2 drops from its logged historical `53.85%` to **47.12%** reproducible test accuracy.
5. **Non-Web Platform Gap & Anti-Aliasing Omission**:
   - Non-web builds (Android/iOS/Windows desktop) compile `StubLiveVoiceCaptureService`, meaning live voice capture works **only** on Flutter Web (`chrome`/Edge). On Web, `ScriptProcessorNode` is deprecated by Web Audio standards and box-averages multi-rate frames down to 16 kHz without low-pass filtering, introducing high-frequency aliasing into spectral contrast / MFCC bands.
6. **Preprocessing & Output Discrepancy Across DSP vs ML Paths**:
   - Path A's 177-dim extractor applies `norm_gain = clip(0.08 / raw_active_rms, 0.15, 25.0)` and `0.97` pre-emphasis over 40 Mel filters + 20 MFCCs (`vocal_feature_extractor.py`), whereas Path A's DSP gate (`extract_acoustic_summary_from_waveform`), Path B, and Dart (`VoiceAcousticAnalyzer`) compute **unnormalized raw RMS** and lack MFCCs altogether, with Path B structurally unable to emit `ANG` (`13.99%` accepted-only accuracy on RAVDESS test).
