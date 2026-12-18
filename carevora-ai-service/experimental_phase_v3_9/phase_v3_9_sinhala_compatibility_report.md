# CAREVORA — Phase V3.9: Sinhala Audio Pipeline Compatibility & Scientific Boundary Report

> **MANDATORY SCIENTIFIC HONESTY NOTICE:**  
> - **Genuine Sinhala Elderly Human Voice Recordings Available:** **`0`**  
> - **Sinhala Elderly Emotion Recognition Validation Status:** **`INSUFFICIENT_DATA`**  
> - This report verifies **technical audio ingestion, format compatibility, duration handling, silence/noise/clipping detection, and preservation of natural vocal characteristics ONLY**. It does **NOT** claim validated Sinhala emotion recognition accuracy, and quarantined single-speaker / synthetic Edge-TTS corpora are **never** presented as genuine elderly Sinhala speech.

---

## 1. Technical Audio Compatibility Verification (Existing Local Sinhala Audio Files)

| Local Audio Set Tested | Provenance Classification | Emotion Accuracy Claimed? | Files Tested | 16 kHz Mono PCM16 Decoded OK | Usable Speech Detected | Duration Range (s) | Median F0 Preserved (Hz) | Median SNR (dB) | `UNCERTAIN` Abstentions (Out-of-Domain Safety!) | Median / P95 AI Latency (ms) |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| `data/sinhala_emotional` | `SINGLE_SPEAKER_QUARANTINED` | **NONE** | `30` | `30 / 30` | `30 / 30` | `4.20–5.12 s` | `202.99 Hz` | `40.00 dB` | **`19 / 30` (`63.3%`)** | `297.99` / `369.89 ms` |
| `data/sinhala_multispeaker` | `SYNTHETIC_EDGE_TTS_QUARANTINED` | **NONE** | `30` | `30 / 30` | `30 / 30` | `2.98–3.62 s` | `190.88 Hz` | `39.93 dB` | **`21 / 30` (`70.0%`)** | `197.56` / `268.69 ms` |

### Key Technical & Safety Observations
1. **16 kHz Mono PCM16 Compatibility (`100%`):** Both local Sinhala sets (`16,000 Hz`, mono, 16-bit signed PCM) and raw PCM16 byte streams (matching Flutter Web's 63-tap Hamming FIR AudioWorklet output) decode cleanly with **zero resampling overhead** (`resampled = False`).
2. **Natural Vocal Characteristics Preserved:** Because V3.9 removes only DC offset (no 65 Hz high-pass filter, no fixed-RMS gain matching, no destructive prosody overrides), natural pitch (`F0`), pause ratios, spectral tilt, and raw loudness RMS are preserved faithfully for future Sinhala acoustic analysis.
3. **Out-of-Domain Safety Behavior Demonstrated Empirically:** When the English-trained RAVDESS M3 engine encountered Sinhala speech, confidence gating automatically abstained as **`UNCERTAIN` on `63.3%` (19/30) of single-speaker Sinhala clips and `70.0%` (21/30) of synthetic Sinhala clips**! This directly confirms two vital facts:
   - English-trained weights **do NOT reliably generalize** to Sinhala prosody/phonetics.
   - V3.9's confidence-aware `UNCERTAIN` gate acts as a genuine safety barrier against confidently inventing wrong emotions on out-of-domain Sinhala speech.

---

## 2. Edge-Case Signal Quality Control (QC) Verification

| Edge-Case Test Input | Expected Behavior | Verified V3.9 Result |
| :--- | :--- | :---: |
| **Pure Silence (`2.0 s` zeros, 16 kHz)** | Reject as `no_speech` (`usable_audio = False`) | **PASS (`true`)** |
| **Too-Short Utterance (`0.20 s` tone)** | Reject as `insufficient_audio` (`< 0.45 s`) | **PASS (`true`)** |
| **Broadband White Noise (`2.0 s`, RMS `0.08`)** | Reject as `no_speech` (`broadband_noise_not_speech`) | **PASS (`true`)** |
| **Hard-Clipped Speech/Tone (`|x| >= 0.995`)** | Flag `is_clipped = True` with exact clipped sample count | **PASS (`true`)** |
| **Raw `16 kHz Mono PCM16` Byte Stream** | Zero-copy decode, `resampled = False`, exact duration match (`< 10 ms` err) | **PASS (`true`)** |

---

## 3. Suitability for Future Sinhala Elderly Voice Research

- **Audio & Engineering Pipeline:** **SUITABLE.** The V3.9 preprocessing, 16 kHz mono PCM16 handling, clipping/silence/noise QC, 198D prosody extraction, confidence-aware `UNCERTAIN` gating, and ONNX Runtime serving framework are cleanly decoupled from the classifier head and ready to host future Sinhala-trained models.
- **Current Trained Weights (`m3_w2v_6l_int8.onnx` + `m3_head_6l.joblib`):** **NOT SUITABLE FOR DEPLOYING AS A SINHALA CLASSIFIER** — suitable **only** as an English-trained baseline comparator during future V3.7/V3.8-governed Sinhala research once:
  1. Written ERC/IRB approval and care-home site authorizations are independently verified (`V3.8.1` blockers `B1`–`B8`),
  2. Genuine consented Sinhala elderly recordings (`>= 20` independent speakers minimum; `36–48` target) are collected under approved protocols, and
  3. A Sinhala-capable multilingual SSL backbone (e.g., `facebook/wav2vec2-xls-r-300m` or `openai/whisper-small` encoder, Apache-2.0 / MIT) is fine-tuned and evaluated on speaker-disjoint Sinhala elderly splits against the M3 baseline.
