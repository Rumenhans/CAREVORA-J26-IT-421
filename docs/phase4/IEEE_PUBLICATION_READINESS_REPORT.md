# CAREVORA – IEEE Publication Readiness Audit Report

**Target Venue Class:** IEEE Biomedical & Health Informatics / IEEE Access / IEEE Conference (Systems & Methodological Track)  
**Overall Verdict:**
- **For a System Architecture & Synthetic Methodological Proof-of-Concept Paper:** `PARTIALLY READY` (strong architecture, leak-free 10-seed comparative & ablation evidence, full reproducibility; needs citation audit and real-world limitation framing).
- **For a Clinical Effectiveness / Real-World Validation Paper:** **`NOT READY — PENDING REAL DATA & ETHICAL APPROVAL`** (0 real elderly-care resident samples evaluated).

---

## Section-by-Section IEEE Manuscript Readiness Audit

| Paper Section | Current Evidence Available | Readiness | Gaps to Close Before Submission |
|---|---|---|---|
| **1. Research Problem & Contribution** | Clear problem statement (early non-diagnostic detection of loneliness & social-isolation deterioration in elderly care via resident-adaptive longitudinal modeling rather than static thresholds). | **READY** | Explicitly scope claims to *algorithmic feasibility and software architecture*; avoid any clinical efficacy claims. |
| **2. Methodology & RALPA Architecture** | Complete end-to-end architecture (Flutter → Spring Boot → FastAPI → RALPA) with unified 4-modality fusion (`0.40 Q, 0.25 S, 0.20 F, 0.15 V`), missing-modality renormalization, probability-weighted facial scoring, elapsed-day OLS trend, and ML/empirical conflict harmonization. | **READY** | Include an architecture figure showing exact data flow, missing-modality reweighting equations, and causal timestamp alignment. |
| **3. Dataset Origin & Limitations** | Reproducible synthetic longitudinal cohort (`150` residents × `10` visits per seed × `10` seeds; `60/20/20` resident-level zero-overlap splits). | **PARTIALLY READY (Synthetic Only)** | Must transparently label all datasets as synthetic (`real_data_samples = 0`). To claim clinical validity, collect ethically approved multi-site elderly-care data paired with UCLA-3 / GDS-15 reference scores. |
| **4. Comparative Experimental Evaluation (Sec 3.3)** | 4 distinct models (Non-Personalized ML, Population-Level Cohort Curves, Current-State, Proposed RALPA) compared across equivalent families (LightGBM & Logistic Regression/Ridge) over **10 seeds** with Mean ± SD, 95% CIs, paired t-tests, Wilcoxon signed-rank tests, Cohen's $d_z$, confusion matrices, and separate cross-distribution evaluation of the deployed 149-feature Colab v2 model. | **READY (Synthetic Benchmark)** | Report both LightGBM and Logistic Regression tables side by side; include deployed 149-feature cross-distribution gap (`36.12 ± 7.67` Macro F1) as an honest domain-shift case study. |
| **5. Ablation Study (Sec 3.5)** | 4-stage progressive ablation (Current-State → +Multimodal Fusion → +Resident Baseline → +Temporal Trend / Full RALPA) verified across 10 seeds in both model families. | **READY (Synthetic Benchmark)** | Include paired significance tests between adjacent ablation stages (Stage 2→3 and Stage 3→4) in the paper appendix. |
| **6. Reproducibility & Implementation Details** | Exact seeds (`[7, 13, 21, 42, 77, 101, 202, 303, 404, 505]`), deterministic scripts (`evaluate_ralpa_methodology.py`, `run_multiseed_ralpa_evaluation.py`, `retrain_ralpa_pipeline.py`), verified JSON artifacts, and automated unit/regression tests across Python, Spring Boot, and Flutter. | **READY** | Pin exact `requirements.txt` package versions (`scikit-learn`, `lightgbm`, `scipy`, `torch`) and publish a clean anonymized artifact repository tag upon acceptance. |
| **7. Limitations & Ethical Considerations** | Documented in `REAL_WORLD_DATA_READINESS.md` and `PRIVACY_AND_RESPONSIBLE_AI_AUDIT.md`: synthetic cohort limitation, non-diagnostic framing, human-in-the-loop oversight, IDOR remediation needed, consent/retention governance, and ERC/IRB prerequisite. | **READY (Honest Disclosure)** | Resolve resident-level RBAC/IDOR controls and persistent consent tracking before any pilot deployment. |
| **8. References & Citation Verification** | Methodology references `IT23228108(2).pdf`, RAVDESS (Livingstone & Russo, 2018), LightGBM (Ke et al., 2017), scikit-learn (Pedregosa et al., 2011), and standardized loneliness/depression scales (UCLA Loneliness Scale, GDS). | **PARTIALLY READY** | Verify every DOI, year, author list, and exact IEEE citation format in the final manuscript `.bib` file; ensure no uncited claims or hallucinated references exist. |

---

## Summary of Key Verified 10-Seed Findings (Synthetic Cohort Only)

- **LightGBM (10 seeds):** RALPA achieves Binary F1 `86.61 ± 3.02%` (vs. `74.05%` Non-Personalized, `77.09%` Population-Level, `74.69%` Current-State; all paired $p \le 0.0001$, $d_z \ge 2.25$) and 3-Class Trajectory Macro F1 `86.81 ± 3.46%` (vs. `61.27%`, `63.77%`, `61.98%`; all paired $p < 0.0001$, $d_z \ge 2.96$).
- **Logistic Regression / Ridge (10 seeds):** RALPA achieves Binary F1 `85.11 ± 2.32%` (all paired $p \le 0.0066$) and 3-Class Trajectory Macro F1 `85.00 ± 3.05%` (vs. `64.79%`, `65.16%`, `63.83%`; all paired $p < 0.0001$, $d_z \ge 2.38$), and lowest next-visit MAE `3.105 ± 0.245` (`p < 0.0001` vs. all 3 baselines).
- **Honest Non-Clinical Claim:** These results validate the **resident-adaptive longitudinal algorithm** under controlled synthetic assumptions; they do **not** prove clinical effectiveness in real elderly-care homes.
