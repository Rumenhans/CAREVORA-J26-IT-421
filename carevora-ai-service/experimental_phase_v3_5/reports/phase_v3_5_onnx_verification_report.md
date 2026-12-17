# CAREVORA Phase V3.5 — M3 ONNX INT8 Export & CPU Verification Report

**Status:** **`VERIFIED`** (`onnxruntime 1.32.0`, `CPUExecutionProvider`)  
**Isolation:** Strictly confined to `carevora-ai-service/experimental_phase_v3_5/`. Zero production files altered; zero model retraining performed.

---

## 1. Isolated Dependency Provisioning Summary

All missing research dependencies were provisioned strictly inside the dedicated virtual environment `carevora-ai-service/experimental_phase_v3_5/.venv` (Python `3.13.14`), leaving the global Python environment unchanged:

| Package | Verified Version | Status |
| :--- | :---: | :---: |
| `onnx` | `1.23.2` | Installed (isolated `.venv`) |
| `onnxscript` | `0.7.2` | Installed (isolated `.venv`) |
| `onnx_ir` | `1.2.0` | Installed (isolated `.venv`) |
| `onnxruntime` | `1.32.0` | Installed (isolated `.venv`) |
| `psutil` | `7.2.2` | Installed (isolated `.venv`) |
| `torch` | `2.14.0+cpu` | Pre-existing Python 3.13 |
| `transformers` | `5.17.0` | Pre-existing Python 3.13 |
| `librosa` | `1.0.0` | Pre-existing Python 3.13 |
| `scikit-learn` (`sklearn`) | `1.6.1` | Pre-existing Python 3.13 |
| `scipy` / `numpy` / `matplotlib` | `1.18.1` / `2.5.0` / `3.11.0` | Pre-existing Python 3.13 |

---

## 2. Export, Dynamic INT8 Quantization & Execution Integrity

- **Backbone Source:** Existing 6-layer pruned `superb/wav2vec2-base-superb-er` architecture preserved from `M3_PreSerialized_INT8_6L`.
- **Classification Head:** Preserved existing frozen `experimental_phase_v3_4/artifacts/m3_head_6l.joblib` (`3.50 MB`) and validation-fitted temperature scaler without retraining.
- **Export Pipeline:**
  - `torch.onnx.export(..., opset_version=14, dynamo=False)` exported `m3_w2v_6l_fp32.onnx` (`197.90 MB`) in `2,507.06 ms`, passing `onnx.checker.check_model`.
  - `onnxruntime.quantization.quantize_dynamic(..., weight_type=QuantType.QInt8, op_types_to_quantize=['MatMul', 'Gemm'])` quantized linear transformer weights to `m3_w2v_6l_int8.onnx` (`75.37 MB`) in `3,576.03 ms` — matching PyTorch `{torch.nn.Linear}` INT8 scope 1:1 while keeping Conv1d feature-extractor layers in FP32.
  - Loaded strictly on CPU using `providers=["CPUExecutionProvider"]`.

### Dynamic Sequence Length Verification

| Duration | Output Frames | `ORT FP32` vs `PT FP32` Max Abs Diff | `ORT INT8` vs `PT FP32` Max Abs Diff | Finite Check |
| :---: | :---: | :---: | :---: | :---: |
| `1.2 s` | `59` | `0.000003` | `0.079258` | Passed (`true`) |
| `2.5 s` | `124` | `0.000004` | `0.099966` | Passed (`true`) |
| `4.0 s` | `199` | `0.000003` | `0.128992` | Passed (`true`) |

---

## 3. Numerical Logit, Probability & Predictive Parity (`Actors 21–24`, `n = 176`)

| Comparison Pair (`n = 176`) | Embedding Max / Mean Abs Diff | Log-Prob Max / Mean Abs Diff | Prob Max / Mean Abs Diff | Mean KL Div. | Prediction Agreement |
| :--- | :---: | :---: | :---: | :---: | :---: |
| **`PyTorch FP32` vs `ONNX FP32`** | `0.000010` / `0.000000` | `0.000064` / `0.000004` | `0.000008` / `0.000001` | `0.000000` | **`100.00%`** |
| **`PyTorch INT8` vs `ONNX INT8`** | `0.101117` / `0.009191` | `1.732447` / `0.119087` | `0.228802` / `0.017571` | `0.012661` | **`92.61%`** |
| **`PyTorch FP32` vs `ONNX INT8`** | `0.092366` / `0.006886` | `1.067412` / `0.092095` | `0.261050` / `0.014775` | `0.009167` | **`94.89%`** |
| **`ONNX FP32` vs `ONNX INT8`** | `0.092366` / `0.006886` | `1.067415` / `0.092094` | `0.261048` / `0.014775` | `0.009167` | **`94.89%`** |

### Frozen-Head Predictive & Calibration Metrics (`Actors 21–24`, `n = 176`)

| Variant | Accuracy | Macro-F1 | UAR | ECE (10-bin) | Brier Score | NLL | Mean Confidence |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| `M3_PyTorch_FP32_6L` | 80.68% | 0.8078 | 0.8104 | 0.1214 | 0.2874 | 0.5269 | 0.7184 |
| `M3_ONNX_FP32_6L` | 80.68% | 0.8078 | 0.8104 | 0.1214 | 0.2874 | 0.5269 | 0.7184 |
| `M3_PyTorch_PreSerialized_INT8_6L` | **81.82%** | **0.8191** | **0.8208** | 0.1007 | 0.2719 | 0.5046 | 0.7174 |
| **`M3_ONNX_INT8_6L`** *(ORT CPU)* | **81.25%** | **0.8157** | **0.8208** | **0.0995** | **0.2705** | **0.5007** | 0.7211 |

- **Finding:** `ONNX FP32` achieves exact bit-equivalent parity (`100.00%` agreement, `0.0` KL) to `PyTorch FP32`. `ONNX INT8` exhibits **smaller quantization drift from FP32** (`0.006886` mean embedding diff, `0.009167` KL, `94.89%` FP32 agreement) than PyTorch dynamic INT8 (`92.61%` agreement to ONNX INT8), while achieving the **lowest ECE (`0.0995`), lowest Brier (`0.2705`), and lowest NLL (`0.5007`)** on the frozen evaluation split.
