# CAREVORA — Phase V3.7: Sinhala Elderly Voice Dataset Collection Plan

**Ethics & Collection Gate Status:** **`NOT_VERIFIED` — PARTICIPANT-FACING COLLECTION STRICTLY HALTED**  
**Current Genuine Sinhala Elderly Recordings on Disk:** **`0` clips (`0` speakers)**

---

## 1. Ethics & Regulatory Inspection Audit (Verified Repository State)

A full inspection of all ethics, consent, and protocol files in the repository confirmed:

| Inspected Artifact | Observed Document Status | Signed Approval / Authorization Present? | V3.7 Gate Status |
| :--- | :--- | :---: | :---: |
| `experimental_phase_v3_4/sinhala_collection_docs/01_sinhala_elderly_recording_protocol.md` | `[DRAFT] FOR INSTITUTIONAL IRB / ERC SUBMISSION ONLY` | No | **`NOT_VERIFIED`** |
| `experimental_phase_v3_4/sinhala_collection_docs/02_participant_information_sheet_draft.md` | `[DRAFT] SUBJECT TO INSTITUTIONAL IRB / ERC APPROVAL` | No | **`NOT_VERIFIED`** |
| `experimental_phase_v3_4/sinhala_collection_docs/03_informed_consent_form_template.md` | `[DRAFT TEMPLATE] DO NOT COLLECT DATA UNTIL APPROVED` | No | **`NOT_VERIFIED`** |
| `experimental_phase_v3_4/sinhala_collection_docs/04_audio_recording_and_qc_instructions.md` | `[DRAFT]` | No | **`NOT_VERIFIED`** |
| `experimental_phase_v3_4/sinhala_collection_docs/05_emotion_annotation_manual.md` | `[DRAFT] REQUIRES IRB/ERC APPROVAL PRIOR TO USE` | No | **`NOT_VERIFIED`** |
| `experimental_phase_v3_4/sinhala_collection_docs/06_dataset_metadata_schema.json` | `"status": "DRAFT_REQUIRES_IRB_APPROVAL"` | No | **`NOT_VERIFIED`** |
| `experimental_phase_v3_4/sinhala_collection_docs/07_anonymization_storage_retention_and_ethics_checklist.md` | `[DRAFT]` — All 7 checklist items unchecked (`[ ]`) | No (zero ERC number/date) | **`NOT_VERIFIED`** |
| `phase_v2_elderly_validation_protocol.md` | Protocol specification (`n = 0` consented participants) | No | **`NOT_VERIFIED`** |

### Mandatory Hard Stop Conditions
- **No recordings of real older adults may be initiated** until ALL FOUR prerequisites are formally issued and archived outside the code repository in the institutional compliance folder:
  1. Signed Ethics Review Committee (ERC / IRB) approval letter with protocol number, approval date, and approved expiration date (`NOT_VERIFIED`).
  2. Written site authorization from participating Sri Lankan elderly care home / geriatric community center administrators (`NOT_VERIFIED`).
  3. Final ERC-approved, back-translated Sinhala & English large-print (`>= 16 pt`) Participant Information Sheet and capacity-aware Informed Consent Form (including Legal Authorized Representative / guardian proxy + ongoing verbal assent clauses) (`NOT_VERIFIED`).
  4. Verified InfoSec sign-off on encrypted local storage volume, offline identity-mapping vault, and 72-hour consent-withdrawal erasure SLA (`NOT_VERIFIED`).

---

## 2. Target Sampling & Recruitment Plan *(Conditional on Verified ERC Approval)*

To satisfy V3.7's minimum speaker-independent statistical gates (`>= 20` minimum speakers; target `35–50` speakers to buffer attrition and `UNCERTAIN` labels):

