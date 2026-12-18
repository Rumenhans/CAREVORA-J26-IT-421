# CAREVORA — Phase V3.6.1: Production Safety & Regression Verification Report

**Audit Type:** Isolated Evaluation-Only Research Audit (`experimental_phase_v3_6_1/`)  
**Production Deployment Status:** **PROHIBITED / NOT DEPLOYED**  
**Final Decision Gate:** **Option 2 — New engine (`voice_engine_v3_5_live.py`) requires redesign** *(and untouched M3-only remains strictly a research candidate, NOT eligible for production deployment based on this small development-exposed evaluation).*

---

## 1. Mandatory Production Safety Checklist

| Safety Condition | Verified Value / Evidence | Status |
| :--- | :--- | :---: |
| `main.py` unmodified | SHA-256 `2ADF6067A6F8176BAD5E47B382B29577C93B19039932CCFC6AC0E6A374FDF635` (exact match to baseline; `git status` clean) | **PASS** |
| `audio_analyzer.py` unmodified | SHA-256 `F6DB5F259C7C1F02BAEA068F753A8B06B64CE5F91A6AFD97A7852BC2022116C7` (exact match to baseline; `git status` clean) | **PASS** |
| Flutter code unmodified during V3.6.1 | Zero edits to any file under `lib/` or `test/` during V3.6.1 | **PASS** |
| `voice_engine_v3_5_live.py` disconnected from production | `Select-String` on `main.py` & `audio_analyzer.py` for `voice_engine_v3_5_live` returned `0` matches | **PASS** |
| `DEFAULT_VOICE_PIPELINE == "legacy"` | Verified in `audio_analyzer.py:60` and via `verify_safety_v3_5.py` | **PASS** |
| `pilot_voice_config.json` -> `pilot_enabled: false` | SHA-256 `D2CDBA0A6FB9AD65D6843626872AFAEC74FD3240F4FD5FF423B805DDA4D9A617`; `global_default: "legacy"`, `pilot_enabled: false` | **PASS** |
| All 16 protected artifact SHA-256 hashes unchanged | `verify_safety_v3_5.py` -> `protected_files_checked: 16`, `all_16_hashes_exact_match: true`, `mismatches: []` | **PASS** |
| No new filters, thresholds, or retraining introduced | All V3.6.1 scripts are strictly read-only evaluation inside `experimental_phase_v3_6_1/` | **PASS** |

---

## 2. Verified 16 Protected Artifact SHA-256 Digests

| Protected File | Verified SHA-256 Digest | Match? |
| :--- | :--- | :---: |
| `carevora-ai-service/audio_analyzer.py` | `F6DB5F259C7C1F02BAEA068F753A8B06B64CE5F91A6AFD97A7852BC2022116C7` | Exact |
| `carevora-ai-service/main.py` | `2ADF6067A6F8176BAD5E47B382B29577C93B19039932CCFC6AC0E6A374FDF635` | Exact |
| `carevora-ai-service/pilot_voice_config.json` | `D2CDBA0A6FB9AD65D6843626872AFAEC74FD3240F4FD5FF423B805DDA4D9A617` | Exact |
| `carevora-ai-service/models/carevora_vocal_model.joblib` | `5DE3753C81F247858B1A4250A20FAF8CB19BF747A8682449AF66D0A22659B5BD` | Exact |
| `carevora-ai-service/models/carevora_vocal_ravdess_model.joblib` | `5CFCE6932ECEF4D3866FCA4D5BA0A4A5AAEC83F72C6371679B5BB9DE44A4BB79` | Exact |
| `carevora-ai-service/models/carevora_vocal_sinhala_model.joblib` | `DA77FD7B2A05710B4E668E0D15C48E49E5E046DEDA9188FE3773AEBD2D457CEA` | Exact |
| `carevora-ai-service/models/carevora_high_risk_model.joblib` | `3FBB37673EFEB61C24A3A0BF896F2B1008EE56BA5C0A7E1D206BFF060B0D383C` | Exact |
| `carevora-ai-service/models/carevora_trajectory_model.joblib` | `3258CB263CC51C2C5B05538DAF1DCA3042E462C9DED6610EC9A026344CCF56BB` | Exact |
| `carevora-ai-service/models/carevora_cognitive_model.joblib` | `CD844046D7953594AA3476D71F2F9791E0A1CBC18BCA0B53C42AAD5C3E807236` | Exact |
| `carevora-ai-service/models/face_detection_yunet_2023mar.onnx` | `8F2383E4DD3CFBB4553EA8718107FC0423210DC964F9F4280604804ED2552FA4` | Exact |
| `carevora-ai-service/clean_seed_emotion.pth` | `9CA95CD5CDC25BCA58786590BC93A18383419B1EC87B13A3EE162BBE1E9A8573` | Exact |
| `carevora-ai-service/emotion_model.pth` | `5B320E3A5ABA0390C0D2FF758167297EED1C1C99D4488C4FAC553B295B90012A` | Exact |
| `carevora-ai-service/emotion_model_checkpoint.pth` | `0A494AD1AF12F834151560E121C9CE62E6D34CC742ABCEA773D05296CB279CB3` | Exact |
| `carevora-ai-service/emotion_model_synthetic.pth` | `C0B414C97ADCB3915E4C14DA73CB59D388A9E59C68267E2F5A2722F7970A1EF7` | Exact |
| `carevora-ai-service/emotion_synthetic_calibrator.joblib` | `F4AC4557F9E470930C888BD20AD2DB4B661AE33A03E001F6A7575A253E3C43B6` | Exact |
| `carevora-ai-service/resnet18_emotion_synthetic.pth` | `E08186942310BF704730C938F802B711E3CCFB43B25F4B27C74E3F377B023D95` | Exact |

