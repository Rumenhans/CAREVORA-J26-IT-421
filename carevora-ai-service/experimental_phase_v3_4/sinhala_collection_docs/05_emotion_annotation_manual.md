# [DRAFT] Sinhala Elderly Emotion Annotation Manual (Blinded Double Annotation)

> **DOCUMENT STATUS: DRAFT — REQUIRES IRB/ERC APPROVAL PRIOR TO USE.**

## 1. Core Annotation Principles
1. **Blinded Double Annotation:** Every utterance must be annotated independently by **at least two fluent native Sinhala raters** (`Rater_A`, `Rater_B`). Neither rater may see the other's label or any resident clinical chart, medical record, GDS-15 depression score, or UCLA-3 loneliness score.
2. **Observable Vocal Expression vs. Clinical State:** Annotate only what is **audibly expressed in vocal tone/prosody/word phrasing** during that segment—never infer psychiatric diagnoses or chronic mood states.
3. **Never Force a Label:** If vocal cues are faint, conflicted, masked by noise, or flatly conversational without clear affect, mark `UNCERTAIN` or `MIXED` rather than guessing among the 5 core categories.

## 2. Five-Class Audible Affect Definitions (+ Abstention Labels)
| Code | Label | Audible Elderly Vocal Indicators (Sinhala Context) |
| :--- | :--- | :--- |
| **`NEU`** | **Neutral / Calm** | Steady habitual conversational prosody, smooth respiratory cadence, calm matter-of-fact tone without distress or excitement. |
| **`HAP`** | **Happy** | Bright warm pitch inflection, upward melodic contours, relaxed laugh/chuckle, engaged expressive energy. |
| **`SAD`** | **Sad** | Subdued or drooping pitch declination, trailing utterance energy, heavier pauses/sighs, tremulous or tearful vocal quality (distinct from habitual soft presbyphonia!). |
| **`ANG`** | **Angry / Frustrated** | Sharp emphatic stress, elevated harsh vocal effort, terse syllable bursts, irritated or complaining tone. |
| **`FEA`** | **Fear / Anxious** | Audible vocal trembling/quaver, hurried/hesitant broken phrasing, worried upward inflection, breathless tension. |
| **`MIXED`** | **Mixed Affect** | Simultaneous conflicting cues (e.g., anxious chuckle or angry sadness); retained for ambiguity analysis, excluded from single-label hard-target forcing. |
| **`UNCERTAIN`** | **Insufficient / Ambiguous** | Evidence insufficient, heavy presbyphonia indistinguishable from affect, or masked by room noise. |

## 3. Inter-Rater Agreement & Disagreement Resolution
- Measure **Cohen's $\kappa$** (two raters) and **Fleiss' $\kappa$** (three+ raters) across the complete 7-tag set and 5 core labels before locking any test fold. Target `kappa >= 0.65` for benchmark inclusion.
- **Disagreement Workflow:** If `Rater_A != Rater_B`, pass blindly to a senior third Sinhala adjudicator (`Rater_C`). Only assign a single hard 5C consensus label if at least 2/3 agree AND `Rater_C` does not confirm `UNCERTAIN` / `MIXED`. Clips with persistent 3-way tie remain marked `AMBIGUOUS`.
