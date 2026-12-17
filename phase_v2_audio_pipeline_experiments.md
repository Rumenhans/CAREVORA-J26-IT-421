# CAREVORA — Phase V2 Audio Pipeline Experiments Report (Workstream 1)

> **Isolation Compliance**: All Workstream 1 code resides in `carevora-ai-service/experimental_voice_pipeline/` (`audio_quality_gates.py`, `resampling_ablation.py`, `worklet_resampler_spec.js`). Production `audio_analyzer.py`, `main.py`, `vocal_feature_extractor.py`, `models/`, and Flutter capture files remain untouched and hash-verified.

---

## 1. Root Causes Diagnosed Before Ablation

1. **Connected-Speech Laughter Misfires (`audio_analyzer.py:509–520, 849`)**:
   - Normal multi-syllable speech utterances in RAVDESS (`"Kids are talking by the door"` -> `5–7` bursts at `3.34–4.46` bursts/sec, `101–165 ms` bursts, `0.50–0.68` pause ratio) match `is_rhythmic_laughter` (`burst_count >= 5`, `burst_dur_ms <= 170`, `pause_ratio >= 0.36`), triggering **`17 / 176` (`9.66%`)** overrides on clean speech (and `21 / 176` under WebRTC bandpass). Because `can_run_speech_ml` blocks ML execution when `is_laughing_pattern == True`, **`15 / 17`** clean overrides misclassified `ANG/FEA/NEU/SAD` clips as high-confidence `HAP`.
2. **Hardcoded Frame & Clip RMS Floors (`audio_analyzer.py:286, 421, 913`)**:
   - Production enforces an unnormalized frame floor `active_rms_thresh = max(0.0045, est_floor * 2.2)` AND a clip floor `rms_mean >= 0.0085`. Clear quiet speech (`rms_mean = 0.003–0.008`, `snr_ratio = 6–10×`) drops below VAD/ambient thresholds, rejecting **`19.32%`** (`34/176` in 16 kHz polyphase replica; `20.45%` on raw 48 kHz WAV) of clean studio clips and **`90.34%`** of `0.16×` far-field speech.
3. **Python Falsy Bug on `0.0` Spectral Flatness (`audio_analyzer.py:464`)**:
   - `float(feats.get("spectral_flatness_mean", 1.0) or 1.0)` coerces an exact `0.0` rounded flatness on clean harmonic waveforms into `1.0` (broadband noise). Our experimental `Q1/Q2` gates fix this via explicit `is None` checks (`0.0 or 1.0` bug documented; production untouched).
4. **ScriptProcessor Box-Averaging Aliasing (`live_voice_capture_web.dart:192–200`)**:
   - Naive multi-sample averaging from `48 kHz` to `16 kHz` without an anti-aliasing low-pass filter leaves out-of-band energy (`> 8 kHz`) only **`6.09 dB`** suppressed (`SFDR`).

---

## 2. Pipeline Configurations & Negative Safety Verification

All ablations hold frozen **Model 3 (`carevora_vocal_sinhala_model.joblib`)** weights constant across `RAVDESS Actors 21–24` (`n = 176`, 16 kHz polyphase baseline):

- **`P0_Prod_Replica`** (`Q0_prod_raw_rms` + `L0_prod_override` + `low_evidence_ambient`)
- **`P1_Fix_Laugh_Keep_RMS`** (`Q0_prod_raw_rms` + `L2_ml_priority_no_bypass` + `low_evidence_ambient`)
- **`P2_Adaptive_VAD_SNR_NoBypass`** (`Q1_vad_snr_adaptive`: noise-floor `max(0.0005, 2.1 * est_floor)`, `snr >= 3.2`, `voiced_dur >= 0.40s`, harmonicity/flatness/hum guards + `L2_ml_priority_no_bypass` — never overrides connected vocal-tract speech)
- **`P3_Adaptive_SoftNorm_StrictLaugh`** (`Q2_vad_snr_soft_norm`: `Q1` admission + `18×`-capped gain conditioning & confidence damping `p^0.85` when `rms < 0.014` + `L1_strict_staccato` tightened laughter rule)

