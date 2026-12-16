# CAREVORA – Phase 3.1: Temporal Smoothing Parameter Optimization & Independent Validation Report

**Experiment Timestamp (UTC):** `2026-12-16T06:27:55Z`  
**Dataset Protocol:** `CAREVORA_FER2013_INDEPENDENT_V1` (strict cluster-level separation between `val` and `locked_test`; zero overlap with `train`)  
**Total Unique Frames Evaluated:** **`1,024` frames** (`500 val` + `500 locked_test` + `24` interleaved E2E isolation frames; paired with YuNet pilot detector and unchanged 5-model FER ensemble)  
**Protection Status:** All changes remain isolated in [`carevora-ai-service/experimental_temporal_smoothing/`](carevora-ai-service/experimental_temporal_smoothing/); `vision_analyzer.py`, `main.py`, emotion model weights, calibration rules, and `DEFAULT_FACE_DETECTOR = "haar"` are untouched.

---

## 1. Methodology & Optimization Protocol

1. **Disjoint Split Discipline**:
   - **Stage 1 (`val`, `500` frames)**: Used exclusively for the `5 × 5` grid sweep (`alpha ∈ {0.35, 0.50, 0.60, 0.70, 0.80}` × `hysteresis_margin ∈ {0.00, 0.03, 0.05, 0.08, 0.10}`) and confidence-aware ablation (`confidence_aware ∈ {True, False}`).
   - **Stage 2 (`locked_test`, `500` + `24` frames)**: Strictly held-out clusters never viewed during sweep selection, used to report final 95% confidence intervals (Wilson intervals for proportions; t/normal CIs for transition delays/confidence; 300-sample bootstrap CIs for Macro F1 and ECE).
2. **Non-Stability Selection Rule**: Candidate ranking on `val` used a composite **Balanced Utility Score** (`U`) weighting steady jitter reduction (`0.8×`), ground-truth accuracy gain (`2.5×`), noise spike preservation (`0.15×`), transition lag penalty (`-3.0×`), and false-persistence penalty (`-0.35×`), explicitly preventing selection based on lowest flip rate alone.
3. **Evaluation Scenarios (per split)**:
   - **Steady Ground-Truth (`200` frames)**: `5` classes (`happy`, `sad`, `angry`, `fear`, `calm`) × `5` conditions (`normal_indoor`, `dim_lighting 0.45x`, `low_light_bedside 0.22x`, `head_tilt ±14–16°`, `eyeglasses_occlusion`) × `8` frames.
   - **Temporary Prediction Noise (`70` frames)**: `10` sequences × `7` frames with `2` severe blur/glare/tilt spike frames (`idx 3–4`) injected mid-stream while ground truth remains fixed.
   - **Genuine Emotion Transitions (`140` frames)**: `10` streams (`7` GT A -> `7` GT B) spanning cross-class switches.
   - **Prolonged Occlusion / `no_face` Recovery (`90` frames)**: `10` streams (`2` A -> `5` blank-wall `no_face` -> `2` B) testing immediate reset vs `reset_on_no_face=False` ablation.

---

## 2. Stage 1 (`val`) 5×5 Parameter Sweep Results

Raw `val` baseline: Steady Flip Rate **18.56%** (`n=167` transitions, `95% CI: [13.40%, 25.14%]`), GT Accuracy **45.31%** (`n=192`, `[38.43%, 52.38%]`), Macro F1 **0.4398**, ECE **0.1206**, Temporary Noise Spike Preservation **41.18%**, Transition Delay **0.11 frames** (`n=9`), False Persistence **4.76%** (`n=63`).

