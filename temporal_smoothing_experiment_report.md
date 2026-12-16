# CAREVORA – Phase 3: Temporal Emotion Prediction Stability Experiment Report

**Experiment Timestamp (UTC):** `2026-12-16T03:34:41Z`  
**Status:** **EXPERIMENTAL MODULE ONLY** (all implementation kept strictly isolated inside `carevora-ai-service/experimental_temporal_smoothing/`; production `vision_analyzer.py`, `main.py`, emotion weights, ensemble fusion, calibration, and global `"haar"` default remain untouched).  
**Total Unique Frames Evaluated:** **`636` frames** (paired with YuNet pilot detector and unmodified 5-model FER ensemble; `0` resident images persisted).

---

## 1. Implemented Experimental Architecture

Implemented in [`carevora-ai-service/experimental_temporal_smoothing/temporal_smoother.py`](carevora-ai-service/experimental_temporal_smoothing/temporal_smoother.py):

1. **Confidence-Aware Exponential Moving Average (EMA)**: Smooths normalized 5-class probabilities (`happy`, `sad`, `angry`, `fear`, `calm`) via `p_t = alpha_eff * raw_p_t + (1 - alpha_eff) * p_{t-1}`. When `raw_confidence < MIN_FACIAL_CONFIDENCE (0.35)`, `alpha_eff` is scaled down proportionally (`low_conf_alpha_scale = 0.35`) so low-confidence spikes do not hijack the resident's active state, while higher-confidence frames (`>= 0.35`) adapt responsively.
2. **Margin-Based Label Hysteresis (`ema_hysteresis`)**: Prevents borderline oscillation by requiring `p_candidate - p_current >= hysteresis_margin` (`0.08` default) before switching `dominant_emotion`.
3. **Immediate Reset on `no_face` / Error**: Any frame returning `status != "success"` or `face_detected == False` immediately clears `(resident_id, session_id)` EMA state (`reset_on_no_face=True`), ensuring the first recovered frame initializes cleanly without outdated prior carry-over.
4. **Strict Resident & Session State Isolation**: Thread-safe `OrderedDict` keyed strictly by `(resident_id, session_id)` with LRU eviction (`max_tracked_sessions = 512`) and staleness timeout (`max_stale_seconds = 30.0`). Zero image bytes are retained.
5. **100% API Compatibility**: Output schema matches `vision_analyzer.analyze_facial_affect` (`dominant_emotion`, `five_class_emotion`, `confidence`, `affect_score`, `is_reliable`, `emotion_breakdown_percent`, `emotion_5class_percent`, `contributing_insight`), using unmodified production `compute_facial_affect_score` and `MOOD_SUMMARY`.

---

## 2. Steady-State Stability Results (`340` Frames / `309` Transitions)

Evaluated across `30` controlled sequences (`normal_indoor`, `dim_lighting 0.45x`, `low_light_bedside 0.22x`, `head_tilt 14–16°`, `eyeglasses_occlusion`) plus `40` volatile-RAM live webcam frames (`live_hardware_40_frames` on device 0):

| Metric | Raw Frame-by-Frame | Confidence-Aware EMA (`alpha=0.35`) | EMA + Hysteresis (`alpha=0.35, margin=0.08`) |
|---|---:|---:|---:|
| Overall Steady Flip Rate (%) | 14.89% (46/309) | **3.88%** (12/309) | **0.65%** (2/309) |
| Mean Mode Agreement (%) | 91.94% | 96.13% | **97.82%** |
| Normal Indoor Flip Rate | 0.00% (0/54) | 0.00% (0/54) | 0.00% (0/54) |
| Dim Lighting (`0.45x`) Flip Rate | 16.67% (9/54) | 5.56% (3/54) | **0.00%** (0/54) |
| Low-Light Bedside (`0.22x`) Flip Rate | 12.96% (7/54) | 5.56% (3/54) | **1.85%** (1/54) |
| Head Tilt (`14–16°`) Flip Rate | 7.41% (4/54) | **0.00%** (0/54) | **0.00%** (0/54) |
| Eyeglasses & Glare Flip Rate | 22.22% (12/54) | **0.00%** (0/54) | **0.00%** (0/54) |
| Live Hardware Webcam Flip Rate (`40` frames) | 35.90% (14/39) | 15.38% (6/39) | **2.56%** (1/39) |
| Mean / Std Confidence | 0.4719 / 0.1843 | 0.4714 / 0.1830 | 0.4682 / 0.1856 |
| Temporal Filter Overhead (Mean / p95 `us`) | 0.83 / 1.30 `us` | 26.33 / 38.72 `us` | 26.40 / 45.55 `us` |

### Per-Class Steady Stability (`flip_rate_pct` across transitions)

| Emotion Class | Raw Flip Rate (%) | EMA Flip Rate (%) | EMA + Hysteresis Flip Rate (%) | Mean Confidence (Raw vs. EMA+Hyst) |
|---|---:|---:|---:|---:|
| `happy` | 4.29% (3/70) | **0.00%** (0/72) | **0.00%** (0/72) | 0.6896 vs 0.6751 |
| `sad` | 17.28% (14/81) | 6.17% (5/81) | **0.97%** (1/103) | 0.4138 vs 0.3883 |
| `angry` | 15.19% (12/79) | 1.39% (1/72) | **0.00%** (0/63) | 0.4370 vs 0.4658 |
| `fear` | 10.00% (1/10) | **0.00%** (0/9) | **0.00%** (0/9) | 0.4154 vs 0.4151 |
| `calm` | 23.19% (16/69) | 8.00% (6/75) | **1.61%** (1/62) | 0.3668 vs 0.3666 |

