# CAREVORA — Voice Emotion Recognition Research Gaps & Prioritized Roadmap (Phase V2+)

> **Compliance Notice**: Do **NOT** claim clinical reliability, diagnostic accuracy, real elderly accuracy, or IEEE publication readiness based on current evidence. Future improvements below must be executed under explicit ethical/institutional approval where real participant data are involved.

---

## 1. Critical Research & Engineering Gaps Identified in Phase V1

| Priority | Gap / Defect | Verified Audit Evidence | Research & Operational Impact |
| :---: | :--- | :--- | :--- |
| **P0** | **No Real Multi-Speaker Sinhala or Consented Elderly Corpus** | `sinhala_emotional` has **1 speaker (`SIN_01`)** split at clip level (`100%` overlap -> fake `100%` acc); `sinhala_multispeaker` is **100% Microsoft Edge Neural TTS** (`2` voices) with hard-coded SSML & DSP emotion rules (`SAD = 0.72x` vol, `FEA = 6.5 Hz` AM); `data/vocal` has **0 raw CREMA-D WAVs** (30-PCA Gaussian CSVs). | Reported `93.18%` Sinhala performance is **unpublishable** in peer-reviewed IEEE venues and unvalidated on real Sinhala or elderly speakers. |
| **P0** | **Laughter Rule Overriding Trained ML (`can_run_speech_ml`)** | On RAVDESS `Actors 21–24` (`n=176`), `is_laughing_pattern` overrode Model 3 on `11` clean speech clips, giving `0.9771` mean confidence and **`0.00%` (`0/11`) accuracy**, dropping live accuracy `63.07% -> 54.29%` and tripling ECE `0.0740 -> 0.1781`. | Destroys top-end calibration and injects false high-confidence `Happy` predictions during normal expressive speech. |
| **P1** | **Unnormalized RMS Gate Blocking Quiet / Far-Field Speech** | `audio_analyzer.py` gates on raw `rms_mean >= 0.0085` *before* gain-normalized `vocal_feature_extractor.py` runs, rejecting **`20.45%` (`36/176`)** of clean studio RAVDESS (`NEU` mean RMS `0.0072`) and **`89.8%` (`158/176`)** of quiet `0.16x` far-field speech. | Soft-spoken elderly residents are silently dropped (`insufficient_audio`), particularly hurting `NEU` and `SAD` recall. |
| **P1** | **Client Live DSP (`Path B` / Dart) Collapse to `SAD`** | Rule-based `classify_from_acoustic_features` achieved only **`13.99%` accuracy (`7.23%` Macro-F1)** on RAVDESS `Actors 21–24`, predicting `SAD` on `73.4%` (`105/143`) of accepted clips and unable to emit `ANG`. | Live on-screen interim emotion labels during recording (`WebLiveVoiceCaptureService`) and offline/JSON fallback give systematically misleading `Sad` readings. |
| **P1** | **Weak Real-Speech `SAD` & `HAP` Precision / Fragility to Aging & Noise** | On unseen speakers (`Actors 21–24`), Model 3 `SAD` recall is **`34.38%`** (`F1=41.51%`); under `10 dB` noise it collapses to **`9.38%`**; under presbyphonia pitch/tremor simulation, overall Acc drops `-8.53 pp` (`63.64% -> 55.11%`). | Low-arousal sadness/apathy—a core indicator in elderly loneliness monitoring—is missed over 65%–90% of the time in realistic conditions. |
| **P2** | **Model 2 Versioning / Extractor Drift** | `carevora_vocal_ravdess_model.joblib` was saved with `sklearn 1.9.1`, warns on load under runtime `1.6.1`, and dropped `53.85% -> 47.12%` after `vocal_feature_extractor.py` updates. | Fallback 6-class model is stale and uncalibrated (`ECE = 0.3426`). |
| **P2** | **Telemetry Flag Aliasing & Missing Native Mic Capture** | `audio_analyzer.py` sets `used_ravdess_model=True` even when `used_sinhala_hybrid_model=True`; `vocal_emotion_ai_service.dart` checks only `used_ravdess_model`; `live_voice_capture_web.dart` box-averages without anti-aliasing; native mobile/desktop uses `StubLiveVoiceCaptureService`. | Frontend cannot distinguish Sinhala Hybrid vs RAVDESS fallback, Web resampling aliases >8 kHz energy, and mobile/desktop tablets cannot record audio. |

