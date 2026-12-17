# CAREVORA Phase V3.4 — Workstream A: M3 Quantization, Pre-Serialization & ONNX Optimization Report

**Target Model:** `M3_V3_3_INT8_6L_Pruned` (6-layer truncated `superb/wav2vec2-base-superb-er` + 198-dim prosody + sklearn fusion head)  
**Production Lock:** Zero production files altered; all artifacts isolated in `experimental_phase_v3_4/artifacts/`.

---

## 1. ONNX Export & ONNX Runtime Dependency Verification

- **Measured Execution Check:** Invoking `torch.onnx.export(..., opset_version=14, dynamo=False)` offline produced `OnnxExporterError: Module onnx is not installed!`. Package inspection across both local Python runtimes (`Python 3.13` and `Python 3.14`) confirmed **`onnx`, `onnxscript`, and `onnxruntime` are NOT installed** in this offline sandboxed environment.
- **Status Classification:** **`BLOCKED / NOT VERIFIED (Missing Dependencies: onnx, onnxscript, onnxruntime)`**. In accordance with strict non-fabrication rules, **zero synthetic ONNX latency or RAM numbers are claimed**.
- **Reproducible Deliverable Included:** Ready-to-run exporter & dynamic-INT8 ORT verifier at `scripts/export_and_verify_onnx_ready.py`.

---

## 2. PyTorch Pre-Serialized 6L INT8 Artifact Optimization (Verified Solution)

Because `onnxruntime` is absent, Workstream A implemented and verified **Pre-Serialized Quantized 6-Layer PyTorch State Loading (`M3_PreSerialized_INT8_6L`)** stored at `artifacts/m3_w2v_6l_int8_state.pt` (`75.22 MB` backbone) + `artifacts/m3_head_6l.joblib` (`3.50 MB` sklearn head, `compress=0`), eliminating full `360.83 MB` FP32 12-layer weight loading.

### Resource & Footprint Comparison (`25` Timed 48→16 kHz RAVDESS Clips, 3 Warmup Runs)

| Variant | Cold Init (ms) | Warmup (ms) | Median Latency (ms) | P95 Latency (ms) | Steady-State RSS (MB) | Peak RSS (MB) | Disk Footprint (MB) |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **`M3_PyTorch_FP32_6L`** *(Reference)* | **386.17** | `406.5 / 410.4 / 371.5` | 421.63 | 519.63 | **790.29** | **880.73** | 364.33 |
| **`M3_PyTorch_Eager_INT8_6L`** *(V3.3)* | 1,103.44 | `371.2 / 351.4 / 312.4` | 342.25 | 382.00 | 1,064.15 | 1,142.39 | 364.33 |
| **`M3_PreSerialized_INT8_6L`** *(V3.4)* | 1,873.54 | `358.6 / 350.7 / 339.0` | **328.84** | **370.34** | **829.17** | **943.37** | **78.72** |

* **Disk Savings (`-78.4%`):** Shrunk total serialized M3 disk footprint from **`364.33 MB` down to `78.72 MB`**.
* **RAM Savings vs. Eager INT8:** Steady-state RSS dropped **`-234.98 MB`** (`1,064.15 → 829.17 MB`), and Peak RSS dropped **`-199.02 MB`** (`1,142.39 → 943.37 MB`). Notably, `M3_PyTorch_FP32_6L` stays lower in RAM (`790.29 / 880.73 MB`) than Eager INT8 because oneDNN `quantize_dynamic` repacks linear tensors into heap buffers (`+274 MB` PyTorch/Transformers base import + weight buffers), trading `+19.2%` latency (`421.63 ms` vs `328.84 ms`).

---

## 3. Numerical Logit, Probability & Predictive Parity (`Actors 21–24`, `n = 176`)

| Comparison Pair | Hidden-State Max / Mean Abs Diff | Log-Prob Max / Mean Abs Diff | Prob Max / Mean Abs Diff | Mean KL Div. | Prediction Agreement |
| :--- | :---: | :---: | :---: | :---: | :---: |
| **`FP32 6L` vs `Eager INT8 6L`** | `3.32823` / `0.06220` | `1.303055` / `0.131263` | `0.275041` / `0.020042` | `0.016019` | `93.18%` |
| **`Eager INT8 6L` vs `Pre-Serialized INT8 6L`** | **`0.0` / `0.0`** | **`0.0` / `0.0`** | **`0.0` / `0.0`** | **`0.0`** | **`100.00%`** |

| Variant (`Actors 21–24`, `n = 176`) | Accuracy | Macro-F1 | UAR | ECE (10-bin) | Brier Score | NLL Log-Loss |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: |
| `M3_PyTorch_FP32_6L` | 80.68% | 80.78% | 81.04% | 0.1214 | 0.2874 | 0.5269 |
| `M3_PyTorch_Eager_INT8_6L` | **81.25%** | **81.36%** | **81.46%** | **0.0954** | **0.2742** | **0.5075** |
| `M3_PreSerialized_INT8_6L` | **81.25%** | **81.36%** | **81.46%** | **0.0954** | **0.2742** | **0.5075** |

## 4. Dynamic Input Lengths & Zero-Padding Sensitivity
- Single-clip variable lengths executed cleanly with finite tensors (`1.2 s` → `59 frames`, `2.5 s` → `124 frames`, `4.0 s` → `199 frames`).
- **Critical Batch-Padding Catch:** Passing a zero-padded batch with `attention_mask` shifted valid output activations by `max_abs_diff = 2.51809` compared to unpadded single-utterance execution. **Single-utterance (unpadded) inference must be preserved.**
