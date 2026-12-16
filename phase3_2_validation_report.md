# CAREVORA – Phase 3.2: Consent-Based Elderly Temporal Emotion Validation Report

**Generated Timestamp (UTC):** `2026-12-16T06:36:09Z`  
**Study Status:** **`PENDING_ETHICS_AND_DATA_COLLECTION`**  
**Consented Participants Enrolled:** **`0`** (Target: `>= 30` across `>= 2` care homes)  
**Consented Annotated Sessions Collected:** **`0`**  
**Production Deployment Authorization:** **UNAUTHORIZED** (`DEFAULT_FACE_DETECTOR = "haar"` unchanged; temporal smoothing strictly experimental)

---

## 1. Ethical & Empirical Readiness Gate Finding

Following [`docs/phase4/REAL_WORLD_DATA_READINESS.md`](docs/phase4/REAL_WORLD_DATA_READINESS.md) and a repository audit, **no institutional IRB/ERC approval (`irb_erc_approved = false`) and no explicitly consented elderly-care participant recordings or blinded human annotations exist in CAREVORA**.

In strict adherence to research integrity:
- **Zero synthetic, augmented, or public-dataset (`FER-2013` / `clean_faces`) images were substituted** for elderly clinical validation.
- **Zero empirical metrics were fabricated** (`measured_results: null` in [`phase3_2_results.json`](phase3_2_results.json)).
- Instead, the complete study protocol, annotation manual, privacy/erasure checklist, participant-grouped evaluation harness, and pre-registered frozen arm configuration were built, unit-tested, and verified ready for execution once IRB approval and resident consent are secured.

---

## 2. Pre-Registered Frozen Experimental Arms

Evaluated in [`phase3_2_validation_harness.py`](carevora-ai-service/experimental_temporal_smoothing/phase3_2_validation_harness.py) (`FROZEN_EXPERIMENTAL_ARMS`):

1. **`arm_1_raw_baseline`**: `mode="raw"`, `alpha=1.00`, `margin=0.00`, `reset_on_no_face=True`
2. **`arm_2_ema_only_050`**: `mode="ema"`, `alpha=0.50`, `margin=0.00`, `confidence_aware=True`, `reset_on_no_face=True`
3. **`arm_3_balanced_ema_hyst_060_005`**: `mode="ema_hysteresis"`, `alpha=0.60`, `margin=0.05`, `confidence_aware=True`, `reset_on_no_face=True`
4. **`arm_4_low_lag_ema_hyst_080_008`**: `mode="ema_hysteresis"`, `alpha=0.80`, `margin=0.08`, `confidence_aware=True`, `reset_on_no_face=True`

![CAREVORA Phase 3.2 Study Status & Frozen Arms](phase3_2_comparison.png)

---

## 3. Enforced Technical & Statistical Safeguards

Verified programmatically inside [`phase3_2_validation_harness.py`](carevora-ai-service/experimental_temporal_smoothing/phase3_2_validation_harness.py):
- **Hard Governance Gate (`validate_manifest_and_ethics_gates`)**: Blocks evaluation (`PENDING_ETHICS_AND_DATA_COLLECTION`) when IRB approval or active consent is absent, rejects withdrawn consent (`consent_withdrawn=True`), rejects identity linkage or unapproved image storage (`identifiable_frames_stored=True` without authorization), and raises `ValueError` on any participant overlap between `val` and `locked_test`.
- **Autocorrelation-Aware Statistics (`participant_cluster_bootstrap_ci`)**: Computes 95% CIs at the **participant-cluster level** (`n_participants` resampled with replacement) so repeated correlated frames never artificially inflate statistical significance.
- **Ambiguity & Non-Diagnostic Ground Truth (`ALLOWED_HUMAN_LABELS` & `compute_cohens_kappa`)**: Supports `uncertain`, `ambiguous`, and `no_visible_face` labels without forcing ambiguous elderly expressions into discrete emotion classes, and audits blinded annotator Cohen's kappa before scoring.

---

## 4. Expected Post-Collection Output Schema (`measured_results`)

Once IRB-approved consented sessions (`val` >=10 participants, `locked_test` >=20 participants) are populated in [`phase3_2_dataset_manifest.json`](phase3_2_dataset_manifest.json), the harness will populate per-arm participant-clustered estimates (`n`, mean, 95% CI) for:
- Overall Accuracy, Macro F1, and Per-Class Precision/Recall/F1 (with uncertain/ambiguous prevalence reported separately).
- Steady Flip Rate, Transition Detection Delay, Post-Transition Target Match, and False Persistence.
- Probability Calibration (10-bin ECE and Brier Score), `no_face` immediate reset verification, cross-resident/session isolation checks, end-to-end latency (`mean`, `p95`), and stratified results across lighting, camera angle, and eyeglasses.

---

## 5. Final Recommendation & Pilot Qualification Decision

- **Pilot Qualification Decision**: **NO CONFIGURATION CURRENTLY QUALIFIES FOR A LARGER CONTROLLED PILOT OR PRODUCTION DEPLOYMENT** because **0 consented elderly participants** have been evaluated (`study_status = PENDING_ETHICS_AND_DATA_COLLECTION`).
- **Authorized Next Step**: Keep production completely unchanged (`DEFAULT_FACE_DETECTOR = "haar"`, YuNet behind feature flag, temporal smoothing strictly inside `experimental_temporal_smoothing/`), obtain formal ERC/IRB approval + care-home MOUs + written informed consent using [`phase3_2_privacy_and_ethics_checklist.md`](phase3_2_privacy_and_ethics_checklist.md), collect and blind-annotate real elderly sessions under [`phase3_2_annotation_guidelines.md`](phase3_2_annotation_guidelines.md), and re-run [`phase3_2_validation_harness.py`](carevora-ai-service/experimental_temporal_smoothing/phase3_2_validation_harness.py).
- **Production Deployment Status**: **REMAINS UNAUTHORIZED.**
