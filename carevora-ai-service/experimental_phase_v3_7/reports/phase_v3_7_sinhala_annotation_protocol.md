# CAREVORA — Phase V3.7: Sinhala Emotion & Hesitation Annotation Protocol

**Document Status:** `RESEARCH DESIGN DRAFT — REQUIRES ERC/IRB APPROVAL (NOT_VERIFIED) BEFORE PARTICIPANT USE`  
**Target Population:** Consented Sinhala-speaking older adults ($\ge 60$ years)  
**Core Affect Taxonomy:** `ANG` (Angry), `SAD` (Sad), `HAP` (Happy), `FEA` (Fear), `NEU` (Calm/Neutral) + Mandatory `MIXED` and `UNCERTAIN` options

---

## 1. Epistemic Foundation: Three Distinct Constructs

A core methodological requirement of V3.7 is **never conflating audible voice cues with internal emotional or clinical state**. Every annotated utterance must strictly separate three independent layers:

| Layer | Construct Name | Data Source | What It Measures | What It Must NEVER Be Claimed As |
| :--- | :--- | :--- | :--- | :--- |
| **Layer 1** | **Expressed Vocal Emotion** *(Primary ML Target)* | Blinded audio-only native Sinhala raters (`Rater_A`, `Rater_B`, adjudicator `Rater_C`) | Audible acoustic/prosodic expression present in the speech clip (pitch contour, vocal energy, cadence, voice quality). | Not proof of the speaker's true internal feelings or psychiatric state. |
| **Layer 2** | **Speaker-Reported Emotional State** *(Optional Self-Report Anchor)* | Immediate brief participant verbal check-in in Sinhala (e.g., *"දැන් ඔබට කොහොමද දැනෙන්නේ?"*) collected strictly after recording, never shown to audio raters | What the older adult consciously reports feeling at that moment (may differ from vocal tone due to politeness norms, stoicism, or presbyphonia). | Not a clinical diagnosis (`GDS-15` / `UCLA-3` remain completely separate instruments). |
| **Layer 3** | **Observer Interpretation** *(Contextual Caregiver / Rater Note)* | Optional free-text or contextual rater/caregiver observation (e.g., *"sounds quiet due to vocal fatigue rather than sadness"*) | Subjective human interpretation incorporating situational/cultural framing; explicitly prone to observer bias and ageist stereotyping. | Never merged into acoustic ground-truth labels without blinded multi-rater agreement. |

> **Hard Scientific Rule:** Recorded or acted speech cannot reliably establish a person's true internal emotional or clinical state. Models trained on Layer 1 (`Expressed Vocal Emotion`) may only be described as estimating **observable vocal expression cues**, never diagnosing depression, anxiety, loneliness, or dementia.

---

## 2. Five-Class Vocal Expression Definitions + Mandatory Uncertainty Options

Raters listen via calibrated headphones at **unmodified original playback level** (with fixed hardware volume calibration — no clip-by-clip auto-gain manipulation that masks quietness) and assign exactly one tag per utterance:

| Code | Label (EN / SI) | Observable Sinhala Elderly Vocal Cues (Layer 1) | Key Elderly Confounders to Guard Against |
| :--- | :--- | :--- | :--- |
| **`ANG`** | **Angry** *(තරහ / කෝපය / කලකිරුණු තද හඬ)* | Elevated vocal tension/effort, abrupt syllable attacks, harsh/pressed phonation, sharp emphatic stress, irritated cadence. | Loud speech used by residents with hearing impairment (**do not label loud-but-neutral speech as `ANG`**). |
| **`SAD`** | **Sad** *(දුක / ශෝකී ස්වරය)* | Downward pitch declination, subdued trailing phrase energy, heavy sighs, slowed tempo with tearful/weary timbre. | Habitual age-related soft/breathy voice (**presbyphonia**); compare against the speaker's baseline neutral demeanor when permitted only in baseline-calibration training, NOT via chart peeking. |
| **`HAP`** | **Happy** *(සතුට / ප්‍රබෝධමත් ස්වරය)* | Warm upward melodic inflection, relaxed bright timbre, genuine laughter/chuckle bursts, lively prosodic variation. | Polite social smiling/courtesy greetings in Sri Lankan culture (*"හොඳින් ඉන්නවා"*) delivered in flat neutral tone -> label `NEU` or `UNCERTAIN` if vocal warmth is absent. |
| **`FEA`** | **Fear** *(බිය / කලබල / තැතිගත් ස්වරය)* | Audible vocal trembling/quaver coupled with hurried/broken phrasing, breathless tension, startled or worried pitch excursions. | Benign essential vocal tremor (age-related neurological pitch wobble in calm speech) -> **do not force `FEA`** if phrasing and breathing are relaxed; use `NEU` or `UNCERTAIN`. |
| **`NEU`** | **Calm / Neutral** *(සන්සුන් / සාමාන්‍ය ස්වරය)* | Steady habitual speaking prosody, balanced cadence, matter-of-fact conversational delivery without strong positive or negative arousal. | Flat affect vs quiet sadness; if genuinely indistinguishable, select `UNCERTAIN`. |
| **`MIXED`** | **Mixed Expression** *(මිශ්‍ර හැඟීම්)* | Simultaneous incompatible vocal cues (e.g., bitter chuckle, angry distress, anxious laughter). | Excluded from hard single-label training; retained for ambiguity & multi-label sensitivity reporting. |
| **`UNCERTAIN`** | **Uncertain / Ambiguous** *(අවිනිශ්චිත / පැහැදිලි නැත)* | **Mandatory non-forced option:** weak/ambiguous affect, heavy presbyphonia indistinguishable from emotion, speech < 1.0 s, or masking background noise. | **Never penalize raters for using `UNCERTAIN`.** High `UNCERTAIN` rates are valuable empirical signal, not annotation failure. |

