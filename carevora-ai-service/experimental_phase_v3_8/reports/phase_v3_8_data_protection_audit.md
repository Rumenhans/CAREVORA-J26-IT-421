# CAREVORA — Phase V3.8: Secure Dataset Infrastructure & Data Protection Audit

**Audit Scope:** Read-only security and privacy review of the Phase V3.7 Sinhala voice research dataset infrastructure (`carevora-ai-service/experimental_phase_v3_7/`), draft research schemas (`experimental_phase_v3_4/sinhala_collection_docs/06`–`07`), and existing CAREVORA operational backend governance (`carevora-backend/` & `docs/phase4b`, `docs/phase4d`).  
**Non-Modification Guarantee:** This audit introduces **zero** new collection endpoints, upload pipelines, or production modifications.

---

## 1. Executive Summary of the 8 Mandatory Security Controls

| # | Control Area | Operational App (`carevora-backend`) | V3.7 Research Dataset Infrastructure | Overall Collection Readiness |
| :---: | :--- | :---: | :---: | :---: |
| **1** | **Anonymized Participant IDs** | **PARTIAL** (`Resident.researchSubjectId` co-located with PII) | **PARTIAL** (Schema regex drafted; no runtime sanitizer in `dataset_validator.py`) | **GAP — REQUIRES FIX** |
| **2** | **Separate Identity Mapping** | **NOT SEPARATED** (`research_subject_id` sits in `residents` PII table) | **NOT IMPLEMENTED** (Offline Consent Key Vault exists as prose blueprint only) | **BLOCKER — INFRA MISSING** |
| **3** | **Encryption at Rest** | **NOT IMPLEMENTED (Infra)** (`REQUIRES EXTERNAL REVIEW`) | **NOT IMPLEMENTED** (Plaintext JSON/files on standard OS disk; no AES-256 vault/KMS) | **BLOCKER — INFRA MISSING** |
| **4** | **Role-Based Access (RBAC)** | **IMPLEMENTED (App Layer)** (`SecurityConfig`, `ResidentAccessControlService`, `ADMIN` erasure) | **NOT IMPLEMENTED** (Zero OS/storage ACL separation across PI, RA, Raters, ML Engineers) | **BLOCKER — INFRA MISSING** |
| **5** | **Consent Tracking** | **IMPLEMENTED (App Layer)** (`ResidentConsent` entity + `assertActiveConsent`) | **PARTIAL / GAP** (Study-level `EthicsApprovalRecord` only; no per-participant consent status in `ClipRecord`) | **GAP — REQUIRES FIX** |
| **6** | **Withdrawal & Deletion Handling** | **IMPLEMENTED (DB Only)** (`withdrawConsent` + transactional `eraseResidentData`; live voice RAM-only `0-day`) | **NOT IMPLEMENTED** (No 72-hour cascade erasure utility for raw WAVs, feature caches, manifests, or rater sheets) | **BLOCKER — CODE & INFRA MISSING** |
| **7** | **Audit Logs** | **PARTIAL** (Numeric-ID app logs + immutable `WITHDRAWN` DB rows; no SIEM/WORM) | **NOT IMPLEMENTED** (`LockedTestSeal.audit_log` is ephemeral in-memory Python list only) | **BLOCKER — INFRA MISSING** |
| **8** | **Backup & Retention Policy** | **DRAFT BLUEPRINT ONLY** (30-day rolling backup + `erasure_suppression_log` unimplemented) | **DRAFT POLICY ONLY** (3-year research WAV ceiling + InfoSec/DPO sign-off unapproved & unautomated) | **BLOCKER — GOVERNANCE & INFRA MISSING** |

---

## 2. Control-by-Control Technical Audit

### 2.1 Anonymized Participant IDs
- **Verified Assets:**
  - `06_dataset_metadata_schema.json` enforces strict no-PII pseudonymous formats: `speaker_pseudonym_id` matching `^SIN_ELDER_[0-9]{3}$` and `clip_id` matching `^SIN_ELDER_[0-9]{3}_U[0-9]{4}$`, with age bucketed into `age_band` (`60-74`, `75-84`, `85+`) rather than date of birth.
  - `dataset_validator.py` groups splits strictly on `ClipRecord.speaker_id` and asserts zero speaker/session/SHA-256 overlap across `train`, `val`, and `locked_test`.
- **Identified Security Gaps:**
  1. `dataset_validator.py` (`validate_manifest_records`, `ClipRecord`) does **not** enforce the `^SIN_ELDER_[0-9]{3}$` regex or reject accidentally typed real names, NIC numbers, phone numbers, or room numbers in `speaker_id`, `session_id`, `clip_id`, or `audio_path`.
  2. In the operational Spring Boot entity `Resident.java` (lines 38–78), `researchSubjectId` is stored inside the `residents` table alongside direct PII (`user` link, `roomNumber`, `dateOfBirth`, `emergencyContact`), which is unsuitable as a standalone research identity boundary.

