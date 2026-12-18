# CAREVORA — Phase V5: Age-Adaptive, Uncertainty-Aware Hybrid Architecture Design

**Implementation Status:** **RESEARCH HYPOTHESIS — MODULAR CODE IMPLEMENTED & CONTRACT-TESTED (`is_trained = False`)**  
**Important Honesty Notice:** The architecture below is a formally specified, unit-tested research hypothesis. **None** of the neural fusion heads (`E2`–`E7`) have been trained on Sinhala elderly speech, and **none** of the three large pretrained speech encoders (`WavLM Base+`, `HuBERT Base`, `XLS-R 300M`) have been downloaded to this workstation.

---

## 1. System Architecture Diagram

```mermaid
flowchart TD
    IN["16 kHz Mono Reference Audio (DC-Offset Only; Zero Gain Matching / Zero 65 Hz HPF)"] --> GOV["V5ResearchGovernanceContext (ERC + Consent + Assent + Pseudonym Guard)"]
    GOV --> QC["Branch B Signal QC Gate (acoustic_feature_extractor_v5.py)"]
    QC -->|"corrupt / < 0.45 s"| INV["INVALID_AUDIO"]
    QC -->|"silence / white noise"| NOS["NO_SPEECH"]
    QC -->|"usable speech"| BA["Branch A: Frozen Pretrained Encoder (50 Hz)\nWavLM Base+ | HuBERT Base | XLS-R 300M\n(wavlm_encoder_v5.py)"]
    QC -->|"usable speech"| BB["Branch B: Acoustic & Presbyphonia Extractor\n- 84D Utterance Vector (MFCC, F0, Jitter, Shimmer,\n  HNR, Energy, Speech Rate, Pauses, Spectral, V4.1 SAD-NEU)\n- 50 Hz Temporal Sequence (T, 32)"]
    BA -->|"SSL seq (B, T, D_ssl)"| FUS["AgeAdaptiveHybridAttentionV5 (hybrid_fusion_model_v5.py)\n1. Age-Adaptive FiLM Modulation (84D + Optional Age Band)\n2. Frame-Level Cross-Modal Sigmoid Gate\n3. 2-Layer BiLSTM (96 hidden/dir)\n4. Masked Additive Attention Pooling"]
    BB -->|"50 Hz seq (B, T, 32) + 84D utt"| FUS
    FUS -->|"Penultimate Repr (128D)"| OOD["RepresentationMahalanobisOOD\n(Class-Conditional Mahalanobis + PCA Recon RMSE)"]
    FUS -->|"5-Class Logits"| CAL["Validation-Only Temperature Scaling T\n+ Confidence / Margin / Normalized Entropy Gate"]
    OOD --> DEC["ReliabilityDecisionV5 (uncertainty_and_ood_v5.py)"]
    CAL --> DEC
    DEC -->|"OOD exceeded"| OODO["OUT_OF_DOMAIN"]
    DEC -->|"low conf / low margin / high entropy"| UNCO["UNCERTAIN"]
    DEC -->|"in-domain & reliable"| OUT["5-Class Output:\nHAPPY | SAD | ANGRY | FEAR | CALM"]
```

---

## 2. Branch A — Pretrained Speech Encoder Candidates (`src/wavlm_encoder_v5.py`)

All three comparative encoders produce `50 Hz` frame representations (`320`-sample stride at `16 kHz`), enabling exact frame-for-frame temporal alignment with Branch B.

| Key | Hugging Face Repo ID | Hidden Dim | Layers | Approx. Params | Approx. Disk | Approx. FP32 RAM | Local Cache (`2026-12-17`) | Hardware Feasibility (`10C CPU, 4.8–5.1 GB Avail RAM, CUDA=False`) |
| :--- | :--- | :---: | :---: | :---: | :---: | :---: | :---: | :--- |
| `wavlm_base_plus` | `microsoft/wavlm-base-plus` | `768` | `12` | `94.7M` | `~380 MB` | `~1.4 GB` | **Not Cached** | Frozen CPU feasible; partial fine-tuning slow without GPU |
| `hubert_base` | `facebook/hubert-base-ls960` | `768` | `12` | `94.7M` | `~380 MB` | `~1.4 GB` | **Not Cached** | Frozen CPU feasible; partial fine-tuning slow without GPU |
| `xls_r_300m` | `facebook/wav2vec2-xls-r-300m` | `1024` | `24` | `317.4M` | `~1,270 MB` | `~4.2 GB` | **Not Cached** | **Tight / infeasible on 5 GB avail CPU RAM** — GPU or quantized inference strongly recommended |

### Strict Download & Freezing Controls
- `allow_remote_download = False` by default; requesting an uncached checkpoint raises `DownloadApprovalRequiredError` with live disk/RAM/CUDA diagnostics.
- **Frozen-First Policy (`freeze_encoder = True`):** Extracts learnable weighted sums over all `L + 1` transformer hidden layers (standard SUPERB protocol), training only the lightweight fusion head first.
- **Partial Fine-Tuning Gate (`unfreeze_top_n_layers > 0`):** Refused programmatically unless `min_dataset_speakers_for_finetune >= 30` and compute resources justify unfreezing top transformer layers.

---

## 3. Branch B — Age-Adaptive Acoustic & Prosodic Extractor (`src/acoustic_feature_extractor_v5.py`)

**Implementation Status:** **100% IMPLEMENTED, DETERMINISTIC & VERIFIED (`6.04 ms` median on 3.0 s audio; zero downloads).**

