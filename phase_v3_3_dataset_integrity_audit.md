# CAREVORA — Phase V3.3 Dataset Integrity Audit

> Root mirror of [carevora-ai-service/experimental_phase_v3_3_audit/phase_v3_3_dataset_integrity_audit.md](carevora-ai-service/experimental_phase_v3_3_audit/phase_v3_3_dataset_integrity_audit.md).

**Audit Status:** `VERIFIED` (Zero speaker leakage in GroupKFold-24; strict provenance separation preserved; `0` real Sinhala elderly recordings).

## 1. Audited Corpus Inventory & Epistemic Classification

| Dataset / Asset | Samples | Speakers / Voices | Genuine Human Speech? | Speaker-Disjoint `GroupKFold-24` Role | Audited Limitations |
| :--- | :---: | :---: | :---: | :--- | :--- |
| **`data/ravdess/audio_speech` (5C)** | **1,056** | **24** (`RAV_01`–`RAV_24`, 12M/12F) | Yes (Acted English, young adult) | **Primary Benchmark (`6` folds x `4` unseen speakers, `0` overlap)** | Young-adult North American English acted studio speech; Actors `21–24` had historical Phase V1 exposure in fixed-split baselines. |
| **`data/ravdess/audio_speech` (6C)** | **1,248** | **24** | Yes (Acted English) | Audited `DIS` mismatch only (`08 surprised` excluded) | Legacy `carevora_vocal_ravdess_model.joblib` predicts `9.09%` out-of-set `DIS` on 5C data. |
| **Local `CREMA-D` HF Cache** | `10` (`8` in 5C) | `2` (`1077`, `1078`) | Yes (Acted English) | Unexposed external sanity check ONLY | **Severely underpowered (`n=8`)**; cannot represent full 91-speaker CREMA-D (`7,442` clips). |
| **`data/sinhala_emotional` (`SIN_01`)** | `499` | **1 speaker** (`SIN_01`) | Yes (Young adult Sinhala) | Excluded from cross-speaker claims | `100%` single-speaker identity across historical random clip splits; `M3` English zero-shot reaches only `18.04%`. |
| **`data/sinhala_multispeaker`** | `540` | `2` TTS voices (`SameeraNeural`, `ThiliniNeural`) | **No (Synthetic Edge Neural TTS)** | Excluded from human claims | Synthetic prosody + DSP gain/tremor; NOT genuine human elderly speech (`M3` zero-shot `25.93%`). |
| **`data/vocal` (`30-PCA`)** | `36,000` | `0` | **No (Synthetic Gaussian PCA)** | Excluded | No raw waveforms. |
| **Real Sinhala Elderly Voice** | **0** | **0** | N/A | **Unavailable (`n = 0`)** | Zero Sinhala elderly clinical/generalization accuracy can be claimed today. |

## 2. Speaker-Overlap & Leakage Verification & Ethics Prerequisites

- Outer folds (`6` folds) and inner calibration folds (`4` nested folds) both passed strict `set(train) & set(test) == empty` assertions. Fixed stress models (`Actors 01–16` -> `17–20`) had zero overlap with `Actors 21–24`.
- Before any Sinhala elderly testing: obtain IRB/ERC approval, written informed consent (`VOCAL`), pseudonymized storage (`>= 25–40` independent speakers across `60–74`, `75–84`, `85+`), and blinded double annotation distinct from clinical diagnostic tools.