### Safety Gate Verification (`n = 5` each for non-speech; `n = 1` synthetic rhythmic laugh)

| Test Input | `P0` (`Q0+L0`) | `P3` (`Q1+L1`) | `P2` (`Q2+L2`) | Outcome |
| :--- | :---: | :---: | :---: | :--- |
| Digital Silence (`0.0`) | `0 / 5` accepted | `0 / 5` accepted | `0 / 5` accepted | **100% rejected** |
| Broadband White Noise (`RMS=0.02`) | `0 / 5` accepted | `0 / 5` accepted | `0 / 5` accepted | **100% rejected** |
| Stationary 60 Hz Hum (`RMS=0.04`) | `0 / 5` accepted | `0 / 5` accepted | `0 / 5` accepted | **100% rejected** |
| Short Micro-Click (`0.15 s` voiced) | `0 / 5` accepted | `0 / 5` accepted | `0 / 5` accepted | **100% rejected** |
| Synthetic Staccato Laughter (`test_02` pattern) | `1 / 1` (`HAP`) | `1 / 1` (`FEA` via ML) | `1 / 1` (`HAP` via narrowband fallback) | **`L2` preserves `HAP` without hurting connected speech** |

---

## 3. Multi-Condition Ablation Results (`RAVDESS Actors 21–24`, `n = 176`)

| Condition | Config | Rej Rate (`Acc / Tot`) | Laugh Overrides | **All-Submitted Acc [95% Spk CI]** | All-Sub UAR | All-Sub Macro-F1 | Accepted-Only Acc | Accepted Macro-F1 | 10-Bin ECE | Brier |
| :--- | :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **Clean** | `P0_Prod_Replica` | `19.32%` (`142/176`) | `17` | `43.18%` `[39.8, 46.6]` | `44.79%` | `46.97%` | `53.52%` | `52.83%` | `0.1838` | `0.6905` |
| | `P1_Fix_Laugh_Keep_RMS` | `19.32%` (`142/176`) | `0` | `50.00%` `[43.8, 55.1]` | `51.88%` | `54.51%` | `61.97%` | `60.78%` | `0.0903` | `0.5378` |
| | **`P2_Adaptive_VAD_SNR`** | **`0.00%`** (`176/176`) | **`0`** | **`63.07%`** `[48.3, 75.0]` | **`62.08%`** | **`61.36%`** | **`63.07%`** | **`61.36%`** | `0.0707` | **`0.5077`** |
| | `P3_Adaptive_SoftNorm` | `0.00%` (`176/176`) | `0` | `60.80%` `[44.9, 73.9]` | `60.21%` | `59.29%` | `60.80%` | `59.29%` | **`0.0593`** | `0.5138` |
| **Presbyphonia** (`0.88x + 5.2 Hz`) | `P0_Prod_Replica` | `19.89%` (`141/176`) | `11` | `40.91%` `[39.2, 42.6]` | `42.92%` | `45.21%` | `51.06%` | `50.43%` | `0.1724` | `0.6691` |
| | **`P2_Adaptive_VAD_SNR`** | **`0.00%`** (`176/176`) | **`0`** | **`52.84%`** `[44.3, 61.4]` | **`53.54%`** | **`53.21%`** | `52.84%` | **`53.21%`** | `0.1321` | `0.6105` |
| **Far-Field Quiet** (`0.16x + noise`) | `P0_Prod_Replica` | `90.34%` (`17/176`) | `3` | `7.39%` `[4.6, 10.2]` | `8.13%` | `12.59%` | `76.47%` | `33.60%` | `0.3671` | `0.3827` |
| | **`P2_Adaptive_VAD_SNR`** | **`66.48%`** (`59/176`) | **`0`** | **`21.59%`** `[15.9, 27.3]` | **`23.75%`** | **`27.03%`** | `64.41%` | **`34.33%`** | **`0.0808`** | `0.4807` |
| | `P3_Adaptive_SoftNorm` | `66.48%` (`59/176`) | `0` | `21.02%` `[14.8, 27.3]` | `23.13%` | `26.42%` | `62.71%` | `33.58%` | `0.1646` | `0.4701` |
| **Room Noise** (`10 dB SNR`) | `P0_Prod_Replica` | `39.20%` (`107/176`) | `16` | `30.68%` `[27.3, 34.1]` | `32.08%` | `35.78%` | `50.47%` | `45.65%` | `0.2240` | `0.7188` |
| | **`P2_Adaptive_VAD_SNR`** | **`0.00%`** (`176/176`) | **`0`** | **`56.25%`** `[46.0, 63.6]` | **`52.29%`** | **`47.84%`** | **`56.25%`** | `47.84%` | `0.1447` | `0.5894` |
| **WebRTC Bandpass** (`200–3600 Hz`) | `P0_Prod_Replica` | `20.45%` (`140/176`) | `21` | `38.07%` `[26.7, 47.7]` | `40.00%` | `41.68%` | `47.86%` | `48.27%` | `0.2399` | `0.7395` |
| | **`P2_Adaptive_VAD_SNR`** | **`0.00%`** (`176/176`) | **`0`** | **`55.11%`** `[33.0, 77.3]` | **`54.79%`** | **`55.34%`** | **`55.11%`** | **`55.34%`** | `0.1153` | **`0.5991`** |

