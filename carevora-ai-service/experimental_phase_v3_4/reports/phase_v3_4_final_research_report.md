# CAREVORA Phase V3.4 — Final Integrated Research & Engineering Report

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

1. **Can M3 run successfully with ONNX INT8?**  
   **`NOT YET RUN (Blocked Offline)`** — `onnx`, `onnxscript`, and `onnxruntime` are not installed (`OnnxExporterError: Module onnx is not installed!`). Reproducible exporter/verifier provided in `scripts/export_and_verify_onnx_ready.py`. Meanwhile, **`M3_PreSerialized_INT8_6L`** in PyTorch achieved deterministic INT8 execution (`100.0%` match to Eager INT8).
2. **How much RAM was saved?**  
   Switching from `M3_PyTorch_Eager_INT8_6L` to **`M3_PreSerialized_INT8_6L`** saved **`234.98 MB` steady-state RSS (`1,064.15 → 829.17 MB`)**, **`199.02 MB` Peak RSS (`1,142.39 → 943.37 MB`)**, and **`285.61 MB` disk (`364.33 → 78.72 MB`, `-78.4%`)**. (`M1_V3_4_FusedFast` remains lowest at `188.68 MB` steady / `206.21 MB` Peak.)
3. **How much CPU latency was reduced?**  
   - **`M3`:** `421.63 ms` (FP32 6L) / `342.25 ms` (Eager INT8) → **`328.84 ms` median (`370.34 ms` P95)** for `M3_PreSerialized_INT8_6L` (`-48%` vs V3.2 `Exp5 FP32 12L`'s `635.3 ms`).  
   - **`M1`:** `61.34 ms` → **`39.31 ms` median (`43.63 ms` P95, `-35.9%`)**.
4. **Does M3 retain its predictive performance?**  
   **Yes.** `M3_PreSerialized_INT8_6L` reproduces Eager INT8 at **`100.0%` prediction agreement / `0.0` KL divergence** (`81.25%` Actors 21–24, `77.18%` GKF-24) and matches FP32 6L cleanly (`93.18%` agreement, `81.25%` vs `80.68%` Actors 21–24).
5. **Is M1 still the better lightweight option?**  
   **Yes, unequivocally.** `M1_V3_4_FusedFast` uses **4.6× less Peak RSS (`206.2 MB` vs `943.4 MB`)**, **8.4× lower latency (`39.3 ms` vs `328.8 ms`)**, **`39.8×` smaller artifact (`1.98 MB` vs `78.72 MB`)**, and maintains competitive stability in reverberation (`52.27%` at `0.45 s`).
6. **What do the full CREMA-D results show?**  
   **Unavailable / Not Reported (`BLOCKED`).** Only `10 / 7,442` clips exist locally (`n=2` speakers). Full `91`-speaker validation remains an essential future external milestone.
7. **Has far-field reverberation robustness improved?**  
   **Yes under controlled synthetic evaluation** (`M3 +18.2%` at `RT60=0.45 s` and `+19.9%` at `0.72 s`; `M1 +6.8%` / `+10.2%`), while noting (a) real-room far-field human validation is still pending, and (b) unconditional dereverberation hurts dry clean/quiet speech slightly unless conditionally gated.
8. **What limitations remain for Sinhala elderly speech?**  
   **Zero genuine Sinhala elderly clips (`n = 0`)**, poor English cross-lingual zero-shot (`18.04%` on `SIN_01`), lack of `onnxruntime`/`wav2vec2-xls-r-300m` in offline storage, full `CREMA-D` absence, and no clinical ground-truth linkage yet.
9. **Is the dataset collection framework ready for ethics review?**  
   **Yes (as a `[DRAFT]` IRB/ERC submission package).** All 7 documents (`protocol, PIS, consent, QC instructions, blinded annotation manual, JSON metadata schema, storage/72h-erasure checklist`) are complete and await institutional/supervisor review.
10. **Is CAREVORA ready for real Sinhala elderly pilot deployment?**  
   **No.** CAREVORA is ready for **IRB/ERC submission, offline dependency provisioning (`onnxruntime`, full `CREMA-D`, `XLS-R`), and Stage 1 consented data collection**, NOT live clinical or production Sinhala elderly rollout. Production remains safely locked to `DEFAULT_VOICE_PIPELINE = "legacy"` and `pilot_enabled = false`.