### 2.2 Separate Identity Mapping
- **Verified Assets:**
  - `07_anonymization_storage_retention_and_ethics_checklist.md` (Section 1) specifies that the mapping table (`Participant Name <-> SIN_ELDER_XXX`) must reside exclusively in an encrypted offline Consent Key Vault controlled by the Principal Investigator (PI) and Ethics Officer, never co-located with audio files or ML servers.
- **Identified Security Gaps:**
  1. **No deployed offline Consent Key Vault exists.** There is no provisioned hardware/encrypted container, split-custody operational procedure, or dual-control key custodian record.
  2. Research dataset collection must **never** store the `Participant Name <-> SIN_ELDER_XXX` link inside the operational `residents` table or inside `carevora-ai-service/`.

### 2.3 Encryption at Rest
- **Verified Assets:**
  - `docs/phase4d/PRODUCTION_INFRASTRUCTURE_SECURITY_REPORT.md` confirms HTTPS/TLS configuration exists in `application-prod.properties` (`TLSv1.3,TLSv1.2`), while explicitly classifying database encryption at rest and KMS secret management as **`NOT IMPLEMENTED (Infra) / REQUIRES EXTERNAL REVIEW`**.
- **Identified Security Gaps:**
  1. All Phase V3.7 files (`phase_v3_7_config.json`, `phase_v3_7_framework_verification.json`) reside as plaintext files on a standard unencrypted developer filesystem.
  2. No AES-256 encrypted institutional research volume (e.g., BitLocker/LUKS/VeraCrypt institutional vault or KMS-managed encrypted research store) has been provisioned or attested by an Information Security Officer to hold consented raw Sinhala `.wav` files.
  3. No automated safeguard currently verifies that a target storage directory is mounted on an encrypted volume before audio ingestion.

### 2.4 Role-Based Access (RBAC)
- **Verified Assets:**
  - Operational Spring Boot implements role- and relationship-based authorization (`SecurityConfig.java`, `ResidentAccessControlService`, `@PreAuthorize("hasRole('ADMIN')")` on `DELETE /api/residents/{residentId}/erasure`, and HMAC/internal-key service authentication between Spring Boot and FastAPI).
- **Identified Security Gaps:**
  1. The V3.7 research dataset directory (`experimental_phase_v3_7/`) has **zero OS-level or storage-level RBAC separation** among distinct research roles:
     - **PI / Ethics Custodian:** Sole access to offline Consent Key Vault (`Name <-> SIN_ELDER_XXX`).
     - **Bilingual Field RA (PII Scrubber):** Temporary write/trim access to raw intake audio only until PII scrubbing is certified.
     - **Blinded Audio Raters (`Rater_A`, `Rater_B`, Adjudicator):** Read-only access to scrubbed audio clips + randomized `clip_id` **only** (must be technically blocked from viewing participant demographics, Layer 2 self-report, or peer rater labels).
     - **ML Researchers:** Read-only access to de-identified scrubbed corpus and manifests (zero access to Consent Key Vault; one-shot sealed access to `locked_test`).

### 2.5 Consent Tracking
- **Verified Assets:**
  - Operational Spring Boot implements persistent, versioned, scope-granular consent tracking in `ResidentConsent.java` (`consentVersion`, `modalityScope` [`ALL`, `QUESTIONNAIRE`, `FACIAL`, `VOCAL`, `SOCIAL_AUDIT`, `RESEARCH_EXPORT`], `authorizedBy` [`RESIDENT`, `LEGAL_GUARDIAN`, `POWER_OF_ATTORNEY`], `guardianName`, `recordedByUserId`, `status` [`GRANTED`/`WITHDRAWN`], `grantedAt`, `expiresAt`, `withdrawnAt`, `withdrawalReason`, `ercProtocolId`).
  - `ConsentAndErasureService.assertActiveConsent(...)` strictly rejects `MISSING`, `WITHDRAWN`, `EXPIRED`, or superseded blanket-`ALL` withdrawals.
  - V3.7 `EthicsApprovalRecord` (`dataset_validator.py:L37-52`) blocks manifest ingestion whenever study-level `erc_approval_verified` or `care_home_site_authorization_verified` is `False` (currently returning `NOT_VERIFIED`).
- **Identified Security Gaps:**
  1. V3.7 `ClipRecord` (`dataset_validator.py:L55-71`) tracks **study-level** ethics status only; it does **not** record per-participant `consent_id`, `consent_version`, `consent_scope` (e.g., recording vs. annotation vs. feature retention), `consent_status`, or `expires_at_utc`.
  2. Consequently, V3.7 cannot automatically exclude clips from training/evaluation if a single participant withdraws `VOCAL` or `RESEARCH_EXPORT` consent after intake.
  3. Neither the operational schema nor V3.7 currently tracks per-session **ongoing verbal assent** verification (required when proxy/LAR consent is used).

