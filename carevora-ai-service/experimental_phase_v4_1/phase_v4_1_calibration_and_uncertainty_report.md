# CAREVORA — Phase V4.1: Probability Calibration, Uncertainty Abstention & Out-of-Domain Safety Report

**Calibration & OOD Module:** [ood_and_calibration_v4_1.py](file:///c:/Users/HP/Downloads/CAREVORA-J26-IT-421-main%20(1)/CAREVORA-J26-IT-421-main/carevora-ai-service/experimental_phase_v4_1/engine/ood_and_calibration_v4_1.py)  
**Source Metrics JSON:** [phase_v4_1_evaluation_results.json](file:///c:/Users/HP/Downloads/CAREVORA-J26-IT-421-main%20(1)/CAREVORA-J26-IT-421-main/carevora-ai-service/experimental_phase_v4_1/outputs/phase_v4_1_evaluation_results.json)  
**Zero Test-Set Tuning Guarantee:** Every Temperature $T$, abstention threshold $(\tau_{\text{conf}}, \tau_{\text{margin}})$, PCA-32 subspace, Mahalanobis covariance matrix, and OOD distance cutoff was fit strictly on each fold's 20-speaker training/inner-validation split — outer test speakers were never touched during calibration or threshold selection.

---

## 1. Validation-Only Calibration Quality Across All 5 Architectures (`GKF-24`, `n = 1,056`)

| Architecture | 10-bin ECE | 10-bin MCE | Multiclass Brier Score | NLL | Mean Predicted Confidence | Forced Accuracy (`100%`) | Calibration Gap (`|Conf - Acc|`) |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **Arch 1: V3.9 M3 Baseline (`198D`)** | `0.0308` | **`0.0739`** | **`0.3324`** | **`0.6343`** | `0.7641` | `77.37%` | `0.96 pp` |
| **Arch 2: V4.1 Lightweight (`216D`)** | **`0.0197`** | `0.1561` | `0.4734` | `0.8882` | `0.6411` | `65.44%` | `1.33 pp` |
| **Arch 3: V4.1 Compact CNN-BiLSTM** | `0.0480` | `0.0982` | `0.5646` | `1.0883` | `0.5377` | `56.72%` | `2.95 pp` |
| **Arch 4 / Arch 5: V4.1 `216D + M3` Fusion** | `0.0397` | `0.2870` | `0.3398` | `0.6401` | `0.7479` | `76.14%` | `1.35 pp` |

### Nested Fold-by-Fold Learned Calibration & OOD Parameters (Zero Test Leakage)
| Outer Fold | Selected Meta-Weights `(Fusion, Acoustic)` | Val-Fit Temperature $T$ | Selected $\tau_{\text{conf}}$ | Selected $\tau_{\text{margin}}$ | PCA-32 Mahalanobis Cutoff | Orthogonal Recon RMSE Cutoff |
| :-: | :---: | :---: | :---: | :---: | :---: | :---: |
| Fold 0 | `(1.0, 0.0)` | `0.9928` | `0.50` | `0.12` | `7.6405` | `1.0992` |
| Fold 1 | `(1.0, 0.0)` | `0.9082` | `0.55` | `0.15` | `7.8351` | `1.1272` |
| Fold 2 | `(1.0, 0.0)` | `0.8612` | `0.50` | `0.12` | `7.6060` | `1.1078` |
| Fold 3 | `(1.0, 0.0)` | `0.9476` | `0.50` | `0.12` | `7.7927` | `1.0994` |
| Fold 4 | `(1.0, 0.0)` | `0.9992` | `0.50` | `0.12` | `7.9389` | `1.1400` |
| Fold 5 | `(1.0, 0.0)` | `0.9995` | `0.50` | `0.12` | `7.7608` | `1.1089` |

*Stability Observation:* Across all 6 independent speaker folds, inner-validation Temperature $T$ clustered tightly in `[0.861, 1.000]`, Mahalanobis thresholds in `[7.606, 7.939]`, and orthogonal reconstruction RMSE cutoffs in `[1.099, 1.140]`, confirming stable generalization across unseen speaker cohorts.

---

## 2. Out-of-Domain (`OUT_OF_DOMAIN`) Cross-Domain Safety Verification

In Phase V4.0, feeding unadapted Sinhala speech into the frozen English V3.9 M3 engine caused severe silent failure: `53.3%` of Sinhala 1-speaker clips received confident non-abstained predictions that collapsed entirely into `SAD` and `NEU` (`0 ANG`, `0 FEA`, `0 HAP`). Phase V4.1 directly addresses this safety hazard with `PCAMahalanobisOODDetector` (fit exclusively on each fold's English training speakers; bounds set at unseen inner-validation `99th percentile × 1.10`):

| Evaluation Audio Domain | Provenance Status | Measured `OUT_OF_DOMAIN` Flag Rate (`GKF-24` Fold-Averaged) | Scientific & Safety Interpretation |
| :--- | :---: | :---: | :--- |
| **Unseen English RAVDESS Speakers (`n = 1,056`)** | In-domain benchmark | **`0.66%`** (`7 / 1,056`) | **Very low false-alarm rate** — preserves `99.34%` of genuine unseen in-domain speech for downstream emotion/uncertainty scoring. |
| **Genuine Sinhala 1-Speaker Human (`n = 100` sample)** | Unadapted Sinhala (Quarantined) | **`89.50%`** | **Major safety gain** — prevents nearly 9 in 10 unadapted Sinhala utterances from silently collapsing into false `SAD`/`NEU` guesses. |
| **Synthetic Sinhala Edge-TTS (`n = 100` sample)** | Synthetic TTS (Quarantined) | **`100.00%`** | **Complete rejection** of synthetic TTS artifacts outside real human acoustic/SSL distribution. |
| **Synthetic Non-Speech Tonal Signals (`n = 20`)** | Non-speech OOD stress test | **`100.00%`** | **Complete rejection** of pure/harmonic non-speech tones even if they bypass broadband energy checks. |

---

## 3. Uncertainty Abstention (`UNCERTAIN`) vs. Forced-Classification Trade-Off

| Policy (`Arch 5` on `n = 1,056`) | Accepted Clips (`Coverage`) | `UNCERTAIN` (`%`) | `OUT_OF_DOMAIN` (`%`) | Accepted Accuracy | All-Submitted Exact Acc. | Wrong Forced Predictions | Relative Reduction in Wrong Predictions |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **Forced 100% (`Arch 1` V3.9 Baseline)** | `1,056` (`100.00%`) | `0` (`0.00%`) | `0` (`0.00%`) | `77.37%` | `77.37%` | `239` (`22.63%`) | Baseline |
| **Forced 100% (`Arch 4` V4.1 Fusion)** | `1,056` (`100.00%`) | `0` (`0.00%`) | `0` (`0.00%`) | `76.14%` | `76.14%` | `252` (`23.86%`) | `+5.4%` *(+13 errors)* |
| **Gated (`Arch 5` V4.1 Confidence + OOD)** | **`901` (`85.32%`)** | **`148` (`14.02%`)** | **`7` (`0.66%`)** | **`82.35%`** | **`70.27%`** | **`159` (`15.06%`)** | **`-33.5%` vs. V3.9 (`-80` fewer errors!)** |

### Why Abstention Concentrates Properly on Ambiguous `SAD` / `NEU` Borderline Cases
- Of the `148` utterances routed to `UNCERTAIN`, **`87` (`58.8%`)** come from the two hardest, most overlapping classes — `NEU` (`45`) and `SAD` (`42`) — compared to only `18` `ANG`, `21` `HAP`, and `22` `FEA`.
- On those `155` abstained/OOD clips (`148 UNC + 7 OOD`), the forced classifier would have been **wrong on `93 / 155` (`60.0%` error rate)** vs. only `159 / 901` (`17.65%` error rate) on accepted predictions — confirming genuine selective-prediction skill (`3.4×` higher error concentration inside the abstained bucket!).
- **Honest Calibration Caveat:** While `ECE = 0.0397` is well below the `0.05` research target, `Arch 4/5` shows a higher single-bin `MCE = 0.2870` (sparse low-confidence bin) than `Arch 1` (`0.0739`); once multi-speaker Sinhala elderly data are available, spline/isotonic or Dirichlet calibration should be re-evaluated strictly on held-out Sinhala validation speakers.
