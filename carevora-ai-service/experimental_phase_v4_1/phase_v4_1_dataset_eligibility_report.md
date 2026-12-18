# CAREVORA — Phase V4.1: Dataset Eligibility & Integrity Audit Report

**Audit Timestamp (UTC):** `2026-12-17T14:23:27Z`  
**Machine-Readable Manifest:** [phase_v4_1_dataset_eligibility_manifest.json](file:///c:/Users/HP/Downloads/CAREVORA-J26-IT-421-main%20(1)/CAREVORA-J26-IT-421-main/carevora-ai-service/experimental_phase_v4_1/manifests/phase_v4_1_dataset_eligibility_manifest.json)  
**Audit Script:** [run_v4_1_safety_and_dataset_audit.py](file:///c:/Users/HP/Downloads/CAREVORA-J26-IT-421-main%20(1)/CAREVORA-J26-IT-421-main/carevora-ai-service/experimental_phase_v4_1/scripts/run_v4_1_safety_and_dataset_audit.py)  

> ### **MANDATORY ELIGIBILITY DETERMINATION**
> **`INSUFFICIENT_DATA_FOR_SINHALA_EMOTION_ACCURACY_VALIDATION`**  
> Across all local disks, repositories, and Hugging Face caches audited in Phase V4.1, **zero (`0`) genuine multi-speaker labelled Sinhala elderly datasets** and **zero (`0`) genuine multi-speaker labelled Sinhala emotion datasets meeting the `>= 20` independent speaker sufficiency gate** are available.

---

## 1. Strict 5-Category Dataset Taxonomy & Provenance Audit

Every local and externally documented dataset was inspected for file integrity, SHA-256 exact duplication, coarse waveform perceptual near-duplication, speaker count, age distribution, recording environment, license, and emotion label availability.

| Cat. | Dataset ID | Local Status | Files | Unique Speakers | License | Language & Age | Sample Rate / Ch / Bits | Duration min / med / max (`s`) | Corrupt | Exact SHA-256 Dups (Cross-Spk) | Perceptual Near-Dups | Speaker-Independent Emotion Validation Eligibility |
| :---: | :--- | :---: | :---: | :---: | :--- | :--- | :---: | :---: | :---: | :---: | :---: | :--- |
| **A** | `local_sinhala_emotional_jithara` (`data/sinhala_emotional`) | Local | `499` | **`1`** (`SIN_01`) | `CC BY 4.0` | `si-LK`; single non-elderly speaker (age undocumented) | `16 kHz` / `1 ch` / `16-bit` | `4.011 / 4.757 / 5.845` | `0` | `0` (`0`) | `244` | **QUARANTINED** — `SINGLE_SPEAKER_ONLY` (`1 < 20` speakers); strictly excluded from speaker-independent evaluation. |
| **A** | `genuine_sinhala_elderly_care_home_corpus` | **None** | **`0`** | **`0`** | Pending ERC/IRB & consent (V3.8.1) | `si-LK`; elderly (`60–85+`) | N/A | N/A | N/A | N/A | N/A | **NOT AVAILABLE** — `INSUFFICIENT_DATA` (`0` clips, blocked pending institutional approvals `B1`–`B8`). |
| **B** | `OpenSLR_SLR52_Google_Sinhala_ASR` | Not cached | `0` local | `478` *(upstream)* | `CC BY-SA 4.0` | `si-LK`; adult crowd ASR | N/A | N/A | N/A | N/A | N/A | **UNLABELLED SPEECH ONLY** — No emotion labels; permitted strictly for unlabelled acoustic profiling or SSL pretraining, **never** auto-labelled as emotion ground truth. |
| **B** | `Mozilla_Common_Voice_si` | Not cached | `0` local | Variable *(upstream)* | `CC0 1.0` | `si-LK`; optional `60+` self-reported subset | N/A | N/A | N/A | N/A | N/A | **UNLABELLED SPEECH ONLY** — No emotion labels; unlabelled acoustic compatibility only. |
| **B** | `Google_FLEURS_si_lk` | Not cached | `0` local | Multi *(upstream)* | `CC-BY 4.0` | `si-LK`; adult ASR/TTS read speech | N/A | N/A | N/A | N/A | N/A | **UNLABELLED SPEECH ONLY** — No emotion labels. |
| **B** | `OpenSLR_SLR30_Google_Sinhala_TTS` | Not cached | `0` local | `4` *(upstream)* | `CC BY-SA 4.0` | `si-LK`; studio neutral TTS corpus | N/A | N/A | N/A | N/A | N/A | **UNLABELLED SPEECH ONLY** — Neutral studio speech reference only. |
| **C** | `local_sinhala_multispeaker_edge_tts` (`data/sinhala_multispeaker`) | Local | `540` | `8` *(synthetic/DSP tags)* | Internal Microsoft Edge-TTS + DSP artifact | `si-LK` *(synthetic)*; **0 real humans** | `16 kHz` / `1 ch` / `16-bit` | `2.496 / 3.408 / 4.608` | `0` | `0` (`0`) | `55` | **QUARANTINED** — `SYNTHETIC_TTS_QUARANTINED`; pitch IQR artificially flattened `> 60%` (`1.52 st` vs `4.48 st`), `0/540` quiet clips, never valid as human elderly speech. |
| **D** | `local_ravdess_speech_5c` (`data/ravdess/audio_speech`) | Local | `1,056` | `24` (`RAV_01..24`) | `CC BY-NC-SA 4.0` | `en-US`; 24 young adult actors (non-elderly) | `48 kHz` / `1,052` mono, `4` stereo / `16-bit` | `2.936 / 3.670 / 5.105` | `0` | `1` (**`0` cross-spk**) | `875` | **OFFLINE ENGLISH ENGINEERING BENCHMARK ONLY** — Development-exposed across V3.3–V3.5; valid strictly for leakage-controlled nested speaker-disjoint `GKF-24` architecture comparison, **NEVER** virgin external test or Sinhala validation. |
| **D** | `hf_partial_crema_d_cache` (`razahtet/crema-d-audio` HF cache) | Partial local cache | **`10`** | **`2`** (ages 20 & 21) | `ODbL v1.0 / DbCL v1.0` *(upstream)* | `en-US`; 2 young actors locally present (`89` actors / `7,432` clips missing) | `16 kHz` / `1 ch` / `16-bit` | `1.869 / 2.486 / 2.970` | `0` | `0` (`0`) | `0` | **QUARANTINED** — `INCOMPLETE_CACHE` (`10 / 7,442` clips -> `INSUFFICIENT_DATA`). |
| **E** | `ehzawad_sinhala_emotion_dataset` | README only (`0` WAVs) | `0` | Unknown | Research/Educational only (underlying copyright/consent unverified) | `si-LK`; speaker IDs, dialect, age unverified | N/A | N/A | N/A | N/A | N/A | **QUARANTINED** — `UNKNOWN_SPEAKER_IDS_AND_LICENSE_UNVERIFIED`. |
| **E** | `SASER_D_and_proprietary_university_corpora` | Not cached | `0` | Proprietary | Institutional DUA required | `si-LK`; no elderly care-home cohort verified | N/A | N/A | N/A | N/A | N/A | **UNAVAILABLE** — Proprietary / no elderly cohort. |
| **E** | `local_data_vocal_legacy_pca` (`data/vocal`) | Local (0 WAVs) | `0` | `0` | Internal synthetic Gaussian PCA norms | Non-audio synthetic norms | N/A | N/A | N/A | N/A | N/A | **QUARANTINED** — Zero audio waveforms. |

---

## 2. Class Distribution Audit of Local Audio Corpora

| Dataset | Category | `ANG` | `FEA` | `HAP` | `NEU` *(incl. calm)* | `SAD` | `DIS` *(Excluded)* | Total Audited |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| `data/ravdess/audio_speech` (5C) | **D** | `192` | `192` | `192` | `288` | `192` | `0` *(excluded)* | `1,056` |
| `data/sinhala_emotional` (1-Speaker) | **A** *(Quarantined)* | `100` | `100` | `99` | `100` | `100` | `0` | `499` |
| `data/sinhala_multispeaker` (Edge-TTS) | **C** *(Quarantined)* | `108` | `108` | `108` | `108` | `108` | `0` | `540` |
| `hf_partial_crema_d_cache` (Incomplete) | **D** *(Quarantined)* | `1` | `2` | `2` | `2` | `1` | `2` | `10` |

*Taxonomy Enforcement:* `DIS` (Disgust) and elderly clinical "Confusion" are strictly excluded from the 5-class CAREVORA V4.1 core emotion taxonomy (`ANG`, `FEA`, `HAP`, `NEU`, `SAD`).

---

## 3. Duplicate, Near-Duplicate & Cross-Speaker Leakage Findings

1. **Exact File Duplication (`SHA-256`):**
   - `data/sinhala_emotional` (`n = 499`): `0` exact duplicates.
   - `data/sinhala_multispeaker` (`n = 540`): `0` exact duplicates.
   - `hf_partial_crema_d_cache` (`n = 10`): `0` exact duplicates.
   - `data/ravdess/audio_speech` (`n = 1,056`): `1` exact SHA-256 duplicate pair detected **within the same actor** (`cross_speaker_exact_duplicates = 0`). Because nested GroupKFold splits strictly by `speaker_id`, zero exact duplicates ever cross train/validation/test speaker boundaries.
2. **Coarse Perceptual Near-Duplicates:**
   - High within-corpus near-duplicate envelope counts in `RAVDESS` (`875`) and `data/sinhala_emotional` (`244`) reflect fixed scripted studio sentences with standardized leading/trailing silence durations, **not** audio leakage across speakers.
   - For future multi-speaker Sinhala elderly datasets (V4.0/V4.1 protocol), both exact SHA-256 and perceptual near-duplicate hashes remain hard-checked across split boundaries alongside zero speaker and zero session overlap.
3. **Development-Exposure Disclosure:**
   - All 24 RAVDESS actors (including Actors 21–24) were previously examined in CAREVORA Phases V3.3–V3.9. Consequently, Phase V4.1 treats RAVDESS strictly as a **leakage-controlled offline English engineering benchmark** (with all scalers, PCA, OOD bounds, temperature $T$, and ensemble weights fit inside each training/inner-validation fold) and **never** claims virgin external test status.

---

## 4. Local Pretrained Model Cache Inspection

Inspecting `%USERPROFILE%\.cache\huggingface\hub` directly confirms:
- **Cached locally:** `models--superb--wav2vec2-base-superb-er` (already distilled/quantized into frozen V3.9 `m3_w2v_6l_int8_opt.onnx`) and `models--trpakov--vit-face-expression` (vision).
- **Not cached locally:** `facebook/wav2vec2-xls-r-300m` and `openai/whisper-small`. In compliance with Phase V4.1 resource discipline, no large pretrained multilingual checkpoints were downloaded without genuine multi-speaker labelled Sinhala training/validation data to justify adaptation.

---

## 5. Dataset Sufficiency Conclusion

Because **0 genuine multi-speaker labelled Sinhala elderly datasets** and **0 eligible multi-speaker labelled Sinhala emotion datasets** exist locally, Phase V4.1 formally records:

- **Status:** `INSUFFICIENT_DATA_FOR_SINHALA_EMOTION_ACCURACY_VALIDATION`
- **Permitted Use of Quarantined Local Sinhala Audio (`data/sinhala_emotional`, `data/sinhala_multispeaker`):** Acoustic feature shift profiling and out-of-domain (`OUT_OF_DOMAIN`) rejection safety verification **only** — never accuracy claims or supervised model validation.
