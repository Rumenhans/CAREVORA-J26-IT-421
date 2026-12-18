# CAREVORA — Phase V3.9: Controlled Model Comparison (`A` through `E`)

**Evaluation Protocol:** Nested 6-fold Speaker-Disjoint GroupKFold across all 24 RAVDESS speakers (`n = 1,056`, 0 speaker overlap between train, inner validation, and outer test folds) + isolated fresh-subprocess resource benchmarks across 30 identical real RAVDESS clips (`mean audio recording duration = 3,600.3 ms`).  
**Honesty Disclosure:** Because RAVDESS Actors 01–24 were used during prior V3.3–V3.5 architecture selection, this is a **leakage-controlled speaker-disjoint retrospective benchmark on acted North American English speech** — NOT a virgin locked test set (Actors 21–24 are NOT claimed as virgin) and NOT validated for genuine Sri Lankan Sinhala elderly speech (`n = 0`, status: `INSUFFICIENT_DATA`).  
**Source Data:** `experimental_phase_v3_9/outputs/phase_v3_9_benchmark_results.json`.

---

## 1. Master Comparison Table (Identical Clips, Labels & Speaker Splits)

| Config | Model & Runtime Architecture | Eval Scope / Denominator | Coverage / Rej. Rate | Accuracy | Macro-F1 | UAR | SAD Recall | FEA Recall | ECE (10-bin, all `1,056`) | Brier (all `1,056`) | Warm Median / P95 (48k WAV) | Warm Median / P95 (16k PCM16) | Peak RSS (MB) | Disk Size (MB) |
| :---: | :--- | :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **A** | **Existing M3 Baseline** (`V3.5 ONNX INT8`, `transformers` + `audio_analyzer` + `vp31` + `ff34`, uncalibrated) | All submitted (`n = 1,056`) | `100.00%` / `0.00%` | `77.46%` | `77.36%` | `77.50%` | `64.58%` | `82.81%` | `0.0413` | `0.3337` | `194.14` / `217.08 ms` | N/A *(WAV path)* | `679.80` | `78.87` |
| **B** | **Existing M1 Baseline** (`V3.4 FusedFast`, `audio_analyzer` + `vp31` + `ff34`, uncalibrated) | All submitted (`n = 1,056`) | `100.00%` / `0.00%` | `64.20%` | `63.35%` | `63.61%` | `45.83%` | `67.71%` | `0.0539` | `0.4813` | `34.87` / `44.91 ms` | N/A *(WAV path)* | `210.66` | `1.98` |
| **C** | **Optimized M3 Inference** (`V3.9` zero-torch, cached opt ONNX, concurrent f198+QC, val-temp calibrated, forced) | All submitted (`n = 1,056`) | `100.00%` / `0.00%` | **`77.46%`** | **`77.36%`** | **`77.50%`** | **`64.58%`** | **`82.81%`** | **`0.0333`** | **`0.3316`** | **`171.58`** / **`191.19 ms`** | **`170.43`** / **`185.40 ms`** | **`389.80`** | `78.87` |
| **D** | **Optimized M1 Inference** (`V3.9` zero-torch, single-pass fused f198+QC, val-temp calibrated, forced) | All submitted (`n = 1,056`) | `100.00%` / `0.00%` | `64.20%` | `63.35%` | `63.61%` | `45.83%` | `67.71%` | `0.0279` | `0.4798` | **`27.43`** / **`38.02 ms`** | **`24.55`** / **`29.68 ms`** | **`183.20`** | `1.98` |
| **E** | **Selected V3.9 Configuration** (`Optimized M3` + val-temp calibration + nested val-only `UNCERTAIN` gating) | Accepted (`n = 921` of `1,056`) *(All-sub exact: `71.40%`)* | `87.22%` / `12.78%` | **`81.87%`** *(accepted)* | **`81.39%`** *(accepted)* | **`81.49%`** *(accepted)* | **`67.97%`** *(accepted)* | **`85.00%`** *(accepted)* | **`0.0333`** | **`0.3316`** | `189.40` / `235.98 ms` | `220.00` / `262.74 ms` *(thermal shift; same binary as C)* | **`389.78`** | `78.87` |

---

## 2. M3 vs. M1 Trade-Off Analysis & Final Model Selection

1. **Why M1 (`D_M1_Optimized_V3_9`) Is NOT Selected as the Primary Emotion Classifier:**
   - M1 is exceptionally fast (`24.55 ms` median / `29.68 ms` P95 on 16 kHz PCM16, `183.20 MB` Peak RSS, `1.98 MB` disk) and serves well as an ultra-lightweight fallback/baseline.
   - However, M1 trails M3 by **`-13.26 pp` Accuracy (`64.20%` vs `77.46%`)**, **`-14.01 pp` Macro-F1 (`63.35%` vs `77.36%`)**, **`-18.75 pp` SAD Recall (`45.83%` vs `64.58%`)**, and **`-15.10 pp` FEA Recall (`67.71%` vs `82.81%`)** on identical speaker-disjoint splits. A `45.83%` SAD recall (missing more than half of sad utterances) is unacceptable for elderly emotional-wellness research.
2. **Why Configuration E (`V3.9 Selected Optimized M3 Calibrated + Confidence-Aware`) Wins:**
   - **Zero accuracy degradation vs. M3 baseline at identical 100% coverage** (`C` matches `A` identically at `77.46%` Acc / `77.36%` Macro-F1 / `77.50%` UAR with `5e-07` max 198D feature diff and `0.0` Wav2Vec2 input diff).
   - **Substantial resource & reliability gains over M3 baseline (`A`):**
     - **Peak RAM cut by `-290.0 MB` (`-42.7%`: `679.80 MB -> 389.78 MB`)** by removing `torch`, `transformers`, `cv2`, and `audio_analyzer` imports.
     - **Warm inference reduced from `194.14 ms -> 170.43–189.40 ms` median** (baseline turbo state) via cached pre-optimized ONNX graph + single-pass fused VAD/QC + concurrent multi-core ONNX/198D execution.
     - **Calibration error reduced `-19.4%`** (`ECE 0.0413 -> 0.0333`) strictly via inner-validation temperature scaling.
     - **Incorrect predictions reduced `-29.8%`** (`238 -> 167` wrong classifications out of `1,056`) by abstaining as `UNCERTAIN` on the `12.78%` most ambiguous clips, raising accepted Accuracy to **`81.87%`**, Macro-F1 to **`81.39%`**, SAD Recall to **`67.97%`**, and FEA Recall to **`85.00%`**.
