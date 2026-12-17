# CAREVORA — Elderly Care Voice Readiness Assessment Report (Phase V1)

> **Epistemic Boundary**: Zero real elderly human voice recordings with verified emotion labels exist anywhere in CAREVORA (`0` elderly speakers evaluated). Accordingly, **no elderly-specific emotion recognition accuracy is claimed**. This report evaluates architectural readiness, acoustic risk factors, and controlled **synthetic perturbation stress tests** applied to real young-adult held-out speakers (`RAVDESS Actors 21–24`, `n=176`, resampled to 16 kHz) solely to quantify failure modes under elder-like and environmental degradations.

---

## 1. Readiness Verdict: **Not Ready for Unsupervised Elderly Pilot / Clinical Deployment**

While CAREVORA implements thoughtful safety controls (consent header guard, explicit `insufficient_audio` refusal on silence, optional 14-dim MFCC elder speaker enrollment gate, and negative-aware transcript stems), the underlying audio pipeline exhibits high fragility under soft speech, room distance, presbyphonia pitch/tremor shifts, background noise, and real Sinhala dialect variation.

---

## 2. Controlled Stress-Test Evidence (RAVDESS `Actors 21–24`, 16 kHz, `n=176`)

The active production classifier (`carevora_vocal_sinhala_model.joblib`, Model 3) and the production DSP usability gate (`audio_analyzer.extract_acoustic_summary_from_waveform`) were evaluated on held-out speakers under five conditions:

| Acoustic Condition | ML Accuracy | ML UAR | ML Macro-F1 | Weighted F1 | 10-Bin ECE | Brier | DSP `usable_audio` Rejection Rate | Key Failure Mode Observed |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :--- |
| **Clean Baseline (16 kHz)** | `63.64%` | `62.29%` | `60.67%` | `62.02%` | `0.0719` | `0.5118` | `30 / 176` (`17.0%`) | `SAD` recall `31.25%` (`F1=0.4000`), `HAP` recall `43.75%` (`F1=0.4828`) |
| **Presbyphonia Sim (`0.88x` pitch/rate + `5.2 Hz` tremor)** | **`55.11%`** *(`-8.53 pp`)* | `55.00%` | **`53.97%`** | `54.84%` | `0.1160` | `0.5789` | `30 / 176` (`17.0%`) | `NEU` drops `77.1% -> 56.3%` (`12 NEU -> SAD`), `SAD` F1 collapses to **`30.77%`** (`P=30.30%, R=31.25%`), `HAP` F1 `40.68%` |
| **Far-Field / Quiet Mic (`0.16x` amp + ambient floor)** | **`35.80%`** *(`-27.84 pp`)* | `38.75%` | **`31.61%`** | `29.62%` | **`0.2749`** | `0.8699` | **`158 / 176` (`89.8%`)** | **Catastrophic gate failure**: `89.8%` of valid speech rejected by `usable_audio`; ML collapses (`HAP` recall **`0.0%`**, `NEU` recall **`6.25%`**, `FEA` precision **`29.27%`**) |
| **Room Noise (`10 dB` SNR broadband)** | **`56.25%`** *(`-7.39 pp`)* | `52.29%` | **`47.94%`** | `49.87%` | `0.1376` | `0.6088` | **`66 / 176` (`37.5%`)** | `SAD` recall collapses to **`9.38%`** (`F1=15.38%`), `HAP` recall **`18.75%`**; background floor causes predictions to pile into `NEU` (`19 SAD -> NEU`, `12 FEA -> NEU`, `8 HAP -> NEU`) |
| **WebRTC Bandpass (`200–3600 Hz`)** | `61.93%` *(`-1.71 pp`)* | `61.46%` | `60.56%` | `61.74%` | `0.0892` | `0.5585` | `31 / 176` (`17.6%`) | Moderate stability overall, but `SAD` recall falls to **`28.12%`** (`F1=36.73%`) and `ANG` recall drops `87.5% -> 62.5%` |

*(Note: Perturbations approximate acoustic phenomena on acted young-adult English speech and must NOT be cited as real elderly accuracy.)*

---

## 3. Elderly Care Risk & Factor Assessment

