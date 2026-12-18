# CAREVORA — Phase V3.7: Sinhala Voice Recognition Research Redesign

**Phase Status:** `ISOLATED RESEARCH REDESIGN & EVALUATION FRAMEWORK ONLY`  
**Production Deployment:** `PROHIBITED` (`DEFAULT_VOICE_PIPELINE = "legacy"`, `pilot_enabled = false`, `16/16` protected hashes preserved)  
**Ethics Approval Readiness:** **`NOT_VERIFIED`** *(only draft ERC/IRB submission templates exist on disk; zero signed approval certificates)*  
**Genuine Sinhala Elderly Voice Recordings Available:** **`0` (`INSUFFICIENT_DATA`)**

---

## 1. Established Scientific Baseline from Phase V3.6.1 Audit

All architectural decisions in Phase V3.7 are anchored directly on the empirical findings of the Phase V3.6.1 audit (`experimental_phase_v3_6_1/reports/`):

1. **Original audio outperformed modified audio on M3 (`n = 40` controlled paired ablation):**
   - Untouched M3 original audio (`Arm A`): **77.50% (31/40)**, Macro-F1 `78.14%`, UAR `77.50%`.
   - Unconditional fixed-target gain matching (`Arm B`, `target_active_rms = 0.038`): dropped accuracy to **65.00% (26/40)** (`-12.50 pp`) by collapsing natural inter-class loudness separation (`ANG` median RMS `0.05091` vs `NEU` `0.00643` and `SAD` `0.00898` in training) and shifting `raw_act_rms_log10_v33` by `+0.916 z`.
   - Causal 65 Hz Butterworth high-pass filtering (`Arm C`): dropped accuracy to **72.50% (29/40)** (`-5.00 pp`) via phase-dispersion crest (`0.193 z`) and `f0_jitter` (`0.100 z`) distortion.
2. **Hand-crafted prosody overrides degraded `SAD` recall:** `voice_engine_v3_5_live.py` (`Arm E`) reduced `SAD` recall from `87.5%` to `50.0%` at `1.0x` (`70.00%` overall) and from `62.5%` (`Arm D`) to `25.0%` at `0.08x` (`55.00%` overall).
3. **5-Class Boundary & `DIS` Mismatch:** M3 is strictly a **5-class model** (`ANG, FEA, HAP, NEU, SAD`) and does not support `DIS`. In RAVDESS, code `07` represents acted **Disgust** (which M3 maps to `ANG` on `5/8` clips and `20/32` full Actors 21–24 `DIS` clips), **not** elderly **Confusion**.
4. **Epistemic Limits of Existing Data:** RAVDESS Actors 21–24 are **development-exposed** (`DEVELOPMENT_EXPOSED_IN_V1_SELECTION` + Phase V3.3 `GroupKFold-24` architecture selection) and cannot serve as a virgin locked test set. Genuine Sinhala elderly recordings on disk equal **`0`**. None of the V3.6.1 RAVDESS English results are evidence of Sinhala emotion recognition accuracy.

---

## 2. Core Research Redesign Pillars (V3.7)

| Pillar | Legacy / Flawed V3.5 Live Approach | Redesigned V3.7 Research Direction |
| :--- | :--- | :--- |
| **Target Taxonomy** | Mixed 6-class (`DIS` remapped to "Confused") | Strict **5-class acoustic taxonomy** (`ANG, FEA, HAP, NEU, SAD`) + mandatory **`UNCERTAIN` / `MIXED`** abstention labels. Confusion/hesitation separated into an independent research track. |
| **Audio Conditioning** | Unconditional per-clip fixed-RMS gain matching + causal 65 Hz HPF | **Original 16 kHz mono audio (DC-removed only)** locked as mandatory primary reference condition (`framework/audio_conditions.py`). Any future microphone-gain invariance must come from **training-time augmentation / speaker-level calibration**, never post-hoc fixed-RMS flattening. |
| **Rule Overrides** | Hand-crafted 6-class prosody overrides + heuristic DIS gate | **Zero hand-crafted emotion overrides.** All probability adjustments limited to validation-only statistical calibration (e.g., 1-parameter Temperature Scaling) + explicit low-confidence abstention. |
| **Language & Domain Fit** | English young-adult acted speech (`Wav2Vec2-SUPERB-ER` + RAVDESS) | Ethics-first genuine multi-speaker **Sinhala elderly** corpus collection (`NOT_VERIFIED` until ERC/IRB approval), benchmarked against multilingual/Sinhala speech SSL encoders (`XLS-R-300M`, `Whisper-Small`). |
| **Evaluation Governance** | Small ad-hoc tests on development-exposed Actors 21–24 | Participant-disjoint + session-disjoint `train / val / locked_test` with SHA-256 duplicate blocking, `LockedTestSeal`, speaker-clustered 95% CIs, and automatic **`INSUFFICIENT_DATA`** gate (`framework/dataset_validator.py`). |

