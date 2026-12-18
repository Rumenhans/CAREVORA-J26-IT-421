# CAREVORA — Phase V5: Ethics, Privacy & Institutional Governance Readiness Report

**Governance Status:** **`NOT_VERIFIED` — HUMAN PARTICIPANT RECRUITMENT & RECORDING STRICTLY HALTED (`n = 0`)**  
**Enforcement Code:** `V5ResearchGovernanceContext` & `assert_training_allowed` inside [emotion_classifier_v5.py](file:///c:/Users/HP/Downloads/CAREVORA-J26-IT-421-main%20(1)/CAREVORA-J26-IT-421-main/carevora-ai-service/experimental_phase_v5/src/emotion_classifier_v5.py)  
**Pre-Run Audit Record:** [phase_v5_compute_and_readiness_audit.json](file:///c:/Users/HP/Downloads/CAREVORA-J26-IT-421-main%20(1)/CAREVORA-J26-IT-421-main/carevora-ai-service/experimental_phase_v5/outputs/phase_v5_compute_and_readiness_audit.json)

---

## 1. Audited Institutional Ethics Status (Carried Verified From V3.8.1 / V4.0 / V4.1)

| Governance Dimension | Verified Phase V5 State | Permitted Action Now |
| :--- | :---: | :--- |
| **ERC / IRB Written Approval Certificate** | `NOT_VERIFIED` (`0` signed approvals found) | **NO** participant recruitment or audio capture |
| **Care-Home Institutional Site Authorizations (`>= 2` sites)** | `NOT_FOUND` (`0` signed letters) | **NO** care-home access or pilot deployment |
| **Signed Independent Blinded Sinhala -> English Back-Translation** | `DRAFT_ONLY` | Must be executed by independent bilingual reviewer |
| **Signed Geriatric Clinical & Biostatistics Review Checklists** | `DRAFT_ONLY` | Required prior to ERC submission |
| **DPO / InfoSec Live Encrypted Storage & Offline Consent Vault** | `PROTOTYPE_ONLY` (V3.8.1 software blueprints verified; institutional hosting pending) | Required prior to storing any human research audio |
| **Genuine Consented Sinhala Elderly Voice Recordings** | **`0` clips / `0` participants** | Strictly `0` until `B1`–`B8` are signed & verified |

---

## 2. Specific Elderly-Protection & Privacy Requirements for Phase V5 Collection

When institutional ethics approval is pursued, the Phase V5 data collection protocol MUST satisfy every vulnerable-adult safeguard established in CAREVORA V3.8.1:

1. **Voluntary Informed Consent & Capacity-Sensitive Assent:**
   - Written Participant Information Sheet (PIS) and Informed Consent Form in plain, culturally respectful **Sinhala** (large-print readable format + verbal read-aloud option for visually impaired elders) reconciled via blinded English back-translation.
   - Formal decision-making capacity screening (geriatric-advisor approved); where mild cognitive impairment requires proxy/legally authorized representative consent, **ongoing verbal participant assent** MUST still be confirmed before every session, and any sign of distress or refusal immediately terminates recording.
2. **Non-Distressing Natural Speech Elicitation (Zero Forced Acting or Emotional Provocation):**
   - Strictly prohibit artificially inducing fear, anger, or severe sadness in older residents.
   - Capture naturally occurring conversational/reminiscence speech across comfortable topics with short session caps (`<= 15 min` with breaks) and immediate withdrawal rights without affecting resident care.
3. **Privacy, Pseudonymization & Secure Storage:**
   - Replace all resident names, NIC numbers, room numbers, and facility identifiers with strict research pseudonyms (`^SIN_ELDER_[0-9]{3}$`).
   - Store the identity-to-pseudonym linkage key exclusively in an air-gapped, dual-custody **Offline Consent Key Vault** separated from encrypted research audio (`AES-256-GCM` + institutional KMS).
   - Run **Sinhala spoken-PII screening** prior to handing clips to external annotators (redacting spoken names, family addresses, or medical identifiers).
   - Enforce **72-hour withdrawal erasure** propagated to backups via deletion-suppression replay (`V3.8.1` security blueprint) and maintain zero cloud egress of raw voice audio.
4. **Triple-Blind Native-Sinhala Annotation Governance:**
   - Provide annotators with de-identified, PII-screened clips only; store annotator tables separately from participant demographics/identities.
   - Train all `>= 3` native-Sinhala annotators explicitly to separate audible vocal expression from internal feeling and to distinguish `CALM` (serene affect) from `NEUTRAL` (flat speech) and `UNCERTAIN`/`MIXED`.
5. **Non-Clinical / Non-Diagnostic Scope:**
   - Voice emotion outputs are strictly assistive affective-pattern research indicators — **never** diagnostic tools for depression, anxiety, cognitive impairment, or psychiatric conditions.

---

## 3. Programmatic Ethics Safeguards Active in Phase V5 Code (`test_07` Verified)

- **`V5ResearchGovernanceContext.validate()`:** Raises `PermissionError("V5_ETHICS_GATE_BLOCKED")` on any `is_live_elderly_participant=True` call missing `erc_protocol_id`, `consent_verified=True`, or `verbal_assent_verified=True`; raises `ValueError` on any non-pseudonymous identifier (e.g., real names).
- **`assert_training_allowed()`:** Raises `PermissionError("V5_TRAINING_GATE_BLOCKED")` whenever any dataset fails `audit_dataset_eligibility_v5()` (including missing ethics fields, synthetic audio, `< 20` speakers, `< 3` annotators, $\alpha < 0.667$, or unseparated `NEU` labels).
- **`UntrainedModelError`:** Prevents accidental real-world inference from untrained Phase V5 research weights.

---

## 4. Remaining Institutional Blockers (`B1`–`B8`) Required Before Human Research Begins

| Blocker | Description | Status |
| :---: | :--- | :---: |
| **B1** | Named PI, institutional affiliation, ethics certificates, grievance officer, and formal ERC application submission | `NOT_VERIFIED` |
| **B2** | Signed independent blinded Sinhala -> English back-translation of PIS and Consent Form | `NOT_VERIFIED` |
| **B3** | Signed Geriatric Clinical Advisor review (capacity screening, non-distressing elicitation, fatigue limits) | `NOT_VERIFIED` |
| **B4** | Signed Biostatistics review (speaker sample size `>= 20` / target `40`, age/sex/dialect stratification, power analysis) | `NOT_VERIFIED` |
| **B5** | Signed Care-Home Site Authorization Letters from `>= 2` Sri Lankan elder-care institutions | `NOT_FOUND` |
| **B6** | Formal written ERC / IRB Approval Certificate (protocol number, approval date, expiry) | `NOT_VERIFIED` |
| **B7** | Signed DPO / InfoSec DPIA approval & live deployment of institutional encrypted storage, Offline Consent Key Vault, RBAC, WORM audit logs, and verified 72-hour erasure drill | `NOT_VERIFIED` |
| **B8** | Training & calibration of `>= 3` independent blinded native-Sinhala annotators to Krippendorff's $\alpha \ge 0.667$ (`target >= 0.80`) with explicit `CALM` vs. `NEUTRAL` protocol | `PENDING_AFTER_B6` |
