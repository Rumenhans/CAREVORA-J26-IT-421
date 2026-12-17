# CAREVORA — Voice Emotion Model Evaluation & Calibration Report (Phase V1)

> **Evaluation Rules Followed**: All 3 frozen `.joblib` models, rule-based DSP baseline (Path B), and full production WAV pipeline (Path A) were evaluated **without modifying any weights, thresholds, or code**. Training resubstitution, leaky single-speaker/TTS splits, historical reported numbers, and speaker-disjoint human evaluation (`RAVDESS Actors 21–24`) are explicitly separated below. Confusion matrices are plotted in [voice_confusion_matrices.png](file:///c:/Users/HP/Downloads/CAREVORA-J26-IT-421-main%20(1)/CAREVORA-J26-IT-421-main/voice_confusion_matrices.png), and raw numbers are stored in [voice_classification_metrics.json](file:///c:/Users/HP/Downloads/CAREVORA-J26-IT-421-main%20(1)/CAREVORA-J26-IT-421-main/voice_classification_metrics.json).

---

## 1. Audited Models & Production Roles

| ID | Model File | Architecture | Input Dim & Preprocessing | Classes | Production Status |
| :---: | :--- | :--- | :--- | :--- | :--- |
| **M1** | `carevora_vocal_model.joblib` | `StandardScaler -> LogisticRegression(C=10.0)` | 30 PCA (`pc1..pc30`) | 6 (`ANG, DIS, FEA, HAP, NEU, SAD`) | Legacy Path C JSON fallback only (cannot process raw audio) |
| **M2** | `carevora_vocal_ravdess_model.joblib` | `StandardScaler -> CalibratedClassifierCV(SVC(C=3.0, rbf), cv=3, sigmoid)` | 177 acoustic features (`vocal_feature_extractor.py`) | 6 (`ANG, DIS, FEA, HAP, NEU, SAD`) | Secondary Path A fallback only (unused when M3 is present) |
| **M3** | `carevora_vocal_sinhala_model.joblib` | `VotingClassifier(soft, weights=[2.5, 1.4, 1.5])`: `CalibratedSVC(C=8.0)` + `MLPClassifier(160,80)` + `HistGradientBoosting(depth=7)` | 177 acoustic features (`vocal_feature_extractor.py`) | 5 (`ANG, FEA, HAP, NEU, SAD`) | **PRIMARY active Path A production ML model** |
| **DSP** | `audio_analyzer.classify_from_acoustic_features` | Hand-crafted thresholds on `rms`, `f0_cv`, `jitter`, `slope`, `centroid`, bursts | 24 DSP summary scalars | 4 (`HAP, SAD, FEA, NEU`) + `INSUFFICIENT` (`ANG` unreachable) | Path B JSON inference, laughter-override branch in Path A, and Dart live ticks |

---

## 2. Historical Logged Metrics vs. Reproducible Evaluation

| Model | Evaluation Split & Epistemic Status | Historical Reported Acc / Macro-F1 | Reproducible Acc | Reproducible UAR | Macro P / R | Macro F1 | Weighted F1 | 10-Bin ECE | Multi-Class Brier | Mean Conf | Rej <0.35 / <0.50 | Mean / p95 Latency (ms) |
| :--- | :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **M1** | Synthetic PCA Train (`n=25,200`) — *Train Resub.* | — | `94.98%` | `94.98%` | `94.97 / 94.98%` | `94.97%` | `94.97%` | `0.0022` | `0.0750` | `0.9481` | `0.06% / 0.88%` | `0.21 / 0.27` |
| **M1** | Synthetic PCA Val (`n=5,400`) — *Synthetic Gaussian* | — | `95.17%` | `95.17%` | `95.19 / 95.17%` | `95.18%` | `95.18%` | `0.0053` | `0.0721` | `0.9510` | `0.07% / 0.94%` | `0.21 / 0.38` |
| **M1** | Synthetic PCA Test (`n=5,400`) — *Synthetic Gaussian* | `94.94% / 94.94%` | **`94.94%`** | `94.94%` | `94.95 / 94.94%` | **`94.94%`** | `94.94%` | `0.0051` | `0.0752` | `0.9485` | `0.02% / 1.06%` | `0.24 / 0.45` |
| **M2** | RAVDESS Train Actors `01–20` (`n=1,040`) — *Train Resub.* | — | `92.40%` | `93.33%` | `92.54 / 93.33%` | `92.65%` | `92.29%` | `0.0862` | `0.1604` | `0.8481` | `0.00% / 0.58%` | `1.36 / 2.14` |
| **M2** | **RAVDESS Test Actors `21–24` 6C (`n=208`) — *Speaker-Disjoint Human*** | `53.85% / 52.06%` | **`47.12%`** | **`47.74%`** | `50.44 / 47.74%` | **`46.84%`** | `47.24%` | **`0.3426`** | **`0.7989`** | `0.8105` | `0.00% / 1.92%` | `1.05 / 1.74` |
| **M2** | Cross-Corpus Zero-Shot on `sinhala_emotional` (`n=499`) | — | `25.85%` | `25.86%` | `10.07 / 21.55%` | `12.85%` | `15.39%` | `0.5892` | `1.2244` | `0.8477` | `0.00% / 0.20%` | `1.07 / 1.61` |
| **M2** | Cross-Corpus Zero-Shot on `sinhala_multispeaker` test (`n=120`) | — | **`21.67%`** | `21.67%` | `12.13 / 18.06%` | **`9.21%`** | `11.05%` | `0.6246` | `1.3051` | `0.8407` | `0.00% / 0.00%` | `0.98 / 1.45` |
| **M3** | RAVDESS 5C Train Actors `01–20` (`n=880`) — *Train Resub.* | — | `100.00%` | `100.00%` | `100.00 / 100.00%` | `100.00%` | `100.00%` | `0.1476` | `0.0392` | `0.8524` | `0.00% / 0.00%` | `8.04 / 11.65` |
| **M3** | **RAVDESS 5C Test Actors `21–24` (`n=176`) — *Speaker-Disjoint Human*** | `63.07% / 61.36%` | **`63.07%`** | **`62.08%`** | `63.05 / 62.08%` | **`61.36%`** | `62.62%` | **`0.0740`** | **`0.5075`** | `0.6799` | `0.57% / 15.91%` | `7.90 / 11.23` |
| **M3** | `sinhala_emotional` Train (`n=399`) — *Same-Speaker Resub.* | — | `100.00%` | `100.00%` | `100.00 / 100.00%` | `100.00%` | `100.00%` | `0.1207` | `0.0260` | `0.8793` | `0.00% / 0.00%` | `8.11 / 12.19` |
| **M3** | `sinhala_emotional` Test (`n=100`) — ***SAME-SPEAKER LEAKAGE (`SIN_01`)*** | `100.00% / 100.00%` | `100.00%` | `100.00%` | `100.00 / 100.00%` | `100.00%` | `100.00%` | `0.1302` | `0.0317` | `0.8698` | `0.00% / 0.00%` | `7.84 / 11.71` |
| **M3** | `sinhala_multispeaker` Train (`n=420`) — *Synthetic TTS Train* | — | `100.00%` | `100.00%` | `100.00 / 100.00%` | `100.00%` | `100.00%` | `0.1473` | `0.0395` | `0.8527` | `0.00% / 0.00%` | `8.11 / 11.56` |
| **M3** | `sinhala_multispeaker` Test (`n=120`) — ***SYNTHETIC EDGE-TTS (2 VOICES)*** | `87.50% / 87.82%` | `87.50%` | `87.50%` | `88.62 / 87.50%` | `87.82%` | `87.82%` | `0.1549` | `0.2391` | `0.7266` | `0.00% / 10.83%` | `7.43 / 10.62` |
| **M3** | Combined Sinhala Test (`n=220`) — *Caveated Mixed Leakage + TTS* | `93.18% / 93.29%` | `93.18%` | `93.18%` | `93.56 / 93.18%` | `93.29%` | `93.29%` | `0.1437` | `0.1449` | `0.7917` | `0.00% / 5.91%` | `8.20 / 11.24` |
| **DSP** | Path B Rule-Based DSP on RAVDESS Actors `21–24` (`n=143` accepted / `176` total) | — | **`13.99%`** *(strict `11.36%`)* | `17.33%` | `5.11 / 17.33%` | **`7.23%`** | `6.22%` | — | — | — | `33/176` (`18.75%`) rejected | — |
| **Live** | **Path A End-to-End `analyze_vocal_affect` on RAVDESS Actors `21–24` (`n=140` accepted / `176` total)** | — | **`54.29%`** *(strict `43.18%`)* | `53.27%` | `58.81 / 53.27%` | **`53.56%`** | `53.83%` | **`0.1781`** | **`0.6890`** | `0.6986` | `36/176` (`20.45%`) rejected + `11` laughter overrides | **`242.75 / 341.96`** *(full WAV incl. DSP)* |

> **Latency Decomposition**: Standalone 177-dim feature extraction (`vocal_feature_extractor.extract_features_from_waveform`) averages **`118.58 ms`** on a full 48 kHz RAVDESS WAV; Model 3 `predict_proba` alone averages **`7.90 ms`** (`p95 = 11.23 ms`); full end-to-end `analyze_vocal_affect` (including WAV decode + 48 kHz pitch autocorrelation summary + 177-dim feature extraction + Model 3 inference) averages **`242.75 ms`** (`p95 = 341.96 ms`, `max = 903.29 ms`).

---

## 3. Per-Class Performance Analysis

### 3.1 Model 2 (`carevora_vocal_ravdess_model.joblib`) on Speaker-Disjoint RAVDESS 6-Class Test (`n=208`)
- **Reproducible discrepancy explanation**: Historical metrics logged `53.85%` (`Macro-F1 = 52.06%`), whereas current runtime achieves **`47.12%`** (`Macro-F1 = 46.84%`, `ECE = 0.3426` severe overconfidence: `mean_conf = 0.8105` vs `47.12%` accuracy!). Two verified causes exist: (a) Model 2 was pickled under `scikit-learn 1.9.1` and unpickled under runtime `1.6.1` (`InconsistentVersionWarning`), and (b) `vocal_feature_extractor.py` was modified in later commits without retraining Model 2.
- **Per-class breakdown**:

| Class | Support | Precision | Recall (Acc) | F1 |
| :--- | :---: | :---: | :---: | :---: |
| `ANG` | 32 | `52.94%` | `84.38%` | `65.06%` |
| `DIS` | 32 | `31.43%` | `34.38%` | `32.84%` |
| `FEA` | 32 | `55.17%` | `50.00%` | `52.46%` |
| `HAP` | 32 | `27.08%` | `40.62%` | **`32.50%`** |
| `NEU` | 48 | `76.00%` | `39.58%` | `52.05%` |
| `SAD` | 32 | `60.00%` | `37.50%` | `46.15%` |

### 3.2 Model 3 (`carevora_vocal_sinhala_model.joblib`) — Primary Production Classifier
#### (a) On Real Unseen Human Speakers (RAVDESS 5-Class `Actors 21–24`, `n=176`):
- **Accuracy = `63.07%`**, **UAR = `62.08%`**, **Macro-F1 = `61.36%`**, **10-bin ECE = `0.0740`**, **Brier = `0.5075`**.

| Class | Support | Precision | Recall (Acc) | F1 | Key Confusion Pattern (from Confusion Matrix) |
| :--- | :---: | :---: | :---: | :---: | :--- |
| `ANG` | 32 | `68.42%` | `81.25%` | `74.29%` | Strongest arousal separation (`26/32` correct) |
| `FEA` | 32 | `70.83%` | `53.12%` | `60.71%` | Confused with `HAP` (`7`) and `SAD` (`5`) |
| `HAP` | 32 | `45.83%` | `68.75%` | `55.00%` | Low precision (`22/48` preds correct); absorbs `NEU` (`10`), `FEA` (`7`), `SAD` (`7`) |
| `NEU` | 48 | `77.78%` | `72.92%` | `75.27%` | High precision (`35/48` correct; `10` misclassified as `HAP`) |
| `SAD` | 32 | `52.38%` | **`34.38%`** | **`41.51%`** | **Weakest class**: `8` misclassified as `NEU`, `7` as `HAP`, `6` as `ANG`; only `11/32` recalled |

#### (b) On Caveated Sinhala Splits (`n=100` Jithara + `n=120` Edge-TTS):
- `sinhala_emotional` test (`n=100`): `100.00%` across all 5 classes (memorized single speaker `SIN_01`; **0%** train-test speaker separation).
- `sinhala_multispeaker` test (`n=120`): `ANG` `F1=84.44%`, `FEA` `F1=91.30%`, `HAP` `F1=71.70%` (`P=65.52%`, `5 ANG + 3 FEA` fell into `HAP`), `NEU` `F1=91.67%`, `SAD` `F1=100.00%`. Note `SAD`'s `100%` on synthetic TTS (`0.72x` volume + `-16%` rate) stands in stark contrast to its **`34.38%` recall on real human RAVDESS speech (`n=32`)**.

### 3.3 Why Full Live Pipeline (`Path A`) Underperforms Raw Model 3 (`54.29%` vs. `63.07%`)
Running `audio_analyzer.analyze_vocal_affect(audio_bytes=...)` end-to-end on the identical `176` RAVDESS test clips reveals two production bottlenecks:
1. **Rejection Rate (`36 / 176 = 20.45%`)**: Unnormalized RMS (`< 0.0085`) and strict SNR/burst thresholds reject 36 valid studio clips (`insufficient_audio`), notably `23/48` `NEU` and `8/32` `SAD` clips (`NEU` support fell `48 -> 25`, `SAD` `32 -> 24`).
2. **Laughter Rule Override (`11 / 140` accepted clips = `7.86%`)**: Model 3 was triggered on `129` clips (`used_sinhala_hybrid_model=True, used_ravdess_model=True`), while `11` clips triggered `is_laughing_pattern == True` inside DSP pre-checks, bypassing ML completely. Inside the `[0.9, 1.0]` confidence bin (`n=11`), calibration accuracy was **`0.00%` (`0/11`)** against `0.9771` mean confidence, tripling ECE from `0.0740` (Model 3) to **`0.1781`** and degrading accepted-only accuracy to **`54.29%`** (`Macro-F1 = 53.56%`; **`43.18%`** strict across all `176` clips).

### 3.4 Rule-Based DSP Baseline (`Path B`, `classify_from_acoustic_features`)
On accepted clips (`143 / 176`, with `33` rejected), Path B achieved only **`13.99%` accuracy (`20 / 143`)** and **`7.23%` Macro-F1** (`strict accuracy = 11.36%`): `SAD` absorbed **`105 / 143` (`73.4%`)** predictions, `ANG` scored **`0%` F1** (structurally absent from the 4-class rule set), `FEA` scored `0%`, `NEU` scored `0%`, and `HAP` scored `9.38%`. Any client path falling back to `acoustic_features` JSON or Dart `classifyFeatures` cannot be relied upon for emotional accuracy.

---

## 4. Key Takeaways
- **No unbiased Sinhala or elderly voice generalization evidence exists yet.**
- **Best genuine human cross-speaker accuracy** is **`63.07%`** (5-class `M3`, UAR `62.08%`, Macro-F1 `61.36%`, ECE `0.0740`) on North American acted young-adult English (`RAVDESS Actors 21–24`), dropping to **`54.29%` accepted / `43.18%` strict** once production `analyze_vocal_affect` gating and laughter overrides are applied.
- **Cross-corpus transfer fails (`21.67%–25.85%`)** when training solely on English (`M2`) and testing zero-shot on Sinhala.