---

## 3. Isolated Experimental Model Comparison Architecture

Implemented in `experimental_phase_v3_7/framework/model_registry.py` (all 6 adapters registered and audited without training or production linkage):

| Model Candidate | Role in V3.7 Comparison | License & Commercial Status | Local Cache Availability (Verified) | Sinhala Pretraining | Current Execution Status |
| :--- | :--- | :--- | :---: | :---: | :--- |
| **`M3_Baseline_6L_ONNX_5C`** | Zero-shot English baseline (`m3_w2v_6l_int8.onnx` + `m3_head_6l.joblib`) | `Apache-2.0` backbone / CAREVORA internal head (**Commercial OK**) | **Available locally** (`ready_for_baseline_eval: true`) | No (English LibriSpeech + IEMOCAP + RAVDESS) | Ready as read-only baseline on original audio |
| **`Lightweight_Acoustic_Prosodic_Baseline`** | Fast CPU prosodic baseline (`M1` 198-dim acoustic/spectral-tilt architecture) | `BSD-3-Clause` (`NumPy/SciPy/scikit-learn`) (**Commercial OK**) | **Available locally** (`ready_for_baseline_eval: true`) | Language-agnostic acoustic features | Ready as baseline; refit strictly on approved Sinhala `train` split only once sufficient data exist |
| **`Sinhala_SSL_XLS_R_300M`** | Primary Sinhala speech representation candidate (`facebook/wav2vec2-xls-r-300m`, 128 languages incl. Sinhala) | `Apache-2.0` (**Commercial & Academic OK**) | **`UNAVAILABLE_NOT_CACHED_LOCALLY`** | **Yes (Sinhala included in pretraining)** | Provisioning & linear/LoRA probe gated on ERC-approved Sinhala data |
| **`Sinhala_SSL_Whisper_Small_Encoder`** | Secondary multilingual encoder candidate (`openai/whisper-small` encoder) | `MIT` (**Commercial & Academic OK**) | **`UNAVAILABLE_NOT_CACHED_LOCALLY`** | **Yes (Multilingual incl. Sinhala)** | Provisioning & encoder-probe gated on ERC-approved Sinhala data |
| **`Sinhala_SSL_MMS_300M_AcademicOnly`** | Academic benchmark reference (`facebook/mms-300m`, 1,400+ languages incl. Sinhala) | **`CC-BY-NC-4.0` (`NON_COMMERCIAL_ACADEMIC_ONLY`)** | **`UNAVAILABLE_NOT_CACHED_LOCALLY`** | **Yes (Sinhala included)** | Academic research comparison **ONLY**; excluded from any commercial deployment path |
| **`Multimodal_Voice_Feature_Fusion`** | Acoustic SSL + Prosody + Sinhala ASR lexical/disfluency fusion | Requires `Apache-2.0` / `MIT` acoustic + ASR components | **`BLOCKED_INSUFFICIENT_SINHALA_DATA`** | Requires verified Sinhala ASR | **Deferred** — must demonstrate statistically significant speaker-clustered gain over acoustic-only models on sufficient independent Sinhala data before adoption |