---

## 2. Recommended Next Research Phase: **Phase V2 — Real Multi-Speaker & Consented Elderly Data Foundation + Pipeline Stabilization**

Rather than tuning hyperparameters on leaked synthetic/single-speaker corpora, **Phase V2** should follow two strictly separated tracks:

### Track A — Immediate Engineering & Leakage-Controlled Baseline Fixes (Offline Research Only, Pre-Deployment)
1. **Fix Evaluation Protocol First**:
   - Retire `data/vocal/` (30-PCA) and remove random clip splitting on single-speaker `jithara` from any headline accuracy claims (keep `jithara` strictly in train or leave-one-corpus-out evaluation; never in speaker-independent test metrics).
   - Explicitly segregate `sinhala_multispeaker` as a *synthetic TTS ablation check* only—never mix TTS metrics with real human test accuracy.
   - Add real multi-speaker public benchmarks (e.g., full **CREMA-D** `91` diverse speakers spanning ages 20–74, plus IEMOCAP/MSP-Podcast or real multi-speaker South Asian emotional speech corpora) with strict **speaker-disjoint train / val / locked-test** partitions (`70% / 15% / 15%` by speaker ID).
2. **Decouple Gain-Invariant VAD & Remove Destructive Laughter Override**:
   - Replace raw `rms_mean >= 0.0085` rejection with SNR + speech periodicity / spectral-flux VAD (calibrated after gentle noise-adaptive gain bounds), preventing the `20.5%` studio `NEU` and `89.8%` quiet-speech dropoff.
   - Replace the hard binary `is_laughing_pattern` ML-bypass rule (or restrict it strictly to non-speech rhythmic unvoiced/voiced laughter signatures verified not to trigger on read speech) so ECE returns below `<= 0.08`.
3. **Explore Self-Supervised Speech Foundation Embeddings (`Wav2Vec2-XLSR` / `HuBERT` / `WavLM`)**:
   - Benchmark pretrained multilingual speech encoders (plus prosodic F0/energy stats) against the current 177-dim handcrafted MFCC+SVM/HGB ensemble on CREMA-D (specifically stratifying **older-adult speakers >= 55 yrs** inside CREMA-D where metadata allows!) and held-out RAVDESS `Actors 21–24`.
4. **Upgrade Capture & Preprocessing Fidelity**:
   - Replace deprecated `ScriptProcessorNode` box-averaging in `live_voice_capture_web.dart` with an `AudioWorkletNode` + proper polyphase / windowed-sinc anti-aliasing resampler to `16 kHz`, and fix `used_sinhala_hybrid_model` telemetry propagation cleanly (behind a research flag until validated).

### Track B — Ethically Approved Real Sinhala & Elderly Human Validation Protocol (Required Before Publication or Clinical Pilot)
1. **ERC / IRB Ethics Approval & Informed Consent**:
   - Obtain institutional ethics clearance for **anonymous/pseudonymous real Sinhala speaker & consenting elderly care-home participant audio collection** (`>= 20–30` real Sinhala speakers across age brackets, plus elder participants with caregiver/clinician witness consent).
2. **In-RAM / Minimal-Retention Privacy Safeguard**:
   - Extract anonymized acoustic embeddings/features on-device or in RAM where possible; store consented audio encrypted with separate pseudonymous IDs and immediate deletion workflow upon consent withdrawal.
3. **Independent Annotation & Non-Diagnostic Ground Truth**:
   - Double-annotate natural/semi-natural elderly speech segments for **visible/audible vocal affect expression** (including an *ambiguous/uncertain* option and *unusable/noise* class) with inter-annotator agreement (`Cohen's kappa` / `Krippendorff's alpha`) alongside standardized wellness/isolation scales (`UCLA-3`, `GDS-15`)—never framing acoustic affect scores as psychiatric diagnoses.
4. **Speaker-Disjoint Cross-Validation & Acoustic Stress Reporting**:
   - Evaluate final candidates strictly per participant (`participant-level clustered bootstrap CIs`, `UAR`, `Macro-F1`, per-class `SAD/FEA/NEU/HAP/ANG` F1, `ECE`, `Brier`, and noise/distance stratified metrics) before any controlled live pilot.
