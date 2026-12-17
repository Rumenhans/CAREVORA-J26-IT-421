# CAREVORA Phase V3.5 — CPU Latency, Memory (RSS) & Footprint Comparison Report

**Methodology:** Every model variant was loaded and timed in an **isolated fresh Python subprocess** (`25` unseen `48 → 16 kHz` `Actor_21` RAVDESS utterances after `3` warmup runs; CPU-only, `psutil` + Win32 `PeakWorkingSetSize`).

---

## 1. Comprehensive Resource Benchmark Table

| Runtime Variant | Cold Init (ms) | Median Latency (ms) | Mean Latency (ms) | P95 Latency (ms) | Process Baseline RSS (MB) | Post-Load RSS (MB) | Steady RSS (MB) | Peak RSS (MB) | Disk Footprint (MB) |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **`M1_V3_4_FusedFast`** *(No Transformer)* | **54.80** | **38.18** | **38.41** | **43.27** | 184.55 | **187.66** | **187.69** | **207.39** | **1.98** |
| **`M3_ONNX_INT8_6L`** *(ORT CPU, Verified)* | 888.15 | **300.50** | **297.18** | **327.73** | 184.64 | **548.64** | **676.32** | **686.76** | 78.87 |
| **`M3_ONNX_FP32_6L`** *(ORT CPU)* | 595.01 | 371.76 | 363.03 | 400.50 | 184.55 | 667.48 | 796.76 | 806.46 | 201.40 |
| **`M3_PyTorch_PreSerialized_INT8_6L`** | 1,757.53 | 354.36 | 358.56 | 421.67 | 184.38 | 853.73 | 976.04 | 1,067.22 | **78.72** |
| **`M3_PyTorch_Eager_INT8_6L`** *(V3.3 Base)* | 1,015.58 | 364.25 | 368.69 | 432.96 | 183.89 | 923.79 | 1,064.29 | 1,144.07 | 364.33 |
| **`M3_PyTorch_FP32_6L`** | 405.48 | 400.98 | 413.13 | 469.63 | 184.48 | 482.98 | 796.30 | 886.42 | 364.33 |
| **`M4_PyTorch_INT8_8L`** *(Ref 8L)* | 1,282.62 | 506.05 | 505.70 | 613.08 | 184.09 | 1,093.87 | 1,217.86 | 1,293.16 | 364.33 |

*(ONNX artifact split: `M3_ONNX_INT8_6L` = `75.37 MB` backbone + `3.50 MB` sklearn head = `78.87 MB`; `M3_ONNX_FP32_6L` = `197.90 MB` + `3.50 MB` = `201.40 MB`.)*

---

## 2. Quantified Memory & Latency Improvements

1. **`M3_ONNX_INT8_6L` vs. Original Eager PyTorch `M3` (`V3.3`):**
   - **Peak RSS dropped `-457.31 MB` (`-40.0%`, `1,144.07 → 686.76 MB`).**
   - **Steady-state RSS dropped `-387.97 MB` (`-36.5%`, `1,064.29 → 676.32 MB`).**
   - **Median CPU latency dropped `-63.75 ms` (`-17.5%`, `364.25 → 300.50 ms`), P95 dropped `-105.23 ms` (`-24.3%`).**
   - **Serialized disk size dropped `-78.4%` (`364.33 → 78.87 MB`).**
2. **`M3_ONNX_INT8_6L` vs. Pre-Serialized PyTorch INT8 (`V3.4`):**
   - **Eliminated PyTorch oneDNN weight-repacking overhead:** Peak RSS dropped **`-380.46 MB` (`1,067.22 → 686.76 MB`, `-35.7%`)** and Steady RSS dropped **`-299.72 MB` (`976.04 → 676.32 MB`)**, while cutting **cold startup in half (`1,757.53 → 888.15 ms`, `-49.5%`)** and improving **median latency (`354.36 → 300.50 ms`, `-15.2%`)**.
3. **`M1_V3_4_FusedFast` Unmatched Lightweight Profile:**
   - Uses **`3.31×` less Peak RAM (`207.39 MB` vs `686.76 MB`)**, **`7.87×` lower median CPU latency (`38.18 ms` vs `300.50 ms`)**, and **`39.8×` smaller disk footprint (`1.98 MB` vs `78.87 MB`)** than even the optimized ONNX INT8 transformer.
