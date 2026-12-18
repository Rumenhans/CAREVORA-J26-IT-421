# CAREVORA — Phase V4.1: Multi-Architecture Experimental Model Comparison

**Benchmark Script:** [run_v4_1_experiments_and_benchmarks.py](file:///c:/Users/HP/Downloads/CAREVORA-J26-IT-421-main%20(1)/CAREVORA-J26-IT-421-main/carevora-ai-service/experimental_phase_v4_1/scripts/run_v4_1_experiments_and_benchmarks.py)  
**Model Config:** [phase_v4_1_model_config.json](file:///c:/Users/HP/Downloads/CAREVORA-J26-IT-421-main%20(1)/CAREVORA-J26-IT-421-main/carevora-ai-service/experimental_phase_v4_1/config/phase_v4_1_model_config.json)  
**Evaluation Provenance:** Strictly identical **6-fold nested speaker-disjoint GroupKFold (`GKF-24`)** across all `1,056` RAVDESS 5-class utterances (`24` speakers; `20` train/inner-val speakers vs. `4` unseen outer-test speakers per fold). Zero test-fold leakage: all scalers, PCA projections, OOD bounds, ensemble weights, temperature $T$, and abstention thresholds are fit strictly inside each fold's 20-speaker training partition.  
**Disclosure:** RAVDESS is acted young-adult English speech and development-exposed across V3.3–V3.9. Results establish offline English engineering comparison only — **zero Sinhala elderly accuracy is claimed (`INSUFFICIENT_DATA_FOR_SINHALA_EMOTION_ACCURACY_VALIDATION`)**.

---

## 1. Candidate Architectures Evaluated (and Multilingual Backbone Resource Decision)

| ID | Architecture | Input Representation | Runtime Footprint / Dependencies | Intended Research Role |
| :---: | :--- | :--- | :--- | :--- |
| **Arch 1** | **Frozen V3.9 M3 Baseline** (`198D + M3 ONNX INT8 6L`) | `198D` acoustic + `1,536D` 6-layer Wav2Vec2 INT8 ONNX | ONNX Runtime + scikit-learn (`0` PyTorch) | Frozen V3.9 reference baseline |
| **Arch 2** | **V4.1 Lightweight Acoustic (`216D`)** | `216D` (`198D` + `18` Sinhala/SAD-NEU features) | Pure NumPy + scikit-learn (`0` ONNX / `0` PyTorch) | Ultra-lightweight CPU & acoustic-only ablation |
| **Arch 3** | **V4.1 Compact 1D-CNN + BiLSTM** ([compact_cnn_bilstm_v4_1.py](file:///c:/Users/HP/Downloads/CAREVORA-J26-IT-421-main%20(1)/CAREVORA-J26-IT-421-main/carevora-ai-service/experimental_phase_v4_1/engine/compact_cnn_bilstm_v4_1.py)) | `(200, 44)` frame Log-Mel + Prosody sequence (`~115K` params) | PyTorch CPU | End-to-end lightweight temporal neural benchmark |
| **Arch 4** | **V4.1 Enhanced `216D + M3` Fusion** | `216D` + `1,536D` ONNX INT8 (`4`-estimator soft-voting fusion incl. `SAD`-focused HGB) | ONNX Runtime + scikit-learn (`0` PyTorch) | SAD-aware enhanced multimodal acoustic + SSL fusion |
| **Arch 5** | **V4.1 Confidence + OOD Ensemble** (`Arch 5 Forced 100%` & `Arch 5 Gated`) | `Arch 4` + `Arch 2` meta-ensemble + Val Temperature $T$ + PCA-Mahalanobis OOD + `(min_conf, min_margin)` | ONNX Runtime + scikit-learn (`0` PyTorch) | Safety-gated research engine separating valid / `UNCERTAIN` / `OUT_OF_DOMAIN` |
| **Future** | **`Wav2Vec2-XLS-R-300M` / `Whisper-Small` Encoder** | Multilingual raw speech / Mel encoder | **NOT DOWNLOADED** (`NotImplementedError` guard) | Deferred until ERC-approved genuine multi-speaker Sinhala elderly dataset exists (prevents wasteful downloads & unvalidated training on 1-speaker/TTS data) |

---

## 2. Head-to-Head Nested Speaker-Disjoint `GKF-24` Comparison (`n = 1,056`, `24` Speakers)

*(Both **Accepted Accuracy** and **All-Submitted Exact Accuracy = correct / 1,056** are reported explicitly on every row.)*

| Architecture | Coverage (`n_acc / 1,056`) | Accepted Acc. (`95% Spk-CI`) | **All-Submitted Exact Acc.** | Wrong Forced Preds (`% of all`) | Macro-F1 (`95% Spk-CI`) | UAR | `SAD` Recall | `FEA` Recall | ECE (`10-bin`) | Brier | NLL | `UNC` % | `OOD` % |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **Arch 1: V3.9 M3 Baseline (`198D`)** | `100.00%` (`1,056`) | **`77.37%`** `[72.54, 81.82]` | **`77.37%`** | `239` (`22.63%`) | **`0.7725`** `[0.7255, 0.8177]` | **`0.7740`** | `64.06%` | **`82.81%`** | `0.0308` | **`0.3324`** | **`0.6343`** | `0.0%` | `0.0%` |
| **Arch 2: V4.1 Lightweight Acoustic (`216D`)** | `100.00%` (`1,056`) | `65.44%` `[60.70, 70.08]` | `65.44%` | `365` (`34.56%`) | `0.6425` `[0.5935, 0.6904]` | `0.6438` | `46.35%` | `63.02%` | **`0.0197`** | `0.4734` | `0.8882` | `0.0%` | `0.0%` |
| **Arch 3: V4.1 Compact CNN-BiLSTM** | `100.00%` (`1,056`) | `56.72%` `[51.99, 61.46]` | `56.72%` | `457` (`43.28%`) | `0.5515` `[0.5057, 0.5969]` | `0.5604` | `38.02%` | `63.54%` | `0.0480` | `0.5646` | `1.0883` | `0.0%` | `0.0%` |
| **Arch 4: V4.1 Enhanced `216D + M3` Fusion** | `100.00%` (`1,056`) | `76.14%` `[71.21, 80.87]` | `76.14%` | `252` (`23.86%`) | `0.7625` `[0.7138, 0.8072]` | `0.7642` | **`66.15%`** | `80.73%` | `0.0397` | `0.3398` | `0.6401` | `0.0%` | `0.0%` |
| **Arch 5 (Forced 100%): V4.1 Ensemble** | `100.00%` (`1,056`) | `76.14%` `[71.21, 80.87]` | `76.14%` | `252` (`23.86%`) | `0.7625` `[0.7138, 0.8072]` | `0.7642` | **`66.15%`** | `80.73%` | `0.0397` | `0.3398` | `0.6401` | `0.0%` | `0.0%` |
| **Arch 5 (Gated): V4.1 Confidence + OOD** | **`85.32%`** (`901`) | **`82.35%`** `[77.81, 86.42]` | **`70.27%`** *(742/1,056)* | **`159` (`15.06%`)** | **`0.8201`** `[0.7758, 0.8583]` | **`0.8222`** | **`72.00%`** *(acc.)* | **`85.03%`** *(acc.)* | `0.0397` | `0.3398` | `0.6401` | `14.02%` | `0.66%` |

---

## 3. Honest Architectural Analysis & Selection Rationale

1. **Why Frozen SSL + Engineered Acoustics (`Arch 1` & `Arch 4`) Decisively Beat Scratch Neural Models (`Arch 3`) & Pure Acoustics (`Arch 2`):**
   - Training a `~115K`-parameter 1D-CNN+BiLSTM from scratch on `880` clips (`20` speakers per fold) reached only **`56.72%`** accuracy (`SAD` Recall `38.02%`, `HAP` Recall `35.42%`), confirming severe data scarcity for scratch deep sequence learning.
   - Pure engineered `216D` acoustics (`Arch 2`) achieved **`65.44%`** accuracy with outstanding probability calibration (`ECE = 0.0197`), proving strong value as an ultra-lightweight fallback/ablation (`0` neural runtime), but trailing SSL fusion by `~11–12 pp`.
2. **Honest Trade-Off Between `Arch 1` (V3.9 `198D` Baseline) and `Arch 4` (V4.1 `216D` Fusion):**
   - On 100%-coverage forced predictions, `Arch 4` improved **`SAD` Recall by `+2.09 pp` (`64.06% -> 66.15%`)**, reduced `SAD -> NEU` misses from `39 -> 32`, and raised `ANG` F1 (`0.8804 -> 0.8912`).
   - However, overall 100%-coverage accuracy dipped slightly by `-1.23 pp` (`77.37% -> 76.14%`; speaker-clustered 95% CIs strongly overlap: `[72.54%, 81.82%]` vs. `[71.21%, 80.87%]`) due to higher dimensionality on `880` training clips and more `NEU -> SAD` false alarms (`44 -> 55`).
   - In all `6/6` nested inner-validation folds, inner-val NLL optimization selected meta-weights `[1.0, 0.0]` (`Arch 4` over `Arch 2`), confirming `Arch 2` did not add probability-level gain to `Arch 4` on clean studio English.
3. **Why `Arch 5` (V4.1 Confidence + OOD Gated Engine) Is Selected as the Isolated Research Engine Architecture:**
   - **Real Error Reduction:** Rather than claiming an artificial accuracy increase, `Arch 5` cuts wrong forced emotion predictions by **`-33.5%` relative** (`239 -> 159` errors out of `1,056` clips, reducing wrong-prediction burden from `22.63% -> 15.06%`) while achieving **`82.35%`** accuracy on the `85.32%` accepted utterances (`70.27%` all-submitted exact accuracy).
   - **Critical Cross-Domain Safety Upgrade Over V3.9:** `Arch 5`'s PCA-Mahalanobis + orthogonal reconstruction OOD gate rejects **`89.5%`** of unadapted genuine Sinhala speech, **`100.0%`** of synthetic Sinhala Edge-TTS, and **`100.0%`** of synthetic non-speech tones while falsely rejecting only **`0.66%`** (`7 / 1,056`) of unseen English speakers.
   - **Zero-Torch Modular Readiness:** Preserves sub-`250 ms` warm CPU latency, `410 MB` Peak RSS, and drop-in adapter slots for `Wav2Vec2-XLS-R-300M` or `Whisper-Small` once genuine ERC-approved Sinhala elderly data exist.
