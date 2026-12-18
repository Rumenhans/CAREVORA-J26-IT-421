# CAREVORA — Phase V4.0: V3.9 Baseline Freeze & Artifact Integrity Record

**Freeze Timestamp (UTC):** `2026-12-17T14:01:29.215586+00:00`  
**Machine-Readable Manifest:** `carevora-ai-service/experimental_phase_v4_0/outputs/phase_v4_0_v3_9_freeze_manifest.json`  
**Isolation Guarantee:** The complete Phase V3.9 directory (`carevora-ai-service/experimental_phase_v3_9/`) and all underlying M3/M1 model artifacts are frozen read-only. All V4.0 scripts, outputs, and reports reside exclusively inside `carevora-ai-service/experimental_phase_v4_0/`.

---

## 1. Frozen V3.9 Engine, Benchmark & Model Artifact SHA-256 Registry (`13 / 13` Artifacts)

| # | Relative Path (`carevora-ai-service/...`) | Size (MB) | Exact SHA-256 Digest |
| :---: | :--- | :---: | :--- |
| **1** | `experimental_phase_v3_9/phase_v3_9_fast_voice_engine.py` | `0.0494` | `c4d49ad257ee18589184b5fda3949ff4bf618985b425172bdd6e63b4f4e5ae04` |
| **2** | `experimental_phase_v3_9/run_phase_v3_9_benchmarks.py` | `0.0395` | `2a0ecaa7cdab2b4aba3a016c67f80340ea4c4c3cee06f230337a37a7f2d0d31f` |
| **3** | `experimental_phase_v3_9/artifacts/m3_w2v_6l_int8_opt.onnx` | `75.2646` | `fa933e2384579e443ff4599d19e756d5376bb4fc1fd01ffe11ad801ced39a9ba` |
| **4** | `experimental_phase_v3_9/outputs/phase_v3_9_benchmark_results.json` | `0.0234` | `011d7882fbe3330c5af7d50d43a95f6f25354d04f70f7eb1c9a1f39f7cecc106` |
| **5** | `experimental_phase_v3_9/phase_v3_9_model_comparison.md` | `0.0049` | `779854f7b00128748e07040b9dba5dc9448cca44b0c6b60e4aa45e04655b3e5f` |
| **6** | `experimental_phase_v3_9/phase_v3_9_accuracy_report.md` | `0.0058` | `85b7c75c14d556508664690c53369bfa7a4163f59624cee5b640d920606c19c0` |
| **7** | `experimental_phase_v3_9/phase_v3_9_latency_benchmark.md` | `0.0049` | `75e1164dba3a2874ed6a06137198f18ef0ce7affeb99f97a161f4a08d34746d5` |
| **8** | `experimental_phase_v3_9/phase_v3_9_confidence_calibration_report.md` | `0.0046` | `9cca30685eb9731021f3cf12cf13c67a87e895150b97df7772e6be7d0ca6a437` |
| **9** | `experimental_phase_v3_9/phase_v3_9_sinhala_compatibility_report.md` | `0.0045` | `0a429f85c4559aa93bc8b35b2da3ecf7b9ff3a012200d202a3152e0b7c2631dc` |
| **10** | `experimental_phase_v3_9/phase_v3_9_integration_readiness.md` | `0.0040` | `b9b76d2980ce841c648e193c981d5501f75f022aebab01b480318f205e70858a` |
| **11** | `experimental_phase_v3_5/artifacts/m3_w2v_6l_int8.onnx` | `75.3699` | `a3926a5e8be0036c38fbc6bf30bdebeeaf0c522d03801534716a1039ec112472` |
| **12** | `experimental_phase_v3_4/artifacts/m3_head_6l.joblib` | `3.5002` | `423c5dcc5b90174d503c99f6c1df863df6989220e0d1bdd5f9fc8a31e6c8dc6d` |
| **13** | `experimental_phase_v3_4/artifacts/m1_fast_5c.joblib` | `1.9848` | `cdbc6d5893de67f76cf89f4c7101f023ab9cc2391e517f458ab974fbe552bb5a` |

---

## 2. Frozen V3.9 Reference Performance Baseline (Do Not Alter)

| Baseline Metric | V3.9 M3 Forced (`Config C`, `n=1,056`) | V3.9 M3 Confidence-Aware (`Config E`, Accepted `n=921` / `87.22%`) |
| :--- | :---: | :---: |
| **Accuracy (Speaker-Disjoint GKF-24, English RAVDESS)** | `77.46%` (`CI [72.63%, 81.91%]`) | `81.87%` (`CI [77.50%, 85.71%]`) *(All-sub exact: `71.40%`)* |
| **Macro-F1 / UAR** | `77.36%` / `77.50%` | `81.39%` / `81.49%` |
| **SAD Recall / FEA Recall** | `64.58%` / `82.81%` | `67.97%` / `85.00%` |
| **ECE (10-bin, all `1,056`) / Brier** | `0.0333` / `0.3316` | `0.0333` / `0.3316` |
| **Warm Median / P95 AI Latency (3.6 s clips, CPU)** | `170.43` / `185.40 ms` (`16k PCM16`) | `189.40` / `235.98 ms` (`48k WAV`; `220.0` / `262.7 ms` sustained thermal) |
| **Peak RSS Memory** | `389.80 MB` (`-42.7%` vs V3.5) | `389.78 MB` |
| **Genuine Sinhala Elderly Validation** | **`INSUFFICIENT_DATA (n = 0)`** | **`INSUFFICIENT_DATA (n = 0)`** |
