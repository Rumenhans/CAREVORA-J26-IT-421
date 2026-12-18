# CAREVORA — Phase V4.1: Final Research Decision & Evidence Separation Summary

**Phase Identifier:** `CAREVORA_PHASE_V4_1_SINHALA_VOICE_RESEARCH_ENGINE`  
**Workspace Scope:** Strictly isolated inside `carevora-ai-service/experimental_phase_v4_1/`  
**Production Deployment Status:** **NOT DEPLOYED** (`DEFAULT_VOICE_PIPELINE = "legacy"`, `pilot_enabled = false`)

---

> ## **FORMAL PHASE V4.1 RESEARCH DECISION**
> ### **`INSUFFICIENT_DATA_FOR_SINHALA_EMOTION_ACCURACY_VALIDATION`**
>
> **Decision Summary:**
> 1. **Offline Research Engine Engineering:** **COMPLETE & VERIFIED** — CAREVORA now has an isolated, zero-torch, sub-`250 ms` CPU research engine (`ExperimentalSinhalaVoiceEngineV41`) featuring `216D` Sinhala/SAD-NEU acoustics, validation-calibrated temperature scaling, selective `UNCERTAIN` abstention (`-33.5%` fewer wrong forced predictions on English GKF-24), PCA-Mahalanobis `OUT_OF_DOMAIN` protection (`89.5%` rejection on unadapted Sinhala human speech, `100.0%` on synthetic TTS and tonal noise, only `0.66%` false alarm on unseen English), non-bypassable ethics/consent invocation guards, and modular adapter hooks for future multilingual backbones (`Wav2Vec2-XLS-R-300M` / `Whisper-Small`).
> 2. **Sinhala & Elderly Emotion Recognition Accuracy Validation:** **BLOCKED (`INSUFFICIENT_DATA_FOR_SINHALA_EMOTION_ACCURACY_VALIDATION`)** — Genuine multi-speaker labelled Sinhala elderly recordings currently available = **`0`** (`0` speakers). Production replacement or clinical/care-home deployment is **NOT APPROVED**.

---

## Mandatory 5-Part Scientific Evidence Separation (Phase V4.1 Section 10)

### 1. Verified English Benchmark Performance *(Development-Exposed Offline Engineering Benchmark — NOT Virgin External Test, NOT Sinhala)*
Evaluated via strict 6-fold nested speaker-disjoint GroupKFold (`GKF-24`, `n = 1,056`, `24` young-adult RAVDESS actors; zero speaker overlap, zero test-fold calibration/threshold leakage):
- **Frozen V3.9 M3 Baseline (`Arch 1`, `100%` coverage):** `77.37%` overall exact accuracy (`95% Spk-CI [72.54%, 81.82%]`), `0.7725` Macro-F1, `0.7740` UAR, `64.06%` `SAD` Recall, `82.81%` `FEA` Recall, `ECE = 0.0308`, `239` wrong forced predictions (`22.63%`).
- **V4.1 Lightweight Acoustic (`Arch 2`, `216D`, `100%` coverage):** `65.44%` accuracy, `0.6425` Macro-F1, `0.6438` UAR, `46.35%` `SAD` Recall, `ECE = 0.0197` (best standalone calibration; `0` neural runtime).
- **V4.1 Compact 1D-CNN + BiLSTM (`Arch 3`, `100%` coverage):** `56.72%` accuracy, `0.5515` Macro-F1, `0.5604` UAR, `38.02%` `SAD` Recall, `ECE = 0.0480` (demonstrates scratch sequence overfitting under small `n = 880` training folds).
- **V4.1 Enhanced `216D + M3` Fusion (`Arch 4`, `100%` coverage):** `76.14%` overall exact accuracy (`95% Spk-CI [71.21%, 80.87%]`), `0.7625` Macro-F1, `0.7642` UAR, **`66.15%` `SAD` Recall (`+2.09 pp` vs. V3.9; `SAD -> NEU` misses reduced `39 -> 32`)**, `ECE = 0.0397`.
- **V4.1 Confidence + OOD Ensemble (`Arch 5`, `85.32%` accepted coverage, `14.02%` `UNCERTAIN`, `0.66%` `OOD`):**
  - **Accepted-subset accuracy:** **`82.35%`** (`742 / 901`, `95% Spk-CI [77.81%, 86.42%]`), `0.8201` Macro-F1, `0.8222` UAR, `72.00%` accepted `SAD` Recall, `85.03%` accepted `FEA` Recall.
  - **All-submitted exact accuracy (`correct / 1,056`):** **`70.27%`** (`742 / 1,056`).
  - **Wrong forced predictions reduced by `-33.5%` relative** (`239 -> 159`, or `22.63% -> 15.06%`).