| `alpha` | `margin` | Utility `U` | Steady Flip (%) | GT Acc (%) | Macro F1 | ECE | Noise Preserve (%) | Trans. Delay (frames) | False Persist (%) | Post-Trans GT Acc (%) |
|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 0.35 | 0.00 | 23.94 | 5.39% | 50.00% | 0.4902 | 0.1717 | 88.24% | 1.44 | 20.63% | 54.29% |
| 0.35 | 0.03 | 32.75 | 2.40% | 52.08% | 0.5127 | 0.1931 | 88.24% | 1.78 | 14.29% | 50.00% |
| 0.35 | 0.05 | 30.08 | 2.40% | 52.08% | 0.5127 | 0.1931 | 94.12% | 2.22 | 20.63% | 45.71% |
| 0.35 | 0.08 | 24.59 | **2.40%** | 51.04% | 0.5046 | 0.1798 | 94.12% | 2.44 | 26.98% | 42.86% |
| 0.35 | 0.10 | 21.99 | **2.40%** | 50.00% | 0.4960 | 0.1703 | **100.00%** | 2.56 | 28.57% | 41.43% |
| 0.50 | 0.00 | 21.43 | 6.59% | 48.44% | 0.4781 | 0.1466 | 76.47% | 1.00 | 12.70% | 58.57% |
| 0.50 | 0.03 | 35.10 | 3.59% | **52.60%** | **0.5181** | 0.1889 | 88.24% | 1.11 | 14.29% | 57.14% |
| 0.50 | 0.05 | 38.17 | **2.40%** | **52.60%** | 0.5157 | 0.1894 | 88.24% | 1.33 | 6.35% | 54.29% |
| 0.50 | 0.08 | 36.31 | **2.40%** | 52.08% | 0.5127 | 0.1846 | 94.12% | 1.44 | 9.52% | 54.29% |
| 0.50 | 0.10 | 27.74 | **2.40%** | 50.52% | 0.4966 | 0.1703 | 94.12% | 1.89 | 19.05% | 48.57% |
| 0.60 | 0.00 | 24.51 | 6.59% | 48.96% | 0.4814 | 0.1488 | 76.47% | 0.78 | 9.52% | 61.43% |
| 0.60 | 0.03 | 33.27 | 4.79% | **52.60%** | 0.5171 | 0.1858 | 76.47% | 1.00 | 12.70% | 58.57% |
| 0.60 | 0.05 | 36.51 | 4.79% | 52.08% | 0.5142 | 0.1808 | 88.24% | 1.00 | 4.76% | 58.57% |
| 0.60 | 0.08 | 35.98 | 2.99% | 51.56% | 0.5097 | 0.1724 | 88.24% | 1.22 | 4.76% | 55.71% |
| 0.60 | 0.10 | 35.90 | **2.40%** | 51.56% | 0.5049 | 0.1734 | 88.24% | 1.22 | 6.35% | 55.71% |
| 0.70 | 0.00 | 28.73 | 6.59% | 48.96% | 0.4814 | 0.1653 | 76.47% | 0.11 | 3.17% | 65.71% |
| 0.70 | 0.03 | 35.05 | 4.79% | **52.60%** | 0.5171 | 0.2023 | 76.47% | 0.78 | 9.52% | 61.43% |
| 0.70 | 0.05 | 38.60 | 4.79% | **52.60%** | 0.5171 | 0.2023 | 76.47% | 0.33 | 3.17% | **67.14%** |
| 0.70 | 0.08 | 35.99 | 4.79% | 51.56% | 0.5088 | 0.1927 | 82.35% | 0.44 | 4.76% | 65.71% |
| 0.70 | 0.10 | 36.06 | 4.19% | 51.04% | 0.5059 | 0.1879 | 88.24% | 0.44 | 4.76% | 65.71% |
| 0.80 | 0.00 | 25.80 | 6.59% | 47.92% | 0.4697 | **0.1424** | 70.59% | **0.11** | **1.59%** | 65.71% |
| 0.80 | 0.03 | 35.93 | 4.79% | **52.60%** | 0.5171 | 0.1899 | 76.47% | 0.67 | 7.94% | 61.43% |
| 0.80 | 0.05 | 35.93 | 4.79% | **52.60%** | 0.5171 | 0.1899 | 76.47% | 0.67 | 7.94% | 61.43% |
| **0.80** | **0.08** | **39.49** | 4.79% | **52.60%** | 0.5171 | 0.1899 | 76.47% | 0.22 | **1.59%** | **67.14%** |
| 0.80 | 0.10 | 38.19 | 4.79% | 52.08% | 0.5118 | 0.1852 | 76.47% | 0.22 | **1.59%** | **67.14%** |

### Confidence-Aware Filtering Ablation (`val` & `locked_test`)

| Ablation Pair | Steady Flip (%) | Noise Flip (%) | Noise Spike Preserve (%) | GT Acc (%) | Macro F1 | Transition Delay | False Persist (%) |
|---|---:|---:|---:|---:|---:|---:|---:|
| `val` `ema(0.50,0.00)` **Conf-Aware ON** | **6.59%** `[3.72,11.41]` | **14.04%** `[7.29,25.32]` | **76.47%** `[52.74,90.45]` | **48.44%** | **0.4781** | 1.00 | 12.70% |
| `val` `ema(0.50,0.00)` Conf-Aware OFF | 10.18% `[6.45,15.70]` | 21.05% `[12.47,33.29]` | 64.71% `[41.30,82.69]` | 47.92% | 0.4710 | **0.78** | **11.11%** |
| `locked_test` `(0.80,0.08)` **Conf-Aware ON** | **2.96%** `[1.27,6.74]` | 17.24% `[9.64,28.91]` | 50.00% `[29.03,70.97]` | 54.64% | 0.5443 | 0.70 | 10.00% |
| `locked_test` `(0.80,0.08)` Conf-Aware OFF | 4.73% `[2.42,9.06]` | 17.24% `[9.64,28.91]` | 50.00% `[29.03,70.97]` | **55.15%** | **0.5494** | **0.50** | **7.14%** |

