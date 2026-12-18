# CAREVORA — Phase V5: Dataset Eligibility, Taxonomy & Linguistic Integrity Report

**Eligibility Enforcement Module:** [dataset_eligibility_v5.py](file:///c:/Users/HP/Downloads/CAREVORA-J26-IT-421-main%20(1)/CAREVORA-J26-IT-421-main/carevora-ai-service/experimental_phase_v5/src/dataset_eligibility_v5.py)  
**Live Preflight Output:** [phase_v5_preflight_and_architecture_telemetry.json](file:///c:/Users/HP/Downloads/CAREVORA-J26-IT-421-main%20(1)/CAREVORA-J26-IT-421-main/carevora-ai-service/experimental_phase_v5/outputs/phase_v5_preflight_and_architecture_telemetry.json)

> ### **VERIFIED PHASE V5 DATASET ELIGIBILITY STATUS**
> **`INSUFFICIENT_DATA_FOR_SINHALA_ELDERLY_VALIDATION`**  
> Running `run_v5_future_benchmark_pipeline.py` confirmed programmatically that **zero (`0`) locally available datasets** pass CAREVORA Phase V5's Sinhala elderly dataset eligibility gates (`training_executed = false`, `pipeline_status = "HALTED_INELIGIBLE_DATA"`).

---

## 1. Current Local Dataset Inventory & Quarantine Enforcement

| Dataset | Language & Provenance | Files | Unique Speakers | Elderly (`60+`) | 3-Rater Krippendorff $\alpha$ | `CALM` Distinct From `NEU`? | Phase V5 Preflight Verdict |
| :--- | :--- | :---: | :---: | :---: | :---: | :---: | :--- |
| **Genuine Sinhala Elderly Care-Home Corpus** | `si-LK` genuine older adults | **`0`** | **`0`** | Target `60–85+` | N/A | Required | **`HALTED_INELIGIBLE_DATA`** (`ZERO_RECORDINGS_AVAILABLE`) |
| `data/sinhala_emotional` (`jithara`, `CC BY 4.0`) | `si-LK` studio read/acted | `499` | **`1`** (`SIN_01`) | No / Undocumented | No (`1` source label) | **No** (contains `NEU`, not `CALM`) | **QUARANTINED** (`6` blockers caught by V5 gate: single speaker, age, ethics, `NEU != CALM`, support, `< 3` raters) |
| `data/sinhala_multispeaker` (Microsoft Edge-TTS + DSP) | `si-LK` **synthetic TTS** | `540` | `8` *(synthetic tags)* | **0 real humans** | None | **No** (contains `NEU`) | **QUARANTINED** (`7` blockers caught by V5 gate: synthetic audio, age, ethics, `< 20` spk, `NEU != CALM`, support, `0` raters) |
| `data/ravdess/audio_speech` (`CC BY-NC-SA 4.0`) | `en-US` acted young adults | `1,056` | `24` | No (young adults) | Multi-rater EN | Separate `calm`/`neutral` in raw RAVDESS (merged in V3–V4.1) | **EXCLUDED FROM SINHALA TRAINING/VALIDATION** (English-only, non-elderly, development-exposed across V3.3–V4.1) |
| `hf_partial_crema_d_cache` | `en-US` partial cache | `10` | `2` (ages 20–21) | No | Incomplete | No | **QUARANTINED** (`INCOMPLETE_CACHE`) |
| `ehzawad_sinhala_emotion_dataset` | `si-LK` README only | `0` WAVs | Unknown | Unknown | Unknown | Unknown | **QUARANTINED** (unverified speakers/license/consent, `0` audio files) |

---

## 2. Mandatory Taxonomic Separation: Vocal Expression, Self-Report, `NEUTRAL` & `CALM`

Phase V5 explicitly corrects a widespread methodological flaw in speech emotion literature: conflating **neutral baseline speech (`NEU`)** with **calm emotional speech (`CALM`)**, and conflating **audible vocal expression** with **internal self-reported emotion**.

| Distinct Concept | Exact Phase V5 Definition | Programmatic Enforcement (`dataset_eligibility_v5.py`) |
| :--- | :--- | :--- |
| **Vocal Emotional Expression** (`vocal_expression_label`) | Audible acoustic/prosodic affect perceived from voice alone by `>= 3` blinded native-Sinhala listeners. | Primary supervision target for the 5-class classifier (`HAPPY`, `SAD`, `ANGRY`, `FEAR`, `CALM`). |
| **Self-Reported Emotional State** (`self_reported_state`) | What the elderly participant reports feeling internally (which may differ from audible expression due to stoicism, fatigue, or cultural restraint). | Stored in a **separate metadata column** — NEVER silently substituted for listener-verified vocal expression. |
| **Neutral Speech** (`NEUTRAL` / `NEU`) | Flat, informational, matter-of-fact speech without clear emotional valence (e.g., reading routine facts or answering demographic questions). | **HARD-BLOCKED from automatic `NEU -> CALM` relabeling** (`allow_neu_as_calm = False` triggers `NEUTRAL_NOT_DISTINGUISHED_FROM_CALM`). Tracked separately or held out as a distinct non-core category. |
| **Calm Emotional Speech** (`CALM`) | Audibly serene, peaceful, relaxed, positive-to-settled low-arousal speech (e.g., peaceful reminiscing, gentle contentment). | Valid 5th core class **only** when native-Sinhala annotators explicitly distinguish serene/calm affect from flat neutrality or masked sadness. |

---

## 3. Genuine Sinhala Elderly Collection & Annotation Eligibility Gates

Every candidate future dataset must pass **all nine** automated checks inside `audit_dataset_eligibility_v5()` before `assert_training_allowed()` permits Phase V5 training:

| Gate # | Eligibility Requirement | Minimum Mandatory Floor | Target Research Standard |
| :---: | :--- | :---: | :---: |
| **1** | **Genuine Human Elderly Provenance** | `0%` synthetic/TTS; `100%` age $\ge 60$ years | Stratified across `60–74`, `75–84`, `85+` |
| **2** | **Verified Ethics, Consent & Ongoing Assent** | `100%` valid `erc_protocol_id`, `consent_verified`, `verbal_assent_verified` | Audited via V3.8.1 `ConsentAssentRegistry` |
| **3** | **Independent Speaker Diversity** | `>= 20` independent speakers (`>= 2` care-home sites) | `36–48` speakers balanced by sex & Sinhala regional dialect (Western, Central/Kandyan, Southern, Sabaragamuwa) |
| **4** | **Independent Native-Sinhala Annotators** | **`>= 3` independent blinded native-Sinhala raters** per clip | `3–5` raters with explicit `UNCERTAIN` / `MIXED` / `NEUTRAL` options |
| **5** | **Inter-Annotator Agreement (Krippendorff's $\alpha$)** | **Nominal $\alpha \ge 0.667$** (`compute_krippendorff_alpha`) | **Target $\alpha \ge 0.800$** (computed across all `>= 3` raters including missing/uncertain tags) |
| **6** | **Explicit `NEU` vs. `CALM` Separation** | `0` unreviewed raw `NEU` labels auto-mapped to `CALM` | Dedicated `CALM` acoustic/semantic annotation guideline |
| **7** | **Per-Class Support & Class Balance** | `>= 50` consensus clips per class (`>= 15` per class in `val` & `locked_test`); `max/min <= 3.0` | `>= 100` clips per class; `max/min <= 2.0` |
| **8** | **Recording Conditions & Audio Quality** | `>= 95%` pass `AcousticFeatureExtractorV5` QC (`16 kHz+`, mono, `< 1%` clipping, verified SNR/voiced activity) | Paired documentation of near-field (`0.4–0.6 m`), far-field (`1.2–1.8 m`), room acoustics, dentures, hearing aids, and presbyphonia status |
| **9** | **Zero Cross-Split Leakage** | `0` speaker overlap, `0` session overlap, `0` exact/perceptual duplicate overlap (`assert_zero_leakage`) | Verified & sealed via V3.8.1 `PersistentLockedTestSeal` |