### Why No New Model Was Trained in V3.7
Training or fine-tuning a Sinhala model today on local disk assets would require either `data/sinhala_emotional` (1 single speaker `SIN_01` — 100% speaker leakage) or `data/sinhala_multispeaker` (2 synthetic Edge Neural TTS voices — non-human). Both are explicitly quarantined by `framework/dataset_validator.py`. Until genuine ERC-approved multi-speaker Sinhala elderly data pass the sufficiency gate (`>= 20` independent speakers across disjoint splits), no new Sinhala model will be trained or claimed.

---

## 4. Separate Confusion / Hesitation Research Track (Non-Clinical)

Because RAVDESS `07` (`Disgust`) is acoustically and semantically incompatible with elderly **Confusion**, V3.7 permanently removes any `DIS -> Confused` mapping from the 5-class affect framework and defines a separate, independently consented research track:

1. **Construct Definition (Observable Communicative Hesitation / Disfluency — NOT Clinical Diagnosis):**
   - Targets **observable conversational markers of communicative uncertainty or cognitive hesitation** in spoken Sinhala (e.g., prolonged filled/unfilled word-finding pauses, self-repair repetitions, rising clarification intonation, explicit verbal uncertainty such as *"තේරෙන්නේ නෑ"* / *"මතක නෑ"*), **strictly distinct from clinical dementia, delirium, or cognitive impairment diagnosis**.
2. **Data & Ethics Prerequisites (`NOT_VERIFIED`):**
   - Requires separate ERC/IRB approval explicitly covering speech-disfluency/hesitation annotation and consent for Sinhala conversational transcripts.
   - Must collect naturally occurring question-answering / routine-recall conversations from consented older adults — never acted disgust or scripted anger.
3. **Annotation & Modeling Architecture (Future Phase, Only After Approved Data):**
   - Independent blinded double annotation using a **3-tier hesitation/uncertainty ordinal scale**: `0 = Fluent / Clear`, `1 = Mild Hesitation / Clarification-Seeking`, `2 = Marked Word-Finding / Utterance Uncertainty`, plus mandatory `UNCERTAIN / MASKED` option (rater target `Krippendorff's alpha >= 0.65`).
   - Feature set centered on **temporal-disfluency + pragmatic cues** (inter-word silence distribution, filled-pause rate, speech-rate variability, self-correction count via privacy-preserving local Sinhala ASR) rather than emotion-acted MFCCs.
   - Explicit clinical safety disclaimer: outputs may only surface non-diagnostic caregiver communication prompts (e.g., *"Consider repeating the question gently"*), never clinical confusion diagnoses.

---

## 5. Clear Distinction of Current Project State

| Category | Exact Verified Status |
| :--- | :--- |
| **Completed Implementation (V3.7)** | Isolated evaluation framework in `experimental_phase_v3_7/framework/` (`audio_conditions.py`, `dataset_validator.py`, `metrics_and_calibration.py`, `model_registry.py`), config, and `run_v3_7_framework_verification.py` (**6/6 verification tests passed**). All 5 V3.7 research deliverables written. |
| **Proposed Research Design (Not Yet Executed)** | Multi-speaker Sinhala elderly data collection, blinded double annotation, Sinhala SSL encoder fine-tuning (`XLS-R-300M` / `Whisper-Small`), optional multimodal fusion, and the separate non-clinical Confusion/Hesitation track. |
| **Missing Data** | **`0` genuine Sinhala elderly voice recordings** (`n = 0` speakers); full 91-speaker CREMA-D external English dataset not provisioned locally (`10` cached clips only); Sinhala SSL model checkpoints (`XLS-R-300M`, `Whisper-Small`, `MMS-300M`) not cached locally. |
| **Ethics Dependencies (`NOT_VERIFIED`)** | Zero signed ERC/IRB approval letters, zero care-home administrative site authorizations, and zero verified bilingual back-translated final consent forms exist on disk. All participant-facing collection is strictly **halted**. |
| **Unresolved Scientific Limitations** | M3 degrades to `35.0%` at `-21.94 dB` attenuated volume without gain-invariant training; zero cross-lingual Sinhala elderly generalization has been demonstrated; presbyphonia, dentures, hearing loss, and regional Sinhala dialects remain empirically untested; observable vocal tone cannot establish internal clinical or psychiatric state. |