---

## 3. Regression Test Execution Results

All regression suites were executed after the V3.6.1 audit script completed, using `carevora-ai-service/experimental_phase_v3_5/.venv/Scripts/python.exe -m unittest`:

| Test Suite | Tests Run | Passed | Failed | Skipped | Duration | Result |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: |
| `tests/test_vocal_emotion_analysis.py` | 18 | 18 | 0 | 0 | (combined 30.03s) | **OK** |
| `tests/test_voice_pipeline_v3_1.py` | 9 | 9 | 0 | 0 | (combined 30.03s) | **OK** |
| `tests/test_ai_service.py` | 9 | 9 | 0 | 0 | 5.30s | **OK** |
| **Total Python AI Service Regression Suites** | **36** | **36** | **0** | **0** | — | **ALL PASSED** |

---

## 4. Final Recommendation

**Selected Decision: `2. New engine requires redesign.`**

### Justification
1. **`voice_engine_v3_5_live.py` degrades M3 under both tested loudness regimes:** On the exact same 40 eligible 5-class clips, it drops clean accuracy by `-7.50 pp` (`70.00%` vs `77.50%`, slashing `SAD` recall from `87.5%` to `50.0%`) and drops quiet `-21.94 dB` accuracy by `-10.00 pp` below gain-matched M3 (`55.00%` vs `65.00%`, slashing `SAD` recall to `25.0%`).
2. **Audio preprocessing defects:** Unconditional fixed-target gain matching (`0.038`) collapses M3's learned inter-class loudness separation (`ANG` is `7.9×` louder than `NEU` and `5.7×` louder than `SAD` in training), reducing clean `n = 40` accuracy from `77.50%` to `65.00%` (`-12.50 pp`) and full `n = 176` accuracy from `81.25%` to `77.27%`, while causal 65 Hz high-pass filtering adds phase-dispersion crest/F0-jitter distortion (`-5.00 pp` on `n = 40`).
3. **Broken `DIS` / Confused architecture:** M3 is strictly 5-class; `voice_engine_v3_5_live.py` achieves `0/8` (`0.0%`) on `DIS` at `1.0x` (`0/32` across all Actors 21–24 `DIS` clips) and maps `7/8` (`87.5%`) to `ANG`. Furthermore, RAVDESS code `07` is acted **Disgust**, not elderly **Confusion**.
4. **No production deployment justified:** Even untouched M3 (`77.50%` on `n = 40` / `81.25%` on `n = 176` at `1.0x`) collapses to `35.00%` at `-21.94 dB`, was evaluated on development-exposed RAVDESS Actors 21–24 (not virgin external speakers), and has **`n = 0` real Sinhala elderly speech validation**. Any future redesign must train a gain-invariant 5-class acoustic backbone/head (with random gain augmentation rather than post-hoc fixed-RMS flattening), drop heuristic prosody overrides and RAVDESS `07 -> Confused` remapping, and undergo independent unseen-speaker + IRB-approved Sinhala elderly validation before production consideration.
