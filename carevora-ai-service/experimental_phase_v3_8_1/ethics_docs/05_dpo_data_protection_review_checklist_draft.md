# [DRAFT – FOR INSTITUTIONAL REVIEW] Data Protection Officer (DPO) & Information Security Review Checklist

> **DOCUMENT STATUS: DRAFT – FOR INSTITUTIONAL REVIEW ONLY.**  
> To be completed by the institution's Data Protection Officer (DPO) / Information Security Officer during formal DPIA and infrastructure readiness review. **Do not fabricate sign-offs or deployment attestations.**

---

## 1. Reviewer Identification (Blank Until Completed)

- **DPO / InfoSec Officer Name & Title:** `[TO BE COMPLETED BY INSTITUTION]`
- **Department / Governance Unit:** `[TO BE COMPLETED BY INSTITUTION]`
- **Applicable Legal / Institutional Framework:** `[e.g., Sri Lanka Personal Data Protection Act (PDPA) No. 9 of 2022 + Institutional Research Data Policy — VERIFY WITH LEGAL COUNSEL]`
- **Date of Review (`YYYY-MM-DD`):** `[PENDING]`

---

## 2. Technical & Organizational Data Protection Verification Matrix

| # | Control Area | V3.8.1 Experimental Software Evidence | Live Institutional Infrastructure Gate (Must Be Verified Before Collection) | Status |
| :---: | :--- | :--- | :--- | :---: |
| **1** | **Pseudonymization & PII Guard** | `sinhala_pii_guard.py` enforces `^SIN_ELDER_[0-9]{3}$`, blocks PII in paths/IDs, flags Sinhala/English spoken PII, requires explicit RA scrub attestation. | Confirm field capture workstations enforce pseudonym-only intake and zero spoken-PII archive bypass. | `[ ] VERIFIED` |
| **2** | **Offline Consent Key Vault** | `offline_consent_vault.py` encrypts `Name <-> SIN_ELDER_XXX` with AES-256-GCM + `scrypt` KDF, strictly segregated from audio/ML directories. | Provision dedicated offline/air-gapped institutional vault storage with dual-custody (PI + Ethics Officer) key management. | `[ ] VERIFIED` |
| **3** | **Encryption at Rest (AES-256)** | `crypto_aes256gcm.py` uses OpenSSL 3.0 `EVP_aes_256_gcm` (NIST SP 800-38D verified) with 96-bit CSPRNG nonce, 128-bit tag, and AAD binding. | Provision institutional BitLocker/LUKS/KMS-encrypted volume & HSM/secret manager for production research keys (never store keys in Git or plaintext disk). | `[ ] VERIFIED` |
| **4** | **OS / Storage RBAC** | `rbac_policy.py` enforces least-privilege matrix across `PI_CUSTODIAN`, `FIELD_RA_SCRUBBER`, `BLINDED_RATER`, `ML_RESEARCHER`, `DPO_AUDITOR` + owner-restricted OS ACL checks. | Map roles to distinct institutional OS/Active Directory accounts and verify storage ACLs block cross-role reads. | `[ ] VERIFIED` |
| **5** | **Per-Participant Consent & Assent** | `consent_assent_registry.py` enforces per-participant `consent_id`, `consent_version`, `consent_scope`, `consent_status`, `expires_at_utc`, and per-session `verbal_assent_verified`. | Verify institutional consent intake procedure keeps registry synchronized before every recording and annotation batch. | `[ ] VERIFIED` |
| **6** | **72-Hour Withdrawal & Cascade Erasure** | `encrypted_research_store.py` performs cryptographic overwrite + purge of raw WAVs, feature caches, annotations, manifests, and vault link, emitting erasure receipt within SLA. | Verify operational SLA staffing (who executes withdrawals on weekends/holidays) and confirm compliance with local PDPA erasure obligations. | `[ ] VERIFIED` |
| **7** | **Tamper-Evident Audit Logging** | `persistent_audit_log.py` writes append-only SHA-256 hash-chained JSONL logs + `PersistentLockedTestSeal` persisting across restarts and detecting log tampering. | Route audit log copies to institutional WORM / SIEM storage so no single admin can silently alter history. | `[ ] VERIFIED` |
| **8** | **Backup Retention & Deletion Suppression Replay** | `backup_suppression.py` manages encrypted backup snapshots, retention-expiry purging, and automatic replay of `erasure_suppression_log` on every restore. | Validate institutional encrypted backup schedule, 3-year raw-WAV retention ceiling (or ERC-specified window), and restore-drill suppression replay. | `[ ] VERIFIED` |
| **9** | **Third-Party Cloud Prohibition** | Protocol prohibits external commercial ASR, translation, cloud GPU, or LLM uploads of raw participant speech. | Confirm network egress / firewall controls on research processing machines block accidental raw-audio cloud uploads. | `[ ] VERIFIED` |

---

## 3. DPO / InfoSec Determination

- `[ ] DPIA APPROVED — INFRASTRUCTURE READY FOR POST-ERC COLLECTION`
- `[ ] SOFTWARE CONTROLS SATISFACTORY — PENDING INSTITUTIONAL INFRASTRUCTURE PROVISIONING`
- `[ ] REMEDIATIONS REQUIRED BEFORE APPROVAL`

**DPO / InfoSec Comments:** `[TO BE COMPLETED BY DPO / INFOSEC]`  
**Signature & Date:** `[PENDING]`