- **Runtime Efficiency (Fresh CPU Subprocess, `n = 30`):** Cold init `489.48 ms`, warm median `245.75 ms` (`48 kHz WAV`) / `241.43 ms` (`16 kHz PCM16`), P95 `290.40 ms` / `335.21 ms` (mean recording duration `3,716.0 ms` reported separately), Peak RSS `410.09 MB`, `80.25 MB` disk size, `10/10` exact determinism, `0` heavy imports (`torch`/`transformers`/`cv2`).

### 2. Verified Sinhala Experimental Emotion Accuracy Performance *(If Eligible Data Exist)*
- **Status:** **`NONE — INSUFFICIENT_DATA_FOR_SINHALA_EMOTION_ACCURACY_VALIDATION`**.
- **Audited Reality:**
  - Genuine multi-speaker Sinhala elderly emotion clips: **`0`** (`0` speakers).
  - `data/sinhala_emotional` (`CC BY 4.0`, `n = 499`): **`1` single non-elderly speaker (`SIN_01`)** — strictly quarantined out of speaker-independent evaluation (`1 < 20` minimum).
  - `ehzawad_sinhala_emotion_dataset` / `SASER-D`: `0` locally verified audio files; speaker IDs, licenses, and age metadata unverified or proprietary.
- **Safety Verification on Unadapted Sinhala Audio:** Instead of silently producing collapsed `SAD`/`NEU` predictions as V3.9 did (`53.3%` non-abstained collapse), V4.1's PCA-Mahalanobis OOD detector correctly flags **`89.5%`** of sampled `data/sinhala_emotional` utterances as `OUT_OF_DOMAIN`.

### 3. Synthetic-Data Experimental Performance *(Strictly Labeled `SYNTHETIC_DEV_ONLY`)*
- **Training-Only RIR/Quiet/Noise Ablation (`Actors 01–16` train -> dev-exposed `Actors 21–24` raw test, `n = 176`/condition):**
  - RIR augmentation lifted overall raw-test accuracy on clean (`80.68% -> 85.80%`), mild reverb (`58.52% -> 66.48%`), moderate reverb (`45.45% -> 61.93%`), and severe reverb (`32.95% -> 55.68%`), **but** exposed a critical `SAD` recall collapse (`3.12%–12.50%` under reverb) caused by V3.5's train-only dereverberation mismatch vs. raw test audio, and degraded unaugmented `-18 dB` quiet speech (`70.45% -> 67.05%`).
  - **Lesson:** Future augmentation must strictly match train/test preprocessing and include pure anechoic quiet-gain copies without dereverb distortion.
- **Synthetic Sinhala Edge-TTS (`data/sinhala_multispeaker`, `n = 540`):** Quarantined (`0` real humans; `100.0%` rejected by V4.1 OOD detector; artificial `voiced_seg_max_ms = 1,235 ms`, `syllable_nucleus_rate_hz = 3.42 Hz`, flattened F0 IQR `1.52 st`). Never valid as human or elderly speech.

### 4. Unlabelled Sinhala Acoustic Compatibility
- **Audio Format & QC Compatibility:** Verified across all `1,039` local `16 kHz / 16-bit / mono` Sinhala WAVs (`100.0%` decode and speech-presence QC pass, `0.0%` clipping, zero resampling needed).
- **Quantified Acoustic Covariate Shift (V4.0 + V4.1 `216D`):** Substantial linguistic/channel separation relative to English RAVDESS across spectral centroid (`d = -3.08`), rolloff (`d = -3.02`), `centroid_half_delta_hz` (`d = +1.99`), `frame_energy_entropy` (`d = +1.87`), `f2_f1_ratio_mean` (`d = +1.82`), `h1_h2_glottal_proxy_db` (`d = +1.70`), and `f1_proxy_mean_hz` (`d = -1.36`).
- **Permitted External Unlabelled Corpora (Future Phase):** `OpenSLR SLR52` (`CC BY-SA 4.0`, `478` speakers), `Mozilla Common Voice si` (`CC0 1.0`), `Google FLEURS si_lk` (`CC-BY 4.0`) — permitted strictly for unlabelled acoustic profiling or SSL pretraining, **never** auto-labelled as emotion ground truth.

