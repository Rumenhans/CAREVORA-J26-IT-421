# CAREVORA — Phase V3.8: Ethics & Consent Documentation Audit

**Audit Scope:** Full read-only inspection of all ethics, consent, privacy, and protocol artifacts across the CAREVORA repository (including `carevora-ai-service/experimental_phase_v3_4/sinhala_collection_docs/`, `experimental_phase_v3_7/`, root protocol files, `docs/phase4*`, and `carevora-backend/`).  
**Signed Approval Artifacts Discovered on Disk (`*.pdf`, `*.doc`, `*.docx`):** **0 (`NOT_FOUND`)**  
**Strict Classification Rule:** No draft template or unexecuted checklist is classified as `APPROVED`.

---

## 1. Document-by-Document Classification Table

| Document Path | Scope / Subject | Classification | Evidence Observed in File |
| :--- | :--- | :---: | :--- |
| `carevora-ai-service/experimental_phase_v3_4/sinhala_collection_docs/01_sinhala_elderly_recording_protocol.md` | Sinhala elderly voice recording protocol (`n = 25–40` target) | **`DRAFT`** | Header states: `DOCUMENT STATUS: DRAFT FOR INSTITUTIONAL IRB / ERC SUBMISSION ONLY`; `real_sinhala_elderly_human_clips = 0`. |
| `carevora-ai-service/experimental_phase_v3_4/sinhala_collection_docs/02_participant_information_sheet_draft.md` | Participant Information Sheet (English + brief 3-bullet Sinhala summary) | **`DRAFT`** | Header states: `DRAFT — SUBJECT TO INSTITUTIONAL IRB / ERC APPROVAL`; missing full back-translated Sinhala text & PI/ERC contact details. |
| `carevora-ai-service/experimental_phase_v3_4/sinhala_collection_docs/03_informed_consent_form_template.md` | Informed Consent Form template (`VOCAL` module — **English only**) | **`DRAFT`** | Header states: `DRAFT TEMPLATE — DO NOT COLLECT DATA UNTIL APPROVED BY IRB/ERC`; blank version/date/signature fields; **no Sinhala translation**. |
| `carevora-ai-service/experimental_phase_v3_4/sinhala_collection_docs/04_audio_recording_and_qc_instructions.md` | Field audio capture & QC instructions | **`DRAFT`** | Header states: `DRAFT — FOR APPROVED STUDY PERSONNEL ONLY`. |
| `carevora-ai-service/experimental_phase_v3_4/sinhala_collection_docs/05_emotion_annotation_manual.md` | Blinded double-annotation manual | **`DRAFT`** | Header states: `DRAFT — REQUIRES IRB/ERC APPROVAL PRIOR TO USE`. |
| `carevora-ai-service/experimental_phase_v3_4/sinhala_collection_docs/06_dataset_metadata_schema.json` | No-PII corpus metadata schema | **`DRAFT`** | Field `"status": "DRAFT_REQUIRES_IRB_APPROVAL"`. |
| `carevora-ai-service/experimental_phase_v3_4/sinhala_collection_docs/07_anonymization_storage_retention_and_ethics_checklist.md` | Anonymization, storage, retention & ERC checklist | **`DRAFT`** | Header states `DRAFT FOR INSTITUTIONAL IRB / ERC SUBMISSION ONLY`; all 7 submission checklist boxes are unchecked (`[ ]`). |
| `carevora-ai-service/experimental_phase_v3_7/reports/phase_v3_7_dataset_collection_plan.md` | V3.7 Sinhala collection plan | **`DRAFT`** | Explicitly gated `NOT_VERIFIED — PARTICIPANT-FACING COLLECTION STRICTLY HALTED`. |
| `carevora-ai-service/experimental_phase_v3_7/reports/phase_v3_7_sinhala_annotation_protocol.md` | V3.7 3-construct Sinhala annotation protocol | **`DRAFT`** | Header states: `RESEARCH DESIGN DRAFT — REQUIRES ERC/IRB APPROVAL (NOT_VERIFIED)`. |
| `phase_v2_elderly_validation_protocol.md` | Phase V2 Sinhala & English elderly voice validation protocol | **`DRAFT`** | States `n = 0` consented elderly participants; protocol blueprint prior to ERC submission. |
| `phase3_2_elderly_validation_protocol.md` | Phase 3.2 elderly facial temporal smoothing validation protocol | **`DRAFT`** | States `PENDING_ETHICS_AND_DATA_COLLECTION` (separate facial study, not voice). |
| `phase3_2_privacy_and_ethics_checklist.md` | Phase 3.2 privacy/ethics compliance checklist (facial) | **`DRAFT`** | States `BLOCKED — PENDING IRB/ERC APPROVAL`; all 13 governance/consent items unchecked (`[ ]`). |
| `docs/phase4b/CONSENT_AND_DATA_ERASURE_IMPLEMENTATION.md` | Application DB consent/erasure implementation guide | **`DRAFT`** *(Policy section)* | Code implemented for Spring Boot app; Section 3 explicitly labeled `Recommended Retention Policy (Requires Institutional / Legal Approval)`. |
| `docs/phase4d/PRODUCTION_INFRASTRUCTURE_SECURITY_REPORT.md` | Infrastructure security & retention blueprint | **`DRAFT`** *(Governance section)* | Explicitly labeled `PARTIALLY VERIFIED` / `REQUIRES EXTERNAL REVIEW`; Section 2 labeled `Proposed Blueprint — REQUIRES EXTERNAL REVIEW`. |

