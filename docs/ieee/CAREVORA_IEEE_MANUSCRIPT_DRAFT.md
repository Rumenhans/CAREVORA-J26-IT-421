# CAREVORA: Resident-Adaptive Multimodal Trajectory Prediction and Closed-Loop Care Support for Loneliness and Social Isolation in Elderly Care Homes

> **Honest Scope & Dataset Transparency Statement:** This manuscript template is scoped as a **System Architecture, Algorithmic Feasibility, and Synthetic Methodological Benchmark**. Zero real elderly-care resident data have been evaluated (`real_data_samples = 0`; clinical validation remains `PENDING_REAL_DATA_COLLECTION` pending Ethics Review Committee approval). All predictions, risk scores (`CAREVORA-OBS-SOC-V1`), and intervention recommendations (`CAREVORA-ADAPT-REC-V1`) are **non-diagnostic decision-support indicators** rather than clinical or psychiatric diagnoses.

---

## Abstract
Loneliness and social isolation among older adults in residential care facilities often progress gradually and remain undetected until acute emotional distress develops. Static single-timepoint questionnaires miss individual baselines and contextual behavioral shifts. We present **CAREVORA**, an end-to-end multimodal wellness monitoring architecture (Flutter, Spring Boot, FastAPI) anchored by **RALPA** (*Resident-Adaptive Longitudinal Prediction Algorithm*). The framework integrates four modalities using missing-modality-aware linear renormalization ($0.40\,Q + 0.25\,S + 0.20\,F + 0.15\,V$), an observational 4-domain social audit (`CAREVORA-OBS-SOC-V1`) incorporating a mobility-barrier fairness exemption, and a closed-loop domain-adaptive intervention recommender (`CAREVORA-ADAPT-REC-V1`). Evaluated across 10 independent seeds ($N=150$ synthetic residents $\times$ 10 visits, strictly zero-overlap 60/20/20 resident-level splits), RALPA outperforms non-personalized ML, population-level curves, and single-timepoint baselines on LightGBM (Binary F1: $86.61 \pm 3.02\%$; 3-class Trajectory Macro F1: $86.81 \pm 3.46\%$, $p < 0.0001$) and Logistic Regression/Ridge (Binary F1: $85.11 \pm 2.32\%$; Trajectory Macro F1: $85.00 \pm 3.05\%$; MAE: $3.105 \pm 0.245$, $p < 0.0001$). Sensitivity analyses verify the canonical fusion weights against latent distress estimation ($\text{MAE}=2.41 \pm 0.11$ vs. $3.61 \pm 0.14$ for questionnaire-only, $d_z = -6.456$, $p = 0.00195$), demonstrate that the mobility-barrier exemption reduces healthy-mobility false isolation alarms from $38.05 \pm 6.72\%$ to $0.26 \pm 0.83\%$ ($p = 0.00195$), and quantify the calibration recovery of a cross-distribution 149-feature ensemble ($37.83\% \rightarrow 88.34\%$ Macro F1 after split-isolated retraining).

---

## I. Introduction & Clinical Context
- Older adults residing in institutional care homes experience elevated loneliness and social isolation risks (Russell, 1996; Wijesiri et al., 2019).
- Limitations of static screenings:
  1. Single-modality self-reports overlook observable social withdrawal and affective cues.
  2. Fixed thresholds fail when an individual elder's baseline shifts relative to their own norm.
  3. Standard activity counts unfairly penalize elders with legitimate physical/mobility limitations (`health_mobility_barriers`).
- Contributions of CAREVORA (`J26-IT-421`):
  1. **Unified 4-Modality Architecture & Persisted Schema (`carevora_real_longitudinal_v1`)**: Persists numeric questionnaire, social, facial, and vocal telemetry alongside missingness reason codes, UTC timestamps, strict opt-in consent audit trails, and optional clinician `UCLA-3` (Hughes et al., 2004) / `GDS-15` (Sheikh & Yesavage, 1986) ground-truth linkage.
  2. **RALPA Longitudinal Engine**: Resident-specific historical baselines, baseline deviations, elapsed-day OLS slopes, and ML/empirical conflict harmonization.
  3. **Observational Social Scoring (`CAREVORA-OBS-SOC-V1`) & Adaptive Closed-Loop Recommender (`CAREVORA-ADAPT-REC-V1`)**: Non-diagnostic domain matching grounded in Sri Lankan elderly coping mechanisms (Wijesiri et al., 2019) with pre/post wellness outcome delta feedback.
  4. **Reproducible Multi-Seed Benchmarks & Calibration Audit**: Leakage-free synthetic evaluation across 10 seeds including weight sensitivity, social-domain ablation, and cross-distribution recalibration.

---

## II. System Architecture & Methodology

