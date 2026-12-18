# CAREVORA — Phase V4.1: Production Safety, SHA-256 Integrity & Regression Verification Report

**Pre-Run Safety Manifest:** [phase_v4_1_safety_manifest_pre.json](file:///c:/Users/HP/Downloads/CAREVORA-J26-IT-421-main%20(1)/CAREVORA-J26-IT-421-main/carevora-ai-service/experimental_phase_v4_1/outputs/phase_v4_1_safety_manifest_pre.json) (`2026-12-17T14:23:27Z`)  
**Post-Run Safety Manifest:** [phase_v4_1_safety_manifest_post.json](file:///c:/Users/HP/Downloads/CAREVORA-J26-IT-421-main%20(1)/CAREVORA-J26-IT-421-main/carevora-ai-service/experimental_phase_v4_1/outputs/phase_v4_1_safety_manifest_post.json) (`2026-12-17T14:49:22Z`)  
**Independent Cross-Check Script:** [verify_safety_v3_5.py](file:///c:/Users/HP/Downloads/CAREVORA-J26-IT-421-main%20(1)/CAREVORA-J26-IT-421-main/carevora-ai-service/experimental_phase_v3_5/scripts/verify_safety_v3_5.py)

---

## 1. Executive Production Safety Verification Summary

| Mandatory Safety Invariant | Pre-Run Check (`14:23:27Z`) | Post-Run Check (`14:49:22Z`) | Verification Method |
| :--- | :---: | :---: | :--- |
| **`DEFAULT_VOICE_PIPELINE`** | `"legacy"` | **`"legacy"`** | `run_v4_1_safety_and_dataset_audit.py` + `verify_safety_v3_5.py` |
| **`pilot_voice_config.json` -> `pilot_enabled`** | `false` | **`false`** | `run_v4_1_safety_and_dataset_audit.py` + `verify_safety_v3_5.py` |
| **Protected Production SHA-256 Digests (`16` files)** | `16 / 16` exact match | **`16 / 16` exact match** | Dual independent SHA-256 checks |
| **Frozen V3.9 Artifact SHA-256 Digests (`13` files)** | `13 / 13` exact match | **`13 / 13` exact match** | `run_v4_1_safety_and_dataset_audit.py` |
| **Production Code (`main.py`, `audio_analyzer.py`, `models/`, `carevora-backend/`, Flutter `lib/`)** | Untouched | **`0` modifications** | `git status --short` verified empty |
| **Experimental Isolation (`experimental_phase_v4_1/`)** | Isolated | **100% isolated** | Zero imports or connections from production |
| **Existing Production & V3.1 AI Regression Tests** | — | **`36 / 36` PASS (`16.115 s`)** | `unittest` (`test_vocal_emotion_analysis.py`, `test_voice_pipeline_v3_1.py`, `test_ai_service.py`) |
| **Isolated Phase V4.1 Unit & Governance Tests** | — | **`7 / 7` PASS (`2.811 s`)** | `experimental_phase_v4_1/tests/test_v4_1_experimental_engine.py` |
| **Production Deployment / Rollout Status** | **NOT DEPLOYED** | **NOT DEPLOYED** | No production hookups created |

---

## 2. Verified Pre- & Post-Run SHA-256 Digests — 16 Protected Production Files

All 16 protected production source, configuration, and trained model files matched bit-for-bit before and after Phase V4.1 execution:

| # | Protected Production File | Verified SHA-256 Digest | Pre / Post Match |
| :-: | :--- | :--- | :---: |
| 1 | `carevora-ai-service/audio_analyzer.py` | `f6db5f259c7c1f02baea068f753a8b06b64ce5f91a6afd97a7852bc2022116c7` | `MATCH` / `MATCH` |
| 2 | `carevora-ai-service/main.py` | `2adf6067a6f8176bad5e47b382b29577c93b19039932ccfc6ac0e6a374fdf635` | `MATCH` / `MATCH` |
| 3 | `carevora-ai-service/pilot_voice_config.json` | `d2cdba0a6fb9ad65d6843626872afaec74fd3240f4fd5ff423b805dda4d9a617` | `MATCH` / `MATCH` |
| 4 | `carevora-ai-service/models/carevora_vocal_model.joblib` | `5de3753c81f247858b1a4250a20faf8cb19bf747a8682449af66d0a22659b5bd` | `MATCH` / `MATCH` |
| 5 | `carevora-ai-service/models/carevora_vocal_ravdess_model.joblib` | `5cfce6932ecef4d3866fca4d5ba0a4a5aaec83f72c6371679b5bb9de44a4bb79` | `MATCH` / `MATCH` |
| 6 | `carevora-ai-service/models/carevora_vocal_sinhala_model.joblib` | `da77fd7b2a05710b4e668e0d15c48e49e5e046deda9188fe3773aebd2d457cea` | `MATCH` / `MATCH` |
| 7 | `carevora-ai-service/models/carevora_high_risk_model.joblib` | `3fbb37673efeb61c24a3a0bf896f2b1008ee56ba5c0a7e1d206bff060b0d383c` | `MATCH` / `MATCH` |
| 8 | `carevora-ai-service/models/carevora_trajectory_model.joblib` | `3258cb263cc51c2c5b05538daf1dca3042e462c9ded6610ec9a026344ccf56bb` | `MATCH` / `MATCH` |
| 9 | `carevora-ai-service/models/carevora_cognitive_model.joblib` | `cd844046d7953594aa3476d71f2f9791e0a1cbc18bca0b53c42aad5c3e807236` | `MATCH` / `MATCH` |
| 10 | `carevora-ai-service/models/face_detection_yunet_2023mar.onnx` | `8f2383e4dd3cfbb4553ea8718107fc0423210dc964f9f4280604804ed2552fa4` | `MATCH` / `MATCH` |
| 11 | `carevora-ai-service/clean_seed_emotion.pth` | `9ca95cd5cdc25bca58786590bc93a18383419b1ec87b13a3ee162bbe1e9a8573` | `MATCH` / `MATCH` |
| 12 | `carevora-ai-service/emotion_model.pth` | `5b320e3a5aba0390c0d2ff758167297eed1c1c99d4488c4fac553b295b90012a` | `MATCH` / `MATCH` |
| 13 | `carevora-ai-service/emotion_model_checkpoint.pth` | `0a494ad1af12f834151560e121c9ce62e6d34cc742abcea773d05296cb279cb3` | `MATCH` / `MATCH` |
| 14 | `carevora-ai-service/emotion_model_synthetic.pth` | `c0b414c97adcb3915e4c14da73cb59d388a9e59c68267e2f5a2722f7970a1ef7` | `MATCH` / `MATCH` |
| 15 | `carevora-ai-service/emotion_synthetic_calibrator.joblib` | `f4ac4557f9e470930c888bd20ad2db4b661ae33a03e001f6a7575a253e3c43b6` | `MATCH` / `MATCH` |
| 16 | `carevora-ai-service/resnet18_emotion_synthetic.pth` | `e08186942310bf704730c938f802b711e3ccfb43b25f4b27c74e3f377b023d95` | `MATCH` / `MATCH` |

---

## 3. Verified Pre- & Post-Run SHA-256 Digests — 13 Frozen V3.9 Baseline Artifacts

All 13 frozen V3.9 engine, benchmark, report, and supporting model files matched bit-for-bit before and after Phase V4.1 execution:

| # | Frozen V3.9 / Reference Artifact | Verified SHA-256 Digest | Pre / Post Match |
| :-: | :--- | :--- | :---: |
| 1 | `experimental_phase_v3_9/phase_v3_9_fast_voice_engine.py` | `c4d49ad257ee18589184b5fda3949ff4bf618985b425172bdd6e63b4f4e5ae04` | `MATCH` / `MATCH` |
| 2 | `experimental_phase_v3_9/run_phase_v3_9_benchmarks.py` | `2a0ecaa7cdab2b4aba3a016c67f80340ea4c4c3cee06f230337a37a7f2d0d31f` | `MATCH` / `MATCH` |
| 3 | `experimental_phase_v3_9/artifacts/m3_w2v_6l_int8_opt.onnx` | `fa933e2384579e443ff4599d19e756d5376bb4fc1fd01ffe11ad801ced39a9ba` | `MATCH` / `MATCH` |
| 4 | `experimental_phase_v3_9/outputs/phase_v3_9_benchmark_results.json` | `011d7882fbe3330c5af7d50d43a95f6f25354d04f70f7eb1c9a1f39f7cecc106` | `MATCH` / `MATCH` |
| 5 | `experimental_phase_v3_9/phase_v3_9_model_comparison.md` | `779854f7b00128748e07040b9dba5dc9448cca44b0c6b60e4aa45e04655b3e5f` | `MATCH` / `MATCH` |
| 6 | `experimental_phase_v3_9/phase_v3_9_accuracy_report.md` | `85b7c75c14d556508664690c53369bfa7a4163f59624cee5b640d920606c19c0` | `MATCH` / `MATCH` |
| 7 | `experimental_phase_v3_9/phase_v3_9_latency_benchmark.md` | `75e1164dba3a2874ed6a06137198f18ef0ce7affeb99f97a161f4a08d34746d5` | `MATCH` / `MATCH` |
| 8 | `experimental_phase_v3_9/phase_v3_9_confidence_calibration_report.md` | `9cca30685eb9731021f3cf12cf13c67a87e895150b97df7772e6be7d0ca6a437` | `MATCH` / `MATCH` |
| 9 | `experimental_phase_v3_9/phase_v3_9_sinhala_compatibility_report.md` | `0a429f85c4559aa93bc8b35b2da3ecf7b9ff3a012200d202a3152e0b7c2631dc` | `MATCH` / `MATCH` |
| 10 | `experimental_phase_v3_9/phase_v3_9_integration_readiness.md` | `b9b76d2980ce841c648e193c981d5501f75f022aebab01b480318f205e70858a` | `MATCH` / `MATCH` |
| 11 | `experimental_phase_v3_5/artifacts/m3_w2v_6l_int8.onnx` | `a3926a5e8be0036c38fbc6bf30bdebeeaf0c522d03801534716a1039ec112472` | `MATCH` / `MATCH` |
| 12 | `experimental_phase_v3_4/artifacts/m3_head_6l.joblib` | `423c5dcc5b90174d503c99f6c1df863df6989220e0d1bdd5f9fc8a31e6c8dc6d` | `MATCH` / `MATCH` |
| 13 | `experimental_phase_v3_4/artifacts/m1_fast_5c.joblib` | `cdbc6d5893de67f76cf89f4c7101f023ab9cc2391e517f458ab974fbe552bb5a` | `MATCH` / `MATCH` |

---

## 4. Regression & Isolation Test Suite Verification

1. **Existing AI Service Regression Suite (`36 / 36` Passed in `16.115 s`):**
   - `tests/test_vocal_emotion_analysis.py` (`18/18 OK`)
   - `tests/test_voice_pipeline_v3_1.py` (`9/9 OK`, including legacy default, malformed config fail-safe, ContextVar concurrency isolation, consent enforcement, and SHA-256 integrity)
   - `tests/test_ai_service.py` (`9/9 OK`)
2. **Phase V4.1 Experimental Engine & Governance Suite (`7 / 7` Passed in `2.811 s`):**
   - Verified `216D` exact `0.0` parity on base `198D`, signal QC (`INVALID_AUDIO` / `NO_SPEECH`), `16 kHz PCM16` determinism, `OUT_OF_DOMAIN` detection on tones and unadapted Sinhala, `UNCERTAIN` gating, non-bypassable `ResearchInvocationContext` ethics gate, and zero runtime imports of `torch`/`transformers`/`cv2`/`audio_analyzer`.
3. **Production Safety Verdict:** **PASSED (`100%` isolated, zero production risk, zero deployment).**