| Dimension | Minimum Viable Research Gate | Target Study Cohort | Rationale |
| :--- | :--- | :--- | :--- |
| **Independent Sinhala Elderly Speakers ($\ge 60$ yrs)** | **20 speakers** (`10 train / 5 val / 5 locked_test`) | **36–48 speakers** (`20–28 train / 8–10 val / 8–10 locked_test`) | Below 20 speakers (or `< 5` locked-test speakers), V3.7 enforces `INSUFFICIENT_DATA`. |
| **Age Stratification** | Representation in `60–74` and `75+` | Balanced across `60–74`, `75–84`, and `85+` | Captures progressive presbyphonia and vocal-fold aging across geriatric strata. |
| **Biological Sex Balance** | $\ge 35\%$ minority sex per split | ~50% female / ~50% male across every split | Prevents gender-pitch confounding in F0 and spectral features. |
| **Sinhala Dialect Coverage** | $\ge 2$ Sri Lankan regional dialects | Western, Central, Southern, plus natural Sinhala–English code-mixed utterances | Avoids single-region overfitting. |
| **Sessions per Participant** | 2 separate sessions (different days) | 2–3 brief sessions ($\le 12$ min each, with rest breaks) | Captures intra-speaker day-to-day voice variation while keeping all sessions of a speaker strictly inside one split (zero session leakage). |
| **Utterances per Participant** | $\ge 15$ usable utterances | 25–35 utterances (`2.5–8.0 s` each) | Targets $\ge 15$ consensus clips per core class in `val` and $\ge 15$ per core class in `locked_test` even after a `15–25%` `UNCERTAIN`/`MIXED` rate. |

---

## 3. Recording Procedure & Original-Audio Preservation (V3.6.1 Lesson Applied)

1. **Preserve Original Raw Audio as Primary Reference:**
   - Capture uncompressed **16-bit mono PCM RIFF WAV** (`48,000 Hz` or `16,000 Hz` native -> linear-phase polyphase `16,000 Hz` only when needed).
   - **Disable destructive on-the-fly DSP:** Log hardware microphone gain setting once per device/session; **do NOT apply per-clip fixed-target gain matching or causal high-pass filtering** to stored primary WAV files (V3.6.1 demonstrated `-12.50 pp` clean degradation from fixed-RMS gain matching and `-5.00 pp` from causal 65 Hz HPF).
2. **Dual-Microphone Parallel Capture (Natural Acoustic Diversity Without Synthetic Distortion):**
   - **Channel A (Reference Near-Field, `0.4–0.6 m`):** Calibrated tabletop/lapel mic capturing clean natural vocal loudness variation across emotions.
   - **Channel B (Realistic Care-Home Distance, `1.2–1.8 m`):** Realistic tablet/laptop browser capture (logging exact ambient room dBA and estimated SNR per clip) so genuine far-field attenuation can be measured separately without corrupting the primary reference channel.
3. **Ethical Elicitation Protocol (No Forced Distress):**
   - Neutral conversational check-in prompts (`NEU`), warm autobiographical memories (`HAP`), gentle reflective prompts (`SAD`/`FEA` — **no induced trauma or severe agitation**, immediate stop-protocol if any emotional discomfort appears), and natural everyday annoyance/frustration reflections (`ANG`).
   - Collect brief optional Layer 2 **speaker self-report** immediately after each prompt block (strictly stored separately from blinded Layer 1 audio annotation).
4. **Immediate PII Scrubbing & Privacy QC:**
   - Never ask for full name, NIC, address, room number, or medical diagnosis during audio recording.
   - Bilingual RA checks raw audio strictly once prior to archiving to purge accidental spoken PII or unconsented third-party background voices.
   - Store audio exclusively on AES-256 encrypted institutional volumes; **zero third-party cloud ASR/LLM uploads**.

---

## 4. Updated Metadata Schema Requirements (Extending V3.4 Draft `06_dataset_metadata_schema.json`)

Before ERC submission, extend the draft schema (`06_dataset_metadata_schema.json`) to add mandatory V3.7 integrity fields:
- `session_id` (unique per participant-visit; verified never shared across speakers)
- `audio_sha256` & `waveform_perceptual_hash` (enforces exact & near-duplicate rejection)
- `hardware_gain_setting` & `browser_agc_enabled` (explicitly tracks capture amplitude conditions)
- `ethics_protocol_id` & `consent_version` (ties dataset batch to verified ERC approval — zero PII)
- Separate fields for `layer1_expressed_vocal_label`, `layer2_speaker_reported_state`, and `layer3_observer_note` (preventing construct conflation).
- Separate optional `hesitation_track` object (`H0`, `H1`, `H2`, `H_UNC`) strictly decoupled from 5-class emotion labels and never referencing `DIS`.
