# [DRAFT] CAREVORA Sinhala Elderly Voice Dataset — Recording Protocol

> **DOCUMENT STATUS: DRAFT FOR INSTITUTIONAL IRB / ERC SUBMISSION ONLY.**  
> No recordings of real elderly participants may be initiated until formal written Ethics Review Committee (IRB/ERC) approval and site authorization are obtained.  
> Current local repository count: `real_sinhala_elderly_human_clips = 0`.

## 1. Study Objective
Collect a consented, speaker-independent, multi-speaker Sinhala elderly emotional voice corpus (`target initial cohort: n = 25–40 participants`) suitable for research validation and domain adaptation of CAREVORA's acoustic/affect pipelines.

*Note on Sample Size & Statistical Power:* An initial cohort of `25–40` speakers is a **feasibility and speaker-independent domain-adaptation sample**, NOT a standalone proof of clinical diagnostic validity. Final statistical sample-size targets and clinical reference validation (e.g., GDS-15 / UCLA-3 comparisons conducted strictly separately from audible emotion labels) must be approved with biostatistics & clinical geriatric supervision.

## 2. Eligibility & Recruitment Stratification
- **Inclusion Criteria:**
  - Native or fluent Sinhala-speaking adults aged **60 years and older** residing in participating care homes or geriatric community centers.
  - Stratified recruitment targets across age bands (`60–74`, `75–84`, `85+`), biological sex (balanced ~50% female / 50% male), and regional Sri Lankan Sinhala dialects.
  - Inclusion of age-related vocal traits (presbyphonia, breathy/soft volume, slower articulation, dentures/hearing-aid use — recorded strictly as non-PII acoustic covariates).
- **Exclusion Criteria:**
  - Unwillingness or inability to provide informed consent (including via Legal Authorized Representative / guardian proxy when applicable).
  - Acute respiratory distress or vocal strain making comfortable speech unsafe.

## 3. Recording Conditions & Prompts (Diversity Matrix)
Each participant contributes short, comfortable sessions (`<= 15 minutes` total including breaks, `~20–30 utterances` across sessions):
1. **Natural Conversational Speech:** Open-ended prompts in everyday conversational Sinhala (e.g., morning routine, favorite family memories, recent meals/weather, music preferences).
2. **Speaking Volume Variations:** Natural comfortable volume and naturally soft/quiet indoor speech (avoiding forced shouting).
3. **Speaking Speed Variations:** Natural pace and unhurried reflective speech.
4. **Microphone & Room Diversity (Parallel Dual-Channel or Paired Takes):**
   - **Near-field:** Caregiver tablet / laptop browser mic at `0.4–0.6 m`.
   - **Far-field:** Ambient tabletop / room distance at `1.5–2.0 m` in normal residential room acoustics (while logging ambient background dBA/SNR).
5. **Strict De-Identification During Speech:** Prompts must NEVER ask participants to state full names, NIC numbers, dates of birth, room numbers, or medical diagnoses on audio.

## 4. Technical Audio Specification
- **Format:** Uncompressed 16-bit PCM RIFF WAV (`16,000 Hz` or `48,000 Hz` native capture -> 63-tap Hamming FIR `16,000 Hz` downsampling), mono channel.
- **No Cloud Externalization:** All audio remains strictly on encrypted local institutional storage; no third-party cloud ASR/TTS uploads unless separately covered by approved Data Processing Agreements and IRB protocol.