### 5. Future Sinhala Elderly Validation Requirements (Gate Before Next Phase)
Before any Sinhala multilingual backbone fine-tuning (`Wav2Vec2-XLS-R-300M` / `Whisper-Small` via V4.1's modular adapter interface) or accuracy validation can begin:
1. **Complete Institutional Ethics & Security Blockers `B1`–`B8`:** Signed ERC/IRB approval certificate, blinded Sinhala -> English back-translation, geriatric & biostatistics sign-offs, `>= 2` signed care-home site authorizations, live institutional AES-256/KMS + air-gapped Offline Consent Key Vault + verified 72-hour erasure & backup-suppression drill.
2. **Collect Genuine Multi-Speaker Sinhala Elderly Cohort:** Minimum **`>= 20` independent consented older adults** (target `36–48` across `60–74`, `75–84`, `85+`, sex, regional dialects, near/far-field care-home acoustics), double-annotated by blinded native-Sinhala raters ($\kappa \ge 0.65$) with explicit `MIXED`/`UNCERTAIN` labels.
3. **Execute Single-Use Locked-Test Evaluation:** Enforce zero speaker/session/duplicate overlap via `PersistentLockedTestSeal` (V3.8.1), compare against frozen V3.9 & V4.1 baselines on identical splits, and verify per-class `SAD`/`FEA` recall, calibration (`ECE`), OOD false-reject rate, and latency before proposing any controlled pilot.

---

## Complete Index of Phase V4.1 Deliverables (`carevora-ai-service/experimental_phase_v4_1/`)

1. [phase_v4_1_dataset_eligibility_report.md](file:///c:/Users/HP/Downloads/CAREVORA-J26-IT-421-main%20(1)/CAREVORA-J26-IT-421-main/carevora-ai-service/experimental_phase_v4_1/phase_v4_1_dataset_eligibility_report.md)
2. [phase_v4_1_sinhala_acoustic_analysis.md](file:///c:/Users/HP/Downloads/CAREVORA-J26-IT-421-main%20(1)/CAREVORA-J26-IT-421-main/carevora-ai-service/experimental_phase_v4_1/phase_v4_1_sinhala_acoustic_analysis.md)
3. [phase_v4_1_model_architecture_comparison.md](file:///c:/Users/HP/Downloads/CAREVORA-J26-IT-421-main%20(1)/CAREVORA-J26-IT-421-main/carevora-ai-service/experimental_phase_v4_1/phase_v4_1_model_architecture_comparison.md)
4. [phase_v4_1_experimental_engine_report.md](file:///c:/Users/HP/Downloads/CAREVORA-J26-IT-421-main%20(1)/CAREVORA-J26-IT-421-main/carevora-ai-service/experimental_phase_v4_1/phase_v4_1_experimental_engine_report.md)
5. [phase_v4_1_speaker_independent_validation_report.md](file:///c:/Users/HP/Downloads/CAREVORA-J26-IT-421-main%20(1)/CAREVORA-J26-IT-421-main/carevora-ai-service/experimental_phase_v4_1/phase_v4_1_speaker_independent_validation_report.md)
6. [phase_v4_1_calibration_and_uncertainty_report.md](file:///c:/Users/HP/Downloads/CAREVORA-J26-IT-421-main%20(1)/CAREVORA-J26-IT-421-main/carevora-ai-service/experimental_phase_v4_1/phase_v4_1_calibration_and_uncertainty_report.md)
7. [phase_v4_1_latency_and_memory_report.md](file:///c:/Users/HP/Downloads/CAREVORA-J26-IT-421-main%20(1)/CAREVORA-J26-IT-421-main/carevora-ai-service/experimental_phase_v4_1/phase_v4_1_latency_and_memory_report.md)
8. [phase_v4_1_ethical_readiness_report.md](file:///c:/Users/HP/Downloads/CAREVORA-J26-IT-421-main%20(1)/CAREVORA-J26-IT-421-main/carevora-ai-service/experimental_phase_v4_1/phase_v4_1_ethical_readiness_report.md)
9. [phase_v4_1_production_safety_report.md](file:///c:/Users/HP/Downloads/CAREVORA-J26-IT-421-main%20(1)/CAREVORA-J26-IT-421-main/carevora-ai-service/experimental_phase_v4_1/phase_v4_1_production_safety_report.md)
10. [phase_v4_1_final_research_decision.md](file:///c:/Users/HP/Downloads/CAREVORA-J26-IT-421-main%20(1)/CAREVORA-J26-IT-421-main/carevora-ai-service/experimental_phase_v4_1/phase_v4_1_final_research_decision.md)