---

## 2. Mandatory Approval & Governance Gap Inventory

| Required Governance Artifact | Current Classification | Specific Missing Elements |
| :--- | :---: | :--- |
| **1. ERC / IRB Approval Certificate** | **`NOT_FOUND`** | No signed institutional Ethics Review Committee / IRB approval letter, protocol reference number, approval date, or expiry period exists anywhere in the workspace. |
| **2. Approved Research Protocol** | **`NOT_FOUND`** | Only unapproved draft protocols (`01_...md`, `phase_v2_...md`, `phase_v3_7_...md`) exist; missing PI name/affiliation, geriatric clinical advisor sign-off, biostatistics sample-size justification, and ERC version stamp. |
| **3. Care-Home Site Authorization** | **`NOT_FOUND`** | No signed institutional permission letters, site MOUs, or care-home director authorizations exist for any Sri Lankan residential facility or geriatric community center. |
| **4. Participant Information Sheet (PIS)** | **`DRAFT`** *(Approved final: **`NOT_FOUND`**)* | `02_participant_information_sheet_draft.md` is an unapproved draft containing full English prose but only a 3-bullet Sinhala summary; missing complete Sinhala translation, independent back-translation certificate, verified `>= 16 pt` accessible layout, and local ERC/PI grievance contact phone/address. |
| **5. Sinhala & English Informed Consent Forms** | **English: `DRAFT`** / **Sinhala: `NOT_FOUND`** | `03_informed_consent_form_template.md` is English-only and unapproved (`DRAFT`). **No full Sinhala Informed Consent Form exists on disk**, and neither form has ERC approval stamp or version control date. |
| **6. Proxy / LAR & Ongoing Assent Procedure** | **`DRAFT`** *(Standalone SOP: **`NOT_FOUND`**)* | High-level proxy/assent rules appear in draft notes (`03`, `phase_v2_...md`, `ResidentConsent.java` supports `LEGAL_GUARDIAN` / `POWER_OF_ATTORNEY`), but no finalized, ERC-reviewed decision-capacity screening SOP, guardian verification checklist, or session-by-session verbal assent script (Sinhala + English) exists. |
| **7. Data Protection & Retention Approval** | **`NOT_FOUND`** | No signed Institutional Data Protection Officer (DPO) / Information Security Officer sign-off, Data Protection Impact Assessment (DPIA), or legally approved retention/erasure policy exists (draft blueprints in `07_...md` and `phase4d` explicitly await external legal/InfoSec review). |

---

## 3. Audit Conclusion

**Zero ethics approvals, site authorizations, or final Sinhala consent instruments are verified.** Every existing ethics/protocol document is strictly `DRAFT`, and all seven required institutional approvals are `NOT_FOUND`. Participant-facing recruitment or audio recording remains **strictly prohibited**.
