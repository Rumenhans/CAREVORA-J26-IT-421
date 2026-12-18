# CAREVORA — Phase V4.0: Future Speaker-Disjoint Sinhala Validation Protocol

**Governance Prerequisite:** Execution of this protocol on real Sinhala elderly participants is **STRICTLY HALTED** until every V3.8.1 institutional blocker (`B1`–`B8`: signed ERC/IRB approval certificate, independent blinded back-translation, geriatric & biostatistics sign-offs, `>= 2` care-home site authorizations, and DPO/InfoSec live encrypted vault & storage provisioning) is independently verified.

---

## 1. Strict Split & Zero-Leakage Protocol

1. **Disjointness Invariants (Hard Assertions via V3.7 `dataset_validator.py` + V3.8.1 `PersistentLockedTestSeal`):**
   - **Zero speaker overlap:** `speakers(train) ∩ speakers(val) ∩ speakers(locked_test) = ∅`.
   - **Zero session overlap:** `sessions(train) ∩ sessions(val) ∩ sessions(locked_test) = ∅`.
   - **Zero duplicate / near-duplicate audio overlap:** Exact `audio_sha256` AND coarse `waveform_perceptual_hash` must be strictly disjoint across all splits.
   - **Zero synthetic / single-speaker contamination:** `SYNTHETIC_EDGE_TTS`, `SINGLE_SPEAKER_QUARANTINED`, and `RAVDESS_DEV_EXPOSED` are hard-blocked from human evaluation splits.
   - **No development-exposed actors as virgin test:** RAVDESS Actors 01–24 (including Actors 21–24) may **never** be reported as a virgin locked test set.
2. **Demographic & Site Stratification:**
   - Recommended split allocation: `60%` train / `20%` validation / `20%` virgin locked test (or site-held-out external test when `>= 3` care homes participate), stratified by `(age_band [60-74, 75-84, 85+], sex, dialect_region)`.
   - All preprocessing parameters, feature scalers, temperature scaling $T$, and `UNCERTAIN` thresholds $(\tau_{\text{conf}}, \tau_{\text{margin}})$ are frozen on `val` ONLY. `locked_test` is unsealed **exactly once** under `PersistentLockedTestSeal` with tamper-evident SHA-256 hash-chained audit logging.

---

## 2. Mandatory `INSUFFICIENT_DATA` Sufficiency Gates

If **any** gate below fails, the evaluation runner **must halt headline metric claims and return `status = "INSUFFICIENT_DATA"`**:

| Sufficiency Gate | Minimum Mandatory Floor | Target Benchmark Cohort |
| :--- | :---: | :---: |
| **Total Independent Real Sinhala Elderly Speakers** | `>= 20` speakers | `36–48` speakers (`>= 2` sites) |
| **Speakers per Split (`train / val / locked_test`)** | `>= 10` / `>= 5` / `>= 5` | `>= 20` / `>= 8` / `>= 8` |
| **Minimum Clips per Core Class (`ANG, FEA, HAP, NEU, SAD`) in `val` & `locked_test`** | `>= 15` clips / class | `>= 30` clips / class |
| **Blinded Dual-Rater Agreement (Cohen's / Fleiss' $\kappa$)** | `>= 0.65` | `>= 0.72` |
| **Per-Participant Consent & Ongoing Verbal Assent** | `100%` verified active (`ConsentAssentRegistry`) | `100%` audited |

---

## 3. Mandatory Evaluation Metrics & Denominator Discipline

Every model candidate evaluated under this protocol (frozen V3.9 M3 English baseline, M1 baseline, and future Sinhala-adapted XLS-R / Whisper-Small / Prosody-Fusion models) MUST report the full table below on **identical clips and splits**:

| Category | Required Metrics | Reporting Rule |
| :--- | :--- | :--- |
| **Classification Quality** | **Accuracy**, **Macro-F1**, **UAR (Balanced Accuracy)** | Report on **both** (a) all-submitted denominator (`n_total`) and (b) accepted non-`UNCERTAIN` subset (`n_accepted`) — **never** conflate denominators. |
| **Per-Class Safety** | **Per-class Precision, Recall, F1 & Support** for all 5 classes (`ANG, FEA, HAP, NEU, SAD`) + `5 × 5` accepted & `5 × 6` all-submitted Confusion Matrices (with `UNCERTAIN` column) | Explicitly highlight `SAD` and `FEA` recall and `SAD <-> NEU` confusion counts; `DIS` must never be mapped to Confusion. |
| **Calibration Quality** | **10-bin ECE**, **MCE**, **Multiclass Brier Score**, **NLL** | Computed on **all submitted** calibrated probabilities prior to abstention, with temperature $T$ fit strictly on `val`. |
| **Statistical Uncertainty** | **Speaker-Clustered Bootstrap 95% CIs** (`n_boot >= 2,000`, resampling speakers, not clips) + paired speaker-level Wilcoxon test vs. frozen V3.9 M3 baseline | Prevents artificially narrow clip-level CIs caused by within-speaker correlation. |
| **Uncertainty Coverage** | **`UNCERTAIN` Rejection Rate (%)**, **Accepted Coverage (%)**, Risk–Coverage Curve | Also report prevalence of human-annotated `MIXED` / `UNCERTAIN` utterances separately from the 5-class core denominator. |
| **Runtime & Resource Efficiency** | **Cold-start (ms)**, **Warm Median & P95 AI Latency (ms)**, **Peak RSS Memory (MB)**, **Artifact Disk Size (MB)** | Measured in fresh isolated CPU subprocesses with audio recording duration explicitly separated from AI processing time. |
| **Environmental & Covariate Slices** | Near-field (`0.4–0.6 m`) vs. far-field (`1.2–1.8 m`), quiet vs. normal room noise, `age_band` (`60-74`, `75-84`, `85+`), `presbyphonia_reported`, `dentures_worn`, `hearing_aid`, regional dialect | Ensures domain adaptation does not fail disproportionately on the oldest (`85+`) or soft-voiced residents. |
