# CAREVORA Phase V3.4 — Workstream E: Sinhala Elderly Voice Dataset Preparation Report

**Current Dataset Status:** **`real_sinhala_elderly_human_clips = 0`**  
**Ethical Safeguard:** Zero real elderly voice clips were collected during Phase V3.4; **all prepared documentation is strictly watermarked `[DRAFT]` pending institutional IRB/ERC approval**, and no fabricated participants, recordings, or approval certificates exist.

---

## 1. Completed Dataset Collection Framework (`sinhala_collection_docs/`)

All 10 requested planning, consent, annotation, and governance components were drafted and structured into 7 review-ready files under `experimental_phase_v3_4/sinhala_collection_docs/`:

1. **`01_sinhala_elderly_recording_protocol.md`** — Covers recruitment targeting **`n = 25–40` independent Sinhala-speaking elderly participants** stratified by age (`60–74`, `75–84`, `85+`), sex, and dialect; natural conversational + reflective tasks across normal/quiet volumes, habitual/slow speech rates, and paired near-field (`0.5 m`) + far-field (`1.5–2.0 m`) conditions. Includes explicit caveat that `25–40` speakers is a **feasibility / domain-adaptation target**, not standalone proof of clinical diagnostic validity.
2. **`02_participant_information_sheet_draft.md`** — Bilingual English + Sinhala accessible large-font information sheet emphasizing non-diagnostic wellness purpose, pseudonymization, voluntary withdrawal, and zero impact on resident care.
3. **`03_informed_consent_form_template.md`** — Itemized **`VOCAL` recording consent** vs. de-identified acoustic feature consent, plus guardian/LAR proxy and independent bilingual witness blocks.
4. **`04_audio_recording_and_qc_instructions.md`** — Technical specs (`16/48 kHz` 16-bit mono PCM WAV, ambient room noise baseline logging, dual mic placement, immediate PII voice deletion rule).
5. **`05_emotion_annotation_manual.md`** — **Blinded double annotation** manual for audible vocal expression (`NEU, HAP, SAD, ANG, FEA`) plus mandatory **`MIXED` / `UNCERTAIN` / `AMBIGUOUS`** abstention categories (never forcing labels or leaking GDS-15/UCLA-3 clinical charts to raters), Cohen's / Fleiss' $\kappa$ agreement tracking ($\kappa \ge 0.65$ QA gate), and third-rater adjudication.
6. **`06_dataset_metadata_schema.json`** — Strict JSON Schema (`NO PII`, `is_genuine_human_speech: true`, age stratum, presbyphonia/hearing-aid/denture covariates, mic distance, SNR, blinded dual-rater fields).
7. **`07_anonymization_storage_retention_and_ethics_checklist.md`** — Encrypted PI-only Consent Key Vault separation, AES-256 institutional storage, prohibition on external third-party cloud uploads without IRB DPA approval, **72-hour erasure SLA** upon withdrawal/revocation, and formal IRB/ERC submission checklist.

---

## 2. Explicit Distinction: Genuine Human vs. Legacy Sinhala Assets

| Corpus | Provenance | Real Sinhala Elderly Human? | Readiness Verdict |
| :--- | :--- | :---: | :--- |
| `data/sinhala_emotional` (`SIN_01`, `499` clips) | Single young-adult speaker | **No** | Invalid for cross-speaker generalization |
| `data/sinhala_multispeaker` (`540` clips) | Synthetic Edge Neural TTS + DSP tremor | **No (Synthetic)** | Must never be reported as human speech |
| **Draft Collection Protocol (`01–07`)** | IRB-pending `25–40+` consented elderly cohort | **Target Corpus (`n = 0` collected yet)** | **Draft framework ready for supervisor & IRB/ERC submission** |