---

## 3. Rater Qualification, Blinding & Adjudication Workflow

1. **Rater Qualifications:** Minimum **two independent native Sinhala raters** (`Rater_A`, `Rater_B`) per clip, plus a third senior adjudicator (`Rater_C`), all fluent in colloquial Sri Lankan Sinhala (including regional Western, Central, and Southern variants) and trained on a 30-clip calibration set (covering presbyphonia, hearing-aid loudness, and polite cultural understatement) prior to annotating study data.
2. **Strict Blinding:**
   - Raters see ONLY `clip_id` (pseudonymous) and original audio.
   - Raters are **blinded** to: participant identity, care-home site, session date, Layer 2 speaker self-report, Layer 3 caregiver notes, `GDS-15` / `UCLA-3` clinical scores, all ML model outputs, and the other rater's labels.
   - Clips are presented in randomized speaker-interleaved order to prevent carry-over bias across consecutive utterances from the same resident.
3. **Agreement & Consensus Rules:**
   - Report **Cohen's $\kappa$** (pairwise `Rater_A` vs `Rater_B`) and **Krippendorff's $\alpha$** (nominal across all 7 tags AND across the 5 core classes) **overall, per emotion class, and per age band (`60–74`, `75–84`, `85+`)**.
   - **Benchmark Inclusion Gate:** Require overall pairwise $\kappa \ge 0.65$ before locking the evaluation benchmark. If $\kappa < 0.65$, retrain raters on explicit boundary guidelines and document ambiguity transparently rather than forcing consensus.
   - **Disagreement Resolution:**
     - If `Rater_A == Rater_B` $\in \{\text{ANG, FEA, HAP, NEU, SAD}\}$ -> direct 5C consensus label.
     - If `Rater_A != Rater_B` -> route blindly to `Rater_C`. Assign a hard 5C consensus label ONLY if 2 of 3 raters agree on a single core class AND `Rater_C` does not assign `UNCERTAIN`/`MIXED`. Otherwise, permanently tag as **`AMBIGUOUS`** (counted in `human_uncertainty_rate`, never forced into 5C training/test!).

---

## 4. Separate Track: Sinhala Confusion / Hesitation Annotation Schema (Future Approved Study Only)

Strictly separated from the 5-class vocal emotion protocol and **never derived from RAVDESS `07 Disgust`**:

| Code | Hesitation / Communicative Uncertainty Tier | Observable Speech Indicators (Audio + Local Sinhala Transcript) |
| :--- | :--- | :--- |
| **`H0`** | **Fluent / Clear Delivery** | Continuous phrasing, normal inter-word pauses, clear semantic flow. |
| **`H1`** | **Mild Hesitation / Clarification-Seeking** | Brief word-search pauses (`>= 0.8 s`), Sinhala hesitation fillers (*"අර..."*, *"මොකක්ද..."*, *"ඒ කියන්නේ..."*), or mild questioning intonation without distress. |
| **`H2`** | **Marked Communicative Uncertainty / Disfluency** | Repeated self-repairs, fragmented broken clauses, prolonged pauses, or explicit verbal uncertainty (*"මට තේරෙන්නේ නෑ"*, *"මතක නෑ"*). |
| **`H_UNC`** | **Uncertain / Unratable** | Audio too short, noisy, or habitual slow articulation indistinguishable from hesitation. |

- **Clinical Non-Diagnostic Rule:** Annotators rate **observable communicative hesitation only**, never cognitive decline, delirium, or dementia.
