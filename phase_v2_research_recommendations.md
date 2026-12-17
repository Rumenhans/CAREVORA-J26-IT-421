# CAREVORA — Phase V2 Research Recommendations & Next Validation Decision

> **Strict Epistemic Disclaimer**: Do **NOT** claim clinical reliability, diagnostic utility, or IEEE publication readiness from Phase V2 results. Zero real Sinhala elderly recordings exist yet (`n = 0`), and all `RAVDESS` speakers (`01–24`) were historically exposed in Phase V1.

---

## 1. Clear Recommendation: Which Experimental Pipeline Deserves Further Validation?

Phase V2 demonstrates two complementary advances—one **immediately ready for an isolated controlled engineering pilot after ethics/QA review**, and one **primary candidate for Phase V3 multi-corpus & Sinhala elderly model development**:

### Recommendation A — Best Near-Term Pipeline Architecture (`P2` Adaptive Pipeline + `AudioWorklet` Resampler)
- **Exact Configuration**: Replace raw unnormalized RMS/amplitude clamping (`Q0`: `0.0045` frame / `0.0085` clip) and connected-speech `is_laughing_pattern` ML-overrides (`L0`) with **`P2_Adaptive_VAD_SNR_NoBypass`** (`Q1_vad_snr_adaptive` SNR/periodicity VAD + `L2_ml_priority_no_bypass`) paired with the **63-tap Hamming-sinc `AudioWorkletProcessor`** ([worklet_resampler_spec.js](file:///c:/Users/HP/Downloads/CAREVORA-J26-IT-421-main%20(1)/CAREVORA-J26-IT-421-main/carevora-ai-service/experimental_voice_pipeline/worklet_resampler_spec.js)).
- **Why It Deserves Further Validation First**:
  1. Zero retraining risk, zero weight growth, zero latency penalty (`~7.9 ms` classifier / `~35 ms` 16 kHz DSP; `+50.97 dB` alias suppression).
  2. Eliminates `17/176` clean speech laughter overrides (`100%` of connected-speech misfires removed).
  3. Cuts false rejections on clean, presbyphonia, `10 dB` noise, and WebRTC speech from **`19.3–39.2%` down to `0.0%`**, lifting all-submitted accuracy by **`+19.89 pp` (clean)** and **`+25.57 pp` (`10 dB` noise)** while preserving **`100%` rejection of silence, white noise, 60 Hz hum, and micro-clicks**.

### Recommendation B — Primary Next Research Model Candidate (`Exp 5`: `Wav2Vec2 + Prosody Hybrid Fusion` Under `P2`)
- **Why It Deserves Phase V3 Validation (Not Yet Production Deployment)**:
  1. **Highest Multi-Speaker Accuracy & Low-Arousal `SAD` Recovery**: Ranks #1 across both 20-speaker `GroupKFold` (`66.48%` Acc, `64.29%` UAR, `63.29%` Macro-F1) and quarantined `Actors 21–24` (`71.59%` Acc, `70.00%` UAR, `69.91%` Macro-F1), raising `SAD` F1 on `21–24` from `41.51%` -> `65.38%` (`Exp 4`: `71.43%`).
  2. **Blockers to Resolve Before Any Live Pilot**:
     - Fix soft-voting underconfidence (`ECE = 0.1273 / 0.1878` vs `Exp 2` `0.0393–0.0431`) using held-out `V2_Dev` temperature scaling.
     - Reduce `~965 ms` CPU inference latency (`ONNX INT8` quantization or 6-layer distilled Wav2Vec2/HuBERT student) to meet `< 350 ms` budget.
     - Pair with lightweight spectral noise suppression (e.g., WebRTC/RNNoise or spectral gating) so `0.16×` far-field quiet speech rejection drops below `10%` (currently `66.48%` due to low `7–8 dB` SNR).

---

## 2. Sequenced Phase V3 Action Plan

1. **Acquire & Lock Real Unexposed English + Elderly Benchmarks (Offline)**:
   - Obtain full **CREMA-D (`91` speakers)** via approved script/download, hold out completely unexposed speakers (explicitly stratifying older-adult speakers $\ge 55$ yrs) as an uncontaminated external locked test set, and benchmark quantized/adapted **`Wav2Vec2` / `XLSR` / `WavLM`** on GPU + CPU.
2. **Execute IRB/ERC Sinhala & English Elderly Collection Protocol**:
   - Implement [phase_v2_elderly_validation_protocol.md](file:///c:/Users/HP/Downloads/CAREVORA-J26-IT-421-main%20(1)/CAREVORA-J26-IT-421-main/phase_v2_elderly_validation_protocol.md) ($N \ge 30$ older adults + $N \ge 15$ adult controls, blinded double annotation, separated `UCLA-3`/`GDS-15` clinical screens, strict `~50%` locked participant holdout).
3. **Controlled Candidate Flag Integration (Only After Approval)**:
   - Keep existing production `audio_analyzer.py` & `ScriptProcessorNode` unchanged until Phase V2 `P2` + `AudioWorklet` pass QA behind an opt-in feature flag, including fixing the `spectral_flatness_mean` falsy `0.0 or 1.0` guard and telemetry flag separation (`used_sinhala_hybrid_model` vs `used_ravdess_model`).
