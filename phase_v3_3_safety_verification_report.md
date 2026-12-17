# CAREVORA — Phase V3.3 Regression and Production Safety Verification Report

**Status:** PASSED (`0` failures, `0` skipped tests, `protected_artifacts_sha256_unchanged: true`, production defaults preserved).

## 1. Production Safety Lock Verification

- `carevora-ai-service/audio_analyzer.py`: `DEFAULT_VOICE_PIPELINE = "legacy"` (unchanged)
- `carevora-ai-service/pilot_voice_config.json`: `"global_default": "legacy"`, `"pilot_enabled": false`, `"require_server_consent": true` (unchanged)
- All Phase V3.3 code, caches, checkpoints, and outputs are strictly isolated inside `carevora-ai-service/experimental_phase_v3_3/`. No production files or `.joblib`/`.pth`/`.onnx` model weights were touched.

## 2. Protected Artifacts SHA-256 Integrity Check (`16/16` Unchanged)

| Artifact | Verified SHA-256 Digest | Status |
| :--- | :--- | :---: |
| `carevora-ai-service/audio_analyzer.py` | `F6DB5F259C7C1F02BAEA068F753A8B06B64CE5F91A6AFD97A7852BC2022116C7` | Unchanged |
| `carevora-ai-service/main.py` | `2ADF6067A6F8176BAD5E47B382B29577C93B19039932CCFC6AC0E6A374FDF635` | Unchanged |
| `carevora-ai-service/pilot_voice_config.json` | `D2CDBA0A6FB9AD65D6843626872AFAEC74FD3240F4FD5FF423B805DDA4D9A617` | Unchanged |
| `carevora-ai-service/models/carevora_vocal_model.joblib` | `5DE3753C81F247858B1A4250A20FAF8CB19BF747A8682449AF66D0A22659B5BD` | Unchanged |
| `carevora-ai-service/models/carevora_vocal_ravdess_model.joblib` | `5CFCE6932ECEF4D3866FCA4D5BA0A4A5AAEC83F72C6371679B5BB9DE44A4BB79` | Unchanged |
| `carevora-ai-service/models/carevora_vocal_sinhala_model.joblib` | `DA77FD7B2A05710B4E668E0D15C48E49E5E046DEDA9188FE3773AEBD2D457CEA` | Unchanged |
| `carevora-ai-service/models/carevora_high_risk_model.joblib` | `3FBB37673EFEB61C24A3A0BF896F2B1008EE56BA5C0A7E1D206BFF060B0D383C` | Unchanged |
| `carevora-ai-service/models/carevora_trajectory_model.joblib` | `3258CB263CC51C2C5B05538DAF1DCA3042E462C9DED6610EC9A026344CCF56BB` | Unchanged |
| `carevora-ai-service/models/carevora_cognitive_model.joblib` | `CD844046D7953594AA3476D71F2F9791E0A1CBC18BCA0B53C42AAD5C3E807236` | Unchanged |
| `carevora-ai-service/models/face_detection_yunet_2023mar.onnx` | `8F2383E4DD3CFBB4553EA8718107FC0423210DC964F9F4280604804ED2552FA4` | Unchanged |
| `carevora-ai-service/clean_seed_emotion.pth` | `9CA95CD5CDC25BCA58786590BC93A18383419B1EC87B13A3EE162BBE1E9A8573` | Unchanged |
| `carevora-ai-service/emotion_model.pth` | `5B320E3A5ABA0390C0D2FF758167297EED1C1C99D4488C4FAC553B295B90012A` | Unchanged |
| `carevora-ai-service/emotion_model_checkpoint.pth` | `0A494AD1AF12F834151560E121C9CE62E6D34CC742ABCEA773D05296CB279CB3` | Unchanged |
| `carevora-ai-service/emotion_model_synthetic.pth` | `C0B414C97ADCB3915E4C14DA73CB59D388A9E59C68267E2F5A2722F7970A1EF7` | Unchanged |
| `carevora-ai-service/emotion_synthetic_calibrator.joblib` | `F4AC4557F9E470930C888BD20AD2DB4B661AE33A03E001F6A7575A253E3C43B6` | Unchanged |
| `carevora-ai-service/resnet18_emotion_synthetic.pth` | `E08186942310BF704730C938F802B711E3CCFB43B25F4B27C74E3F377B023D95` | Unchanged |

## 3. Regression Test Execution (`python -m unittest ... -v`)

Command executed in `carevora-ai-service` (`OPENBLAS_NUM_THREADS=1`):

```text
python -m unittest tests.test_vocal_emotion_analysis tests.test_voice_pipeline_v3_1 tests.test_phase4_reliability -v
```

- **Result:** `Ran 33 tests in 19.087s — OK` (`0` failures, `0` skips).
  - `tests.test_vocal_emotion_analysis`: `18/18` passed.
  - `tests.test_voice_pipeline_v3_1`: `9/9` passed (confirming `DEFAULT_VOICE_PIPELINE == "legacy"`, `pilot_enabled == False`, malformed config fail-safe, adaptive VAD safety, forged/revoked consent protection, concurrent `ContextVar` isolation, and SHA-256 integrity).
  - `tests.test_phase4_reliability`: `6/6` passed.

## 4. Phase V3.3 Negative Non-Speech Safety Gate (`n = 60` Fixtures)

- Digital silence (`15/15`), broadband white noise (`15/15`), stationary 50/60 Hz AC hum (`15/15`), and impulsive transient clicks (`15/15`): **60/60 (`100.0%`) rejected** by `P2 Adaptive VAD/SNR Gate`, `V3.1`, and `Legacy`.
