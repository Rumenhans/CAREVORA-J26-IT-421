# CAREVORA — Phase V3.8: ERC / IRB Ethics Submission Preparation Checklist

**Submission Package Status:** **`INCOMPLETE — WAITING FOR INSTITUTIONAL DOCUMENTS`**  
**Integrity Rule:** No approval numbers, dates, signatures, or institutional endorsements are fabricated in this document. All `[ ]` items must be completed and verified by human investigators and institutional officers before submission.

---

## 1. Administrative & Institutional Prerequisites

- [ ] **Named Principal Investigator (PI) & Institutional Affiliation:** Formal PI name, academic/institutional department, email, and telephone contact populated across protocol, PIS, and consent forms.
- [ ] **Geriatric / Elder-Care Advisor Review:** Written review by a qualified geriatric clinician or elder-care specialist verifying prompt appropriateness and emotional-distress stop procedures.
- [ ] **Target ERC / IRB Identification:** Confirm governing institutional Ethics Review Committee (e.g., University Faculty of Computing/Medicine ERC or Sri Lankan national health research ethics guidelines) and format protocol to that committee's exact application template.
- [ ] **Care-Home Site Endorsement / Permission Letters:** Obtain written provisional or final site authorization letters from participating care-home administrators (`>= 2` sites recommended) confirming zero impact on routine resident care.
- [ ] **Biostatistics / Sample-Size Justification:** Document rationale for initial cohort (`>= 20` minimum independent speakers; target `36–48` speakers stratified across `60–74`, `75–84`, `85+` and sex) matching V3.7 `INSUFFICIENT_DATA` statistical gates.

---

## 2. Substantive Ethics Review Checklist (10 Mandatory Domains)

### 2.1 Research Purpose and Non-Clinical Scope
- [ ] Explicitly state study purpose: research evaluation and domain adaptation of **observable Sinhala elderly vocal expression** (`ANG, SAD, HAP, FEA, NEU` + `MIXED/UNCERTAIN`) and, only if separately approved, **non-clinical communicative hesitation** (`H0–H2`).
- [ ] Explicitly state **non-diagnostic boundary**: CAREVORA voice research outputs are **NOT** medical or psychiatric diagnoses (not screening for clinical depression, anxiety disorders, loneliness diagnosis, delirium, or dementia) and will **NOT** drive automated clinical decisions.
- [ ] Explicitly disclose current state (`0` genuine Sinhala elderly recordings; existing models trained on young North American English actors cannot be assumed valid for Sri Lankan older adults).

### 2.2 Participant Eligibility
- [ ] **Inclusion criteria verified:** Native/fluent Sinhala-speaking adults aged $\ge 60$ years across care homes or community senior centers, stratified across `60–74`, `75–84`, `85+`, biological sex, and regional Sinhala dialects (including benign presbyphonia, dentures, and hearing-aid users as non-PII acoustic covariates).
- [ ] **Exclusion criteria verified:** Inability/unwillingness to provide informed consent (when no valid Legal Authorized Representative/proxy consent + verbal assent exists), acute respiratory distress, severe vocal pain/laryngitis, or acute psychological distress making comfortable speech unsafe.

