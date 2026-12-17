# CAREVORA Phase V3.4 — Final Integrated Research & Engineering Report

> Root mirror of [carevora-ai-service/experimental_phase_v3_4/reports/phase_v3_4_final_research_report.md](carevora-ai-service/experimental_phase_v3_4/reports/phase_v3_4_final_research_report.md). All isolated scripts, reports, metrics, visualizations, and Sinhala IRB draft documents reside inside `carevora-ai-service/experimental_phase_v3_4/`.

**Status:** Completed in strict isolation under `carevora-ai-service/experimental_phase_v3_4/`  
**Production Locks:** `DEFAULT_VOICE_PIPELINE = "legacy"`, `pilot_enabled = false`, `16/16` protected SHA-256 digests unchanged, `33/33` regression tests passing (`0` failures, `0` skips), **zero production deployment**.

---

## 1. Executive Summary of Workstreams A–F

| Workstream | Outcome | Headline Measured Metrics |
| :--- | :---: | :--- |
| **A. M3 ONNX & Pre-Serialization** | `Pre-Ser. VERIFIED` / `ONNX BLOCKED` | `onnx`/`onnxruntime` missing offline (`OnnxExporterError`). Built real **`M3_PreSerialized_INT8_6L`** (`78.72 MB` vs `364.33 MB`, **-78.4% disk**; steady RSS `829.17 MB` vs `1,064.15 MB`, **-235 MB RAM**; Peak `943.37 MB` vs `1,142.39 MB`; **`328.84 ms` median CPU**; **`100.0%` agreement / `0.0` KL** vs Eager INT8; `81.25%` Actors 21–24). |
| **B. M1 Lightweight Optimization** | **`VERIFIED`** | Confirmed exact 5-class schema (`ANG, FEA, HAP, NEU, SAD`, zero `DIS`). Fused batched F0 + single-pass STFT cut **median CPU latency by `35.9%` (`61.34 ms → 39.31 ms`, P95 `43.63 ms`)**, steady/peak RSS **`188.68 / 206.21 MB`**, `1.98 MB` disk, lifting `GroupKFold-24` slightly (`64.20% → 64.87%`). |
| **C. Full CREMA-D Validation** | **`BLOCKED`** *(Missing Full Data)* | Local cache holds only **`10 / 7,442` clips (`2 / 91` speakers)**. Full CREMA-D validation NOT run (`0` fabricated scores). Exploratory `n=8` sanity check strictly segregated (`M1=62.5%`, `M3=50.0%`). |
| **D. Far-Field & RIR Robustness** | **`VERIFIED`** *(Synthetic Disjoint RIR)* | `0` recorded RIR WAV datasets locally; trained strictly on `Actors 01–16` synthetic RIR + `1.5 ms` STFT tail suppression and tested on unseen rooms (`Actors 21–24`). Moderate `0.45 s` reverb: **`M3 44.32% → 62.50%` (+18.2%)**, **`M1 45.45% → 52.27%` (+6.8%)**; Severe `0.72 s` reverb: **`M3 32.95% → 52.84%` (+19.9%)**, **`M1 36.36% → 46.59%` (+10.2%)**. Trade-off: unconditional dereverb softened dry clean (`M3 80.68% → 75.00%`) & dry `-18 dB` (`68.18% → 55.11%`). |
| **E. Sinhala Elderly Dataset Prep** | **`DRAFT READY`** | `real_sinhala_elderly_human_clips = 0`. Created full 7-document IRB/ERC-ready draft collection framework (`sinhala_collection_docs/01..07`) covering `25–40+` speaker stratification, consent, privacy, `72h` erasure, metadata JSON schema, & blinded double annotation manual. |
| **F. Cross-Language Feasibility** | **`VERIFIED`** | Empirical acoustic shift explains English `M3` `18.04%` zero-shot score on `SIN_01` (`-2.403` vs `-1.739` spectral tilt; TTS `f0_iqr_st = 1.521` unnatural). Recommends low-resource calibrated `M1` baseline + future `XLS-R-300M` (128-language incl. Sinhala) adaptation once IRB data exists. |

---

## 2. Direct Answers to Section 12 Final Evaluation Questions

1. **Can M3 run successfully with ONNX INT8?** **`NOT YET RUN (Blocked Offline)`** — `onnx`/`onnxruntime` absent (`OnnxExporterError`). Reproducible script saved; PyTorch **`M3_PreSerialized_INT8_6L`** verified at `100%` INT8 parity.
2. **How much RAM was saved?** **`-234.98 MB` steady (`1,064.15 → 829.17 MB`), `-199.02 MB` Peak (`1,142.39 → 943.37 MB`), `-78.4%` disk (`364.33 → 78.72 MB`)** vs Eager INT8 (`M1` stays `188.68 / 206.21 MB`).
3. **How much CPU latency was reduced?** `M3`: **`328.84 ms` median** (`-48%` vs V3.2 `Exp5 FP32 12L`'s `635.3 ms`); `M1`: **`39.31 ms` median (`-35.9%` vs V3.3 `M1`'s `61.34 ms`)**.
4. **Does M3 retain its predictive performance?** **Yes** (`100.0%` agreement / `0.0` KL vs Eager INT8; `81.25%` Actors 21–24; `77.18%` GKF-24).
5. **Is M1 still the better lightweight option?** **Yes** (`4.6×` lower Peak RSS, `8.4×` faster CPU, `39.8×` smaller artifact).
6. **What do the full CREMA-D results show?** **`BLOCKED`** — only `10 / 7,442` clips locally; full validation requires downloading the full 91-speaker ODbL corpus.
7. **Has far-field robustness improved?** **Yes under synthetic disjoint RIR evaluation** (`M3 +18.2%` at `0.45 s` / `+19.9%` at `0.72 s`), requiring conditional dereverb gating to protect dry speech + real-room elderly confirmation.
8. **What limitations remain for Sinhala elderly speech?** `n = 0` genuine Sinhala elderly clips, `18.04%` cross-lingual zero-shot on `SIN_01`, missing offline `onnxruntime`/`XLS-R`, and missing full `CREMA-D`.
9. **Is the dataset collection framework ready for ethics review?** **Yes (strictly as a `[DRAFT]` submission package)** awaiting PI, statistical, and IRB/ERC approval.
10. **Is CAREVORA ready for real Sinhala elderly pilot deployment?** **No** — ready only for IRB/ERC review and Phase V3.5 isolated dependency/data steps. Production stays locked on `legacy` (`pilot_enabled: false`).
