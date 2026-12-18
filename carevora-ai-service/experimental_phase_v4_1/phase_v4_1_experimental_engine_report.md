# CAREVORA — Phase V4.1: Experimental Sinhala-Ready Voice Engine Technical Report

**Isolated Engine Package:** `carevora-ai-service/experimental_phase_v4_1/engine/`  
- [phase_v4_1_sinhala_voice_engine.py](file:///c:/Users/HP/Downloads/CAREVORA-J26-IT-421-main%20(1)/CAREVORA-J26-IT-421-main/carevora-ai-service/experimental_phase_v4_1/engine/phase_v4_1_sinhala_voice_engine.py) (`ExperimentalSinhalaVoiceEngineV41`, `V41EngineConfig`, `ResearchInvocationContext`)  
- [sinhala_acoustic_features_v4_1.py](file:///c:/Users/HP/Downloads/CAREVORA-J26-IT-421-main%20(1)/CAREVORA-J26-IT-421-main/carevora-ai-service/experimental_phase_v4_1/engine/sinhala_acoustic_features_v4_1.py) (`216D` extractor + `(200, 44)` sequence extractor)  
- [ood_and_calibration_v4_1.py](file:///c:/Users/HP/Downloads/CAREVORA-J26-IT-421-main%20(1)/CAREVORA-J26-IT-421-main/carevora-ai-service/experimental_phase_v4_1/engine/ood_and_calibration_v4_1.py) (`PCAMahalanobisOODDetector`, `fit_temperature_val_only`, `evaluate_single_reliability_decision`)  
- [compact_cnn_bilstm_v4_1.py](file:///c:/Users/HP/Downloads/CAREVORA-J26-IT-421-main%20(1)/CAREVORA-J26-IT-421-main/carevora-ai-service/experimental_phase_v4_1/engine/compact_cnn_bilstm_v4_1.py) (offline PyTorch sequence benchmark module — never imported by the runtime engine)  
**Saved Isolated Artifact:** [v4_1_selected_engine.joblib](file:///c:/Users/HP/Downloads/CAREVORA-J26-IT-421-main%20(1)/CAREVORA-J26-IT-421-main/carevora-ai-service/experimental_phase_v4_1/artifacts/v4_1_selected_engine.joblib) (`80.25 MB` combined with frozen V3.9 `m3_w2v_6l_int8_opt.onnx`)  
**Unit Test Verification:** [test_v4_1_experimental_engine.py](file:///c:/Users/HP/Downloads/CAREVORA-J26-IT-421-main%20(1)/CAREVORA-J26-IT-421-main/carevora-ai-service/experimental_phase_v4_1/tests/test_v4_1_experimental_engine.py) (`7 / 7` passed; [phase_v4_1_unit_test_results.json](file:///c:/Users/HP/Downloads/CAREVORA-J26-IT-421-main%20(1)/CAREVORA-J26-IT-421-main/carevora-ai-service/experimental_phase_v4_1/outputs/phase_v4_1_unit_test_results.json))  
**Deployment Status:** **STRICTLY ISOLATED / NOT CONNECTED TO PRODUCTION (`DEFAULT_VOICE_PIPELINE = "legacy"`, `pilot_enabled = false`).**

---

## 1. End-to-End Inference Pipeline & 5-Way Decision Hierarchy

`ExperimentalSinhalaVoiceEngineV41` supports both raw `WAV` bytes (`predict_wav_bytes`), direct browser AudioWorklet `16 kHz PCM16` (`predict_pcm16_bytes`, zero resampling overhead), and NumPy arrays (`predict_waveform`). Every call passes sequentially through five deterministic gates:

```mermaid
flowchart LR
    A["Audio Input (WAV / 16k PCM16)"] --> B["ResearchInvocationContext Ethics & Pseudonym Guard"]
    B --> C["Reference 16 kHz Mono Prep (DC-Offset Only; Zero Gain/HPF)"]
    C -->|"corrupt or < 0.45 s"| D["INVALID_AUDIO"]
    C -->|"valid length"| E["Concurrent: 216D Acoustic/QC + M3 ONNX INT8 SSL (1,536D)"]
    E -->|"silence / white noise / non-speech"| F["NO_SPEECH"]
    E -->|"usable speech"| G["216D+SSL Fusion + Temperature T + PCA-Mahalanobis OOD"]
    G -->|"mahal > thresh OR recon > thresh"| H["OUT_OF_DOMAIN"]
    G -->|"top1_p < min_conf OR margin < min_margin"| I["UNCERTAIN"]
    G -->|"in-domain & reliable"| J["5-Class Output: ANG | FEA | HAP | NEU | SAD"]
```

### Explicit Separation of All 5 System Outcomes
| Outcome Label | `status` Field | `is_reliable` | Trigger Condition | Purpose |
| :--- | :--- | :---: | :--- | :--- |
| `ANG` / `FEA` / `HAP` / `NEU` / `SAD` | `"ok"` | `true` | Valid audio, usable speech, in-domain OOD check passed, calibrated confidence $\ge \tau_{\text{conf}}$ & top-2 margin $\ge \tau_{\text{margin}}$ | Accepted vocal expression prediction |
| **`UNCERTAIN`** | `"low_confidence_uncertain"` | `false` | In-domain speech whose calibrated top-1 probability $< 0.50$ or top-2 margin $< 0.12$ | Honest abstention on ambiguous vocal expressions |
| **`OUT_OF_DOMAIN`** | `"out_of_domain"` | `false` | PCA-32 Mahalanobis distance or orthogonal reconstruction RMSE exceeds unseen-validation `99th pct × 1.10` bound | Prevents silent hallucination on unadapted Sinhala speech, synthetic TTS, or tonal artifacts |
| **`NO_SPEECH`** | `"no_speech"` | `false` | Silence, broadband white noise, or failed speech-activity QC | Prevents classifying ambient noise as emotion |
| **`INVALID_AUDIO`** | `"invalid_audio"` | `false` | Corrupt/unreadable WAV header or utterance duration `< 0.45 s` | Safe rejection of malformed or truncated captures |

---

## 2. Architecture Details & Zero-Torch Runtime Isolation

1. **Frozen Backbone Reuse (Zero Redundant Downloads):**
   - Loads `experimental_phase_v3_9/artifacts/m3_w2v_6l_int8_opt.onnx` directly via `onnxruntime.InferenceSession` (`CPUExecutionProvider`, `ORT_DISABLE_ALL` pre-optimized graph, `intra_op_num_threads=6`).
   - Verified in isolated subprocess benchmark and `test_07`: **`heavy_imports_loaded = []`** — zero imports of `torch`, `transformers`, `cv2`, or production `audio_analyzer`.
2. **Concurrent Feature Execution (`ThreadPoolExecutor(max_workers=1)`):**
   - Runs `extract_features_216_and_qc` on a worker thread concurrently with `self._run_onnx_ssl(y16)` so `216D` acoustic/formant/glottal/temporal extraction overlaps cleanly with ONNX execution (`f216_sequential_ms = 0.0` in concurrent mode).
3. **Saved Offline Engineering Artifact (`v4_1_selected_engine.joblib`):**
   - Trained strictly on RAVDESS Actors `01–20` (`n = 880` English clips; `training_provenance = "RAVDESS_EN_ACTORS_01_20_OFFLINE_ENGINEERING_ONLY"`) using inner 5-fold speaker-disjoint OOF probabilities for Temperature Scaling ($T$) and OOD thresholds.
   - Note on ensemble weights: During outer 6-fold nested evaluation (`Arch 5`), inner-val NLL selected `[1.0, 0.0]` (`fusion` only) on all 6 folds; the saved demo/unit-test bundle retains lightweight `[0.90, 0.10]` acoustic smoothing alongside the `fusion_model_216_ssl` and `acoustic_model_216` heads, preserving calibrated probabilities and OOD guards.
4. **Explicit Scientific Metadata in Every Response Payload:**
   - Every response embeds `"sinhala_elderly_validation_status": "INSUFFICIENT_DATA_FOR_SINHALA_EMOTION_ACCURACY_VALIDATION"` and a non-diagnostic `"scientific_disclaimer"` stating that current weights originate from English acted speech only.
5. **Modular Post-ERC Sinhala Multilingual Adapter Guard:**
   - `SUPPORTED_FUTURE_BACKBONES` defines explicit adapter slots for `"xls_r_300m_future_sinhala_adapter"` and `"whisper_small_future_sinhala_adapter"`. Attempting to instantiate either raises `NotImplementedError` until ERC-approved genuine Sinhala elderly data and approved multilingual checkpoints are provisioned (`test_07` verified).

---

## 3. Isolated Unit & Governance Verification (`7 / 7` Passed)

Executed via `experimental_phase_v3_5/.venv/Scripts/python.exe experimental_phase_v4_1/tests/test_v4_1_experimental_engine.py`:

| # | Test Case | Verified Behavior | Result |
| :-: | :--- | :--- | :---: |
| 1 | `test_01_taxonomy_and_216d_exact_parity_with_v39_198d` | Exact 5-class taxonomy (`DIS`/Confusion absent); `216D[:198]` matches V3.9 `198D` to `0.0` floating-point drift | **PASS** |
| 2 | `test_02_signal_qc_invalid_silence_noise_and_clipping` | Corrupt bytes / `0.2 s` -> `INVALID_AUDIO`; silence / broadband noise -> `NO_SPEECH`; clipping ratio flagged | **PASS** |
| 3 | `test_03_pcm16_16khz_zero_resample_and_determinism` | `16 kHz PCM16` path executes without resampling and yields identical label/confidence across repeated calls | **PASS** |
| 4 | `test_04_out_of_domain_detection_on_tone_and_unadapted_sinhala` | Pure tonal OOD signal and unadapted Sinhala audio flagged `OUT_OF_DOMAIN` (`is_out_of_domain=True`) | **PASS** |
| 5 | `test_05_uncertain_abstention_without_ood_when_confidence_or_margin_low` | Low-confidence and narrow top-2 margin in-domain probabilities return `UNCERTAIN` cleanly | **PASS** |
| 6 | `test_06_ethics_invocation_guard_and_pseudonym_validation` | `is_live_elderly_participant=True` blocked with `PermissionError` without ERC/consent/assent; invalid pseudonyms rejected | **PASS** |
| 7 | `test_07_runtime_isolation_and_unapproved_multilingual_backbone_guard` | Zero `torch`/`transformers`/`cv2`/`audio_analyzer` imports; unapproved multilingual backbones raise `NotImplementedError` | **PASS** |
