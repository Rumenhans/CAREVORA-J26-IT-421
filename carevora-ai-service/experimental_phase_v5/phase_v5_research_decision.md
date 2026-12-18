# CAREVORA — Phase V5: Research Decision & Next Milestone Determination

**Research Title:** *"An Age-Adaptive, Uncertainty-Aware Hybrid Speech Emotion Recognition Framework for Sinhala-Speaking Elderly Individuals"*  
**Isolation Root:** `carevora-ai-service/experimental_phase_v5/`  
**Production Deployment Status:** **NOT DEPLOYED (`DEFAULT_VOICE_PIPELINE = "legacy"`, `pilot_enabled = false`)**

---

> ## **FORMAL PHASE V5 RESEARCH DECISION**
> ### **`RESEARCH_INFRASTRUCTURE_READY — MODEL_TRAINING_AND_VALIDATION_BLOCKED_BY_ETHICS_AND_DATA`**
> - **Sinhala Elderly Dataset Eligibility Status:** **`INSUFFICIENT_DATA_FOR_SINHALA_ELDERLY_VALIDATION`** (`n = 0` genuine Sinhala elderly recordings; `0` speakers).
> - **Institutional Ethics Readiness Status:** **`NOT_VERIFIED`** (`0` signed ERC/IRB approvals; blockers `B1`–`B8` unresolved).
> - **Large Pretrained Backbones (`WavLM Base+`, `HuBERT Base`, `XLS-R 300M`):** **NOT DOWNLOADED** (programmatically gated behind explicit user approval & resource review).
> - **Model Training Status:** **`NOT_EXECUTED` (`0` training runs performed on ineligible datasets; `0` fabricated accuracy claims).**

---

## 1. Honest Component-by-Component Implementation Status

| Component / Module | File Path | Status | What Is Validly Verified Now | What Remains Blocked Until Genuine Data + Approval |
| :--- | :--- | :---: | :--- | :--- |
| **Branch A Encoder Adapter** | `src/wavlm_encoder_v5.py` | **Implemented (Adapter + Guard)** | Registry (`WavLM Base+`, `HuBERT Base`, `XLS-R 300M`), live HF cache & RAM/disk/CUDA audit, `DownloadApprovalRequiredError` guard, frozen-first policy, offline contract stub (`test_01`) | Remote checkpoint download (requires user approval) & real speech representation extraction |
| **Branch B Acoustic Extractor** | `src/acoustic_feature_extractor_v5.py` | **100% Implemented & Functional** | Full `84D` utterance features (MFCC, F0, Jitter, Shimmer, HNR, energy, speech rate, pauses, spectral, V4.1 `SAD-NEU` cues), `50 Hz (T, 32)` aligned temporal sequence, `INVALID_AUDIO`/`NO_SPEECH` QC, quiet speech preservation, `6.04 ms` CPU median (`test_02`) | Validation of elderly Sinhala acoustic feature distributions |
| **Hybrid Fusion Models (`E2`–`E5`)** | `src/hybrid_fusion_model_v5.py` | **Implemented (Untrained Hypothesis)** | Forward contracts, masked padding, FiLM age conditioning, frame-level gated fusion, 2-layer BiLSTM, masked attention, gradient flow, exact param counts (`E5 = 543,054`), `6.16 ms` head overhead (`test_03`) | Supervised training & ablation comparison on eligible Sinhala elderly splits |
| **Uncertainty & OOD Module** | `src/uncertainty_and_ood_v5.py` | **100% Implemented & Functional** | Validation-only Temperature Scaling, ECE/MCE, normalized entropy, class-conditional Mahalanobis + PCA recon OOD, `OOD-FAR`, 5-way decision hierarchy (`test_04`) | Calibration & OOD threshold fitting on real Sinhala elderly validation speakers |
| **Dataset Eligibility & Krippendorff $\alpha$** | `src/dataset_eligibility_v5.py` | **100% Implemented & Functional** | Exact 3-annotator nominal Krippendorff's $\alpha$, strict `NEU != CALM` refusal, synthetic/single-speaker quarantine, zero-leakage speaker/session/SHA-256 splitting (`test_05`, `test_06`, live preflight halt) | Auditing the future genuine ERC-approved Sinhala elderly corpus |
| **Unified Classifier & Ethics Guard** | `src/emotion_classifier_v5.py` | **Implemented (Gated Untrained)** | Non-bypassable `V5ResearchGovernanceContext` (ERC/consent/assent/pseudonym), `assert_training_allowed()`, `UntrainedModelError` protection (`test_07`) | Loading trained V5 checkpoints after valid speaker-independent training |
| **Evaluation Engine & `E1`–`E7` Registry** | `src/evaluation_engine_v5.py` | **100% Implemented & Functional** | All Section 7 metrics (dual accuracy denominators, Macro-F1, UAR, Balanced Acc., `SAD`/`FEAR` safety alerts, `5×5`/`5×7` CMs, ECE/Brier/NLL, `OOD-FAR`, Coverage–Risk/AURC, speaker-clustered 95% CIs, CPU latency/Peak RSS) (`test_08`) | Executing `E1`–`E7` speaker-independent training & single-use `locked_test` evaluation |

---

## 2. Remaining Blockers Preventing Phase V5 Model Training & Validation

1. **Institutional Ethics & Security Blockers (`B1`–`B8`):** Formal ERC/IRB approval certificate, blinded Sinhala -> English back-translation, geriatric & biostatistics sign-offs, `>= 2` signed care-home site authorizations, and live DPO/InfoSec encrypted storage + Offline Consent Key Vault + 72-hour erasure verification.
2. **Genuine Multi-Speaker Sinhala Elderly Voice Dataset (`n = 0`):** Minimum `>= 20` (target `36–48`) consented Sinhala-speaking elderly participants (`60–85+`), triple-annotated by `>= 3` blinded native-Sinhala raters achieving Krippendorff's $\alpha \ge 0.667$ (`target >= 0.80`) with explicit `CALM` vs. `NEUTRAL` distinction.
3. **Explicit User Download Approval & Compute Planning for Large Encoders:** Explicit approval to download `microsoft/wavlm-base-plus` (`~380 MB`), `facebook/hubert-base-ls960` (`~380 MB`), and — if GPU/RAM compute is provisioned — `facebook/wav2vec2-xls-r-300m` (`~1.27 GB`, `~4.2 GB` RAM).

---

## 3. Next Recommended Research Milestone

**Milestone V5.1 (Human Governance & Institutional Execution — Outside Codebase):**
1. Complete the institutional ERC/IRB submission package (using CAREVORA V3.8.1's draft Sinhala PIS, Sinhala Consent Form, Capacity Assessment SOP, Proxy/Assent SOP, and Back-Translation template) and obtain signed approvals `B1`–`B7`.
2. Train `>= 3` native-Sinhala annotators on the Phase V5 taxonomy (`HAPPY`, `SAD`, `ANGRY`, `FEAR`, `CALM` strictly distinguished from `NEUTRAL`, `MIXED`, `UNCERTAIN`, and participant self-report) and verify pilot Krippendorff's $\alpha \ge 0.667$.
3. Once the first genuine consented cohort (`>= 20` speakers) passes `dataset_eligibility_v5.py` with `eligible_for_training_and_validation = True`, request explicit user approval to cache `WavLM Base+` and `HuBERT Base` (and provision GPU compute for `XLS-R 300M`) to run the complete speaker-independent `E1`–`E7` comparative study.
