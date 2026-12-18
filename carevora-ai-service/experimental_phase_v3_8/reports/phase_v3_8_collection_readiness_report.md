# CAREVORA — Phase V3.8: Sinhala Elderly Voice Dataset Collection Readiness Report

**Phase Scope:** Research governance, ethics documentation verification, proposed Sinhala recording SOP preparation, and V3.7 secure dataset infrastructure audit.  
**Real Sinhala Elderly Human Voice Recordings Collected:** **`0`** (Participant-facing collection remains **strictly halted**).

---

## 1. Formal Readiness Decision

> ### **FINAL DECISION: `2. WAITING_FOR_INSTITUTIONAL_DOCUMENTS`**

### Rationale for Decision Selection
- **Why `2. WAITING_FOR_INSTITUTIONAL_DOCUMENTS` is required:**
  - Every ethics, consent, and protocol file currently in the repository is explicitly classified as **`DRAFT`**, and all seven mandatory institutional approvals/certificates are **`NOT_FOUND`** (`0` signed `.pdf`/`.doc`/`.docx` approval artifacts exist on disk).
  - The repository is **not yet ready for formal ERC/IRB submission** (`1. READY_FOR_ETHICS_SUBMISSION` is disqualified) because mandatory submission-bundle documents are still missing or incomplete:
    1. **No full Sinhala Informed Consent Form exists** (`03_informed_consent_form_template.md` is English-only `DRAFT`).
    2. **No full Sinhala Participant Information Sheet or independent back-translation certificate exists** (`02_participant_information_sheet_draft.md` contains only a 3-bullet Sinhala summary).
    3. **No standalone Capacity, LAR/Proxy & Ongoing Verbal Assent SOP** or Sinhala teach-back comprehension check exists.
    4. **No institutional ERC application form**, named PI/institutional affiliation, geriatric care advisor review, biostatistics sample-size sign-off, investigator ethics training certificates, care-home site endorsement letters, or InfoSec/DPO Data Protection Impact Assessment (DPIA) attestation exists.
  - Options **`3. APPROVAL_VERIFIED_BUT_SITE_AUTHORIZATION_PENDING`** and **`4. COLLECTION_READY_WITHIN_APPROVED_PROTOCOL`** are strictly disqualified because neither ERC/IRB approval nor care-home site authorization exists, and critical research-storage security controls (AES-256 encrypted institutional volume, offline Consent Key Vault, storage RBAC, 72-hour research-corpus cascade erasure, persistent tamper-evident audit logging) are not yet deployed.

---

## 2. Consolidated V3.8 Audit Findings

| Audit Workstream | Report Deliverable | Key Verified Status | Blocking Gaps |
| :--- | :--- | :---: | :--- |
| **1. Ethics Documentation Audit** | `phase_v3_8_ethics_document_audit.md` | **14 existing files: `DRAFT` / 7 mandatory approvals: `NOT_FOUND`** | Zero ERC/IRB approval certificate, zero approved protocol, zero site authorizations, missing full Sinhala consent form & full Sinhala PIS, missing proxy/assent SOP, missing DPO/InfoSec approval. |
| **2. Ethics Submission Preparation** | `phase_v3_8_submission_checklist.md` | **Checklist Ready / Submission Bundle Incomplete** | All 10 ethics domains documented without fabricating references, dates, or signatures; 9 required submission attachments mapped (`5 NOT_FOUND`, `4 DRAFT`). |
| **3. Sinhala Recording Preparation** | `phase_v3_8_sinhala_recording_protocol.md` | **Proposed SOP Ready for ERC Review Only** | Covers quiet room-tone check, fixed-gain unmodified original 16-bit PCM WAV capture (preserving V3.6.1 safeguards), natural open-ended Sinhala speech, dialect/vocal covariate logging, comfort/distress-stop breaks, QC checks, and strict bans on forced acting & leading questions. **Collection halted until approvals verified.** |
| **4. Secure Dataset Infrastructure Audit** | `phase_v3_8_data_protection_audit.md` | **Operational App: Partial / V3.7 Research Corpus: 6 Blockers + 2 Gaps** | Operational Spring Boot has `ResidentConsent` + `ADMIN` DB erasure, but V3.7 research infrastructure lacks offline identity vault, AES-256 encrypted research volume, storage RBAC, regex PII sanitizer, per-participant consent/assent fields on `ClipRecord`, 72-hour research-file cascade erasure, persistent tamper-evident audit logs, and automated backup suppression replay. |

