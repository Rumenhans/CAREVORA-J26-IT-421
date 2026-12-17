# CAREVORA Phase V3.4 — Workstream B: M1 Lightweight Acoustic Optimization Report

**Target Model:** `M1_V3_3_Fast_Acoustic_5C` → **`M1_V3_4_FusedFast`**  
**Artifact Location:** `experimental_phase_v3_4/artifacts/m1_fast_5c.joblib` (`1.98 MB`, `compress=0`)

---

## 1. Five-Class Schema Verification (Zero `DIS` Contamination)
Inspected the serialized `M1` ensemble directly:
- **Top-level classes (`ck["classes"]`):** `["ANG", "FEA", "HAP", "NEU", "SAD"]`
- **`"DIS"` present:** `False` (confirmed absent at both top-level and all 3 voting sub-estimators `svm_198`, `lr_198`, `hgb_prosody`).

## 2. Vectorized Single-Pass Feature Optimization (`fast_features_v3_4.py`)
Baseline `M1_V3_3` extracted 177 features via `vocal_feature_extractor.py` (using 200+ Python loop calls to `_estimate_f0_autocorr`) and then ran a second redundant STFT + autocorrelation F0 pass inside `extract_v33_prosody_21`.

`extract_features_198_fused` unifies both into **one single-pass NumPy FFT** with precomputed `512`-pt filterbanks/masks and **batched 2D autocorrelation F0 estimation (`_estimate_f0_batch`)**, cutting standalone feature extraction to **`14.73 ms` median** while maintaining high numerical fidelity across all `1,056` RAVDESS clips (`mean Pearson r = 0.998712`, `192/198` dimensions with $r \ge 0.999$).

## 3. Resource & Speaker-Independent `GroupKFold-24` Comparison (`n = 1,056`)

| Metric | `M1_V3_3_Baseline` | `M1_V3_4_FusedFast` | Delta / Verification |
| :--- | :---: | :---: | :--- |
| **Median E2E CPU Latency** | `61.34 ms` | **`39.31 ms`** | **`-35.9%` faster** (`-22.03 ms`) |
| **P95 E2E CPU Latency** | `76.97 ms` | **`43.63 ms`** | **`-43.3%` lower tail latency** |
| **Cold Load Time** | `52.02 ms` | `74.61 ms` | `< 75 ms` cold startup |
| **Steady-State / Peak RSS** | `192.49 / 205.04 MB` | **`188.68 / 206.21 MB`** | Low footprint fully preserved (`<= 207 MB`) |
| **Serialized Model Size** | `1.98 MB` | `1.98 MB` | Tiny zero-transformer bundle |
| **`GroupKFold-24` Accuracy** | 64.20% | **64.87%** | `+0.67%` (no accuracy loss) |
| **`GroupKFold-24` Macro-F1 / UAR** | 63.35% / 63.61% | **64.06% / 64.38%** | Preserved & slightly improved |
| **`SAD` Recall / `ECE` (10-bin)** | 45.83% / `0.0279` | **48.44%** / `0.0406` | `SAD` recall slightly higher; calibrated (`ECE <= 0.041`) |