### 2.3 Recruitment Procedure
- [ ] Define **non-coercive recruitment workflow:** Initial study introduction conducted by an independent study coordinator (not a resident's direct daily care provider/supervisor who controls services) so residents never feel obligated to agree.
- [ ] Document cooling-off period (minimum 24 hours between receiving the PIS and signing consent) so older adults and family members can review and ask questions without pressure.

### 2.4 Voluntary Participation
- [ ] Explicitly guarantee in both Sinhala and English documents that declining participation, skipping any prompt, pausing a session, or withdrawing later carries **zero penalty** and will **never affect daily care, meals, medical support, or housing**.

### 2.5 Consent Comprehension & Proxy / Assent Safeguards
- [ ] Produce **complete Sinhala translation** of the Participant Information Sheet (`02`) AND Informed Consent Form (`03`), independently **back-translated** into English by a second bilingual translator to verify meaning equivalence.
- [ ] Format printed Sinhala and English forms in accessible **large print (`>= 16 pt`, high contrast)** and authorize verbal read-aloud administration in Sinhala with an independent bilingual witness for residents with visual impairment or literacy barriers.
- [ ] Attach a finalized **Teach-Back Comprehension Check** (3–4 simple Sinhala questions confirming the participant understands voluntary status, voice recording, non-clinical purpose, and withdrawal rights).
- [ ] Attach a finalized **Capacity, LAR/Proxy & Ongoing Assent SOP** specifying: (a) how legal proxy authority (`LEGAL_GUARDIAN` / `POWER_OF_ATTORNEY`) is documented when cognitive impairment limits independent consent, (b) mandatory resident **verbal assent** before every session, and (c) immediate stop if verbal/non-verbal dissent appears even when proxy consent was signed.
- [ ] Include **granular opt-in checkboxes** separating: (1) research voice recording, (2) blinded native-Sinhala rater annotation, (3) optional non-reconstructible acoustic feature retention, and (4) optional separate hesitation-track analysis (if included in protocol).

### 2.6 Recording Procedure
- [ ] Attach the finalized V3.8 Sinhala Recording Protocol (`phase_v3_8_sinhala_recording_protocol.md`) documenting natural conversational prompts (no forced acting, no distressing/traumatic prompts, no leading questions), `<= 12–15 min` session cap with breaks, quiet indoor rooms, unmodified original PCM WAV capture, and immediate distress-stop trigger.

### 2.7 Participant Privacy
- [ ] Document pseudonymous coding (`SIN_ELDER_XXX`), physical/logical separation of the encrypted offline Consent Key Vault from audio/ML storage, pre-archive RA scrubbing of accidental spoken PII (names, NIC, room numbers, medical histories), and **strict prohibition of third-party cloud ASR/LLM uploads**.
- [ ] Confirm raw participant audio will **never** be published, played publicly, or uploaded to public ML repositories; academic outputs report de-identified aggregate statistics only.

### 2.8 Withdrawal Rights
- [ ] Define simple verbal or written withdrawal channels (participant, family proxy, or care staff on participant's behalf) with immediate capture halt.
- [ ] Document verified **72-hour cascade erasure workflow** purging raw research WAVs, extracted feature caches (`.npz`), annotation rows, and identity-vault links while retaining only a minimal non-PII erasure/withdrawal audit receipt.

### 2.9 Data Retention and Deletion
- [ ] Specify exact ERC-bound retention window for raw consented WAVs (e.g., 3 years post-study completion or immediately upon withdrawal, whichever occurs first), verified cryptographic destruction procedure, and backup suppression replay so erased data cannot reappear on restore.
- [ ] Obtain written Institutional DPO / InfoSec Officer sign-off on storage encryption (AES-256 at rest), RBAC separation, and retention schedule.

### 2.10 Risks, Safeguards, and Benefits
- [ ] **Documented Risks:** Mild vocal fatigue, brief emotional discomfort when reflecting on sad/worried memories, accidental voice-biometric re-identification if storage were breached, or misinterpretation of voice labels as medical diagnoses.
- [ ] **Risk Mitigations:** Short relaxed sessions with water/rest breaks, non-traumatic gentle prompts, immediate stop + warm caregiver/counselor check-in protocol on any distress, encrypted offline vault + RBAC + zero cloud sharing, and strict non-diagnostic framing.
- [ ] **Honest Benefit Statement:** State transparently that participants receive **no direct medical or financial benefit**; societal benefit is building culturally respectful, non-diagnostic Sinhala elder-care assistive technology evaluated rigorously rather than relying on ill-fitting English models.

---

## 3. Pre-Submission Document Bundle Manifest (Required Attachments)

| Attachment # | Document | Current Status |
| :---: | :--- | :---: |
| 1 | Institutional ERC / IRB Application Form (completed & signed by PI) | **`NOT_FOUND`** |
| 2 | Final Research Protocol v1.0 (incorporating V3.7/V3.8 design + biostatistics review) | **`DRAFT`** |
| 3 | Full Sinhala & English Large-Print PIS + Back-Translation Certificate | **`DRAFT` (Incomplete Sinhala)** |
| 4 | Full Sinhala & English Granular Informed Consent Forms + Proxy/Assent Addendum | **EN `DRAFT` / SI `NOT_FOUND`** |
| 5 | Care-Home Site Authorization / Support Letters (`>= 2` facilities) | **`NOT_FOUND`** |
| 6 | Sinhala Conversational Prompt Script & Distress-Stop SOP | **`DRAFT`** |
| 7 | Blinded Double-Annotation Manual (V3.7 3-Construct Framework) | **`DRAFT`** |
| 8 | Data Protection Impact Assessment (DPIA) & InfoSec Storage/Erasure Attestation | **`NOT_FOUND`** |
| 9 | PI & Co-Investigator CVs + Research Ethics Training Certificates | **`NOT_FOUND`** |
