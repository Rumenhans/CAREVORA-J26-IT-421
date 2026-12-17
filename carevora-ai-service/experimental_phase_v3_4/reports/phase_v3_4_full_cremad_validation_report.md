# CAREVORA Phase V3.4 — Workstream C: Full CREMA-D Dataset Validation & Provenance Report

**Status:** **`BLOCKED / UNAVAILABLE LOCALLY` (Only `10 / 7,442` clips present on disk; `7,432` clips missing in offline environment)**

---

## 1. Local File & Provenance Inspection

| Attribute | Reference Full `CREMA-D` Target | Audited Local Disk (`datasets--razahtet--crema-d-audio`) | Verification Status |
| :--- | :---: | :---: | :---: |
| **Audio Clips** | `7,442` WAV files | **`10`** WAV files (`8` in 5-class `ANG, FEA, HAP, NEU, SAD` + `2` `DIS`) | **Missing 7,432 clips** |
| **Unique Speakers** | `91` actors (`48M / 43F`) | **`2`** speakers (`CREMA_1077`, `CREMA_1078`) | **Missing 89 speakers** |
| **Sample Rate** | `16,000 Hz` | `16,000 Hz` (`10/10` verified) | Verified on sample |
| **Duration Range** | ~1.5–5.0 s | `1.869 – 2.970 s` (`mean = 2.446 s`) | Verified on sample |
| **Corrupt / Duplicate Files** | — | `0` corrupt / `0` SHA-256 duplicates | Verified on sample |
| **License** | `Open Database License (ODbL v1.0)` | Derived HF partial snapshot (`164b28...`) | Strictly exploratory only |

In compliance with Workstream C scientific integrity rules, **the 10 cached clips are NOT substituted as full CREMA-D validation**, and no synthetic audio was fabricated.

---

## 2. Separated Benchmark Results (Never Combined Into One Score)

### A. Primary Real Human `GroupKFold-24` Benchmark (`RAVDESS`, `n = 1,056`, 24 Speakers, Zero Overlap)

| Model | Protocol | Accuracy | Macro-F1 | UAR | `ECE` (10-bin) | Brier | Median Latency / Peak RSS |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| `V3.2 Exp5 FP32` (`M0`) | GKF-24 | 69.13% | 66.74% | 67.12% | 0.0529 | 0.4261 | `635.3 ms / 1,042.8 MB` |
| **`M1_V3_4_FusedFast`** | GKF-24 | **64.87%** | **64.06%** | **64.38%** | `0.0406` | `0.4793` | **`39.3 ms / 206.2 MB`** |
| **`M3_PreSerialized_INT8_6L`** *(PyTorch)* | GKF-24 | **77.18%** | **77.22%** | **77.26%** | `0.0422` | **0.3306** | `328.8 ms / 943.4 MB` |
| `M4_V3_3_INT8_8L_Pruned` | GKF-24 | 76.80% | 76.71% | 76.91% | **0.0284** | 0.3385 | — |
| `M3_ONNX_INT8` | GKF-24 | **NOT RUN** | **NOT RUN** | — | — | — | Blocked (`onnx` / `onnxruntime` missing) |

### B. Exploratory Cached `CREMA-D` Sample (`n = 8` 5-Class Clips, `2` Unexposed Actors — Underpowered)
- `M1_Fast_5C` (`Actors 01–16` trained): `62.50%` (`5/8`)
- `M3_INT8_6L` (`Actors 01–16` trained): `50.00%` (`4/8`)
- **Action Required for Next Phase:** Acquire the full ODbL `CREMA-D` archive (`7,442` WAVs, `91` speakers including older-adult actors `>= 55` yrs) in an approved online/mounted storage run, then execute speaker-disjoint evaluation without altering training folds.
