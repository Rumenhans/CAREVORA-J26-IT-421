# CAREVORA – IEEE Publication Readiness Audit Report

**Target Venue Class:** IEEE Biomedical & Health Informatics / IEEE Access / IEEE Conference (Systems & Methodological Track)  
**Overall Verdict:**
- **For a System Architecture & Synthetic Methodological Proof-of-Concept Paper:** `PARTIALLY READY` (strong architecture, leak-free 10-seed comparative & ablation evidence, full reproducibility; needs citation audit and real-world limitation framing).
- **For a Clinical Effectiveness / Real-World Validation Paper:** **`NOT READY — PENDING REAL DATA & ETHICAL APPROVAL`** (0 real elderly-care resident samples evaluated).

---

## Section-by-Section IEEE Manuscript Readiness Audit

| Paper Section | Current Evidence Available | Readiness | Gaps to Close Before Submission |
|---|---|---|---|
| **1. Research Problem & Contribution** | Clear problem statement (early non-diagnostic detection of loneliness & social-isolation deterioration in elderly care via resident-adaptive longitudinal modeling + closed-loop intervention support). | **READY** | Explicitly scope claims to *algorithmic feasibility and software architecture*; avoid any clinical efficacy claims. |
| **2. Methodology & RALPA Architecture** | Complete end-to-end architecture (Flutter → Spring Boot → FastAPI → RALPA + `CAREVORA-ADAPT-REC-V1`) with unified 4-modality fusion (`0.40 Q, 0.25 S, 0.20 F, 0.15 V`), missing-modality renormalization, mobility-exempt `CAREVORA-OBS-SOC-V1`, persisted numeric biometrics/UTC timestamps, and `UCLA-3`/`GDS-15` ground-truth capture. | **READY** | Compile IEEEtran draft (`docs/ieee/carevora_ieee_paper.tex`) with system figure showing exact data flow and causal timestamp alignment. |
| **3. Dataset Origin & Limitations** | Reproducible synthetic longitudinal cohort (`150` residents × `10` visits per seed × `10` seeds; `60/20/20` resident-level zero-overlap splits) plus `carevora_real_longitudinal_v1` pseudonymized research export pipeline. | **PARTIALLY READY (Synthetic Only)** | Must transparently label all datasets as synthetic (`real_data_samples = 0`). To claim clinical validity, collect ethically approved multi-site elderly-care data paired with UCLA-3 / GDS-15 reference scores. |
| **4. Comparative Experimental Evaluation (Sec 3.3)** | 4 distinct models compared across LightGBM & Logistic Regression/Ridge over **10 seeds** + **Phase 5 (`PHASE5_IEEE_EXPERIMENTS.json`)**: non-circular weight sensitivity (`MAE = 2.41` vs `3.61` Q-only), `CAREVORA-OBS-SOC-V1` leave-one-out ablation (`0.26%` vs `38.05%` mobility FP), closed-loop recommender counterfactual (`25.99` vs `2.08` pts reduction), and deployed 149f Platt recalibration check (`37.83% → 88.34%` Macro F1). | **READY (Synthetic Benchmark)** | Include deployed 149-feature cross-distribution gap as an honest domain-shift case study alongside the recalibration candidate metrics. |
| **5. Ablation Study (Sec 3.5)** | 4-stage progressive RALPA ablation + 4-domain Social Audit ablation + Recommender open-vs-closed-loop ablation across 10 seeds with paired tests ($p$, Cohen's $d_z$). | **READY (Synthetic Benchmark)** | Verify table formatting against target conference page limits. |
| **6. Reproducibility & Implementation Details** | Exact seeds (`[7, 13, 21, 42, 77, 101, 202, 303, 404, 505]`), deterministic scripts (`evaluate_ralpa_methodology.py`, `run_multiseed_ralpa_evaluation.py`, `retrain_ralpa_pipeline.py`, `evaluate_phase5_ieee_experiments.py`), verified JSON artifacts, and automated unit/integration tests across Python, Spring Boot, and Flutter. | **READY** | Pin exact `requirements.txt` package versions (`scikit-learn`, `lightgbm`, `scipy`, `torch`) and publish a clean anonymized artifact repository tag upon acceptance. |
| **7. Limitations & Ethical Considerations** | Documented in `REAL_WORLD_DATA_READINESS.md`, `PRIVACY_AND_RESPONSIBLE_AI_AUDIT.md`, and `PHASE_4D_FINAL_REMEDIATION_REPORT.md`: RBAC/IDOR remediation verified, opt-in consent governance modal (`ALL`..`RESEARCH_EXPORT`) + `UCLA-3`/`GDS-15` clinician UI wired, non-diagnostic framing, and ERC/IRB gate. | **READY (Pre-Pilot Ready)** | Obtain Institutional ERC/IRB sign-off and live TLS/KMS ops review prior to real care-home pilot collection. |
| **8. References & Citation Verification** | Verified DOIs and metadata stored in `docs/ieee/references.bib` covering Russell (1996), Hughes et al. (2004, UCLA-3), Sheikh & Yesavage (1986, GDS-15), Wijesiri et al. (2019), Livingstone & Russo (2018, RAVDESS), Cao et al. (2014, CREMA-D), Goodfellow et al. (2015, FER2013), Ke et al. (2017, LightGBM), Pedregosa et al. (2011, scikit-learn), plus manuscript drafts (`docs/ieee/CAREVORA_IEEE_MANUSCRIPT_DRAFT.md`, `carevora_ieee_paper.tex`). | **READY (IEEE Conference Track)** | Final proofread by co-authors and IEEE PDF eXpress compliance check on submission. |

---

## Summary of Key Verified 10-Seed Findings (Synthetic Cohort Only)

- **LightGBM (10 seeds):** RALPA achieves Binary F1 `86.61 ± 3.02%` (vs. `74.05%` Non-Personalized, `77.09%` Population-Level, `74.69%` Current-State; all paired $p \le 0.0001$, $d_z \ge 2.25$) and 3-Class Trajectory Macro F1 `86.81 ± 3.46%` (vs. `61.27%`, `63.77%`, `61.98%`; all paired $p < 0.0001$, $d_z \ge 2.96$).
- **Logistic Regression / Ridge (10 seeds):** RALPA achieves Binary F1 `85.11 ± 2.32%` (all paired $p \le 0.0066$) and 3-Class Trajectory Macro F1 `85.00 ± 3.05%` (vs. `64.79%`, `65.16%`, `63.83%`; all paired $p < 0.0001$, $d_z \ge 2.38$), and lowest next-visit MAE `3.105 ± 0.245` (`p < 0.0001` vs. all 3 baselines).
- **Honest Non-Clinical Claim:** These results validate the **resident-adaptive longitudinal algorithm** under controlled synthetic assumptions; they do **not** prove clinical effectiveness in real elderly-care homes.
