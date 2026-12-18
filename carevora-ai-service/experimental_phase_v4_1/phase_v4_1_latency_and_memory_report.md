# CAREVORA — Phase V4.1: CPU Latency, Memory Footprint & Determinism Report

**Measurement Source:** [phase_v4_1_latency_memory_results.json](file:///c:/Users/HP/Downloads/CAREVORA-J26-IT-421-main%20(1)/CAREVORA-J26-IT-421-main/carevora-ai-service/experimental_phase_v4_1/outputs/phase_v4_1_latency_memory_results.json)  
**Measurement Protocol:** Fresh isolated CPU-only subprocess (`--bench-worker` inside [run_v4_1_experiments_and_benchmarks.py](file:///c:/Users/HP/Downloads/CAREVORA-J26-IT-421-main%20(1)/CAREVORA-J26-IT-421-main/carevora-ai-service/experimental_phase_v4_1/scripts/run_v4_1_experiments_and_benchmarks.py)), `OPENBLAS_NUM_THREADS=1`, `ort_intra_threads=6`, `n = 30` balanced clips across 5 classes, strictly separating **audio recording duration** from **AI processing time**.

---

## 1. Benchmark Hardware & Environment Specifications

| Hardware / Environment Dimension | Measured Specification |
| :--- | :--- |
| **Operating System** | `Windows-11-10.0.26300-SP0` |
| **CPU** | `Intel64 Family 6 Model 154 Stepping 4, GenuineIntel` |
| **CPU Cores (Physical / Logical)** | `10` physical / `12` logical |
| **Total System RAM** | `16.84 GB` |
| **Execution Provider** | CPU-only (`onnxruntime` `CPUExecutionProvider`, `ORT_DISABLE_ALL` on pre-optimized INT8 graph) |
| **Heavy Runtime Libraries Loaded** | **`[]` (ZERO)** — `torch`, `transformers`, `cv2`, and production `audio_analyzer` are never imported |

---

## 2. Cold Start, Warm Inference Latency & Recording-Duration Separation (`n = 30` Clips)

| Timing Metric | Measured V4.1 Value | Notes / Interpretation |
| :--- | :---: | :--- |
| **Mean Audio Recording Duration** *(NOT AI latency)* | `3,716.0 ms` (`3.72 s`) | Real-time utterance duration spoken by the speaker; strictly separated from backend compute time. |
| **Engine Cold Initialization** (`ONNX + joblib load`) | **`489.48 ms`** | Sub-0.5 s startup in fresh CPU subprocess. |
| **One-Time Warmup Call** (`2.0 s` synth audio) | `143.46 ms` | Initializes ONNX memory arena and worker thread. |
| **48 kHz WAV Input — Warm Median AI Latency** | **`245.75 ms`** | Includes WAV decode + 48->16 kHz polyphase resample + concurrent 216D + ONNX INT8 + OOD + Calibration. |
| **48 kHz WAV Input — Warm P95 AI Latency** | **`290.40 ms`** | Sub-300 ms tail latency on full 48 kHz studio WAVs. |
| **16 kHz PCM16 Input (AudioWorklet) — Warm Median AI Latency** | **`241.43 ms`** | Zero-resampling path directly matching browser 16 kHz AudioWorklet PCM16 payload (`~0.065×` real-time factor!). |
| **16 kHz PCM16 Input (AudioWorklet) — Warm P95 AI Latency** | **`335.21 ms`** | Well within interactive `< 500 ms` responsiveness envelope on CPU. |

---

## 3. Memory Usage, Disk Footprint & Exact Determinism

| Resource / Reliability Metric | Measured V4.1 Value |
| :--- | :---: |
| **Process RSS Before Engine Load** | `164.64 MB` |
| **Process RSS Immediately After Engine Load** | `279.80 MB` |
| **Process RSS Steady-State (Post-30 Clips)** | `397.56 MB` |
| **Process Peak RSS (Fresh Subprocess)** | **`410.09 MB`** *(64% lower than V3.3 eager PyTorch `1,141.94 MB`)* |
| **Total Artifact Size on Disk** (`m3_w2v_6l_int8_opt.onnx` + `v4_1_selected_engine.joblib`) | **`80.25 MB`** |
| **10-Call Repeated Identical Input Determinism** | **`true` (`exact` — `1` unique label, confidence spread = `0.0`)** |

---

## 4. Performance Comparison Context (V4.1 vs. Frozen V3.9 Reference)

- **Added Capability Cost:** Extending V3.9's `198D` pipeline with `18` Sinhala/SAD-NEU formant/glottal/temporal features, a 4-estimator fusion + acoustic meta-ensemble, and the `PCA-32` Mahalanobis + orthogonal reconstruction OOD detector keeps warm CPU latency around **`241–246 ms` median** (`~15.4×` faster than real-time on a `3.72 s` clip), cold start at **`489.48 ms`**, and Peak RSS at **`410.09 MB`** with **zero PyTorch/Transformers overhead**.
- **Suitability for Future Lightweight Deployment (Post-Validation):** Hardware resource efficiency is well within CAREVORA's CPU-only server budget; however, latency/memory readiness does **not** override the `INSUFFICIENT_DATA_FOR_SINHALA_EMOTION_ACCURACY_VALIDATION` and `NOT_VERIFIED` ethics deployment gates.
