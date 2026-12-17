# [DRAFT] Anonymization, Secure Storage, Retention Policy & Ethics Approval Checklist

> **DOCUMENT STATUS: DRAFT FOR INSTITUTIONAL IRB / ERC SUBMISSION ONLY.**

## 1. De-Identification & Anonymization Procedure
1. **Identity Separation:** Assign sequential pseudonyms (`SIN_ELDER_001`..`040`) at intake. Store the mapping table (`Participant Name <-> SIN_ELDER_XXX`) in an encrypted offline Consent Key Vault controlled exclusively by the Principal Investigator (PI) and Ethics Officer—**never** co-located with audio files or ML servers.
2. **Audio Scrubbing:** Prior to archiving, a bilingual research assistant listens once strictly to cut or purge any accidental spoken PII (names, locations, caregiver names).
3. **Speaker-Independent Partitioning:** All train/val/test assignments (`GroupKFold` / locked external test) lock on `speaker_pseudonym_id` so zero clips from one person cross splits.

## 2. Secure Audio Storage & Cloud Prohibition
- Raw WAVs reside on **AES-256 bit encrypted institutional research volumes** with RBAC access audit logs.
- **Strict Third-Party Prohibition:** Do **not** upload raw participant speech to external commercial ASR, translation, cloud GPU APIs, or LLM services unless separately specified and explicitly consented inside the approved IRB protocol.
- During CAREVORA inference pilots, prefer RAM-only feature processing consistent with Phase V3.1 proxy consent safeguards.

## 3. Data Retention & Erasure Policy
- Raw consented research WAVs are retained only for the IRB-approved study window (e.g., 3 years post-publication or earlier upon participant withdrawal).
- Upon participant/proxy erasure request or `VOCAL` consent revocation: delete raw audio files and mapping key entries within **72 hours**, logging the cryptographic erasure audit record. Non-reconstructible anonymized aggregate metrics remain statistical summaries only.

## 4. Research Ethics Review (IRB/ERC) Submission Checklist
- `[ ]` Protocol v1.0 approved & signed by Principal Investigator and Geriatric Care Advisor.
- `[ ]` Draft Participant Information Sheet (`02`) translated & back-translated (Sinhala / English, `>= 14 pt`).
- `[ ]` Informed Consent Form Template (`03`) including LAR/Proxy & witness blocks approved.
- `[ ]` Sample size (`25–40` initial speakers) reviewed with biostatistician & explicit non-clinical boundary statement verified.
- `[ ]` Encryption keys, isolated vault, & 72-hour erasure SLA verified by Information Security Officer.
- `[ ]` Rater blinding protocol & Fleiss'/Cohen's $\kappa$ QA plan attached.
- `[ ]` **NO real recordings collected until formal IRB/ERC approval letter number & date are issued.** *(No fabricated certificate attached.)*
