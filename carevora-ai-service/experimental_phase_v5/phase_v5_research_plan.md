# CAREVORA — Phase V5: Research Plan

**Research Title:** *"An Age-Adaptive, Uncertainty-Aware Hybrid Speech Emotion Recognition Framework for Sinhala-Speaking Elderly Individuals"*  
**Isolation Root:** `carevora-ai-service/experimental_phase_v5/`  
**Research Stage:** Isolated Architecture Design, Modular Engineering, Governance & Evaluation Infrastructure (Untrained — Awaiting Eligible Genuine Sinhala Elderly Data & Institutional Approvals `B1`–`B8`)  
**Production Deployment Status:** **STRICTLY PROHIBITED / NOT DEPLOYED (`DEFAULT_VOICE_PIPELINE = "legacy"`, `pilot_enabled = false`)**

---

## 1. Research Motivation & Continuity From Phases V3.9, V4.0 & V4.1

Auditing CAREVORA's completed research lineage establishes the exact empirical foundation for Phase V5:

| Prior Phase | Established Scientific Finding | Key Unresolved Research Gap Carried Into Phase V5 |
| :--- | :--- | :--- |
| **V3.9 (Frozen)** | Fast zero-torch 6-layer Wav2Vec2 INT8 ONNX + `198D` acoustic baseline reached `77.46%` forced / `81.87%` accepted (`87.22%` cov., `71.40%` all-submitted exact) on English RAVDESS `GKF-24` (`ECE 0.0333`), `~170–220 ms` CPU latency, `389.8 MB` Peak RSS. | Trained solely on young-adult North American English (`RAVDESS`, dev-exposed); `SAD <-> NEU` overlap remains primary error mode; raw-amplitude drop under quiet speech; `0` real Sinhala elderly clips. |
| **V4.0 (Completed)** | Quantified severe cross-language acoustic covariate shift across `2,095` WAVs (`|d| > 2.2` centroid/rolloff/MFCC-1/crest factor); proved Edge-TTS flattens F0 IQR `> 60%` (`1.52 st` vs `4.48 st`) and removes pauses (`pause_ratio 0.318` vs `0.521–0.577`); exposed silent `SAD`/`NEU` collapse (`53.3%`) when English V3.9 ran on unadapted Sinhala speech. | Needs genuine multi-speaker Sinhala elderly dataset + multilingual encoder comparison once ethics gates clear. |
| **V4.1 (Completed)** | Added `18` Sinhala/SAD-NEU acoustic discriminators (`216D`, lifting `SAD` recall `64.06% -> 66.15%`, cutting `SAD -> NEU` misses `39 -> 32`), cut wrong forced English predictions `-33.5%` (`239 -> 159`), and introduced PCA-Mahalanobis OOD gating rejecting `89.5%` of unadapted Sinhala human speech & `100.0%` of synthetic TTS/tones (`0.66%` false alarm on unseen English). Formal decision: **`INSUFFICIENT_DATA_FOR_SINHALA_EMOTION_ACCURACY_VALIDATION`**. | Current SSL encoder is English-only; `NEU` vs. `CALM` was collapsed in RAVDESS; temporal frame-level cross-modal fusion and explicit elderly presbyphonia age-adaptation remain untested hypotheses pending genuine Sinhala elderly data. |

---

## 2. Core Research Objectives & Hypotheses

Phase V5 prioritizes **accuracy AND reliability** across five vocal emotional expression classes — **`HAPPY`, `SAD`, `ANGRY`, `FEAR`, `CALM`** — paired with explicit **`UNCERTAIN`**, **`OUT_OF_DOMAIN`**, **`NO_SPEECH`**, and **`INVALID_AUDIO`** safety outcomes:

- **Hypothesis H1 (Multilingual / Denoising SSL Backbone Advantage):** Frozen representations from `WavLM Base+` (or comparative `HuBERT Base` / cross-lingual `XLS-R 300M`) capture speaker-invariant prosody and room-noise resilience better than pure acoustic vectors (`E1`) on elderly Sinhala speech.
- **Hypothesis H2 (Age-Adaptive Acoustic + Temporal Fusion):** Combining 50 Hz frame-aligned Branch A SSL representations with Branch B explicit presbyphonia-sensitive acoustics (`F0`, `Jitter`, `Shimmer`, `HNR`, `H1-H2`, formants, speech rate, pauses) via Age-Adaptive FiLM modulation, Gated Cross-Modal Fusion, BiLSTM, and Masked Attention (`E5`) improves `SAD` and `FEAR` recall over encoder-only (`E2`/`E3`) and late-fusion (`E4`) baselines.
- **Hypothesis H3 (Reliability & Safe Rejection):** Validation-only Temperature Scaling + entropy/margin `UNCERTAIN` abstention + representation-based Mahalanobis OOD detection reduces wrong forced emotion classifications and maintains low OOD False Acceptance Rate (`OOD-FAR`) on non-target languages, non-speech, and degraded audio without disguising abstention as artificial overall accuracy.
- **Hypothesis H4 (Linguistic & Taxonomic Precision):** Explicitly separating **vocal emotional expression**, **self-reported emotional state**, **neutral speech (`NEUTRAL`)**, and **calm emotional speech (`CALM`)** under 3-annotator native-Sinhala labeling ($\text{Krippendorff's }\alpha \ge 0.667$) reduces label-noise confusion between calm positive affect and flat/depressed neutrality.

---

## 3. Staged Research Execution Roadmap

| Stage | Scope | Current Phase V5 Status |
| :---: | :--- | :--- |
| **Stage 1** | Audit Git state, SHA-256 hashes (production + V3.9 + V4.0 + V4.1), and V3.9/V4.1 reports | **COMPLETED** |
| **Stage 2** | Assess dataset availability, ethics blockers (`B1`–`B8`), compute hardware, RAM, storage, HF cache, and Python dependencies | **COMPLETED** |
| **Stage 3** | Author complete Phase V5 research, architecture, dataset, ethics, comparison, evaluation, isolation, and decision documentation | **COMPLETED** |
| **Stage 4–5** | Implement and unit-test isolated modular V5 source files (`wavlm_encoder_v5.py`, `acoustic_feature_extractor_v5.py`, `hybrid_fusion_model_v5.py`, `emotion_classifier_v5.py`, `uncertainty_and_ood_v5.py`, `dataset_eligibility_v5.py`, `evaluation_engine_v5.py`) | **COMPLETED (`8/8` unit tests passing; zero ineligible training)** |
| **Stage 6** | Prepare future gated speaker-independent `E1`–`E7` training & evaluation pipeline (`run_v5_future_benchmark_pipeline.py`) | **COMPLETED (Verified preflight halt on `n = 0` data)** |
| **Stage 7** | Verify post-run SHA-256 integrity, zero production modifications, and full regression suite | **COMPLETED** |
| **Future Milestone M1** | Resolve institutional ethics/security blockers `B1`–`B8` (ERC/IRB approval, blinded back-translation, `>= 2` care-home authorizations, DPO/InfoSec live encrypted vault) | **BLOCKED (Institutional Action Required)** |
| **Future Milestone M2** | Collect & triple-annotate (`>= 3` blinded native-Sinhala raters, $\alpha \ge 0.667$) `>= 20` (target `40`) independent Sinhala elderly (`60+`) speakers | **BLOCKED (Requires M1)** |
| **Future Milestone M3** | Obtain explicit user approval for backbone download + GPU/compute allocation, then execute speaker-independent `E1`–`E7` benchmarks and single-use `locked_test` evaluation | **BLOCKED (Requires M1 + M2 + User Download Approval)** |

---

## 4. Non-Negotiable Scientific Integrity Rules

1. **Zero Training on Ineligible Data:** `data/sinhala_emotional` (1 speaker) and `data/sinhala_multispeaker` (synthetic Edge-TTS) are permanently quarantined from V5 supervised training and accuracy evaluation.
2. **Zero Fabricated Metrics:** All `E1`–`E7` model accuracy tables remain explicitly marked `NOT_RUN — AWAITING ELIGIBLE SINHALA ELDERLY DATA`.
3. **Zero Unapproved Downloads:** `WavLM Base+`, `HuBERT Base`, and `XLS-R 300M` are NOT downloaded automatically; local cache and compute feasibility are audited first.
4. **Non-Clinical Framing:** CAREVORA V5 investigates observable vocal affective expression only — never clinical diagnosis of depression, dementia, or anxiety.