```mermaid
flowchart LR
    A[Elder / Caregiver Flutter Client] -->|JWT + Opt-In Consent Verified| B[Spring Boot REST & RBAC Layer]
    B -->|Persist Assessment + SocialAudit + UCLA-3/GDS-15| C[(Relational DB & Pseudonymized Research Export)]
    B -->|Causal History + Domain Features + Outcomes| D[FastAPI AI Service Port 8000]
    D --> E[Vision CNN: FER-2013 & Affect Scoring]
    D --> F[Vocal Acoustics: RAVDESS / CREMA-D Norms]
    D --> G[RALPA Engine + CAREVORA-ADAPT-REC-V1]
    G --> B --> A
```

### A. Missing-Modality-Aware Multimodal Fusion (Sec 3.2)
Given observed scores $S_m \in [0, 100]$ for $m \in \{Q, S, F, V\}$ with nominal weights $(w_Q, w_S, w_F, w_V) = (0.40, 0.25, 0.20, 0.15)$ and availability indicator $I_m \in \{0, 1\}$:
$$W_{\text{fused}} = \frac{\sum_{m \in \{Q,S,F,V\}} I_m \cdot w_m \cdot S_m}{\sum_{m \in \{Q,S,F,V\}} I_m \cdot w_m}, \qquad R_{\text{risk}} = 100 - W_{\text{fused}}$$
Missing or low-confidence (`< 0.35`) modalities receive $I_m = 0$ and are explicitly tagged (`NOT_INCLUDED`, `LOW_CONFIDENCE`, `LOW_SNR`) rather than fabricated.

### B. Observational Social Isolation Scoring (`CAREVORA-OBS-SOC-V1`)
Computes an index over 4 weighted observational domains:
1. **Family & External Contact ($0.30$):** $\min(100, 25 + 18.75 \cdot N_{\text{contacts}})$
2. **Peer Interaction Frequency ($0.30$):** Ordinal mapping (`VERY_OFTEN`=100, `OFTEN`=80, `SOMETIMES`=55, `RARELY`=20)
3. **Group Activity Participation ($0.25$):** Attendance ratio, with fairness score $= 75.0$ when `health_mobility_barriers = true`
4. **Solitude Context ($0.15$):** Distinguishes voluntary solitude (`CHOSEN_SOLITUDE`=85) from `MIXED` (55) and `INVOLUNTARY_ISOLATION` (20)

### C. Closed-Loop Domain-Adaptive Recommender (`CAREVORA-ADAPT-REC-V1`)
Ranks culturally grounded non-pharmacological interventions (peer buddy pairing, assisted family video/phone contact, soothing classical/traditional chants, spiritual reflection per Wijesiri et al., 2019, seated story reading, courtyard mobility) by combining: (i) modality and Social Audit domain deficits, (ii) physical mobility constraints (`requires_mobility` down-ranking when `health_mobility_barriers = true`), and (iii) closed-loop feedback from resident post-intervention wellness deltas ($\Delta W = W_{\text{post}} - W_{\text{baseline}}$).

---

## III. Experimental Results (Synthetic Benchmarks Only)

### Table I: 10-Seed Comparative & Ablation Evaluation of RALPA (Phase 4 Verified)
| Model Family | Variant | Binary F1 (%) | 3-Class Trajectory Macro F1 (%) |
|---|---|---|---|
| **LightGBM** | Non-Personalized ML | 74.05 | 61.27 |
| **LightGBM** | Population-Level Curves | 77.09 | 63.77 |
| **LightGBM** | Current-State | 74.69 | 61.98 |
| **LightGBM** | **Proposed RALPA** | **86.61 ± 3.02** | **86.81 ± 3.46** |
| **LogReg / Ridge** | Non-Personalized ML | 79.60 ± 3.60 | 64.79 ± 6.53 |
| **LogReg / Ridge** | Population-Level Curves | 78.66 ± 3.74 | 65.16 ± 7.18 |
| **LogReg / Ridge** | Current-State | — | 63.83 |
| **LogReg / Ridge** | **Proposed RALPA** | **85.11 ± 2.32** | **85.00 ± 3.05** |

*Paired statistical tests across all 10 seeds show statistically significant gains for RALPA vs. all baselines ($p \le 0.0066$ Binary F1, $p < 0.0001$ Trajectory Macro F1; LogReg/Ridge next-visit MAE $= 3.105 \pm 0.245$).*

### Table II: Multimodal Weight Sensitivity Analysis (10 Seeds, Non-Circular Latent Wellness)
| Weight Scheme | Latent Risk MAE ($\downarrow$) | Binary F1 (%) | ROC-AUC ($\uparrow$) |
|---|---|---|---|
| Questionnaire-Only (`1.00 Q`) | 3.6130 ± 0.1447 | 79.19 ± 4.47 | 0.9577 ± 0.0111 |
| Equal Weights (`0.25 each`) | 2.6683 ± 0.1436 | 82.73 ± 4.22 | 0.9675 ± 0.0110 |
| Perturbed Biometric-Heavy (`0.30/0.20/0.25/0.25`) | 2.6595 ± 0.1399 | 83.46 ± 4.48 | 0.9679 ± 0.0106 |
| Perturbed Social-Heavy (`0.30/0.30/0.25/0.15`) | 2.4924 ± 0.1116 | 83.27 ± 4.12 | 0.9690 ± 0.0092 |
| **Canonical Sec 3.2 (`0.40/0.25/0.20/0.15`)** | **2.4135 ± 0.1081** | **83.34 ± 3.77** | **0.9698 ± 0.0088** |
| Data-Learned Ridge (`0.436/0.278/0.157/0.129`) | 2.3890 ± 0.1120 | 83.40 ± 4.16 | 0.9701 ± 0.0086 |

