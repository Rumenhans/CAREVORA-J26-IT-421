# CAREVORA — Phase V4.1: Ethical Governance, Privacy & Collection Readiness Report

**Governance Scope:** Read-only verification of institutional approvals, privacy safeguards, and programmatic research-mode consent guards carried forward from Phases V3.8, V3.8.1, and V4.0 into Phase V4.1.  
**Pre-Run Safety & Ethics Manifest:** [phase_v4_1_safety_manifest_pre.json](file:///c:/Users/HP/Downloads/CAREVORA-J26-IT-421-main%20(1)/CAREVORA-J26-IT-421-main/carevora-ai-service/experimental_phase_v4_1/outputs/phase_v4_1_safety_manifest_pre.json)

---

## 1. Current Institutional Ethics Gate Status

| Governance Check | Audited Phase V4.1 Value | Status |
| :--- | :---: | :---: |
| **ERC / IRB Formal Written Approval** | `NOT_VERIFIED` | **BLOCKED** |
| **Signed Approval PDFs / Institutional Certificates on Disk** | `0` | **BLOCKED** |
| **Genuine Consented Sinhala Elderly Recordings Collected** | `0` | **HALTED (`n = 0`)** |
| **Participant Recruitment or Live Care-Home Audio Capture Permitted** | `false` | **STRICTLY PROHIBITED** |
| **Signed Care-Home Site Authorizations (`>= 2` facilities)** | `0` | **BLOCKED** |
| **Signed Independent Blinded Sinhala -> English Back-Translation** | `0` (Draft template only) | **BLOCKED** |
| **Signed Geriatric Clinical & Biostatistics Review Checklists** | `0` (Draft checklists only) | **BLOCKED** |
| **DPO / InfoSec Live Encrypted Vault & Storage Provisioning** | `0` (Software prototypes verified in V3.8.1; institutional deployment pending) | **BLOCKED** |

**Explicit Compliance Statement:** Phase V4.1 conducted **zero** participant recruitment, **zero** elderly audio recording, **zero** care-home pilot collection, and **zero** fabrication of institutional names, signatures, dates, or ERC reference numbers.

---

## 2. Programmatic Privacy, Consent & Isolation Safeguards Built Into the V4.1 Experimental Engine

Even though real human participant collection is halted pending institutional approval, the isolated V4.1 research engine ([phase_v4_1_sinhala_voice_engine.py](file:///c:/Users/HP/Downloads/CAREVORA-J26-IT-421-main%20(1)/CAREVORA-J26-IT-421-main/carevora-ai-service/experimental_phase_v4_1/engine/phase_v4_1_sinhala_voice_engine.py)) enforces hard technical safeguards verified by unit test `test_06_ethics_invocation_guard_and_pseudonym_validation`:

1. **Non-Bypassable Human-Participant Ethics Guard (`ResearchInvocationContext`):**
   - Any invocation tagged `is_live_elderly_participant=True` is **immediately rejected with `PermissionError` (`ETHICS_GATE_BLOCKED`)** unless all three conditions hold simultaneously:
     1. Non-empty `erc_protocol_id`
     2. `consent_verified=True`
     3. `verbal_assent_verified=True`
   - Default configuration sets `is_live_elderly_participant=False` strictly for offline archival/benchmark corpora (`RAVDESS`, quarantined acoustic/OOD stress checks).
2. **Pseudonymous Participant Identifier Enforcement:**
   - Rejects raw names, national IDs, or non-pseudonymous strings whenever `participant_pseudonym` is supplied; enforces strict pseudonymous regex (`^SIN_ELDER_[0-9]{3}$`, e.g., `SIN_ELDER_001`).
   - Session IDs are isolated per call; the V4.1 engine holds **zero cross-call mutable speaker/resident state**, preventing cross-resident leakage.
3. **RAM-Only In-Memory Processing & Zero Unnecessary Persistence:**
   - Audio waveforms, decoded PCM arrays, spectrograms, and acoustic vectors remain strictly in volatile RAM and are never written to disk, logs, or external APIs during inference.
   - No raw audio bytes are transmitted over the network (`HF_HUB_OFFLINE=1`; zero cloud egress).
4. **Non-Clinical / Non-Diagnostic Framing:**
   - Outputs explicitly report observable vocal acoustic/affective expression categories (`ANG`, `FEA`, `HAP`, `NEU`, `SAD`) alongside explicit uncertainty and domain-validity gates (`UNCERTAIN`, `OUT_OF_DOMAIN`, `NO_SPEECH`, `INVALID_AUDIO`).
   - Voice emotion predictions are **never** labeled as clinical diagnoses (depression, dementia, anxiety, or confusion).
5. **Upstream V3.8.1 Security & Erasure Readiness (Preserved Untouched):**
   - All 8 V3.8.1 research-data security prototypes (Offline Consent Key Vault, AES-256-GCM research storage, OS/RBAC boundaries, Sinhala spoken-PII review workflow, `ConsentAssentRegistry`, 72-hour erasure workflow, tamper-evident `PersistentLockedTestSeal`, and backup deletion suppression replay) remain intact under `experimental_phase_v3_8_1/` for institutional InfoSec/DPO deployment once approved.

---

## 3. Mandatory Institutional Blockers (`B1`–`B8`) Required Before Any Real Sinhala Elderly Data Collection

| Blocker ID | Institutional / Human Requirement | Current State |
| :---: | :--- | :--- |
| **B1** | Named Principal Investigator (PI), institutional affiliation, ethics training certificates, grievance officer contacts, and formal ERC application submission | `DRAFT / PENDING` |
| **B2** | Executed & signed **independent blinded Sinhala -> English back-translation** reconciling the full Sinhala Participant Information Sheet (PIS) and Informed Consent Form | `DRAFT / PENDING` |
| **B3** | Signed **Geriatric Clinical Advisor** review covering cognitive capacity screening, fatigue limits (`<= 15 min` sessions with breaks), and non-distressing natural speech prompts | `DRAFT / PENDING` |
| **B4** | Signed **Biostatistics** review validating speaker sample-size stratification (`>= 20` minimum, `36–48` target across `60–74`, `75–84`, `85+`, sex, and regional Sinhala dialects) | `DRAFT / PENDING` |
| **B5** | Signed, stamped **Care-Home Site Authorization Letters** from `>= 2` Sri Lankan elder-care residences | `NOT_FOUND` |
| **B6** | Formal written **ERC / IRB Approval Certificate** specifying protocol ID, approval date, validity period, and proxy-consent / ongoing verbal assent rules | `NOT_VERIFIED` |
| **B7** | Signed **DPO / InfoSec DPIA Approval** & live provisioning of institutional AES-256/KMS storage, dual-custody Offline Consent Key Vault, separate RBAC accounts, WORM audit logs, and verified 72-hour erasure/backup-suppression drill | `PENDING_PROVISIONING` |
| **B8** | Blinded **dual native-Sinhala human annotation team** trained on the V3.7/V4.0 annotation protocol (explicitly supporting `MIXED` / `UNCERTAIN` labels, separating audible expression from internal feeling, and achieving inter-annotator agreement $\kappa \ge 0.65$) | `PENDING_AFTER_B6` |

---

## 4. Ethical Readiness Verdict

- **Offline Technical & Governance Architecture:** **READY** (non-bypassable ethics guardrails, RAM-only inference, pseudonym enforcement, V3.8.1 security blueprints, and V4.0 validation seal in place).
- **Human Elderly Data Collection & Clinical/Care-Home Use:** **HALTED (`NOT_VERIFIED`)** until blockers `B1`–`B8` are formally executed and independently verified outside the AI workspace.
