# CAREVORA — Phase V3.8.1: Remaining Blockers & Institutional Review Readiness Decision

**Phase Status:** Stage 1 (all 10 ethics & governance drafts), Stage 2 (all 8 isolated research-data security remediation modules), and Stage 3 (8/8 synthetic security verification tests) are complete inside `carevora-ai-service/experimental_phase_v3_8_1/`.

---

## 1. Formal V3.8.1 Final Decision

> ### **FINAL DECISION: `3. READY_FOR_INSTITUTIONAL_REVIEW`**

### Strict Non-Authorization Notice
- **Ethics approval is NOT granted.** Every ethics document generated in Phase V3.8.1 is strictly marked **`DRAFT – FOR INSTITUTIONAL REVIEW`**.
- **Participant recruitment and real audio recording remain STRICTLY PROHIBITED** (`real_sinhala_elderly_human_clips = 0`).
- Selecting `READY_FOR_INSTITUTIONAL_REVIEW` certifies **only** that the complete draft documentation bundle and tested experimental security controls are now ready to hand over to human investigators, independent translators, clinical/statistical advisors, care-home directors, DPO/InfoSec officers, and the institutional ERC/IRB for formal review.

---

## 2. Complete Inventory of Remaining Human, Institutional & Infrastructure Blockers

No participant-facing activity may begin until **every** blocker below is resolved with authentic, independently verified institutional records:

| # | Blocker Category | Specific Unresolved Prerequisite | Responsible Human / Institutional Party | Current Status |
| :---: | :--- | :--- | :--- | :---: |
| **B1** | **Principal Investigator & Official ERC Application** | Populate PI name, institutional affiliation, co-investigators, official grievance contacts, CVs, research ethics training certificates, and transfer protocol into target institution's official ERC/IRB form (`ethics_docs/01_pi_erc_submission_checklist_draft.md`). | Principal Investigator & Department Head | **`PENDING HUMAN INPUT`** |
| **B2** | **Independent Blinded Back-Translation** | Have an independent bilingual Sinhala–English translator (unexposed to English source files) complete and sign `phase_v3_8_1_back_translation_review.md` for both `phase_v3_8_1_participant_information_sheet_si.md` and `phase_v3_8_1_sinhala_consent_draft.md`, then reconcile any wording differences. | Independent Blinded Bilingual Translator | **`PENDING EXECUTION`** |
| **B3** | **Geriatric Clinical Advisor Sign-Off** | Review Sinhala register, distress-stop triggers, `phase_v3_8_1_capacity_proxy_assent_sop.md`, and prompt safety; complete & sign `ethics_docs/02_geriatric_advisor_review_checklist_draft.md`. | Qualified Geriatric Physician / Elder-Care Specialist | **`PENDING REVIEW`** |
| **B4** | **Biostatistics Review Sign-Off** | Review feasibility sample size (`>= 20` min; `36–48` target), speaker-clustered bootstrap CI methodology, IRR $\kappa$ threshold (`>= 0.65`), and single-use locked-test seal; complete & sign `ethics_docs/03_biostatistics_review_checklist_draft.md`. | Biostatistician / Research Methodologist | **`PENDING REVIEW`** |
| **B5** | **Care-Home Site Authorization Letters (`>= 2` sites)** | Obtain signed, stamped site authorization letters on official care-home letterhead using `ethics_docs/04_care_home_site_authorization_template_draft.md`. | Care-Home Directors / Superintendents | **`PENDING AUTHORIZATION`** |
| **B6** | **Formal Written ERC / IRB Approval Certificate** | Submit complete ERC dossier, address committee revisions, and receive signed ERC approval certificate bearing official protocol ID, approval date, and validity period. | Institutional Ethics Review Committee (ERC / IRB) | **`NOT_ISSUED`** |
| **B7** | **DPO / InfoSec DPIA & Live Institutional Infrastructure Provisioning** | Complete `ethics_docs/05_dpo_data_protection_review_checklist_draft.md`, formally approve retention/erasure policy under applicable law (e.g., Sri Lanka PDPA No. 9 of 2022), and provision live institutional infrastructure: dedicated encrypted research storage volume + HSM/KMS key management, air-gapped Offline Consent Key Vault with dual-custody PI + Ethics Officer shares, distinct OS/AD accounts per research role, WORM/SIEM audit-log sink, encrypted off-site backups with verified suppression-replay restore drill, and firewall egress blocks preventing cloud ASR/LLM audio upload. | Data Protection Officer (DPO) & Information Security Team | **`PENDING PROVISIONING & SIGN-OFF`** |
| **B8** | **Bilingual RA & Blinded Rater Training** | Train independent field coordinators on Teach-Back / ongoing assent / distress-stop SOPs, train bilingual RAs on audio spoken-PII scrubbing, and calibrate blinded native-Sinhala raters (`Rater_A`, `Rater_B`, Adjudicator) on synthetic/practice clips before any live data. | PI & Study Coordinator | **`POST-ERC PREREQUISITE`** |

---

## 3. Summary of V3.8.1 Completed Assets

### Stage 1 & Stage 4 Reports (`carevora-ai-service/experimental_phase_v3_8_1/reports/`)
1. `phase_v3_8_1_sinhala_consent_draft.md` *(Full Sinhala Informed Consent Form — DRAFT)*
2. `phase_v3_8_1_participant_information_sheet_si.md` *(Full Sinhala PIS — DRAFT)*
3. `phase_v3_8_1_back_translation_review.md` *(Independent English Back-Translation Comparison Template — DRAFT)*
4. `phase_v3_8_1_capacity_proxy_assent_sop.md` *(Capacity Assessment + Proxy Consent & Participant Assent SOP — DRAFT)*
5. `phase_v3_8_1_security_remediation_report.md` *(8-Control Isolated Security Remediation Architecture)*
6. `phase_v3_8_1_security_test_report.md` *(8/8 Passing Synthetic Security Verification Report)*
7. `phase_v3_8_1_remaining_blockers.md` *(This Report)*

### Additional Stage 1 Governance Checklists & Templates (`carevora-ai-service/experimental_phase_v3_8_1/ethics_docs/`)
- `01_pi_erc_submission_checklist_draft.md`
- `02_geriatric_advisor_review_checklist_draft.md`
- `03_biostatistics_review_checklist_draft.md`
- `04_care_home_site_authorization_template_draft.md`
- `05_dpo_data_protection_review_checklist_draft.md`

### Isolated Experimental Security Modules & Tests (`carevora-ai-service/experimental_phase_v3_8_1/`)
- `security/{crypto_aes256gcm.py, persistent_audit_log.py, rbac_policy.py, offline_consent_vault.py, sinhala_pii_guard.py, consent_assent_registry.py, backup_suppression.py, encrypted_research_store.py}`
- `tests/test_v3_8_1_security_remediation.py` (`8/8` passed on synthetic data)
- `outputs/phase_v3_8_1_security_test_results.json`
