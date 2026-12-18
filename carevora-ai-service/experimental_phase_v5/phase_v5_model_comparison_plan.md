# CAREVORA — Phase V5: Experimental Model Comparison Plan (`E1`–`E7`)

**Experiment Registry & Preflight Code:** [evaluation_engine_v5.py](file:///c:/Users/HP/Downloads/CAREVORA-J26-IT-421-main%20(1)/CAREVORA-J26-IT-421-main/carevora-ai-service/experimental_phase_v5/src/evaluation_engine_v5.py) & [run_v5_future_benchmark_pipeline.py](file:///c:/Users/HP/Downloads/CAREVORA-J26-IT-421-main%20(1)/CAREVORA-J26-IT-421-main/carevora-ai-service/experimental_phase_v5/scripts/run_v5_future_benchmark_pipeline.py)  
**Execution Status:** **`NOT_RUN — HALTED PENDING ELIGIBLE GENUINE SINHALA ELDERLY DATA & EXPLICIT BACKBONE DOWNLOAD APPROVAL`**  
*(Zero models were trained on ineligible single-speaker or synthetic TTS datasets, and zero experimental accuracy figures were fabricated.)*

---

## 1. Controlled Ablation & Cross-Backbone Experimental Matrix (`E1`–`E7`)

All seven experiments will execute on **strictly identical speaker-independent splits** (`train / val / locked_test`, zero speaker/session/SHA-256 overlap) once genuine ERC-approved Sinhala elderly data pass `dataset_eligibility_v5.py`:

| Exp. ID | Model Configuration | Branch A Encoder (Frozen First) | Branch B Acoustics | Temporal & Fusion Module | Implemented Head Class & Head Params | Scientific Question Answered | Current Status |
| :---: | :--- | :--- | :---: | :--- | :--- | :--- | :--- |
| **E1** | **Existing V4.1 Acoustic Baseline** *(+ V5 84D comparator)* | None | `216D` / `84D` utterance | Utterance statistics only | `Arch 2` (`V4.1`) / `AcousticFeatureExtractorV5` | What accuracy, `SAD`/`FEAR` recall, and calibration are achievable with zero neural backbone? | `READY_AWAITING_DATA` |
| **E2** | **WavLM Base+ + MLP** | `microsoft/wavlm-base-plus` (`94.7M`, `768D`) | None | Masked Mean+Std Pooling | `EncoderMLPHeadV5` (`430,341` params) | How much does a denoising SSL encoder improve over acoustic-only `E1`? | `SCAFFOLDED_UNTRAINED` |
| **E3** | **WavLM Base+ + BiLSTM** | `microsoft/wavlm-base-plus` (`94.7M`, `768D`) | None | 1-Layer BiLSTM + Masked Attention | `EncoderBiLSTMHeadV5` (`311,686` params) | Does temporal sequence modeling over `50 Hz` WavLM frames beat static pooling (`E2`)? | `SCAFFOLDED_UNTRAINED` |
| **E4** | **WavLM Base+ + Acoustic Feature Fusion** | `microsoft/wavlm-base-plus` (`94.7M`, `768D`) | `84D` utterance | Softmax-gated utterance fusion | `LateAcousticFusionV5` (`231,791` params) | Does fusing explicit presbyphonia/prosody acoustics (`F0`, `HNR`, `Jitter`, `Shimmer`, `H1-H2`) improve `SAD`/`FEAR` recall over `E2`? | `SCAFFOLDED_UNTRAINED` |
| **E5** | **WavLM Base+ + Acoustic Features + BiLSTM + Attention** *(Primary V5 Hypothesis)* | `microsoft/wavlm-base-plus` (`94.7M`, `768D`) | `50 Hz (T, 32)` + `84D` utt. | Age-Adaptive FiLM + Frame-Gated Fusion + 2-Layer BiLSTM + Masked Attention | `AgeAdaptiveHybridAttentionV5` (`543,054` params) | Does joint frame-aligned age-adaptive temporal fusion outperform both `E3` and `E4` on elderly Sinhala speech? | `SCAFFOLDED_UNTRAINED` |
| **E6** | **HuBERT Base + Acoustic Feature Fusion** | `facebook/hubert-base-ls960` (`94.7M`, `768D`) | `84D` *(+ optional `E5` temporal)* | Gated acoustic fusion | `LateAcousticFusionV5` (`231,791` params) | How does HuBERT compare against WavLM under identical Sinhala elderly acoustic conditions? | `SCAFFOLDED_UNTRAINED` |
| **E7** | **XLS-R 300M + Acoustic Feature Fusion** | `facebook/wav2vec2-xls-r-300m` (`317.4M`, `1024D`) | `84D` *(+ optional `E5` temporal)* | Gated acoustic fusion (`1024D`) | `LateAcousticFusionV5` (`298,351` params) / `E5` (`568,142` params) | Does 128-language cross-lingual pretraining (`XLS-R`) outperform English-pretrained `WavLM`/`HuBERT` on native Sinhala prosody despite `3.3×` compute cost? | `SCAFFOLDED_UNTRAINED_GPU_RECOMMENDED` |

---

## 2. Two-Stage Training Policy: Frozen-Encoder-First -> Conditional Partial Fine-Tuning

1. **Phase A — Frozen Pretrained Encoder (`freeze_encoder = True`, Default for ALL `E2`–`E7`):**
   - Extract cached `50 Hz` multi-layer hidden representations once per utterance (using learnable weighted-sum layer weights over all transformer layers, standard SUPERB protocol).
   - Train ONLY the lightweight `232K`–`568K`-parameter head with `AdamW`, class-balanced cross-entropy (with optional focal/label-smoothing ablation on `val`), cosine decay, and early stopping on **validation Macro-F1 + `min(SAD_recall, FEAR_recall)`**.
   - **Why Frozen First:** Prevents severe overfitting on small-to-medium elderly cohorts (`20–40` speakers), drastically reduces RAM/compute requirements, and isolates representation quality cleanly.
2. **Phase B — Conditional Partial Fine-Tuning (`unfreeze_top_n_layers` in `{2, 4}`):**
   - Permitted **ONLY** if:
     1. Verified independent training speaker count $\ge 30$ (enforced programmatically inside `FrozenSpeechEncoderAdapter.load_weights()`),
     2. Frozen-encoder validation results confirm underfitting rather than label noise, AND
     3. GPU / sufficient RAM compute resources are allocated (at least `12–16 GB` VRAM or `>= 16 GB` free RAM for `XLS-R 300M`).
   - Uses discriminative learning rates (e.g., `1e-5` on unfrozen top encoder layers vs. `1e-3` on fusion head) and strict regularization to prevent catastrophic forgetting.

---

## 3. Compute, Storage & User-Approval Gate Before Downloading Large Checkpoints

Live hardware audit ([phase_v5_compute_and_readiness_audit.json](file:///c:/Users/HP/Downloads/CAREVORA-J26-IT-421-main%20(1)/CAREVORA-J26-IT-421-main/carevora-ai-service/experimental_phase_v5/outputs/phase_v5_compute_and_readiness_audit.json)):
- **Workstation:** Intel 10-core / 12-thread CPU, `CUDA = false` (`torch 2.14.0+cpu`), `16.84 GB` total RAM (`4.77–5.14 GB` available), `162.8 GB` free disk on `C:\`.
- **Cache State:** **0 of 3** V5 encoders (`WavLM Base+`, `HuBERT Base`, `XLS-R 300M`) are locally cached.
- **Resource Verdict:**
  - Storage (`162.8 GB` free) is sufficient for all three checkpoints (`~2.03 GB` combined).
  - CPU-only frozen inference is feasible for `WavLM Base+` and `HuBERT Base` (`~1.4 GB` RAM each), **not** feasible for `XLS-R 300M` fine-tuning (and tight even for FP32 inference at `~4.2 GB` RAM on `4.8–5.1 GB` free RAM) -> recommend GPU workstation / institutional compute node or INT8 ONNX export for `E7`.
  - **Approval Gate:** Zero checkpoints will be downloaded until genuine eligible data exist AND the user explicitly authorizes the download.