### 3.1 Age-Related Vocal Fold Physiology (Presbyphonia)
- Older adults frequently exhibit bowed vocal folds, glottal chink/breathiness, lower harmonic-to-noise ratio (HNR), increased jitter/shimmer, vocal tremor (`4–7 Hz`), and shifted fundamental frequency (lowered in elderly females; sometimes raised or unstable in elderly males).
- **Risk in CAREVORA**: Because `train_sinhala_hybrid_model.py` and `generate_sinhala_multispeaker_dataset.py` synthesize `FEA` using `4.9–6.5 Hz` sinusoidal AM tremor (`0.15` depth on `sinhala_multispeaker`), benign physiological vocal tremor or slower bowed phonation in an older adult risks **systematic false positives toward `FEA` (Anxiety) or `SAD`**, as seen in the presbyphonia stress test where `12/48 NEU` shifted to `SAD` and `5 ANG + 9 HAP` shifted to `FEA`.

### 3.2 Speech Rate, Pauses & Vocal Energy
- Older speakers—especially residents fatigued, frail, or cognitively slower—speak with slower articulation rates and longer inter-word pauses.
- **Risk in CAREVORA**:
  1. The DSP summary gate (`audio_analyzer.py:413-424`) rejects utterances with `voiced_duration < 0.45 s` or `strong_pitched_dur < 0.20 s`, while `classify_from_acoustic_features` scores long pause ratios + soft RMS heavily as `SAD` (`73.4%` collapse on RAVDESS!).
  2. When soft-spoken seniors fall below `rms_mean = 0.0085` (which happened even on clean RAVDESS `NEU` speech at `0.0072` and on `89.8%` of far-field `0.16x` clips), **the system completely refuses inference**, starving monitoring sessions of valid observations.

### 3.3 Pitch Tracking & Speaker Lock Fragility
- Both `audio_analyzer.py` (`L340`) and `vocal_feature_extractor.py` (`L354`) restrict F0 search to **`75–420 Hz`** with harmonicity gating (`>= 0.30 / 0.42`). Breathier/creakier elderly phonation (`< 75 Hz` vocal fry or low HNR) drops pitched-frame counts cleanly to zero.
- Furthermore, speaker verification (`verify_speaker_against_profile`) checks cosine similarity on MFCC `c2..c15` plus loudness ratio `cur_rms < base_rms * 0.20` (`if base_rms >= 0.020`) and pitch drift `> 10.5` semitones. If an elder moves slightly farther from a laptop/tablet mic than during enrollment (`cur_rms < 0.20 * base_rms`), **valid resident speech gets misclassified as `BACKGROUND_VOICE` and silently ignored**.

### 3.4 Background Noise, Microphone Distance & Browser Capture Stack
- Shared care-home lounges introduce TV audio, fan/AC hum, caregiver speech, and reverberation (`> 0.5–1.0 m` mic distance). Under just `10 dB` broadband noise, `37.5%` of speech was rejected and `SAD` recall fell to `9.38%` (`F1 = 15.38%`).
- On Flutter Web (`live_voice_capture_web.dart`), `getUserMedia` requests browser WebRTC `echoCancellation: true, noiseSuppression: true, autoGainControl: false` and downsamples via deprecated `ScriptProcessorNode` box-averaging without an anti-aliasing filter. If an older adult sits `> 1 m` from the screen with `autoGainControl: false`, quiet speech suffers quantization & DSP-gate rejection. Meanwhile, **Android/iOS/Windows native tablets have zero microphone capture (`StubLiveVoiceCaptureService`)**.

### 3.5 Sinhala vs. English Language, Dialect & Hearing/Speech Variability
- Real elderly Sinhala residents speak diverse regional dialects, mixed Sinhala-English ("Singlish") phrases, colloquial filler particles, dentures/dysarthria, and hearing-loss-induced loudness/articulation shifts.
- Currently, **zero** real spontaneous elderly Sinhala recordings exist in CAREVORA (`sinhala_emotional` = `1` speaker; `sinhala_multispeaker` = `2` Edge TTS synthetic voices), and English-to-Sinhala zero-shot transfer fails completely (`21.67%–25.85%` accuracy).
- Additionally, transcript soft-fusion (`_extract_transcript_emotion_prior`) matches a fixed bag of keyword stems with single-token negation (`නෑ, නැත, නෙවෙයි, not, no`), which is vulnerable to Sinhala STT transcription errors, sarcastic/idiomatic phrasing, and mixed-clause negations.
