# [DRAFT – FOR INSTITUTIONAL REVIEW] Decision-Making Capacity Assessment, Proxy (LAR) Consent, and Ongoing Participant Assent SOP

> **DOCUMENT STATUS: DRAFT – FOR INSTITUTIONAL REVIEW ONLY.**  
> This Standard Operating Procedure (SOP) governs **Stage 1 (#4 Capacity Assessment SOP & #5 Proxy Consent / Participant Assent SOP)** for the proposed CAREVORA Sinhala Elderly Voice Expression Research study.  
> **DO NOT** apply this SOP to real care-home residents until reviewed by a qualified geriatric clinical advisor and formally approved in writing by the institutional ERC/IRB.

---

# PART A — Decision-Making Capacity Assessment SOP (DRAFT)

## A.1 Guiding Ethical Principles
1. **Presumption of Capacity:** Every older adult ($\ge 60$ years) is **presumed to have decision-making capacity** to consent independently unless structured, study-specific comprehension screening indicates otherwise. Age, hearing loss, visual impairment, literacy barriers, physical frailty, or care-home residency **never** by themselves imply incapacity.
2. **Communication Accessibility First:** Before judging comprehension, the study coordinator **must** eliminate sensory and communication barriers:
   - Ensure the participant is wearing their habitual glasses and/or working hearing aids.
   - Conduct the conversation in a quiet private room with clear natural Sinhala speech and `>= 16 pt` large-print PIS/consent documents.
   - Offer verbal read-aloud administration in Sinhala with an independent bilingual witness if preferred.
   - Allow a minimum **24-hour cooling-off period** between PIS review and final consent signing.
3. **Study-Specific (Not Global Clinical) Screening:** This SOP evaluates whether the participant understands **this specific low-risk voice recording study** using the four internationally recognized functional pillars (**Understanding, Appreciation, Reasoning, and Expressing a Choice**). It is **NOT** a clinical cognitive or psychiatric diagnosis.

## A.2 Structured Sinhala Teach-Back Comprehension Protocol
Prior to signing `phase_v3_8_1_sinhala_consent_draft.md`, the trained independent study coordinator administers **five plain-Sinhala open-ended Teach-Back questions** (avoiding simple yes/no leading questions):

| # | Functional Pillar | Sinhala Prompt (Open-Ended) | English Equivalent | Required Core Understanding |
| :---: | :--- | :--- | :--- | :--- |
| **TB-1** | **Understanding (Activity)** | *"මේ පර්යේෂණයට සහභාගී වුණොත් ඔබෙන් මොනවාද කරන්න ඉල්ලන්නේ?"* | *"If you take part in this study, what will you be asked to do?"* | Talking naturally in Sinhala while voice is audio-recorded (no forced acting). |
| **TB-2** | **Understanding (Non-Clinical)** | *"මේක ඔබේ ලෙඩ රෝග පරීක්ෂා කරන වෛද්‍ය පරීක්ෂණයක්ද?"* | *"Is this a medical test to check or diagnose your illnesses?"* | Clearly recognizes it is **NOT** a medical test or diagnosis. |
| **TB-3** | **Appreciation (Voluntary)** | *"ඔබට මේකට අකමැති නම් හෝ බැහැ කිව්වොත් ඔබේ රැකවරණයට මොකක් හරි බලපෑමක් වෙනවද?"* | *"If you say no or don't want to join, will anything happen to your daily care?"* | Understands participation is voluntary with **zero penalty** to care/meals/housing. |
| **TB-4** | **Reasoning (Withdrawal)** | *"පටිගත කරන අතරතුර මහන්සි හිතුණොත් හෝ පසුව හඬ පට මකා දාන්න ඕන වුණොත් ඔබට මොනවාද කරන්න පුළුවන්?"* | *"If you feel tired during recording or later want your recordings deleted, what can you do?"* | Knows they can stop/pause immediately and request permanent deletion. |
| **TB-5** | **Expressing a Choice** | *"මේ විස්තර ඇහුවට පස්සේ ඔබට මේකට සහභාගී වෙන්න කැමතිද, අකමැතිද, නැත්නම් තව ටිකක් හිතලා බලන්න ඕනද?"* | *"After hearing this, do you want to join, decline, or think about it longer?"* | Communicates a clear, unpressured, consistent choice. |

## A.3 Decision Outcomes & Documentation Rules
- **Outcome 1 — Full Study-Specific Capacity Confirmed (All 5 Teach-Back items answered accurately, with up to 2 gentle re-explanations):**
  - Proceed with **direct participant informed consent** (`authorized_by = "RESIDENT"`).
  - Document `capacity_screen_outcome = "CAPABLE_INDEPENDENT"` on the offline Consent Registry only (never inside audio metadata).
- **Outcome 2 — Transient Barrier (Fatigue, mild illness, noisy room, missing hearing aid/glasses):**
  - **Pause screening** and offer to revisit on another day when the resident is rested. Do **not** classify transient fatigue as incapacity.
- **Outcome 3 — Persistent Comprehension Limitation Despite Accessible Re-Explanation:**
  - Do **not** obtain independent consent.
  - Check whether the ERC-approved protocol authorizes **Proxy (LAR) Consent + Participant Assent** (Part B below). If the institutional ERC excludes proxy enrollment for this study, respectfully **exclude** the individual without affecting care.
  - **Strict Rule:** If the person expresses *any* reluctance, fear, or refusal during screening, **stop immediately** — proxy consent may **never** override a resident's refusal.

---

# PART B — Proxy Consent (LAR) and Ongoing Participant Assent SOP (DRAFT)

## B.1 Legal Authorized Representative (LAR / Proxy) Verification
*(Applicable ONLY if explicitly authorized in the written ERC/IRB approval certificate and consistent with Sri Lankan guardianship / power-of-attorney legal standards.)*

1. **Eligible Proxy Categories** (matching CAREVORA `ResidentConsent.authorizedBy` taxonomy):
   - `LEGAL_GUARDIAN` — Court-appointed or legally recognized guardian / designated next-of-kin per ERC-approved hierarchy.
   - `POWER_OF_ATTORNEY` — Holder of valid written Power of Attorney covering personal/research decisions.
   - **Prohibition:** Care-home directors, nurses, caregivers, or members of the CAREVORA research team **cannot** act as a resident's Proxy/LAR (conflict of interest / coercion safeguard).
2. **Proxy Verification Checklist (Stored Offline in Consent Key Vault Only):**
   - [ ] Confirm original/certified authority document sighted (log **document type only**; do not scan/retain NIC copies in ML storage).
   - [ ] Provide the Proxy with the full Sinhala/English PIS (`phase_v3_8_1_participant_information_sheet_si.md`) and observe the **>= 24-hour cooling-off period**.
   - [ ] Obtain granular opt-in initials (`C1`–`C10`) and signed Section 4B of `phase_v3_8_1_sinhala_consent_draft.md` in the presence of an independent witness when needed.
   - [ ] Record `authorized_by`, `consent_version`, `consent_scope`, and `expires_at_utc` in the offline Consent Registry (recording **pseudonym only** in research pipeline records).

## B.2 Mandatory Ongoing Participant Assent (Before & During EVERY Session)
**Proxy consent alone is NEVER sufficient to record an older adult.** Affirmative, unpressured **Participant Verbal Assent** is mandatory before **every single recording session**:

1. **Pre-Session Sinhala Assent Script:**
   > *"ආයුබෝවන් [ගෞරවනීය ආමන්ත්‍රණය]. අපි අද විනාඩි කිහිපයක් සාමාන්‍ය කතාබහක් කරලා ඔබේ කටහඬ පටිගත කරන්න කැමතියි. මෙය වෛද්‍ය පරීක්ෂණයක් නෙවෙයි. ඔබට දැන් සනීපෙන්, පහසුවෙන් කතා කරන්න කැමතිද? ඔබට අකමැති නම් හෝ මහන්සි නම් අපි නොකර ඉමු."*  
   > *(English equivalent: "Hello [respectful greeting]. Today we would like to chat briefly and record your voice. This is not a medical test. Do you feel well and happy to talk now? If you prefer not to or feel tired, we will simply skip it.")*
2. **Session-Level Verification Gate (`verbal_assent_verified = True`):**
   - Log `session_id`, `participant_pseudonym`, `verbal_assent_verified`, `assent_timestamp_utc`, and `assent_recorder_role` before capturing any audio.
   - Any session lacking affirmative `verbal_assent_verified == True` **must be rejected automatically** by the V3.8.1 research ingestion validator.

## B.3 Absolute Dissent & Distress-Stop Rule (Dissent ALWAYS Overrides Proxy Consent)
Recording must stop **immediately and unconditionally** if the participant displays **any** verbal or non-verbal indicator of dissent or distress — **even when signed LAR/Proxy consent is active**:

- **Verbal Dissent:** *"බැහැ"* ("No"), *"ඇති"* ("Enough"), *"මහන්සියි"* ("Tired"), *"මට කතා කරන්න ඕන නැහැ"* ("I don't want to talk"), or requesting the researcher to leave.
- **Non-Verbal Dissent / Distress:** Turning face/body away from microphone, pushing mic away, sustained silence with tense posture, frowning/agitation, tearfulness, or breathlessness.
- **Mandatory Researcher Action on Dissent:**
  1. Immediately stop recording and remove microphone from sight.
  2. Reassure the participant warmly in Sinhala that stopping is completely fine.
  3. Ask gently (if comfortable) whether the current clip should be deleted immediately; if **any doubt exists, delete immediately**.
  4. Log `verbal_assent_verified = False` (`DISSENT_STOP`); if dissent recurs on two consecutive visits, permanently withdraw the participant from the study without pressure and notify the Proxy/LAR.

---

## B.4 Institutional Review Sign-Off Placeholders (Do Not Fabricate)

- **Geriatric Advisor Review & Approval:** `[PENDING — NAME, CREDENTIALS, SIGNATURE, DATE]`
- **ERC / IRB Determination on Proxy Enrollment:** `[ ] APPROVED WITH PROXY + ASSENT`  `[ ] INDEPENDENT CONSENT ONLY (PROXY EXCLUDED)`  `[ ] REVISIONS REQUIRED`
- **ERC Reference & Date:** `[NOT YET ISSUED]`