*Canonical Sec 3.2 beats Questionnaire-Only ($\Delta\text{MAE} = -1.200$, Cohen's $d_z = -6.456$, Wilcoxon $p = 0.00195$) and Equal Weights ($\Delta\text{MAE} = -0.255$, $d_z = -4.568$, Wilcoxon $p = 0.00195$).*

### Table III: `CAREVORA-OBS-SOC-V1` 4-Domain Leave-One-Out & Mobility Fairness Ablation (10 Seeds)
| Configuration | ROC-AUC | Isolation F1 (%) | Healthy-Mobility FP Rate (%) |
|---|---|---|---|
| **Full `CAREVORA-OBS-SOC-V1`** | **0.9992 ± 0.0009** | **98.20 ± 1.16** | **0.26 ± 0.83** |
| Equal Domain Weights (`0.25` each) | 0.9988 ± 0.0008 | 97.84 ± 0.73 | 1.30 ± 1.70 |
| Ablate External Contact (`w1=0`) | 0.9925 ± 0.0041 | 95.05 ± 0.98 | 1.33 ± 1.16 |
| Ablate Peer Interaction (`w2=0`) | 0.9958 ± 0.0019 | 96.31 ± 0.77 | 2.01 ± 1.85 |
| Ablate Group Activity (`w3=0`) | 0.9967 ± 0.0020 | 96.43 ± 1.23 | 2.86 ± 2.14 |
| Ablate Solitude Context (`w4=0`) | 0.9979 ± 0.0019 | 96.76 ± 1.48 | 0.63 ± 1.04 |
| **Without Mobility Exemption** | 0.9971 ± 0.0013 | 90.83 ± 1.85 | **38.05 ± 6.72** |

### Table IV: Closed-Loop Adaptive Recommender Counterfactual Ablation (10 Seeds Synthetic)
| Strategy | 6-Cycle Risk Reduction ($\Delta$) | Domain Alignment (%) | Mobility Safety Violation (%) |
|---|---|---|---|
| No Intervention | -2.37 ± 0.13 | 0.0% | 0.0% |
| Static Legacy Activity | 2.08 ± 0.45 | 0.0% | 40.50 ± 3.05 |
| Random Activity Choice | 12.20 ± 0.27 | 34.81 ± 3.36 | 6.57 ± 0.62 |
| Adaptive Open-Loop | 25.52 ± 0.39 | 100.0% | 0.0% |
| **Proposed Closed-Loop (`CAREVORA-ADAPT-REC-V1`)** | **25.99 ± 0.50** | **100.0%** | **0.0%** |

*Closed-loop adaptation outperforms Open-Loop ($\Delta = +0.465$, $d_z = 1.642$, paired $t\text{-test } p = 0.00057$) and Static Legacy ($\Delta = +23.91$, Wilcoxon $p = 0.00195$).*

### Table V: Cross-Distribution 149-Feature Model Calibration Diagnostic (Seed 42)
| Artifact | Threshold | Binary F1 (%) | Binary ROC-AUC | 3-Class Trajectory Macro F1 (%) | Brier Score (Test) |
|---|---|---|---|---|---|
| Deployed Colab v2 Ensemble (Uncalibrated) | 0.31 | 62.96 | 0.8687 | 37.83 | — |
| **Recalibrated Candidate (Platt + Val Threshold)** | **0.21** | **83.46** | **0.9695** | **88.34** | **0.0625 → 0.0603** |

---

## IV. Limitations, Privacy Safeguards & Pre-Pilot Readiness
1. **Zero Real Resident Data:** All empirical metrics evaluate synthetic cohorts and counterfactual models; real clinical validation requires Institutional Ethics Review Committee (ERC/IRB) approval paired with collected UCLA-3 and GDS-15 clinician ground truth (enabled in `CAREVORA` via `/api/residents/{id}/clinical-references` and `/api/residents/{id}/research-export`).
2. **Demographic & Linguistic Scope:** FER-2013 (Goodfellow et al., 2015) and RAVDESS (Livingstone & Russo, 2018) reflect predominantly adult/Western acted or portrait data; domain shift in South Asian older adults motivates future in-domain fine-tuning.
3. **Rule-Informed Weight Priors:** Prior clinical calibration of fusion weights and observational social domain parameters remains future real-cohort work.
