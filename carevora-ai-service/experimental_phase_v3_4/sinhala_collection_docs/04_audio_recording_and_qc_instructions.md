# [DRAFT] Audio Recording & Quality Control Instructions

> **DOCUMENT STATUS: DRAFT — FOR APPROVED STUDY PERSONNEL ONLY.**

## 1. Pre-Session Checklist
1. Verify signed active **`VOCAL` research consent** in the Consent Registry before opening the recorder.
2. Confirm assigned pseudonymous ID (`SIN_ELDER_XXX`) — **never type participant names into filenames or transcripts**.
3. Measure ambient room noise floor (`~3 sec` quiet room check before speaking); confirm room noise is logged (`quiet < 40 dBA`, `normal 40–52 dBA`, `noisy > 52 dBA`).

## 2. Recording Procedure
- **Hardware:** CAREVORA approved tablet/laptop microphone at `48 kHz` or `16 kHz`, 16-bit mono PCM WAV (Browser WebRTC capture via validated 63-tap Hamming FIR resampler with AEC/NS status logged).
- **Take Pair A (Near-Field, `~0.5 m`):** Seated upright/reclined naturally, microphone angled away from drafts/fan noise.
- **Take Pair B (Far-Field, `~1.5–2.0 m`):** Same room conversation captured from realistic bedside/table distance to support authentic far-field testing.
- **Target Clip Length:** `2.5–8.0 seconds` per segmented utterance (trimmed of long non-speech lead/tail > 1.5s if containing third-party caregiver speech).

## 3. Quality Control & Privacy Rejections
Immediately **delete & re-record** any clip that contains:
- Spoken personal identifiers (names, NIC, room number, medical records).
- Third-party unconsented background voices overlapping the participant's voice.
- Hard digital clipping (`|sample| >= 0.995` on > 5 consecutive frames) or microphone contact rustle.