### 2.6 Withdrawal and Deletion Handling
- **Verified Assets:**
  - Operational Spring Boot exposes `POST /api/residents/{residentId}/consents/{consentId}/withdraw` and `ADMIN`-only transactional `DELETE /api/residents/{residentId}/erasure` (`ConsentAndErasureService.java:L313-431`), wiping assessments, recommendations, clinician references, social audits, cognitive/metabolic/alert/game rows, `User.faceEmbedding`, `User.avatarUrl`, and `Resident.researchSubjectId`, while preserving immutable `WITHDRAWN` consent records and returning a structured erasure receipt.
  - Live production voice inference uses transient RAM-only audio buffers (`0 days` persistent audio storage).
- **Identified Security Gaps:**
  1. **No research-corpus cascade erasure tool exists in V3.7.** If a consented Sinhala study participant withdraws, there is currently no deterministic script/utility to locate and cryptographically delete all files keyed by `SIN_ELDER_XXX` across: (a) raw `.wav` directories, (b) extracted acoustic/SSL feature caches (`.npz`/`.npy`), (c) annotation CSV/JSON files, (d) train/val/locked_test split manifests, and (e) offline identity-vault lookup entries within the proposed **72-hour SLA**.
  2. No automated verification check confirms that previously trained experimental checkpoints/split manifests are flagged for rebuild/invalidation when a training speaker withdraws consent (within ERC-disclosed boundaries regarding published aggregate statistics).

### 2.7 Audit Logs
- **Verified Assets:**
  - `ConsentAndErasureService.java` strictly logs numeric IDs only (`residentId`, `consentId`, `userId`, `adminUserId`) without leaking resident names, guardian names, or clinical notes, and retains immutable `WITHDRAWN` timestamps in `resident_consents`.
- **Identified Security Gaps:**
  1. In V3.7 (`dataset_validator.py:L313`), `LockedTestSeal.audit_log` is an **ephemeral in-memory Python list** (`field(default_factory=list)`) that disappears as soon as the Python process exits.
  2. There is **no persistent, append-only, tamper-evident audit log** (e.g., hash-chained JSONL or institutional WORM/SIEM audit store) recording audio intake, PII scrubbing completion, rater access, manifest creation, `locked_test` single-use unsealing, consent revocation checks, and 72-hour erasure confirmations.

### 2.8 Backup and Retention Policy
- **Verified Assets:**
  - Draft blueprints exist in `07_anonymization_storage_retention_and_ethics_checklist.md` (3-year post-publication raw WAV retention limit or immediate deletion on withdrawal; strict ban on third-party cloud ASR/LLM uploads) and `docs/phase4d/PRODUCTION_INFRASTRUCTURE_SECURITY_REPORT.md` (30-day rolling encrypted daily DB backups + separate encrypted `erasure_suppression_log` replay upon restore; 5–7 year withdrawn-consent audit retention).
- **Identified Security Gaps:**
  1. **Governance unapproved:** Both retention policies are explicitly marked `DRAFT` / `REQUIRES EXTERNAL REVIEW` and lack institutional DPO/Legal/ERC approval.
  2. **Zero automated enforcement:** No scheduled retention-expiry scanner, encrypted institutional backup workflow, or `erasure_suppression_log` restore-replay mechanism is deployed. Without suppression replay, restoring an older backup could inadvertently resurrect a withdrawn participant's audio or database rows.

---

## 3. Mandatory Remediation Checklist (Prior to Any Real Audio Ingestion)

1. Provision an **AES-256 encrypted institutional research volume** + separate **offline encrypted Consent Key Vault** with InfoSec/DPO written attestation.
2. Implement **storage/OS RBAC separation** across PI Custodian, PII-Scrubbing RA, Blinded Raters, and ML Engineers.
3. Extend V3.7 validation (after ERC approval, before any data ingestion) to enforce:
   - Strict `^SIN_ELDER_[0-9]{3}$` pseudonym & zero-PII path regex validation.
   - Per-participant `consent_id`, `consent_version`, `consent_status`, `consent_scope`, and session `verbal_assent_verified` gating.
   - Persistent, append-only hash-chained audit logging (replacing in-memory-only `LockedTestSeal.audit_log`).
   - Deterministic 72-hour cascade erasure utility (`purge_participant(SIN_ELDER_XXX)`) with erasure-receipt logging and backup `erasure_suppression_log` integration.
4. Obtain signed institutional DPO/InfoSec approval of the **DPIA** and **Backup/Retention/Erasure Policy**.
