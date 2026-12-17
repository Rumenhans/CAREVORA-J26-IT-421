# CAREVORA — Phase V2 Ethics-Approved Sinhala & English Elderly Voice Validation Protocol

> **Research Integrity Notice**: Zero real elderly voice data exist in CAREVORA today (`n = 0` consented elderly participants). **No elderly emotion recognition accuracy is claimed or fabricated.** This document defines the complete Institutional Review Board / Ethics Review Committee (IRB/ERC) study protocol required before any future elderly vocal pilot or publication claim.

---

## 1. Study Objective & Scope

Evaluate whether isolated Phase V2 voice pipeline improvements (noise-adaptive VAD/SNR gating, connected-speech laughter guard, anti-aliased 16 kHz capture, and prosodic / self-supervised speech models) accurately and safely recognize observable vocal affect expressions among consenting older adults ($\ge 60$ years) speaking **Sinhala**, **English**, and **code-mixed Sinhala–English ("Singlish")** in realistic care-home environments—without misclassifying benign presbyphonia, vocal tremor, dysarthria, or soft speech.

---

## 2. Ethics, Consent & Privacy Governance

1. **Mandatory Pre-Collection Approvals**:
   - Written clearance from a recognized **Ethics Review Committee (ERC) / Institutional Review Board (IRB)** and residential care-home administration before recording a single participant.
   - **Capacity-Aware Informed Consent**:
     - Plain-language **Sinhala** and **English** consent forms (large-print 16 pt+, read aloud if visual/literacy support is needed).
     - Explicit separate opt-in checkboxes for: (a) voice recording for acoustic analysis, (b) blinded external research annotation, and (c) optional anonymized feature retention (default **RAM-only feature extraction + audio purge** when raw archival consent is declined).
     - For residents with cognitive impairment who cannot give independent consent: dual caregiver/legal-guardian written proxy consent **plus** documented ongoing verbal assent prior to every session.
2. **Pseudonymization & Identity Isolation**:
   - Assign strictly non-identifying research IDs (`ELV_P001`, `ELV_P002`, ...) generated outside the mobile/web UI.
   - Store the participant-to-ID key in an encrypted, access-controlled institutional vault **physically and logically separated** from `.wav` files, annotation tables, and care-home EHR logs.
3. **Consent Withdrawal & Data Deletion**:
   - Participants or legally authorized representatives may withdraw at any time without affecting care; withdrawal deletes raw audio, derived embeddings, and unprocessed annotations within 48 hours (`verified via deletion audit log`).

---

## 3. Target Cohort, Inclusion & Stratified Sampling

- **Target Recruitment (Minimum Power Target)**: $N \ge 30$ older-adult participants ($\ge 60$ years; stratified `60–74` vs `75+`, balanced sex, hearing/denture status recorded) + $N \ge 15$ healthy adult Sinhala controls (`25–55` years) to isolate age-specific acoustic shift from language/dialect shift.
- **Languages & Dialect Coverage**: Western, Central, and Southern spoken Sinhala colloquial variants, Sri Lankan English, and natural code-mixed Sinhala–English utterances.
- **Channel & Environment Recording Matrix**:
  - Paired near-field reference microphone (`0.25 m`, `48 kHz` uncompressed 24-bit WAV) **synchronized** with realistic care-home tablet/laptop microphone (`0.75–1.5 m` browser `AudioWorklet` anti-aliased `16 kHz` WAV) across quiet rooms and natural common-area background noise (`SNR` measured per clip in dB).
- **Non-Identifiable Metadata Logged per Participant (Zero PII)**:
  - Age bracket (`60–69`, `70–79`, `80+`), sex, primary spoken language/dialect, self/staff-reported vocal tremor/dysarthria/denture/hearing-aid flags (strictly de-identified covariates), microphone distance tier, and ambient room SNR band.

---

## 4. Recording Tasks & Elicitation Design

To avoid unnatural theatrical acting while capturing authentic affect variability safely:
1. **Neutral Baseline Reading / Daily Routine Check-In** (`NEU`): Standardized daily wellness prompt ("අද ඔබට කොහොමද දැනෙන්නේ? උදේ කෑම කාලා ඉවරද?" / "How are you feeling today?").
2. **Natural Autobiographical Recall** (semi-structured prompts vetted by elder-care psychologist for mild happy memories `HAP`, mild loneliness/sadness reflection `SAD`, mild worry/concern `FEA`, or frustration recall `ANG` — with immediate distress-stop protocol if participant shows discomfort).
3. **Controlled Cough / Laughter / Filler Checks**: Brief genuine conversational chuckles vs. rapid connected syllables to validate laughter-override false-positive rate (`target <= 2%` false bypass).

---

## 5. Independent Blinded Double Annotation Protocol

1. **Strict Separation of Construct Labels**:
   - **Vocal Affect Labels (`Visible / Audible Expression`)**: Annotated by **two independent bilingual Sinhala–English trained raters** listening **blinded** to participant ID, date, session outcome, model outputs, and clinical scores.
     - Allowed choices: `ANG`, `FEA`, `HAP`, `NEU`, `SAD`, plus mandatory **`AMBIGUOUS / MIXED`** and **`UNUSABLE / BACKGROUND_ONLY`** options (never force-labeling unclear clips!).
     - Clips failing dual-rater consensus (`Cohen's kappa` / `Krippendorff's alpha` reported separately per emotion and language) are analyzed both in consensus-only and full-ambiguity sensitivity strata.
   - **Standardized Wellness & Loneliness Measures (`Clinical Context`)**: Collected independently by trained care staff / researchers using validated **`UCLA-3`** loneliness scale and **`GDS-15`** geriatric depression screen (strictly **separate** from acoustic affect ground truth; never equate momentary vocal tone with psychiatric diagnosis).

---

## 6. Statistical Evaluation & Quarantine Rules

1. **Strict Speaker-Disjoint Partitions (`Zero Participant Overlap`)**:
   - Split strictly by **participant ID** (`~50%` external development/calibration vs `~50%` **strictly locked untouched participant holdout**, $\ge 15$ completely unseen elderly speakers).
   - Never mix repeated utterances or age-shifted augmentations of test participants into training or threshold tuning.
2. **Required Evaluation Metrics & Stratified Reporting**:
   - Report **both** `Accepted-Only` and `All-Submitted` scores (`Accuracy`, `UAR`, `Macro-F1`, `Weighted-F1`, per-class `Precision/Recall/F1`, `Confusion Matrix`, `10-bin ECE`, `Multi-class Brier`, `Rejection Rate`, and `Latency`).
   - Stratify metrics across: **Age (`60–74` vs `75+`)**, **Language (`Sinhala` vs `English` vs `Code-Mixed`)**, **Speech Volume (`RMS / SNR bands`)**, **Mic Distance (`0.25 m` vs `1.0+ m`)**, and **Presbyphonia/Tremor covariate presence**.
   - Compute **participant-level metrics** (`per-participant mean ± SD`, **participant-clustered 95% bootstrap confidence intervals**, and **paired participant-level McNemar / permutation tests** accounting for intra-participant clip correlation).
3. **Go / No-Go Criteria Before Controlled Live Pilot**:
   - Speech rejection rate on valid clear & quiet elderly speech `<= 10%` (`vs 89.8%` V1 baseline on quiet speech).
   - False laughter override rate on connected elderly speech `<= 2%`.
   - Unseen elderly speaker `UAR >= 70%` and `SAD` recall `>= 60%` across Sinhala & English with `ECE <= 0.10` and documented inter-rater $\kappa \ge 0.65$.
