# CAREVORA — Phase V3.9: Confidence Calibration, Uncertainty Rejection & Temporal Smoothing Report

**Strict Zero-Leakage Rule:** Every calibration temperature $T$ and confidence/margin rejection threshold $(\tau_{\text{conf}}, \tau_{\text{margin}})$ in Configuration `E` was fit **strictly inside each outer fold's inner 4-fold speaker-disjoint validation loop** — never touching outer test speakers.

---

## 1. Validation-Only Temperature Scaling Results (`n = 1,056`, All-Submitted)

| Model | Uncalibrated ECE | Val-Calibrated ECE | ECE Improvement | Uncalibrated Brier | Val-Calibrated Brier | Val-Calibrated NLL | Mean Inner-Val Temp $T$ |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **M3 (`ONNX INT8 6L + 198D`)** | `0.0413` | **`0.0333`** | **`-19.4%`** | `0.3337` | **`0.3316`** | `0.6336` | `0.8862` *(median `0.8881`)* |
| **M1 (`198D Fast Acoustic`)** | `0.0539` | **`0.0279`** | **`-48.2%`** | `0.4813` | **`0.4798`** | `0.9027` | `1.3073` |

- *Interpretation:* M3's soft-voting ensemble was slightly under-confident (`mean T = 0.8862 < 1.0`), whereas M1 was over-confident (`mean T = 1.3073 > 1.0`). Validation-only temperature scaling improved ECE, MCE, Brier score, and NLL on both models without changing any argmax decision boundary.

---

## 2. Nested Validation-Selected Uncertainty Rejection (`UNCERTAIN` Gating)

Inside each of the 6 outer speaker folds, inner-validation OOF probabilities selected $(\tau_{\text{conf}}, \tau_{\text{margin}})$ maximizing Macro-F1 subject to validation coverage $\ge 78\%$ and SAD recall $\ge 65\%$:

| Outer Fold | Selected `min_conf` | Selected `min_margin` | Inner-Val Temp $T$ |
| :---: | :---: | :---: | :---: |
| Fold 0 | `0.50` | `0.12` | `0.9341` |
| Fold 1 | `0.58` | `0.15` | `0.8609` |
| Fold 2 | `0.50` | `0.12` | `0.8224` |
| Fold 3 | `0.50` | `0.12` | `0.8571` |
| Fold 4 | `0.50` | `0.12` | `0.9153` |
| Fold 5 | `0.50` | `0.12` | `0.9276` |

- **Stability Across Folds:** 5 of 6 speaker-disjoint folds independently selected the exact same operating point **`(min_confidence = 0.50, min_margin = 0.12)`**, confirming strong stability rather than brittle overfitting.
- **Outcome on Unseen Outer Speakers (`n = 1,056`):**
  - **Accepted (`87.22%`, `n = 921`):** Accuracy **`81.87%`**, Macro-F1 **`81.39%`**, UAR **`81.49%`**, SAD Recall **`67.97%`**, FEA Recall **`85.00%`**.
  - **Abstained as `UNCERTAIN` (`12.78%`, `n = 135`):** Prevented **`71` wrong classifications** (`238 -> 167` errors; `-29.8%` error reduction), while honestly abstaining on `64` borderline cases rather than inventing an emotion.

---

## 3. Selective Prediction Risk–Coverage Curve (Calibrated M3 OOF, `n = 1,056`)

| `min_conf` | `min_margin` | Coverage | Rejection (`UNCERTAIN`) | Accepted Accuracy | Accepted Macro-F1 | Accepted UAR | SAD Recall (Acc.) | FEA Recall (Acc.) |
| :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| `0.00` | `0.00` | `100.00%` | `0.00%` | `77.46%` | `77.36%` | `77.50%` | `64.58%` | `82.81%` |
| `0.40` | `0.05` | `95.64%` | `4.36%` | `78.81%` | `78.58%` | `78.76%` | `65.56%` | `83.96%` |
| `0.45` | `0.08` | `92.61%` | `7.39%` | `80.16%` | `79.87%` | `80.09%` | `67.65%` | `85.16%` |
| **`0.50`** | **`0.12`** | **`88.64%`** | **`11.36%`** | **`81.41%`** | **`81.00%`** | **`81.17%`** | **`67.92%`** | **`85.00%`** |
| `0.55` | `0.15` | `83.62%` | `16.38%` | `83.35%` | `82.76%` | `82.89%` | `71.13%` | `86.13%` |
| `0.60` | `0.18` | `78.69%` | `21.31%` | `84.60%` | `83.81%` | `83.84%` | `70.77%` | `86.06%` |
| `0.65` | `0.20` | `72.54%` | `27.46%` | `86.16%` | `85.47%` | `85.52%` | `75.21%` | `88.28%` |

- Monotonic accuracy & Macro-F1 improvement across every stricter confidence tier proves calibrated probabilities meaningfully rank prediction reliability.

---

## 4. Optional Temporal Smoothing Verification (`SessionTemporalSmoother`)

Implemented in `phase_v3_9_fast_voice_engine.py` (`EMA alpha = 0.60`, `hysteresis_margin = 0.05`, disabled by default for single-utterance evaluation, opt-in per `session_id` for consecutive utterances):
- **Cross-Session Isolation (`session_a_isolated_from_b = true`):** Interleaved `RES_A` and `RES_B` streams maintain independent state dictionaries with zero bleed.
- **Immediate No-Speech Reset (`silence_triggers_no_speech_and_reset = true`):** Injecting silence immediately clears `RES_A`'s EMA buffer while leaving `RES_B` intact (`session_b_unaffected_by_a_reset = true`), preventing stale emotion carry-over.
- **Anti-Masking Guarantee (`raw_prediction_always_preserved = true`):** Every smoothed output retains `raw_utterance_label`, `smoothed_label`, and `smoother_changed_label` so temporal smoothing can never hide systematic classifier confusion (such as persistent `SAD <-> NEU` errors).
