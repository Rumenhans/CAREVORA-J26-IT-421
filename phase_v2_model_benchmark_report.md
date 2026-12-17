# CAREVORA — Phase V2 Speech Foundation & Prosodic Fusion Benchmark Report (Workstreams 3 & 4)

> **Checkpoints & Metrics**: New experimental checkpoints are stored solely under `carevora-ai-service/experimental_voice_pipeline/checkpoints/` (production `models/` unchanged). Full JSON metrics and confusion matrices are in [phase_v2_metrics.json](file:///c:/Users/HP/Downloads/CAREVORA-J26-IT-421-main%20(1)/CAREVORA-J26-IT-421-main/phase_v2_metrics.json) and [phase_v2_comparison.png](file:///c:/Users/HP/Downloads/CAREVORA-J26-IT-421-main%20(1)/CAREVORA-J26-IT-421-main/phase_v2_comparison.png).

---

## 1. Workstream 3 Pre-Training Feasibility, Data, Licensing & Compute Assessment

Before executing training or fine-tuning, each candidate architecture was evaluated for local weight availability, data sufficiency, licensing, compute (`CUDA=False`, 10-thread CPU), and reproducibility:

| Candidate Architecture | Weights Cached Offline? | Params / Size | License | Fine-Tuning Justified Locally? | Verdict & Rationale |
| :--- | :---: | :---: | :--- | :---: | :--- |
| **Existing Model 3 Baseline** (`SVM+MLP+HGB` 177-dim) | Yes | — | Internal (`scikit-learn`) | Pre-trained baseline | Keep frozen as production anchor (`~126.5 ms` end-to-end 16kHz / `~242.8 ms` raw 48kHz). |
| **`Wav2Vec2-XLSR-53`** (`facebook/wav2vec2-large-xlsr-53`) | **No** | `317 M` (`~1.26 GB`) | `Apache-2.0 / CC-BY-4.0` | **No** | Blocked offline (no HF cache); zero real Sinhala multi-speaker human speech on disk (fine-tuning 317M params on single-speaker/TTS Sinhala would memorize speaker/TTS cues; CPU latency `>2.5 s/clip`). |
| **`WavLM`** (`wavlm-base-plus` / `large`) | **No** | `94.7 M+` | `Microsoft Attribution / Research` | **No** | Blocked offline (no HF cache); licensing review required for commercial care-home deployment; GPU needed for fine-tuning. |
| **`HuBERT-Base`** (`hubert-base-ls960`) | **No** | `94.7 M` | `MIT` | **No** | Blocked offline (no HF cache); unsupervised acoustic model requires external labeled multi-speaker fine-tuning corpus. |
| **`superb/wav2vec2-base-superb-er`** (Zero-Shot & Frozen Probe) | **Yes** (local HF snapshot) | `94.4 M` (`378 MB`) | `Apache-2.0 / FAIR` | End-to-end fine-tuning **No**; **Frozen Probe + Fusion Yes** | Evaluated reproducibly: zero-shot 4C baseline + frozen 1,536-dim (`mean+std` hidden state) probe & fusion trained strictly on clean `Actors 01–16` (`965.5 ms` CPU single-clip extractor time). |
| **`Prosodic_Spectral_Fusion_V2`** (Clean 177-dim Ensemble) | Yes | `< 5 MB` | Internal (`scikit-learn`) | **Yes** (`01–16` only) | Fast CPU baseline (`5.5 ms` classifier latency; calibrated `SVM + LR-PCA + HGB`). |

---

## 2. Zero-Shot 4-Class Evaluation (`Exp 3`: `superb/wav2vec2-base-superb-er` vs. Model 3, `n = 144`)

On the 4 shared classes of IEMOCAP SER (`ANG, HAP, NEU, SAD` across `RAVDESS Actors 21–24`, removing `FEA`):

| Model (4-Class, `n = 144`) | Acc | UAR | Macro-F1 | Weighted-F1 | ECE | Brier | `ANG` F1 | `HAP` F1 | `NEU` F1 | `SAD` F1 | Speaker Mean ± SD |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **`wav2vec2-base-superb-er` Zero-Shot** | `41.67%` | `40.10%` | `31.80%` | `34.10%` | `0.3535` | `0.8882` | `61.39%` | **`7.41%`** | `52.53%` | **`5.88%`** | `41.66% ± 6.21%` |
| **Model 3 (Restricted to 4C logits)** | **`66.67%`** | **`65.89%`** | **`64.39%`** | **`65.69%`** | **`0.0715`** | **`0.4386`** | `76.06%` | `60.53%` | `76.09%` | `44.90%` | `66.66% ± 14.83%` |

**Finding**: Off-the-shelf `wav2vec2-base-superb-er` IEMOCAP weights collapse on RAVDESS `HAP` (`6.25%` recall) and `SAD` (`3.12%` recall) with severe overconfidence (`mean_conf = 0.7702`, `ECE = 0.3535`) due to conversational-to-acted corpus shift—confirming **unadapted zero-shot SER checkpoints must never replace calibrated baselines**.

---

## 3. Clean 5-Class Speaker-Disjoint Model Benchmarks (`ANG, FEA, HAP, NEU, SAD`)

All `Exp 1, 2, 4, 5` checkpoints were trained **exclusively on `RAVDESS Actors 01–16` (`n = 704`, 16 human speakers)**, with hyperparameters chosen on **`Actors 17–20` (`n = 176`, 4 speakers)** and evaluated without tuning on **`Actors 21–24` (`n = 176`, 4 V1-exposed speakers)** plus **5-fold speaker-disjoint `GroupKFold` (`Actors 01–20`, `20` speakers, `n = 880`)**:

### 3.1 Quarantined Evaluation (`Actors 21–24`, `n = 176`, `0%` rejection; Accepted = Submitted)

| Experiment | Acc [95% Spk CI] | UAR | Macro-F1 [95% Spk CI] | W-F1 | ECE | Brier | Clf / Total Latency (ms) | `ANG / FEA / HAP / NEU / SAD` F1 (%) |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **`M3_Prod` Raw** *(01–20+TTS)* | `63.07%` `[48.3, 75.0]` | `62.08%` | `61.36%` `[49.3, 73.8]` | `62.62%` | `0.0740` | `0.5075` | `7.90 / ~126` | `74.3 / 60.7 / 55.0 / 75.3 / 41.5` |
| **`M3_Prod` Live Path A (`P0`)** | `43.18%` *(all 176)* / `53.52%` *(142 acc)* | `44.79%` *(all)* | `46.97%` *(all)* / `52.83%` *(acc)* | `46.17%` | `0.1838` | `0.6905` | `242.75 (p95 342)` | *19.3% rejected; 17 laugh overrides* |
| **`Exp 1`: M3 Arch (`01–16` clean)** | `57.95%` `[47.7, 65.9]` | `56.87%` | `56.89%` `[49.8, 64.1]` | `57.78%` | `0.0812` | `0.5408` | `6.80 / ~125` | `73.9 / 56.7 / 44.2 / 66.7 / 43.1` |
| **`Exp 2`: Prosody Fusion V2 (`01–16`)** | `59.66%` `[47.7, 67.1]` | `58.54%` | `57.78%` `[49.1, 65.6]` | `58.59%` | **`0.0431`** | `0.5100` | `5.52 / ~124` | `78.3 / 53.3 / 51.4 / 66.7 / 39.2` |
| **`Exp 4`: Wav2Vec2 Probe (`01–16`)** | `71.02%` `[63.1, 76.1]` | **`70.00%`** | `69.89%` `[61.4, 76.0]` | `70.63%` | `0.1777` | **`0.4451`** | `1.16 + 965.5` | `80.0 / 64.2 / 55.9 / 78.0 /` **`71.4`** |
| **`Exp 5`: Wav2Vec2 + Prosody (`01–16`)** | **`71.59%`** `[61.9, 80.7]` | **`70.00%`** | **`69.91%`** `[60.1, 79.7]` | **`70.90%`** | `0.1878` | `0.4469` | `15.4 + ~1,084` | **`83.3 / 65.5` / `54.6` / `80.8` / `65.4`** |

### 3.2 `V2_Dev` (`Actors 17–20`, `n = 176`) & 5-Fold `GroupKFold` (`Actors 01–20`, `20` Unseen Speakers, `n = 880`)

| Experiment | `V2_Dev (17–20)` Acc / Macro-F1 | **`GroupKFold (20 Spk)` Acc [95% Spk CI]** | **`GroupKFold` UAR / Macro-F1** | `GroupKFold` Speaker Mean ± SD | `GroupKFold` ECE / Brier | `CREMA-D (n=8, 2 Spk)` Sanity Check |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: |
| **`Exp 1`: M3 Arch Clean** | `67.05% / 62.71%` | `64.32%` `[60.45%, 68.75%]` | `63.00% / 62.59%` | `64.32% ± 9.56%` | **`0.0362 / 0.4834`** | `25.0%` (`2/8`) |
| **`Exp 2`: Prosody Fusion V2** | `65.91% / 62.17%` | `63.18%` `[59.55%, 67.16%]` | `61.54% / 61.18%` | `63.18% ± 8.76%` | `0.0393 / 0.4936` | `25.0%` (`2/8`) |
| **`Exp 4`: Wav2Vec2 Probe** | `66.48% / 62.84%` | `63.75%` `[58.86%, 68.64%]` | `61.96% / 61.02%` | `63.75% ± 11.01%` | `0.0641 / 0.4909` | `25.0%` (`2/8`) |
| **`Exp 5`: Wav2Vec2 + Prosody** | **`67.61%` / `62.70%`** | **`66.48%`** `[62.27%, 70.68%]` | **`64.29% / 63.29%`** | **`66.48% ± 10.01%`** | `0.1273 /` **`0.4810`** | **`37.5%`** (`3/8`) |

*(Note: `CREMA-D n=8` spans only 2 unexposed speakers `1077` & `1078` and is reported solely for transparency—never as statistical evidence of generalization.)*

---

## 4. Scientific Synthesis of Model Benchmarks

1. **Why `Exp 5` (`Wav2Vec2 + Prosody Fusion`) Wins Consistent Multi-Speaker Performance**:
   - Even when evaluated across 20 completely unseen human speakers in `GroupKFold`, fusing `Wav2Vec2-base` embeddings with CAREVORA's 177-dim acoustic/prosodic features outperforms both single-modality approaches (`66.48%` Acc / `63.29%` Macro-F1 vs `63.18–64.32%` and `61.02–62.59%`), and raises quarantined `Actors 21–24` `SAD` F1 from **`41.51%` (`M3`)** -> **`65.38%` (`Exp 5`)** / **`71.43%` (`Exp 4`)** while cutting inter-speaker gap (`RAV_23` rises from `40.91%` to `56.82–59.09%`).
2. **Where `Exp 4 / Exp 5` Still Need Work Before Deployment**:
   - **Calibration (`ECE = 0.1273 / 0.1878`)**: Soft-voting calibrated LR + SVM outputs over-shrinks posterior confidence (`mean_conf = 0.53–0.54` vs `~66–71%` accuracy), whereas `Exp 1/2` achieved `ECE = 0.0362–0.0431`. Post-hoc temperature scaling on `V2_Dev` is needed cleanly.
   - **CPU Latency (`~1.08 s/clip` vs `~0.125 s/clip`)**: End-to-end CPU inference with 94M-param `Wav2Vec2-base` takes `~8.7×` longer than 177-dim handcrafted ensembles.
   - **Cross-Corpus Transfer Gap**: On unexposed `CREMA-D (n=8)` and low-arousal `SAD` across `01–20` (`38.46%` `GroupKFold` `SAD` F1), single-corpus English RAVDESS training remains insufficient—underscoring the need for CREMA-D + IRB Sinhala multi-speaker data before any real deployment.
