# CAREVORA – Phase 3.1 Validation Summary & Research Recommendation

**Evaluation Date (UTC):** `2026-12-16T06:27:55Z`  
**Total Frames Evaluated:** **`1,024` frames** (`500 val` + `500 locked_test` + `24` interleaved isolation frames) from `CAREVORA_FER2013_INDEPENDENT_V1`  
**Production Impact:** **NONE** — global default stays `"haar"`, YuNet stays pilot-only, and temporal smoothing stays isolated inside [`carevora-ai-service/experimental_temporal_smoothing/`](carevora-ai-service/experimental_temporal_smoothing/).

---

## 1. Key Findings: Stability vs. True Recognition Accuracy

1. **Temporal Smoothing Consistently Cuts Prediction Jitter Without Hurting Aggregate `locked_test` Accuracy**:
   - On held-out `locked_test` (`n=169` transitions, `n=194` valid frames): Raw steady flip rate **18.93%** (`[13.74%, 25.51%]`) dropped to **4.73%** under `EMA (alpha=0.35)`, **2.96%** under `val`-selected `(alpha=0.80, margin=0.08)`, and **0.59%** under `(alpha=0.35, margin=0.08)`, while aggregate GT accuracy moved from `52.58%` (raw) to `54.64%–56.19%` (within overlapping 95% CIs) and `eyeglasses_occlusion` accuracy rose from `88.24%` to `94.12%`.
2. **Stability Can Mask Per-Condition Accuracy Loss**:
   - Under `low_light_bedside (0.22x)` on `locked_test`, smoothing dropped jitter from `17.14%` to `0.00%`, **but GT accuracy dropped from `55.00%` to `40.00%`** due to early low-light error lock-in.
   - Under `locked_test` genuine shifts (`n=70` Phase B frames), `(alpha=0.35, margin=0.08)` caused **40.00% false persistence** (`2.80` frames mean delay), whereas `(alpha=0.80, margin=0.08)` cut false persistence **4×** to **10.00%** (`0.70` frames delay) — while sacrificing mid-stream blur-spike rejection (`50.00%` vs `100.0%`).
   - Across the `val` grid, **`alpha=0.50–0.60, margin=0.05–0.08`** forms the intermediate Pareto knee (e.g., `(0.60, 0.05)`: `4.79%` steady flip, `88.24%` spike rejection, `1.00` frame delay, `4.76%` false persistence, `52.08%` GT accuracy; `(0.50, 0.05)`: `2.40%` flip, `88.24%` spike rejection, `1.33` frame delay, `6.35%` false persistence).
3. **Safety Invariants Confirmed**:
   - **Immediate `no_face` reset (`reset_on_no_face=True`)** achieved **`100.0%` (`10/10`) immediate recovery** with `0.0%` stale carryover on `locked_test`; disabling it dropped recovery to `70.0%` (`22.22%` stale carryover even at `alpha=0.80`).
   - **Resident/Session Isolation**: **`0 / 24` cross-resident or cross-session leaks** (`~25.8 us` per-frame filter compute).

---

## 2. Explicit Validation Recommendation

- **Production Deployment Authorization**: **NOT AUTHORIZED.** Do not integrate temporal smoothing into production endpoints or modify `vision_analyzer.py` / `main.py` at this stage.
- **Recommendation for Larger Controlled Validation Study**: **YES — recommended as a research-only, consent-gated multi-resident study (Phase 3.2)** before any production pilot consideration, comparing three frozen experimental arms against `raw` on multi-minute annotated elderly care videos:
  1. **Primary Balanced Arm**: `alpha = 0.55–0.60, hysteresis_margin = 0.05` (`confidence_aware=True, reset_on_no_face=True`) — targets `<5%` jitter and `~88%` transient spike rejection without severe false persistence.
  2. **Low-Lag Arm**: `alpha = 0.80, hysteresis_margin = 0.08` — validated `val` utility winner (`10.0%` false persistence, `0.70` frame lag).
  3. **No-Hysteresis Arm**: `EMA (alpha = 0.50, margin = 0.00)` — tests probability calibration preservation (`ECE = 0.1466` vs `0.19+`).
- **Pre-requisites for that study**: Clinician ground-truth frame/segment labels on real multi-resident video (instead of synthetic `10`-frame composites) plus re-checking confidence calibration (`ECE`) after smoothing.