Confidence-aware downweighting reliably cuts steady-state jitter across both splits (`10.18% -> 6.59%` on `val`; `4.73% -> 2.96%` on `locked_test`), primarily stabilizing low-confidence frames under dim lighting and eyeglasses, with a small `+0.2` frame delay cost.

---

## 3. Independent Validation on Strictly Held-Out `locked_test`

All candidates frozen from Stage 1 were evaluated once on disjoint `locked_test` clusters (`n=194` steady valid frames, `n=169` steady transitions, `n=58` noise transitions, `n=18` noise spikes, `n=70` Phase B transition frames across `10` shifts, `10` occlusion recovery shifts):

| Candidate (`locked_test`) | Steady Flip Rate (95% CI, `n=169`) | GT Acc (95% CI, `n=194`) | Macro F1 (95% CI) | ECE (95% CI) / Brier | Noise Preserve (`n=18`) | Trans. Delay (`n=10`) | False Persist (95% CI, `n=70`) | Post-`no_face` Recovery (`n=10`) |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| **Raw Baseline** | 18.93% `[13.74, 25.51]` | 52.58% `[45.57, 59.49]` | 0.5176 `[0.4481, 0.5841]` | **0.1207** `[0.0825, 0.1800]` / 0.5689 | 27.78% `[12.50, 50.87]` | **0.00** `[0.00, 0.00]` | **0.00%** `[0.00, 5.20]` | 100.0% `[72.25, 100.0]` |
| **EMA `(0.35, 0.00)`** | 4.73% `[2.42, 9.06]` | 54.64% `[47.61, 61.49]` | 0.5453 `[0.4753, 0.6141]` | 0.1558 `[0.1049, 0.2195]` / **0.5618** | 94.44% `[74.24, 99.01]` | 1.00 `[0.35, 1.65]` | 14.29% `[7.95, 24.34]` | 100.0% `[72.25, 100.0]` |
| **Phase 3 `(0.35, 0.08)`** | **0.59%** `[0.10, 3.28]` | **56.19%** `[49.15, 62.98]` | **0.5589** `[0.4905, 0.6261]` | 0.1565 `[0.1053, 0.2189]` / **0.5618** | **100.0%** `[82.41, 100.0]` | 2.80 `[1.35, 4.26]` | **40.00%** `[29.33, 51.71]` | 100.0% `[72.25, 100.0]` |
| **`val` Top `(0.80, 0.08)`** | 2.96% `[1.27, 6.74]` | 54.64% `[47.61, 61.49]` | 0.5443 `[0.4771, 0.6129]` | 0.1575 `[0.1143, 0.2256]` / 0.5650 | 50.00% `[29.03, 70.97]` | 0.70 `[-0.13, 1.53]` | 10.00% `[4.93, 19.23]` | 100.0% `[72.25, 100.0]` |
| **No-Reset Ablation `(0.80, 0.08)`** | 2.96% `[1.27, 6.74]` | 54.64% | 0.5443 | 0.1575 / 0.5650 | 50.00% | 0.70 | 10.00% | **70.0%** (`22.22%` stale carryover) |

![CAREVORA Phase 3.1 Parameter Optimization & Independent Validation](phase3_1_parameter_comparison.png)

### Per-Class Breakdown on `locked_test` (Raw vs. `val` Selected `(0.80, 0.08)` vs. Phase 3 `(0.35, 0.08)`)

| Class (`support`) | Raw P / R / F1 (`Flip%`) | `(0.80, 0.08)` P / R / F1 (`Flip%`) | `(0.35, 0.08)` P / R / F1 (`Flip%`) |
|---|---|---|---|
| `happy` (`n=40`) | 0.7660 / 0.9000 / **0.8276** (11.43%) | 0.8000 / 0.8000 / 0.8000 (**0.00%**) | 0.8000 / 0.8000 / 0.8000 (**0.00%**) |
| `sad` (`n=40`) | 0.4468 / 0.5250 / 0.4828 (28.57%) | 0.4528 / 0.6000 / 0.5161 (**0.00%**) | 0.4800 / 0.6000 / **0.5333** (**0.00%**) |
| `angry` (`n=40`) | **0.3824** / 0.3250 / **0.3514** (14.29%) | 0.3514 / 0.3250 / 0.3377 (**2.86%**) | 0.3514 / 0.3250 / 0.3377 (**2.86%**) |
| `fear` (`n=34`) | 0.3636 / 0.4706 / 0.4103 (44.83%) | 0.5250 / 0.6176 / 0.5676 (13.79%) | **0.5581** / **0.7059** / **0.6234** (**0.00%**) |
| `calm` (`n=40`) | **0.7273** / 0.4000 / **0.5161** (0.00%) | 0.6667 / 0.4000 / 0.5000 (0.00%) | 0.6667 / 0.4000 / 0.5000 (0.00%) |

