# CAREVORA — Phase V2 Dataset Integrity & Exposure Report (Workstream 2)

> **Artifact Generated**: [voice_locked_protocol_v2.json](file:///c:/Users/HP/Downloads/CAREVORA-J26-IT-421-main%20(1)/CAREVORA-J26-IT-421-main/carevora-ai-service/evaluation_datasets/voice_locked_protocol_v2.json) via [dataset_protocol.py](file:///c:/Users/HP/Downloads/CAREVORA-J26-IT-421-main%20(1)/CAREVORA-J26-IT-421-main/carevora-ai-service/experimental_voice_pipeline/dataset_protocol.py).

---

## 1. Corpus Exposure & Provenance Re-Audit

| Dataset / Corpus | Provenance Classification | Total Clips | Unique Human Speakers | V1 Exposure Status | Phase V2 Protocol Role |
| :--- | :--- | :---: | :---: | :--- | :--- |
| **`data/vocal/` (30-PCA)** | **Synthetic Gaussian PCA** | `36,000` vectors (`0` WAVs) | `0` real speakers | Used to train Model 1 (`carevora_vocal_model.joblib`) | **EXCLUDED**: zero raw audio waveforms |
| **`data/sinhala_emotional/` (`jithara`)** | **Single-Speaker Corpus (`SIN_01`)** | `499` WAVs | **`1`** | Random clip split (`80/20`) shared `SIN_01` across train & test during Model 3 dev | **EXCLUDED FROM CROSS-SPEAKER EVAL**: `100%` speaker overlap (`SIN_01`); V1 `100.0%` score invalid as speaker generalization |
| **`data/sinhala_multispeaker/`** | **100% Synthetic Microsoft Edge Neural TTS + DSP** | `540` WAVs | **`0` real humans** (`2` TTS voices: Sameera & Thilini) | Both TTS voices appeared in Model 3 train & test (`s00–s13` vs `s14–s19`) | **SEPARATED AS SYNTHETIC TTS ONLY**: must never be presented as real Sinhala human speaker generalization |
| **`data/ravdess/` (`Actors 01–20`)** | Real Human Acted Speech (English) | `1,040` (6C) / `880` (5C) | `20` (10M, 10F) | **Model 2 & Model 3 training / 5-fold CV** | Split cleanly into **`V2_Train` (`01–16`)** and **`V2_Dev` (`17–20`)** for new isolated V2 models; plus 5-fold speaker-disjoint `GroupKFold` (`01–20`) |
| **`data/ravdess/` (`Actors 21–24`)** | Real Human Acted Speech (English) | `208` (6C) / `176` (5C) | `4` (2M, 2F) | **HISTORICALLY DEVELOPMENT-EXPOSED** (reported repeatedly during V1 Model 2 & Model 3 selection) | **`v2_quarantined_eval`**: never tuned on in Phase V2, but permanently flagged as **historically V1-exposed** |
| **HuggingFace Cached CREMA-D Sample** | Real Human Acted Speech (English) | `10` WAVs (`8` in 5C) | **`2`** (`CREMA_1077`, `CREMA_1078`) | **UNEXPOSED** external speakers | **Underpowered Exploratory Sanity Check Only** (`n = 8` clips across `2` speakers; no statistical power) |
| **Elderly Sinhala / English Speech** | Real Older-Adult Care Speech | **`0`** | **`0`** | None | Defined in [phase_v2_elderly_validation_protocol.md](file:///c:/Users/HP/Downloads/CAREVORA-J26-IT-421-main%20(1)/CAREVORA-J26-IT-421-main/phase_v2_elderly_validation_protocol.md) |

---

## 2. Clean Phase V2 Speaker-Disjoint Partition Specification

To prevent Phase V2 feature selection, classifier hyperparameters, or fusion weights from leaking into `Actors 21–24`, all new experimental Phase V2 models (`Exp 1, Exp 2, Exp 4, Exp 5`) follow a strict zero-overlap speaker split (`verified assertion len(S_tr & S_dev) == 0`, `len(S_tr & S_eval) == 0`, `len(S_dev & S_eval) == 0`):

| Partition | Actors | Speakers (M/F) | 5C Clips | 6C Clips | Class Balance (`ANG / FEA / HAP / NEU / SAD`) | Permissible Usage |
| :--- | :---: | :---: | :---: | :---: | :---: | :--- |
| **`v2_train`** | `RAV_01 .. RAV_16` | `16` (`8M / 8F`) | `704` | `832` | `128 / 128 / 128 / 192 / 128` | Clean real-human training ONLY (no synthetic TTS or single-speaker leaks mixed in) |
| **`v2_dev`** | `RAV_17 .. RAV_20` | `4` (`2M / 2F`) | `176` | `208` | `32 / 32 / 32 / 48 / 32` | Hyperparameter, PCA dim, and probability fusion calibration ONLY |
| **`v2_quarantined_eval`** | `RAV_21 .. RAV_24` | `4` (`2M / 2F`) | `176` | `208` | `32 / 32 / 32 / 48 / 32` | Single-pass quarantined comparison (`V1 development-exposed` disclosure required) |
| **5-Fold `GroupKFold`** | `RAV_01 .. RAV_20` | `20` (`10M / 10F`) | `880` | — | 4 unseen speakers held out per fold (`100%` speaker-disjoint OOF) | Speaker-level variance & 95% cluster bootstrap CI estimation across `20` speakers |

---

## 3. Critical Epistemic Disclosure

Because **all 24 actors in RAVDESS** were touched during Phase V1 (training on `01–20`, test inspection on `21–24`), **zero truly unexposed, statistically powered real multi-speaker test sets exist locally inside the repository**. The local cached CREMA-D sample (`n = 8` 5-class clips, `2` speakers) provides an unexposed sanity check only. Unbiased final evaluation requires downloading and locking untouched external speakers (e.g., full CREMA-D `91` speakers + IRB-approved Sinhala elderly recordings).
