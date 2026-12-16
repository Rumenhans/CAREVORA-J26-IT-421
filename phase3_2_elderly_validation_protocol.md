# CAREVORA – Phase 3.2: Consent-Based Elderly Temporal Emotion Validation Protocol

**Study ID:** `CAREVORA-PHASE3-2-ELDERLY-TEMPORAL-VALIDATION`  
**Current Status:** **`PENDING_ETHICS_AND_DATA_COLLECTION`** (`0` consented elderly participants enrolled; `0` synthetic substitutes permitted)  
**Harness Module:** [`carevora-ai-service/experimental_temporal_smoothing/phase3_2_validation_harness.py`](carevora-ai-service/experimental_temporal_smoothing/phase3_2_validation_harness.py)  
**Manifest Schema:** [`phase3_2_dataset_manifest.json`](phase3_2_dataset_manifest.json)

---

## 1. Research Objective & Hypotheses

Evaluate in real elderly-care environments whether probability-level temporal smoothing (`EMA` and `EMA + margin hysteresis` with `reset_on_no_face=True`) improves consecutive-frame prediction stability **without** suppressing genuine facial expression transitions, inducing excessive outdated-emotion false persistence, or degrading human-annotated emotion recognition accuracy or confidence calibration.

*Core Principle*: Stability (lower frame-to-frame flip rate) must be evaluated jointly alongside accuracy, Macro F1, transition delay, and false persistence—never as a standalone proxy for correctness.

---

## 2. Frozen Experimental Arms (Pre-Registered)

All four arms are frozen prior to data collection and **never tuned on `locked_test`**:

| Arm ID | Mode | `alpha` | `hysteresis_margin` | `confidence_aware` | `reset_on_no_face` | Rationale |
|---|---|---:|---:|---|---|---|
| `arm_1_raw_baseline` | `raw` | 1.00 | 0.00 | No | `True` | Unmodified frame-by-frame production ensemble comparator |
| `arm_2_ema_only_050` | `ema` | 0.50 | 0.00 | Yes | `True` | Tests pure probability smoothing & ECE preservation |
| `arm_3_balanced_ema_hyst_060_005` | `ema_hysteresis` | 0.60 | 0.05 | Yes | `True` | Selected balanced arm (within `0.55–0.60, 0.05` band) |
| `arm_4_low_lag_ema_hyst_080_008` | `ema_hysteresis` | 0.80 | 0.08 | Yes | `True` | Low-lag `val` utility arm from Phase 3.1 |

All arms invoke the unchanged YuNet pilot face detector (scoped strictly to the experimental harness) and unchanged 5-model FER ensemble (`1.08x` unaligned square crop). Production `vision_analyzer.py`, `main.py`, model weights, calibration rules, and `DEFAULT_FACE_DETECTOR = "haar"` remain untouched.

---

## 3. Participant Sampling, Split Design & Environmental Strata

1. **Inclusion & Exclusion**: Explicitly consented elderly residents (`>= 60` years) or legal-guardian proxy-consented participants across `>= 2` participating care homes; immediate exclusion upon consent withdrawal.
2. **Minimum Target Enrollment**:
   - At least **`N >= 30` distinct participants** (`val`: `>= 10` participants; `locked_test`: `>= 20` participants) to avoid single-site or convenience-sample overclaims.
   - Multi-session recording per participant (`2–4` natural care-routine sessions per resident spanning `2–5` minutes each at `1 Hz` CAREVORA capture cadence).
3. **Strict Participant-Level Split**:
   - Data is partitioned **exclusively by `pseudonymous_participant_id`** (`validate_manifest_and_ethics_gates` raises `ValueError` on any participant overlap between `val` and `locked_test`).
   - Random frame-level or random session-level splitting across participants is strictly prohibited.
4. **Stratified Environmental Metadata** (logged per session without retaining images):
   - **Lighting**: Normal indoor (`>= 150 lux`), dim (`40–149 lux`), low-light bedside (`< 40 lux`).
   - **Camera Angle**: Frontal (`|yaw|, |roll| < 10°`) vs. natural head tilt/off-axis (`>= 10°`).
   - **Eyewear / Facial Context**: No glasses vs. prescription eyeglasses; documented facial occlusions or assistive devices.
5. **No Synthetic Substitution Rule**: Synthetic images, augmented FER-2013 composites, or unconsented public web portraits must **never** be used as substitutes for Phase 3.2 real elderly validation.

---

## 4. Required Evaluation Metrics

For every experimental arm (overall, by class, and stratified by lighting, camera angle, and glasses):

1. **Classification Agreement Against Blinded Human Visible-Expression Consensus**:
   - Accuracy, Macro F1, and Per-Class Precision, Recall, and F1 (excluding or reporting `"uncertain"`, `"ambiguous"`, and `"no_visible_face"` frames separately rather than forcing discrete labels).
2. **Temporal Stability & Transition Dynamics**:
   - Frame-to-frame flip rate (%) within annotated steady expression segments.
   - Transition detection delay (frames from human-annotated visible expression onset to arm switch).
   - Post-transition target match rate (%) and false persistence rate (%) of outdated prior labels.
3. **Probability Calibration**:
   - 10-bin Expected Calibration Error (ECE) and Multi-Class Brier Score.
4. **Operational & Safety Metrics**:
   - Immediate state reset recovery after `no_visible_face` / `no_face` segments (`0` stale carry-over).
   - Zero cross-resident/cross-session state leakage (`(pseudonymous_participant_id, session_id)` key isolation).
   - End-to-end API/pipeline latency (`mean`, `p95` ms).

---

## 5. Statistical Analysis Plan Accounting for Temporal Correlation

Because consecutive video frames within a resident session are strongly autocorrelated:
1. **Cluster-Resampled Confidence Intervals**: Primary 95% CIs are computed via **participant-cluster bootstrap** (`participant_cluster_bootstrap_ci` in `phase3_2_validation_harness.py`, `1,000` resamples over whole participants—not individual frames), reporting exact `n_participants` and `n_observations`.
2. **Paired Participant-Level Hypothesis Testing**: Arm differences (e.g., `Arm 3` vs. `Arm 1 Raw` on participant-mean Accuracy, Macro F1, Flip Rate, False Persistence, and Brier Score) are tested using paired Wilcoxon signed-rank tests at the **participant level (`n = n_participants`)** with Holm-Bonferroni correction across the 3 smoothing arms.
3. **Honest Generalization Limits**: Results from `N < 30` or single-site convenience cohorts must be explicitly flagged as exploratory and non-generalizable across ethnicities, age bands, dementia/neurological hypomimia subgroups, or camera hardware.