### Key Ablation Insights
- Eliminating the connected-speech laughter bypass (`P1`) alone reduces `clean` ECE from `0.1838 -> 0.0903` and lifts all-submitted accuracy `+6.82 pp`.
- Pairing `L2` with adaptive SNR frame VAD (`P2`) eliminates **100% of false speech rejections** (`19.3–39.2% -> 0.0%`) across clean, presbyphonia, 10 dB noise, and WebRTC bandpass conditions, boosting all-submitted accuracy by **`+19.89 pp` (clean)** and **`+25.57 pp` (10 dB noise)** with zero drop in non-speech rejection safety.
- **Far-Field Limitation Found**: On `0.16x` far-field speech mixed with `0.0022` room noise, `P2` rescues `3.5×` as many utterances (`59` vs `17`, all-submitted `21.59%` vs `7.39%`), **but `66.48%` still fall below `SNR = 3.2`**. Simply boosting gain (`Q2`/`P3`) amplifies noise alongside speech; true far-field recovery requires spectral noise suppression / beamforming prior to VAD.

---

## 4. 48 kHz -> 16 kHz Resampling & AudioWorklet Experiment (`worklet_resampler_spec.js`)

| Downsampler (`48 kHz -> 16 kHz`) | Alias Rejection SFDR (`440 Hz` vs `12/14.5 kHz` fold) | Clean Inband RMSE | Resample Latency / 1s Clip | RAVDESS 177-Dim Feature RMSE | Prediction Agreement vs Reference | RAVDESS `21–24` Acc / Macro-F1 |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: |
| `legacy_box_average_scriptprocessor` | **`6.09 dB`** *(severe aliasing)* | `0.08819` | `284.43 ms` *(Python loop)* | `5.5047` | `87.50%` | `62.50% / 60.61%` |
| **`worklet_hamming_fir_63tap`** | **`57.06 dB`** *(`+50.97 dB` gain)* | **`0.00091`** *(`97×` cleaner)* | **`4.63 ms`** | **`2.3097`** *(`2.4×` closer)* | **`91.48%`** | `60.80% / 59.71%` |
| `scipy_polyphase_reference` | `61.98 dB` | `0.00100` | `2.46 ms` | `0.0000` (ref) | `100.00%` | `63.07% / 61.36%` |

An experimental `AudioWorkletProcessor` specification ([worklet_resampler_spec.js](file:///c:/Users/HP/Downloads/CAREVORA-J26-IT-421-main%20(1)/CAREVORA-J26-IT-421-main/carevora-ai-service/experimental_voice_pipeline/worklet_resampler_spec.js)) implementing the 63-tap Hamming-windowed sinc FIR low-pass resampler (`fc = 7200 Hz`) eliminates >50 dB of high-frequency spectral folding and cuts MFCC/177-dim distortion by `2.4×`.