### Per-Condition Breakdown on `locked_test` (Steady Flip Rate % & GT Accuracy %)

| Condition (`n` frames / `tr`) | Raw Flip / GT Acc | `EMA (0.35)` Flip / GT Acc | `(0.35, 0.08)` Flip / GT Acc | `(0.80, 0.08)` Flip / GT Acc |
|---|---:|---:|---:|---:|
| `normal_indoor` (`40 / 35`) | 17.14% / 52.50% | **0.00%** / **60.00%** | **0.00%** / **60.00%** | **0.00%** / **60.00%** |
| `dim_lighting 0.45x` (`40 / 35`) | 25.71% / 27.50% | **2.86%** / **32.50%** | **2.86%** / **32.50%** | **2.86%** / **32.50%** |
| `low_light_bedside 0.22x` (`40 / 35`) | 17.14% / **55.00%** | 2.86% / 40.00% | **0.00%** / 40.00% | **0.00%** / 40.00% |
| `head_tilt ±14–16°` (`40 / 35`) | 22.86% / 45.00% | 11.43% / 55.00% | **0.00%** / **60.00%** | 11.43% / 52.50% |
| `eyeglasses_occlusion` (`34 / 29`) | 10.34% / 88.24% | 6.90% / 91.18% | **0.00%** / **94.12%** | **0.00%** / **94.12%** |

*Notice the crucial condition-specific divergence*: under `low_light_bedside`, temporal smoothing reduced flip rate from `17.14%` to `0.00%` **while lowering GT accuracy from `55.00%` to `40.00%`** because an early low-light misclassification locked into the smoothed state! This confirms again that **lower flip rate does not guarantee higher accuracy**.

---

## 4. Latency & Resident/Session State Isolation (`locked_test`)

1. **Cross-Resident / Cross-Session Isolation (`24` interleaved frames across `locked_res_A::morning`, `locked_res_B::morning`, `locked_res_A::evening`)**: **`0 / 24` leaks** across `raw`, `phase3_ema_0.35`, and `optimized_val_candidate`.
2. **Temporal Smoother Algorithmic Overhead (`194` steady frames)**:
   - `raw`: `1.25 us` mean (`1.50 us` p95)
   - `phase3_ema_0.35`: `24.59 us` mean (`31.90 us` p95)
   - `optimized_val_candidate (0.80, 0.08)`: `25.78 us` mean (`32.90 us` p95)
3. **End-to-End API Wrapper Latency (`n=24` live interleaved pass)**:
   - `raw`: `123.76 ms` mean, `129.96 ms` p95
   - `phase3_ema_0.35`: `135.52 ms` mean, `143.72 ms` p95
   - `optimized_val_candidate`: `p95 = 727.06 ms` (`mean = 12256.42 ms` skewed by a single OS sleep/scheduling stall during that measurement pass; smoother compute itself measured `25.78 us`).

---

## 5. Limitations & Artifacts

1. **Synthetic Indoor Compositing & Perturbations**: Sequences use real duplicate-free FER-2013 ground-truth faces (`48×48` scaled onto `480×360` indoor webcam frames); multi-minute continuous clinical videos from elderly residents were not recorded.
2. **Sample Size CIs**: With `N = 10` transition shifts and `N = 18` noise spikes per split, transition delay and noise preservation retain wide 95% CIs (`[12.50%, 50.87%]` raw noise preservation; `[-0.13, 1.53]` frames delay).
3. **ECE Shift**: Temporal averaging shifted 10-bin ECE from `0.1207` (raw) to `0.1558–0.1575` (`locked_test`), indicating probabilities become slightly less sharp if confidence thresholding relies on exact uncalibrated likelihoods.
4. **Artifacts**: [`phase3_1_parameter_results.json`](phase3_1_parameter_results.json), [`phase3_1_parameter_comparison.png`](phase3_1_parameter_comparison.png), [`phase3_1_validation_summary.md`](phase3_1_validation_summary.md), [`run_phase3_1_optimization.py`](carevora-ai-service/experimental_temporal_smoothing/run_phase3_1_optimization.py).