---

## 3. Emotion Transition Delay, False Persistence & Stability–Responsiveness Tradeoff

*Important safeguard: A lower flip rate does **not** automatically indicate better emotion recognition.* Across **`180` frames (`9` verified 20-frame expression shifts from Emotion A -> Emotion B)**, stronger smoothing directly introduces lag and outdated-emotion persistence:

| Configuration | Switch Completion (`out of 9`) | Mean Transition Delay (frames) | False Persistence Rate (% of Phase B stuck on A) | Post-Transition Target Match (%) |
|---|---:|---:|---:|---:|
| **Raw Frame-by-Frame** | **9 / 9 (100.0%)** | **0.00** (med 0, max 0) | **0.00%** (0.00 frames) | **95.56%** |
| **EMA (`alpha=0.35`)** | 8 / 9 (88.89%) | 2.22 (med 2, max 10) | 20.00% (2.00 frames) | 77.78% |
| **EMA + Hysteresis (`alpha=0.35, m=0.08`)** | 8 / 9 (88.89%) | 3.67 (med 2, max 10) | 36.67% (3.67 frames) | 63.33% |
| *Balanced Sweep Candidate* (`alpha=0.50, m=0.08`) | — | **2.00** | **20.00%** | **80.00%** (steady flip **0.65%**) |
| *Responsive Sweep Candidate* (`alpha=0.70, m=0.05`) | — | **1.11** | **6.67%** | **88.89%** (steady flip **1.62%**) |

**Key Tradeoff Finding**:
- At overly conservative settings (`alpha=0.20, margin=0.18`), steady flip rate reaches `0.0%`, **but** `false_persistence_rate_pct` climbs to **`67.78%`** (`mean_transition_delay = 6.78` frames, dropping post-transition accuracy to **`32.22%`**).
- Increasing responsiveness to **`alpha=0.50, margin=0.08`** preserves the exact same **`0.65%` steady flip rate** while cutting transition delay from `3.67` down to **`2.00` frames** and lifting post-transition target match to **`80.00%`**. At **`alpha=0.70, margin=0.05`**, steady jitter drops **`89.1%`** (`14.89% -> 1.62%`) while transition lag stays near ~1 frame (`1.11` frames, `88.89%` match).

![CAREVORA Phase 3 Temporal Stability Comparison](temporal_smoothing_comparison.png)

---

## 4. `no_face` Recovery, Session Isolation & Latency (`80` + `36` Frames)

1. **Immediate `no_face` Reset vs. No-Reset Ablation (`10` occlusion shifts, `80` frames)**:
   - With `reset_on_no_face = True` (`ema` and `ema_hysteresis`): **`10 / 10 (100.0%)` immediate target recovery** on the first post-occlusion frame (`0.0%` stale prior carryover).
   - Ablation with `reset_on_no_face = False` (`ema_hysteresis_no_reset_ablation`): **`0 / 10 (0.0%)` immediate recovery — `100.0% (10/10)` stale carryover** of the outdated pre-occlusion emotion! Immediate reset on `no_face` is therefore strictly required.
2. **Resident / Session State Isolation (`36` interleaved frames across `resident_alpha::sess_morning`, `resident_beta::sess_morning`, `resident_alpha::sess_evening`)**:
   - **0 / 36 cross-resident or cross-session leaks** observed in `raw`, `ema`, and `ema_hysteresis` compared against single-stream isolated runs.
3. **End-to-End Wrapper Latency (`36` live frames including YuNet + 5-model ensemble)**:
   - `raw`: mean `136.65 ms`, p95 `167.49 ms`
   - `ema`: mean `129.37 ms`, p95 `139.37 ms` (`26.33 us` filter overhead)
   - `ema_hysteresis`: mean `128.50 ms`, p95 `138.23 ms` (`26.40 us` filter overhead)

---

## 5. Limitations

1. **Abrupt Single-Frame Expression Switches in Track B**: Real elderly affect rarely shifts instantaneously across all facial muscles in `1` frame; our `10+10` step transitions stress worst-case responsiveness (`1` out of `9` subtle margin pairs did not flip within 10 frames under `alpha=0.35` when post-shift probabilities stayed close).
2. **Webcam Lighting & Frame Variability**: Session 1 live webcam frames (`40` frames) showed elevated raw jitter (`35.90%`) on a borderline confidence sequence (`mean_confidence = 0.3614`); `ema_hysteresis` lowered consecutive flips to `2.56%`, though ground-truth live clinician annotations were not collected.
3. **Experimental Status**: All code lives solely inside [`carevora-ai-service/experimental_temporal_smoothing/`](carevora-ai-service/experimental_temporal_smoothing/).

---

## 6. Recommendation for Next Approval Step

If approved for pilot-only integration (kept behind a feature flag and strictly off globally), use **`alpha = 0.50, hysteresis_margin = 0.08`** (or `alpha = 0.70, margin = 0.05` if sub-2-frame transition responsiveness is prioritized over `<1%` jitter), paired with mandatory `reset_on_no_face = True` and `(resident_id, session_id)` key isolation.
