# CAREVORA — Phase V3.3 Dataset Integrity Audit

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

## 2. Speaker-Overlap & Leakage Verification

- **Outer Folds (`6` folds):** Verified `set(train_speakers) & set(test_speakers) == empty` across all 6 folds (`176` test clips / fold, `880` train clips / fold).
- **Inner Calibration Folds (`4` nested folds):** Verified `set(inner_train) & set(inner_val) == empty`; 1-parameter Temperature Scaling (`T`) was fit strictly on inner OOF predictions, never touching outer test folds.
- **Fixed Stress Evaluation (`Actors 21–24`):** Models loaded (`v3_3_fast_acoustic_5c.joblib`, `v3_3_int8_6l_pruned.joblib`) were fit exclusively on `Actors 01–16` and Temperature-Scaled exclusively on `Actors 17–20`.

## 3. Mandatory Ethical Requirements Before Real Elderly Collection

1. Institutional IRB / ERC review and formal written approval before any recording.
2. Documented participant (and legal-guardian where applicable) `VOCAL` informed consent with right-to-withdraw/erasure.
3. Pseudonymous participant IDs separating clinical charts from audio/embeddings (`>= 25–40` independent speakers stratified by age `60–74`, `75–84`, `85+`).
4. Blinded double annotation of audible vocal expression by fluent Sinhala raters (measuring Cohen's / Fleiss' kappa), kept distinct from GDS-15 / UCLA-3 clinical scores.
