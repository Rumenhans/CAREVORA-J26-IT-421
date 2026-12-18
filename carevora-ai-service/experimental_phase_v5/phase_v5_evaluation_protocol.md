# CAREVORA — Phase V5: Speaker-Independent Evaluation Protocol

**Evaluation Engine Code:** [evaluation_engine_v5.py](file:///c:/Users/HP/Downloads/CAREVORA-J26-IT-421-main%20(1)/CAREVORA-J26-IT-421-main/carevora-ai-service/experimental_phase_v5/src/evaluation_engine_v5.py)  
**Uncertainty & OOD Code:** [uncertainty_and_ood_v5.py](file:///c:/Users/HP/Downloads/CAREVORA-J26-IT-421-main%20(1)/CAREVORA-J26-IT-421-main/carevora-ai-service/experimental_phase_v5/src/uncertainty_and_ood_v5.py)  
**Unit Verification:** All metric formulas, bootstrap CIs, OOD-FAR, Coverage–Risk/AURC, and zero-leakage assertions are verified by `test_04`, `test_05`, `test_06`, and `test_08` (`8 / 8` passed).

---

## 1. Strict Split Architecture & Leakage Prevention

1. **Speaker-Independent Partitioning (`create_speaker_independent_splits` + `assert_zero_leakage`):**
   - Primary split ratio: `60%` train speakers / `20%` validation speakers / `20%` virgin locked-test speakers (or nested speaker-disjoint GroupKFold for `20–30` speaker pilot cohorts, paired with an untouched held-out institutional site when `>= 2` care homes participate).
   - **Three Hard Leakage Assertions:**
     1. `speakers(train) ∩ speakers(val) ∩ speakers(locked_test) = ∅`
     2. `sessions(train) ∩ sessions(val) ∩ sessions(locked_test) = ∅`
     3. `audio_sha256(train) ∩ audio_sha256(val) ∩ audio_sha256(locked_test) = ∅`
   - All feature scalers, PCA subspaces, Mahalanobis covariances, temperature $T$, and uncertainty thresholds $(\tau_{\text{conf}}, \tau_{\text{margin}}, \tau_{\text{ent}})$ are fit strictly inside `train` / `val`. `locked_test` is unsealed **exactly once** under tamper-evident logging (`V3.8.1 PersistentLockedTestSeal`).
2. **External Institutional Validation:**
   - Reserved exclusively for a geographically/institutionally separate Sri Lankan care home once ethics approval (`B1`–`B8`) and multi-site data collection are completed — never simulated using synthetic or single-speaker audio.

---

## 2. Complete Mandatory Section 7 Metric Definitions

Every model in `E1`–`E7` MUST report **all 13+ metrics below** via `evaluate_predictions_v5()` on identical speaker-disjoint splits:

| # | Metric | Exact Definition & Denominator Rule | Safety / Reliability Target |
| :-: | :--- | :--- | :--- |
| **1** | **All-Submitted Exact Accuracy** | `correct_accepted / n_total_submitted` (abstained `UNCERTAIN` & `OUT_OF_DOMAIN` count as non-exact in denominator) | Reported side-by-side with Accepted Accuracy; **never** hidden |
| **2** | **Accepted-Subset Accuracy** | `correct_accepted / n_accepted` (evaluated strictly on non-abstained predictions) | Demonstrates selective prediction reliability |
| **3** | **Macro-F1** | Unweighted arithmetic mean of F1 across `HAPPY`, `SAD`, `ANGRY`, `FEAR`, `CALM` | Primary class-balanced performance metric |
| **4** | **UAR (Unweighted Average Recall)** | Mean of per-class recalls across all 5 classes | Prevents majority-class bias |
| **5** | **Balanced Accuracy** | Numerically identical to multiclass UAR (`sklearn.metrics.balanced_accuracy_score`) | Reported explicitly alongside UAR |
| **6** | **Per-Class Precision & Recall** | Individual Precision, Recall, F1, accepted support, `UNCERTAIN` count, and `OOD` count for each of the 5 classes | **Mandatory safety focus on `SAD` Recall and `FEAR` Recall** (`sad_recall_safety_alert` & `fear_recall_safety_alert` trigger if `< 0.65`) |
| **7** | **Confusion Matrices (`5×5` & `5×7`)** | `5×5` accepted matrix AND `5×7` all-submitted matrix (`+ UNCERTAIN, OUT_OF_DOMAIN` columns) | Exposes `SAD <-> CALM`, `SAD <-> FEAR`, and abstention distribution |
| **8** | **Expected Calibration Error (`ECE`, 10-bin)** | Weighted absolute gap between bin accuracy and bin confidence computed on **all submitted** calibrated probabilities pre-abstention (plus `MCE`, `Brier`, `NLL`) | Target `ECE <= 0.05` |
| **9** | **OOD False Acceptance Rate (`OOD-FAR`)** | `1 - OOD_Detection_Rate`: fraction of **true OOD** samples (non-Sinhala speech, synthetic TTS, non-speech noise/tones, corrupted audio) erroneously accepted as in-domain | Lower is safer; target `OOD-FAR <= 0.10` with in-domain false OOD `<= 0.03` |
| **10** | **Coverage–Risk Curve & `AURC`** | Selective error rate `Risk(c)` as coverage `c` varies across confidence cutoffs, summarized by Area Under Risk–Coverage Curve (`AURC`) | Quantifies whether high confidence reliably predicts low error |
| **11** | **Speaker-Clustered 95% CIs** | Bootstrap resampling **whole speakers** (`n_boot = 2,000`), NOT individual clips, for Accuracy, Macro-F1, and UAR | Accounts for within-speaker correlation across elderly participants |
| **12** | **CPU Inference Latency** | Cold-start (ms), warm median (ms), and P95 (ms) measured in fresh CPU subprocess with **audio recording duration separated explicitly** from AI compute time | Target interactive `< 500 ms` warm median on CPU |
| **13** | **Peak Memory Usage (`Peak RSS`)** | Process `peak_wset` / Peak RSS (MB) and artifact disk size (MB) measured in fresh isolated subprocess | Ensures feasible institutional care-home server deployment |

---

## 3. Mandatory Elderly Covariate & Acoustic Stress Slicing

Once genuine Sinhala elderly data exist, `evaluate_predictions_v5()` will be disaggregated by:
- **Age Band:** `60–74`, `75–84`, `85+` (verifying whether `AgeAdaptiveHybridAttentionV5`'s FiLM conditioning actually prevents accuracy degradation in the oldest cohort).
- **Vocal Aging & Medical Covariates:** Documented presbyphonia / breathy voice (`low HNR`), dentures worn, hearing-aid use, and sex.
- **Recording Environment:** Near-field quiet (`0.4–0.6 m`) vs. far-field residential room (`1.2–1.8 m`) vs. natural care-home ambient noise.
- **Regional Sinhala Dialect:** Western, Central/Kandyan, Southern, Sabaragamuwa.
- **Vocal Expression vs. Self-Report Cross-Tabulation:** Reported separately to study cultural stoicism and expressive-vs-internal affect divergence without contaminating acoustic classifier ground truth.
