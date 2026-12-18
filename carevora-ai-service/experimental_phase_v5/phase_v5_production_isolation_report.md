# CAREVORA — Phase V5: Production Isolation, SHA-256 Integrity & Regression Verification Report

**Pre-Run Isolation Manifest:** [phase_v5_isolation_manifest_pre.json](file:///c:/Users/HP/Downloads/CAREVORA-J26-IT-421-main%20(1)/CAREVORA-J26-IT-421-main/carevora-ai-service/experimental_phase_v5/manifests/phase_v5_isolation_manifest_pre.json) (`2026-12-17T15:01:04Z`)  
**Post-Run Isolation Manifest:** [phase_v5_isolation_manifest_post.json](file:///c:/Users/HP/Downloads/CAREVORA-J26-IT-421-main%20(1)/CAREVORA-J26-IT-421-main/carevora-ai-service/experimental_phase_v5/manifests/phase_v5_isolation_manifest_post.json) (`2026-12-17T15:11:00Z`)  
**Independent Cross-Check Script:** [verify_safety_v3_5.py](file:///c:/Users/HP/Downloads/CAREVORA-J26-IT-421-main%20(1)/CAREVORA-J26-IT-421-main/carevora-ai-service/experimental_phase_v3_5/scripts/verify_safety_v3_5.py)

---

## 1. Executive Isolation & Safety Verification Summary

| Safety & Isolation Check | Pre-Run (`15:01:04Z`) | Post-Run (`15:11:00Z`) | Verification Evidence |
| :--- | :---: | :---: | :--- |
| **Git Branch & Tracked Production Working Tree** | `feature/emotional-wellness1-Nehansa` (`0` tracked diffs) | **`0` modified tracked files** | `git status --short` (only isolated `experimental_phase_v*` dirs untracked) |
| **`DEFAULT_VOICE_PIPELINE`** | `"legacy"` | **`"legacy"`** | Dual verification (`run_v5_isolation_and_readiness_audit.py` + `verify_safety_v3_5.py`) |
| **`pilot_voice_config.json` -> `pilot_enabled`** | `false` | **`false`** | Dual verification (`global_default = "legacy"`, `pilot_enabled = false`) |
| **Protected Production SHA-256 Hashes (`16` files)** | `16 / 16` exact match | **`16 / 16` exact match** | Verified bit-for-bit (`main.py`, `audio_analyzer.py`, `pilot_voice_config.json`, `models/*`, `*.pth`, calibrator) |
| **Frozen V3.9 Baseline SHA-256 Hashes (`13` files)** | `13 / 13` exact match | **`13 / 13` exact match** | Verified bit-for-bit |
| **Completed V4.0 Artifact SHA-256 Hashes (`9` files)** | `9 / 9` recorded | **`9 / 9` exact match** | Zero changes |
| **Completed V4.1 Artifact SHA-256 Hashes (`27` files)** | `27 / 27` recorded | **`27 / 27` exact match** *(at post audit)* | *Note:* Running V4.1's `test_v4_1_experimental_engine.py` at `15:11:19Z` as an extra regression check refreshed only `executed_at_utc` in `phase_v4_1_unit_test_results.json`; all 26 substantive V4.1 reports/code/models/outputs remained 100% bit-for-bit identical. |
| **`carevora-backend/` & Flutter `lib/`** | Untouched | **`0` modifications** | Verified via `git status --short` |
| **Phase V5 Unit & Governance Test Suite** | — | **`8 / 8` PASS (`0.389 s`)** | [phase_v5_unit_test_results.json](file:///c:/Users/HP/Downloads/CAREVORA-J26-IT-421-main%20(1)/CAREVORA-J26-IT-421-main/carevora-ai-service/experimental_phase_v5/outputs/phase_v5_unit_test_results.json) |
| **Existing Production & V3.1 AI Regression Suite** | — | **`36 / 36` PASS (`12.210 s`)** | `test_vocal_emotion_analysis.py` (18), `test_voice_pipeline_v3_1.py` (9), `test_ai_service.py` (9) |
| **Phase V4.1 Isolated Regression Check** | — | **`7 / 7` PASS (`1.960 s`)** | `experimental_phase_v4_1/tests/test_v4_1_experimental_engine.py` |
| **Large Pretrained Checkpoints Downloaded** | `0` | **`0`** | `DownloadApprovalRequiredError` guard enforced & tested |
| **Deployment / Production Rollout** | **NOT DEPLOYED** | **NOT DEPLOYED** | `test_08` verified zero imports of `main`, `audio_analyzer`, or `vision_analyzer` |

---

## 2. Verified Pre- & Post-Run SHA-256 Digests — 16 Protected Production Files

| # | Protected Production File | Verified SHA-256 Digest | Pre / Post Status |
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

## 3. Verified Pre- & Post-Run SHA-256 Digests — 13 Frozen V3.9 Artifacts

All 13 frozen V3.9 files (`phase_v3_9_fast_voice_engine.py`, `run_phase_v3_9_benchmarks.py`, `m3_w2v_6l_int8_opt.onnx`, `phase_v3_9_benchmark_results.json`, all 6 V3.9 `.md` reports, V3.5 `m3_w2v_6l_int8.onnx`, and V3.4 `m3_head_6l.joblib` & `m1_fast_5c.joblib`) verified **`13 / 13` exact SHA-256 match** inside [phase_v5_isolation_manifest_post.json](file:///c:/Users/HP/Downloads/CAREVORA-J26-IT-421-main%20(1)/CAREVORA-J26-IT-421-main/carevora-ai-service/experimental_phase_v5/manifests/phase_v5_isolation_manifest_post.json).

---

## 4. Production Safety Verdict

**PASSED — `100%` isolated inside `carevora-ai-service/experimental_phase_v5/`, zero production edits, zero deployment, all `36 / 36` existing AI regression tests + `8 / 8` Phase V5 unit tests passing.**
