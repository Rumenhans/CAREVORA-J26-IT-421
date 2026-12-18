# CAREVORA — Phase V3.8.1: Isolated Security Remediation Test Report

**Test Suite:** `carevora-ai-service/experimental_phase_v3_8_1/tests/test_v3_8_1_security_remediation.py`  
**Machine-Readable Results:** `carevora-ai-service/experimental_phase_v3_8_1/outputs/phase_v3_8_1_security_test_results.json`  
**Test Data Policy:** **100% synthetic test data only** (generated sine-wave RIFF WAV bytes, synthetic pseudonyms `SIN_ELDER_901`–`SIN_ELDER_909`, temporary isolated directories automatically destroyed on teardown). **Zero real participant audio or PII used.**

---

## 1. Execution Summary

| Metric | Observed Result |
| :--- | :--- |
| **Crypto Backend Exercised** | `openssl_evp_aes_256_gcm` (OpenSSL 3.0.21 `libcrypto-3.dll` + `hashlib.scrypt`) |
| **Total Security Test Cases Run** | **8** |
| **Passed** | **8 / 8 (`100%`)** |
| **Failures / Errors** | **0 / 0** |
| **Execution Time** | `3.075 s` |
| **Real Participant Audio Used** | `false` (`0` real clips) |

---

## 2. Detailed Verification Results (All 8 Required Stage 3 Security Domains)

| # | Required Security Domain | Test Method | Assertions Verified | Result |
| :---: | :--- | :--- | :--- | :---: |
| **1** | **Unauthorized access denial** | `test_01_unauthorized_access_denial_and_role_isolation` | Unknown role rejected; `FIELD_RA_SCRUBBER`, `BLINDED_RATER`, `ML_RESEARCHER`, and `DPO_AUDITOR` all denied `OfflineConsentKeyVault` access; `BLINDED_RATER` denied features & erasure and receives ONLY `opaque_clip_id` + audio bytes (zero pseudonym/name); `ML_RESEARCHER` denied withdrawal; co-located vault inside corpus raises `VaultSeparationError`; owner-only NTFS ACL (`icacls`) applied; `>= 7` `DENY` records logged to valid hash-chained audit log. | **PASS** |
| **2** | **Consent verification** | `test_02_consent_verification_expiry_scope_and_dissent_override` | Unverified `StudyEthicsGate` (`erc_approval_verified=False`) blocks consent recording (`ETHICS_NOT_VERIFIED`); missing consent blocks ingestion (`CONSENT_MISSING`); expired consent blocks access (`CONSENT_EXPIRED`); scope mismatch (`ACOUSTIC_FEATURES` not opted in) blocks feature storage (`CONSENT_SCOPE_DENIED`); participant `dissent_observed=True` unconditionally overrides active `LEGAL_GUARDIAN` proxy consent (`PARTICIPANT_DISSENT_OR_NO_ASSENT`). | **PASS** |
| **3** | **Participant withdrawal** | `test_03_participant_withdrawal_immediate_block_and_sla` | `PI_CUSTODIAN` withdrawal immediately marks `SIN_ELDER_901` `WITHDRAWN` with exact `72.0-hour` `erasure_due_by_utc` deadline; immediately blocks blinded rater reads, ML feature reads, and split-manifest inclusion for `SIN_ELDER_901` while keeping active participant `SIN_ELDER_902` accessible. | **PASS** |
| **4** | **Research-file deletion (72h cascade)** | `test_04_research_file_72h_cascade_deletion_and_resuppression` | `execute_cascade_erasure` executed at `+2h` confirms `sla_72h_compliant=True`; securely overwrites & deletes raw audio (`1`), derived features (`1`), and annotations (`1`); purges withdrawn speaker row (`1`) from encrypted split manifest while preserving `SIN_ELDER_902`; erases identity mapping from `OfflineConsentKeyVault` (`lookup -> None`); logs entry in `erasure_suppression_log`; permanently blocks re-ingestion (`SUPPRESSED_PARTICIPANT`). | **PASS** |
| **5** | **Backup deletion replay & retention** | `test_05_backup_deletion_suppression_replay_and_retention_expiry` | Encrypted backup taken *prior* to `SIN_ELDER_901` withdrawal/erasure; `DPO_AUDITOR` verifies suppression log entry; `restore_backup_with_suppression_replay` blocks all 3 erased artifact files (`raw_audio`, `features`, `annotation`) and scrubs `1` manifest row so zero `SIN_ELDER_901` data resurrects, while `SIN_ELDER_902` audio & manifest decrypt cleanly byte-for-byte; `purge_expired_backups` destroys 45-day-old snapshot (`> 30d` policy) and retains 5-day-old snapshot. | **PASS** |
| **6** | **Audit-log persistence & `LockedTestSeal`** | `test_06_audit_log_persistence_tamper_detection_and_locked_test_seal` | Prohibited PII keys (`full_name`) rejected from audit log; `PersistentLockedTestSeal` blocks unseal prior to freeze, permits single unseal after freeze, and strictly blocks second unseal after simulated process restart (fresh reload from disk); editing `unsealed_count` in seal file raises `AuditLogTamperError`; reloading `HashChainedAuditLog` passes `verify_chain()`, and altering 1 field in persisted JSONL raises `AuditLogTamperError`. | **PASS** |
| **7** | **PII detection & RA scrub gate** | `test_07_sinhala_spoken_pii_detection_pseudonym_hygiene_and_ra_gate` | Valid `SIN_ELDER_901` / `_S01` / `_U0001` passes; real names, room numbers, phones, and NICs in IDs or filenames raise `PIIGuardViolationError`; Sinhala Unicode spoken PII (`මගේ නම...`, `මගේ ගම...`, phone `077-...`, 12-digit NIC) and English/code-switched spoken PII + custom care-home name flagged across all expected categories; clean natural Sinhala returns `pii_detected=False` while keeping `requires_human_ra_review=True`; missing RA verification, ignoring automated flags, or archiving `DELETED` clips all fail closed; `TRIMMED_AND_REVERIFIED` passes. | **PASS** |
| **8** | **Encryption / decryption integrity** | `test_08_encryption_decryption_integrity_and_nist_aes256gcm_vectors` | Byte-for-byte match on official **NIST SP 800-38D AES-256-GCM Test Case 13** (tag `530f8afbc74536b9a963b4f1c4cb738b`) and **Test Case 14** (ct `cea7403d4d606b6e074ec5d3baf39d18`, tag `d0d1c8a799996bf0265b98b5d48ab919`); fresh 96-bit nonces yield distinct ciphertexts; zero plaintext `RIFF` header on disk; 1-bit ciphertext flip, wrong AAD, and wrong key all raise `CryptoIntegrityError`; `OfflineConsentKeyVault` stores zero plaintext name on disk and rejects wrong dual-custody passphrase. | **PASS** |
