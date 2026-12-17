# CAREVORA Phase V3.4 — Workstream F: Cross-Language Feasibility Investigation Report

**Baseline Reality:** **`real_sinhala_elderly_human_clips = 0`**  
No genuine Sinhala elderly speech recordings exist locally; English-trained results cannot be treated as Sinhala emotion recognition accuracy.

---

## 1. Empirical Cross-Lingual Acoustic & Representation Shift (`n = 2,095` Audited Clips)

| Corpus | Provenance | `W2V-6L` Cosine to RAVDESS | Mean F0 (Hz) | F0 IQR (st) | Pause Ratio | Voiced Ratio | Spectral Tilt Slope | Shimmer (dB) |
| :--- | :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **`RAVDESS` (24 English Speakers, `n=1,056`)** | Acted Human English | `1.00000` | `209.5` | `4.494` | `0.577` | `0.438` | `-1.739` | `1.531` |
| **`SIN_01` (`n=499`, Single Sinhala Speaker)** | Human Sinhala (**1 speaker only**) | `0.97395` | `238.6` | `4.485` | `0.521` | `0.491` | `-2.403` | `1.251` |
| **`Edge-TTS` (`n=540`, 2 Synthetic Voices)** | **Synthetic Neural TTS** (NOT human) | `0.93227` | `162.5` | `1.521` | `0.318` | `0.692` | `-2.778` | `1.261` |

* **Key Observation:** Even though Layer-6 English Wav2Vec2 embeddings exhibit `0.974` mean centroid cosine similarity with `RAVDESS`, `SIN_01` shows markedly steeper negative spectral tilt (`-2.403` vs `-1.739`), lower shimmer (`1.251` vs `1.531 dB`), and higher pitch (`238.6 Hz`), contributing to **zero-shot failure (`18.04%` Acc / `0.1036` MF1 on `SIN_01`)**. Furthermore, `Edge-TTS` displays artificially compressed prosody (`f0_iqr_st = 1.521` vs natural human `4.49`) and unnatural low pause ratio (`0.318`), confirming TTS cannot proxy natural Sinhala elderly cadence.

---

## 2. Multilingual Pretrained Architecture & Adaptation Assessment

| Candidate Backbone | Language Coverage | Local Availability | Param / RAM Profile (CPU Estimate Band) | Transfer Feasibility for Sinhala Elderly SER |
| :--- | :--- | :---: | :--- | :--- |
| **`superb/wav2vec2-base-superb-er`** *(Current `M3`)* | English (`Librispeech 960h + IEMOCAP`) | Cached offline | ~95M params (`6L` = ~52M, `75.2 MB` INT8) | **Poor zero-shot cross-lingual (`18.04%`)**; acoustic Layers 1–6 only usable as weak frozen initializer requiring supervised Sinhala fine-tuning. |
| **`facebook/wav2vec2-xls-r-300m`** *(Recommended Research Candidate)* | **128 languages incl. Sinhala (`CommonVoice` / `BABEL`)** | **NOT cached offline** | ~300M params (~`1.2 GB` FP32 disk; heavier than `M3` unless layer-pruned + INT8/ONNX) | Strongest documented cross-lingual phonetic-prosodic representation for low-resource Sinhala adaptation once layer-pruned + LoRA/adapter-tuned. |
| **`M1` Prosodic 198-Dim Acoustic Ensemble** | Language-agnostic acoustic descriptors | Local (`1.98 MB`) | Pure NumPy/SciPy + sklearn (`206 MB` RSS, `39 ms`) | **High low-resource adaptability:** ~`200`-dim prosody/MFCC/shimmer features require far fewer Sinhala elderly labels (`n = 25–40` speakers) for speaker-independent `GroupKFold` adaptation than fine-tuning 300M neural weights. |

## 3. Recommended Phased Cross-Language Validation Plan
1. **Strict Guardrail:** Never deploy synthetic TTS-trained models (`carevora_vocal_sinhala_model.joblib` remains quarantined).
2. **Stage 1 (Low-Resource Baseline):** Once IRB-approved Sinhala elderly audio (`>= 25–40` independent speakers) is collected, establish speaker-independent `GroupKFold` baselines first with calibrated **`M1_V3_4_FusedFast` (`198`-dim acoustic features)** using speaker-normalized pitch/energy (`semitones`, `spectral tilt`, `shimmer`).
3. **Stage 2 (Multilingual Neural Adaptation):** Evaluate pruned/LoRA-adapted **`XLS-R`** (with `ONNX INT8` profiling) vs `M3 (English-initialized)`, reporting Sinhala elderly `GroupKFold` accuracy/MF1/ECE strictly separately from English `RAVDESS`/`CREMA-D`.
