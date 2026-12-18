# CAREVORA — Phase V4.0: Independent External Sinhala & Cross-Corpus Dataset Review

**Review Rule:** Ordinary Sinhala ASR/TTS speech corpora are **strictly separated** from emotion-labeled corpora and are **never** treated as emotion ground truth. Previously development-exposed RAVDESS actors (`Actors 01–24`) are **never** classified as virgin test data. All dataset properties below reflect verified public documentation as of this audit; any unverified metadata field is explicitly marked **`UNVERIFIED`**.

---

## 1. Public Sinhala Speech Corpora (NOT Emotion-Labeled)

| Dataset | Language | License | Verified Speaker Count & Volume | Provenance | Emotion Labels? | Age Distribution (`60+` Elderly?) | Legitimate Research Use in CAREVORA V4.0+ |
| :--- | :---: | :---: | :--- | :--- | :---: | :--- | :--- |
| **OpenSLR SLR52** *(Large Sinhala ASR — Google)* | `si-LK` | `CC BY-SA 4.0` | **478 speakers**, ~224 hrs (~185,000 read utterances) | Crowdsourced Android recordings in Sri Lanka | **NO** | General adult crowd; elderly `60+` breakdown **UNVERIFIED** | Unlabelled Sinhala acoustic domain-shift baseline, SSL continued pretraining, or Sinhala ASR — **NEVER** emotion evaluation. |
| **OpenSLR SLR30** *(Sinhala Multi-Speaker TTS — Google)* | `si-LK` | `CC BY-SA 4.0` | **4 professional speakers** (~10,000 scripted sentences) | Studio read speech in Sri Lanka | **NO** | Professional adult voice actors (non-elderly) | Neutral studio Sinhala reference only; far too few speakers (`4`) for generalization. |
| **Google FLEURS (`si_lk`)** | `si-LK` | `CC-BY 4.0` | Multi-speaker read benchmark (~2–3k utterances across splits) | FLoRes-101 read benchmark via speech providers | **NO** | Age brackets not documented (`UNVERIFIED`) | Sinhala ASR / language-ID / unlabelled SSL evaluation only. |
| **Mozilla Common Voice (`si` — Sinhala)** | `si-LK` | `CC0 1.0` *(Public Domain)* | Crowdsourced variable (requires live release audit before use) | Crowdsourced online read speech | **NO** | Optional self-reported brackets include `sixties`, `seventies`, `eighties`, `nineties` (actual `60+` Sinhala count **UNVERIFIED**) | If `60+` Sinhala recordings exist in latest release, usable for **unlabelled** elderly acoustic/presbyphonia distribution analysis & SSL pretraining ONLY — **NEVER** emotion ground truth. |

---

## 2. Public & Academic Sinhala Emotion-Labeled Datasets

| Dataset | Language | License / Access | Speaker Count & Volume | Provenance | Emotion Labels | Age Distribution (`60+` Elderly?) | Speaker-Independent Elderly Evaluation Feasibility |
| :--- | :---: | :--- | :--- | :--- | :--- | :--- | :---: |
| **`jithara/sinhala-emotional-tts-dataset`** *(Local: `data/sinhala_emotional`)* | `si-LK` | `CC BY 4.0` | **`1` speaker** (`SIN_01`), `499` clips (16 kHz) | Single-speaker studio TTS/emotional read speech | 5 classes (`ANG, FEA, HAP, NEU, SAD`) | Single non-elderly speaker | **NOT FEASIBLE** (`1` speaker -> zero speaker-independent evaluation). |
| **`ehzawad/sinhala-emotion-dataset`** *(Hugging Face)* | `si-LK` | **Research / Educational Only** *(no locked permissive commercial license badge; underlying copyright/consent requires audit)* | ~`2,999` clips (~4.5 hrs, 22,050 Hz WAV, avg 5.4 s); **speaker count & speaker IDs UNVERIFIED** | Mixed conversational, news, and religious audio clips | Emotion-tagged *(exact class schema & IRR **UNVERIFIED**)* | Elderly `60+` breakdown **UNVERIFIED** | **UNVERIFIED / BLOCKED** until license, copyright/consent, exact speaker IDs (for zero-leakage speaker-disjoint splits), and label reliability are audited. |
| **`SASER-D` & University Sinhala SER Corpora** | `si-LK` | **Proprietary / Institutional** *(not publicly open-sourced; author DUA required)* | Localized university speaker panels (adult / child speakers) | Controlled / semi-controlled academic acting/elicitation | Typically 4 core classes (`HAP, SAD, ANG, NEU`; `FEA` often absent) | Non-elderly adult or child cohorts | **NOT FEASIBLE** without formal institutional Data Use Agreement; lacks `60+` care-home cohort and often lacks `FEA`. |
| **Local Synthetic Edge-TTS (`data/sinhala_multispeaker`)** | `si-LK` | Internal synthetic artifact | `0` real human speakers (`540` TTS + DSP clips) | Microsoft Edge-TTS + DSP pitch/mic shifts | Synthetic prompt tags | **0 real elderly humans** | **PROHIBITED** for validation (Section 2 proved `-60%` pitch-range flattening & `-5.96` pause-ratio distortion). |

---

## 3. Non-Sinhala Independent English Benchmark Reference (Cross-Corpus Only)

| Dataset | Language | License | Speakers & Volume | Emotion Labels | Age Distribution | Role in CAREVORA V4.0+ |
| :--- | :---: | :---: | :--- | :--- | :--- | :--- |
| **CREMA-D** *(NOT locally provisioned: `0` WAVs on disk)* | `en-US` | `ODbL v1.0 / DBCL` | **91 actors** (48M / 43F), **7,442 clips** | 6 classes (`ANG, DIS, FEA, HAP, NEU, SAD` -> drop `DIS` for 5C) | **20–74 years** (mean ~36; small older-adult subset up to 74) | Valid **virgin English external test set** (strictly superior to development-exposed RAVDESS Actors 21–24) to verify cross-corpus English generalization & quiet-speech augmentation — **NEVER** a substitute for Sinhala elderly validation. |

---

## 4. Core Dataset Audit Conclusion

**No publicly available, permissively licensed, multi-speaker, emotion-annotated Sinhala elderly (`60+`) speech dataset exists today.** Consequently:
1. Public Sinhala ASR corpora (`OpenSLR SLR52`, `Mozilla Common Voice si`, `FLEURS si_lk`) can support **unlabelled Sinhala acoustic adaptation / SSL pretraining only** — never emotion evaluation.
2. Independent cross-corpus English validation should provision **CREMA-D** (`91` unseen actors) rather than reusing development-exposed RAVDESS Actors 21–24.
3. Genuine **ERC/IRB-approved, site-authorized Sri Lankan Sinhala elderly voice collection** (governed by Phase V3.8 / V3.8.1) is the **only** scientifically valid path to evaluate or adapt CAREVORA for Sinhala elderly care homes.
