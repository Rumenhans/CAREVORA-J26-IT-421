# [DRAFT – FOR INSTITUTIONAL REVIEW] Biostatistics & Experimental Evaluation Review Checklist

> **DOCUMENT STATUS: DRAFT – FOR INSTITUTIONAL REVIEW ONLY.**  
> To be completed by a qualified biostatistician or ML methodology reviewer prior to ERC/IRB submission.

---

## 1. Reviewer Identification (Blank Until Completed)

- **Reviewer Full Name & Credentials:** `[TO BE COMPLETED BY BIOSTATISTICIAN]`
- **Department / Institution:** `[TO BE COMPLETED BY BIOSTATISTICIAN]`
- **Date of Review (`YYYY-MM-DD`):** `[PENDING]`

---

## 2. Sample Size, Stratification & Statistical Validity Review Items

- [ ] **Honest Study Phase Classification:** Initial cohort (`min >= 20` independent speakers; target `36–48` speakers across `>= 2` care homes) is explicitly framed as a **feasibility, benchmarking, and speaker-independent domain-adaptation sample** — NOT a confirmatory clinical effectiveness trial.
- [ ] **Data-Sufficiency Floor Verified (V3.7 Gate):** Confirms hard minimum thresholds before reporting Sinhala headline metrics (`>= 20` total independent speakers: `>= 10` train, `>= 5` val, `>= 5` locked_test; `>= 15` clips per core class in `val` and `locked_test`; otherwise report `INSUFFICIENT_DATA`).
- [ ] **Speaker-Disjoint & Session-Disjoint Partitioning:** Confirms zero speaker overlap, zero session overlap, and zero exact/perceptual audio duplicate leakage across `train`, `val`, and `locked_test`, stratified by `(age_band, sex)` (`60-74`, `75-84`, `85+`).
- [ ] **Clustered Uncertainty Estimation:** Confirms primary metrics (Accuracy, Macro-F1, UAR, per-class Precision/Recall/F1, ECE, Brier score, NLL) use **speaker-clustered bootstrap 95% confidence intervals** (resampling speakers, not clips) to account for within-speaker correlation.
- [ ] **Paired Model Comparisons & Multiple-Testing Control:** Confirms paired non-parametric comparisons across candidate models (e.g., speaker-level paired Wilcoxon / bootstrap paired difference) with explicit adjustment or primary-endpoint pre-specification.
- [ ] **Inter-Rater Reliability (IRR) Protocol:** Confirms blinded dual native-Sinhala annotation (`Rater_A`, `Rater_B`, blinded third adjudicator) with pre-specified Cohen's $\kappa$ / Fleiss' $\kappa$ reporting (minimum quality bar `>= 0.65`) and explicit `MIXED` / `UNCERTAIN` / `AMBIGUOUS` retention rather than forced-choice distortion.
- [ ] **Single-Use Locked Test Seal:** Confirms `locked_test` is accessed **once only** after model selection, feature normalization, temperature scaling, and thresholds are frozen on `val`, enforced via persistent hash-chained audit logging (`PersistentLockedTestSeal`).
- [ ] **Provenance & Taxonomy Integrity:** Confirms zero synthetic TTS / single-speaker mixing into human evaluation splits and prohibition of mapping RAVDESS code `07` (Disgust) to elderly Confusion.

---

## 3. Biostatistician Determination

- `[ ] STATISTICALLY SOUND FOR FEASIBILITY / BENCHMARKING PROTOCOL`
- `[ ] REVISIONS REQUIRED (SEE BELOW)`

**Statistical Recommendations / Sample-Size Adjustments:**  
`[TO BE COMPLETED BY BIOSTATISTICIAN]`

**Signature & Date:** `[PENDING]`