---

## 3. Ordered Unblock Gates Required Before Any Participant-Facing Recording

### Gate A — Complete Institutional Submission Package (Moves Status to `READY_FOR_ETHICS_SUBMISSION`)
1. Assign named **Principal Investigator (PI)**, **Geriatric Care Advisor**, and **Biostatistics Reviewer**; finalize Protocol v1.0 using the target institution's official ERC/IRB application template.
2. Produce complete, accessible (`>= 16 pt`) **Sinhala + English Participant Information Sheet** and **Granular Informed Consent Form** with independent **back-translation certificate**, **Sinhala Teach-Back Comprehension Check**, and standalone **Capacity / LAR Proxy / Session Verbal Assent SOP**.
3. Secure provisional or final **Care-Home Site Endorsement / Authorization Letters** from participating Sri Lankan facilities (`>= 2` sites recommended).
4. Complete a formal **DPIA** and obtain written **InfoSec / DPO attestation** covering storage encryption, RBAC, retention period, and 72-hour erasure SLA.

### Gate B — Independent Ethics & Site Verification
1. Submit the complete bundle to the institutional ERC/IRB and archive the authentic, signed **ERC/IRB Approval Certificate** (with official protocol number, approval date, and validity period) plus signed **Care-Home Site Authorizations**.
2. Independently verify every approval document before changing `erc_irb_approval_status` from `NOT_VERIFIED`.

### Gate C — Research Infrastructure Security Hardening (Required for `COLLECTION_READY_WITHIN_APPROVED_PROTOCOL`)
1. Provision the **AES-256 encrypted institutional research volume** and separate **offline encrypted Consent Key Vault** (`Participant Name <-> SIN_ELDER_XXX`, strictly isolated from `residents` DB rows and ML servers).
2. Enforce **OS/storage RBAC** isolating PI Custodian, PII-Scrubbing RA, Blinded Audio Raters (`Rater_A` / `Rater_B`), and ML Engineers.
3. Harden V3.7 validation with strict `^SIN_ELDER_[0-9]{3}$` pseudonym validation, per-participant consent/assent tracking in `ClipRecord`, persistent hash-chained audit logging, a verified **72-hour research-corpus cascade erasure utility**, and backup `erasure_suppression_log` replay.

---

## 4. Production Safety & Regression Verification Results

All existing production safeguards, protected model checksums, and automated test suites were freshly executed and verified **after** completing Phase V3.8:

| Verification Check | Observed Result | Status |
| :--- | :--- | :---: |
| **`DEFAULT_VOICE_PIPELINE`** (`verify_safety_v3_5.py`) | `"legacy"` | **PASS** |
| **`pilot_voice_config.json -> pilot_enabled`** (`verify_safety_v3_5.py`) | `false` | **PASS** |
| **Protected Model & Code SHA-256 Hashes** (`verify_safety_v3_5.py`) | **`16 / 16` exact match** | **PASS** |
| **Production File Isolation (`git status`)** | `main.py`, `audio_analyzer.py`, `pilot_voice_config.json`, `models/`, Flutter `lib/`: **0 modifications** (only new untracked `carevora-ai-service/experimental_phase_v3_8/`) | **PASS** |
| **Existing Python AI Regression Tests** (`unittest`: `test_vocal_emotion_analysis.py`, `test_voice_pipeline_v3_1.py`, `test_ai_service.py`) | **`36 / 36` tests passed (`OK` in 12.106 s)** | **PASS** |
| **V3.7 Framework Verification** (`run_v3_7_framework_verification.py`) | **`all_framework_tests_passed: true`**, `ethics_status: "NOT_VERIFIED"`, `zero_clip_status: "INSUFFICIENT_DATA"`, `models_audited: 6` | **PASS** |

---

## 5. Index of Phase V3.8 Deliverables

All five required governance and audit deliverables are saved strictly inside `carevora-ai-service/experimental_phase_v3_8/reports/`:

1. `phase_v3_8_ethics_document_audit.md`
2. `phase_v3_8_submission_checklist.md`
3. `phase_v3_8_sinhala_recording_protocol.md`
4. `phase_v3_8_data_protection_audit.md`
5. `phase_v3_8_collection_readiness_report.md`