Preserves CAREVORA's V3.6.1/V3.9/V4.1 preprocessing invariants: `16 kHz` mono float64 reference, DC-offset removal ONLY, **zero test-time fixed-RMS gain matching**, **zero 65 Hz high-pass filtering**, preserving quiet elderly speech down to `peak_rms >= 0.0012` while rejecting dead silence, corrupt/`< 0.45 s` audio (`INVALID_AUDIO`), and broadband noise (`NO_SPEECH`).

| Feature Group | Utterance Dim (`84D` Total) | Elderly & Sinhala Modeling Rationale |
| :--- | :---: | :--- |
| **MFCC + Delta-MFCC** | `39` (`13` mean, `13` std, `13` $\Delta$ mean) | Spectral vocal-tract envelope & articulation dynamics |
| **Fundamental Frequency ($F_0$)** | `6` (mean, median, std, IQR st, range st, voiced frac.) | Intonation contour; `65–420 Hz` range covers older bass male & female voices |
| **Jitter & Shimmer** | `2` (`jitter_local`, `shimmer_local_db`) | Vocal-fold perturbation markers distinguishing age-related vocal tremor from acute `FEAR`/`SAD` |
| **Harmonic-to-Noise Ratio (`HNR`)** | `2` (`hnr_mean_db`, `hnr_std_db`) | Key clinical presbyphonia / breathiness index preventing elderly breathy voices from defaulting to `SAD` |
| **Energy & Intensity** | `5` (active RMS, RMS dB mean/std/dyn. range, crest factor) | True unmodified loudness dynamics (crucial for `ANGRY` vs. soft `SAD`/`CALM`) |
| **Speech Rate & Pause Duration** | `6` (syllable rate, articulation rate, pause ratio, pauses/s, mean/max pause ms) | Captures naturally slower elderly tempo & breathing pauses |
| **Spectral Features** | `10` (centroid mean/std, rolloff 85%, bandwidth, flatness, tilt, low/high dB, kurtosis, ZCR mean/IQR) | Captures cross-language spectral balance & vocal tension |
| **V4.1 `SAD vs. NEU` Discriminators** | `14` (F1/F2/F3 proxies, F1/F2 std, F2/F1 ratio, `H1-H2` glottal breathiness dB, 2nd-vs-1st-half energy/F1/centroid deltas, voiced-seg mean/max ms, energy entropy, low-energy ratio) | Directly carries forward V4.1's empirically strongest `SAD vs. NEU` acoustic cues (`H1-H2` `d = -0.68`, energy half-delta `d = +0.54`) |
| **Frame-Level Temporal Sequence** | `(T, 32)` at exact **`50 Hz`** (`20 ms` hop) | `13` z-norm MFCC + `13` $\Delta$MFCC + `[RMS_dB, dRMS_dB, log-F0, HNR, ZCR, Centroid]` aligned 1:1 with Branch A |

---

## 4. Fusion, Age-Adaptation & Parameter Footprint (`src/hybrid_fusion_model_v5.py`)

| Architecture Class | Experiment ID | Head Parameters (`Total = Trainable`) | Representation Dim (for OOD) | Key Mechanism |
| :--- | :---: | :---: | :---: | :--- |
| `EncoderMLPHeadV5` | `E2` | `430,341` | `128` | Masked mean+std pooling of Branch A -> 2-layer MLP |
| `EncoderBiLSTMHeadV5` | `E3` | `311,686` | `128` | Frame projection -> 1-layer BiLSTM -> Masked Attention |
| `LateAcousticFusionV5` (`768D` / `1024D`) | `E4` / `E6` / `E7` | `231,791` / `298,351` | `128` | Softmax modality gate fusing pooled Branch A + `84D` Branch B |
| **`AgeAdaptiveHybridAttentionV5` (`768D` / `1024D`)** | **`E5`** *(Primary)* / `E7+` | **`543,054`** / `568,142` | **`128`** | **Age-Adaptive FiLM** (84D presbyphonia context + optional age-band token `0=unknown, 1=60-74, 2=75-84, 3=85+`) -> **Frame-Level Sigmoid Gate** -> **2-Layer BiLSTM** -> **Masked Additive Attention Pooling** |

*Measured Offline Compute Overhead (3.0 s clip, CPU, excluding uncached Branch A SSL encoder):*
- Branch B `AcousticFeatureExtractorV5`: **`6.04 ms` median** (`6.52 ms` P95).
- Untrained `AgeAdaptiveHybridAttentionV5` fusion head forward pass: **`6.16 ms` median** (`6.78 ms` P95).

---

## 5. Calibration, Uncertainty Estimation & OOD Rejection (`src/uncertainty_and_ood_v5.py`)

**Implementation Status:** **100% IMPLEMENTED & UNIT-TESTED.**
1. **Validation-Only Temperature Scaling ($T$):** Scalar $T \in [0.25, 5.0]$ minimized strictly on unseen validation speakers' NLL (`fit_temperature_val_only`), preventing test-set calibration leakage.
2. **Tri-Signal Uncertainty Gate (`UNCERTAIN`):** Rejects ambiguous in-domain predictions whenever calibrated top-1 probability $< \tau_{\text{conf}}$ (`0.52`), top-2 margin $< \tau_{\text{margin}}$ (`0.12`), OR normalized Shannon predictive entropy $> \tau_{\text{ent}}$ (`0.78`).
3. **Representation-Based OOD Detector (`RepresentationMahalanobisOOD`):** Fit exclusively on training-fold `128D` penultimate representations (`class-conditional tied-covariance Mahalanobis distance` + `orthogonal PCA reconstruction RMSE`), with thresholds calibrated at unseen validation speakers' `99th percentile × 1.10`.
4. **Decision Precedence:** `INVALID_AUDIO` -> `NO_SPEECH` -> `OUT_OF_DOMAIN` -> `UNCERTAIN` -> `HAPPY | SAD | ANGRY | FEAR | CALM`.
