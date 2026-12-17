# CAREVORA Phase V3.5 — Final Research & Engineering Evaluation Report

**Isolation Directory:** `carevora-ai-service/experimental_phase_v3_5/`  
**Production Locks:** `DEFAULT_VOICE_PIPELINE = "legacy"`, `pilot_enabled = false`, `16/16` SHA-256 hashes unchanged, `33/33` regression tests passed (`11.400s`), **zero production deployment**.

---

## 1. Task Classification Matrix

| Workstream / Objective | Classification | Evidence Summary |
| :--- | :---: | :--- |
| **B. Dependency Provisioning (`experimental_phase_v3_5/.venv`)** | **`VERIFIED`** | Installed `onnx 1.23.2`, `onnxscript 0.7.2`, `onnx_ir 1.2.0`, `onnxruntime 1.32.0`, `psutil 7.2.2` cleanly in isolated `.venv` without touching global Python (`torch 2.14.0+cpu`, `transformers 5.17.0`, `librosa 1.0.0`, `sklearn 1.6.1`). |
| **C. M3 ONNX INT8 Verification** | **`VERIFIED`** | Exported 6-layer Wav2Vec2 to ONNX FP32 (`197.90 MB`) & dynamically quantized linear ops to INT8 (`75.37 MB`). Executed on `CPUExecutionProvider`: `92.61%` agreement vs PyTorch INT8 / `94.89%` vs FP32, `81.25%` Acc (`0.0995` ECE) on Actors 21–24, **`300.50 ms` median CPU**, **`686.76 MB` Peak RSS** (`-457.31 MB` vs Eager PyTorch). |
| **D. Full CREMA-D Dataset Provisioning** | **`BLOCKED`** | Verified upstream `ODbL v1.0` license and `7,442`-clip / `91`-speaker manifest (`12` actors >=55 yrs). Full `606.16 MB` WAV/Parquet transfer blocked by `14.5–21.9 KB/s` WAN link (`3.9–11.6 hrs`). Cached `10` clips (`2` speakers) NOT substituted. |
| **E. Speaker-Independent Evaluation** | **`PARTIALLY VERIFIED`** *(RAVDESS Complete; Full CREMA-D Blocked)* | On `RAVDESS GroupKFold-24` (`n=1,056`, 24 speakers, zero overlap): `M3_ONNX_INT8_6L` = **`77.37%`** (`CI [0.7254, 0.8182]`, `0.0308` ECE), `M3_PT_INT8_6L` = **`77.08%`**, `M4_INT8_8L` = **`76.70%`**, `M1_FusedFast` = **`64.87%`** (`38.18 ms`, `207.39 MB`). CREMA-D full speaker-independent eval blocked cleanly. |
| **F. RIR Robustness Verification** | **`VERIFIED`** *(Synthetic Disjoint Rooms)* | Reproduced strong reverb gains on `Actors 21–24` (`M3_ONNX` `46.02% → 67.05%` at `0.45 s`; `32.95% → 62.50%` at `0.72 s`; `M1` `+14.78%` / `+15.34%`). Val-tuned blind reverb gate resolved dry penalties: `clean` `80.68% → 84.66%` (`2.27%` trigger) and `quiet -18 dB` recovered `+7.96%` (`58.52% → 66.48%`). |
| **G. Sinhala Research Preparation** | **`PARTIALLY VERIFIED`** *(Draft Ready; No XLS-R / No Real Clips)* | Verified all 7 V3.4 `[DRAFT]` IRB docs unchanged; **`real_sinhala_elderly_human_clips = 0`**; `facebook/wav2vec2-xls-r-300m` is not cached locally (`present: false`). Existing `SIN_01` single-speaker shift (`-2.403` vs `-1.739` spectral tilt) requires real multi-speaker Sinhala elderly collection post-IRB. |
| **I. Final Safety Checks** | **`VERIFIED`** | `DEFAULT_VOICE_PIPELINE == "legacy"`, `pilot_enabled == false`, `16/16` protected SHA-256 hashes exact match, `33/33` unit/safety tests passed (`11.400s`). |

---

## 2. Final Section J Decision Answers

1. **Does M3 ONNX INT8 work on CPU?**
   **Yes (`VERIFIED`).** `M3_ONNX_INT8_6L` executes deterministically on `onnxruntime 1.32.0` (`CPUExecutionProvider`) across variable sequence lengths, achieving `92.61%` prediction agreement (`0.0127` KL) with PyTorch INT8, `94.89%` agreement (`0.0092` KL) with FP32, `81.25%` accuracy on frozen Actors 21–24, **`77.37%` accuracy / `0.7725` Macro-F1 / `0.0308` ECE** on `GroupKFold-24`, and `300.50 ms` median (`327.73 ms` P95) CPU latency. *Operational note:* long-lived single-process execution >2,000 dynamic-length ORT calls hit Windows C++ heap `bad allocation`; bounded session recycling or worker rotation (`<=200–500` clips) eliminates this completely.
2. **Has memory usage improved?**
   **Yes, substantially.** Switching `M3` to **`M3_ONNX_INT8_6L`** cut Peak RSS by **`457.31 MB` (`-40.0%`, `1,144.07 → 686.76 MB`)** vs Eager PyTorch INT8 (`-380.46 MB` vs Pre-Serialized PyTorch INT8 `1,067.22 MB`, and `-606.40 MB` vs `M4` 8L `1,293.16 MB`), while cutting serialized disk size by **`78.4%` (`364.33 → 78.87 MB`)**. `M1_V3_4_FusedFast` stays lowest overall at **`207.39 MB` Peak RSS / `187.69 MB` steady / `38.18 ms` median latency**.
3. **Is full CREMA-D validation complete?**
   **No (`BLOCKED`).** While upstream `ODbL v1.0` licensing, `91`-speaker demographics (`12` actors >=55 yrs), and `7,442`-clip manifest integrity were verified, downloading the `606.16 MB` audio corpus was blocked by `14.5–21.9 KB/s` WAN bandwidth constraints. The `10` cached clips were strictly segregated and not substituted.
4. **Do M1 and M3 improvements generalize across speakers?**
   **Yes on `RAVDESS` (`n = 24` speakers, zero overlap)** — `M3_ONNX_INT8_6L` reached `77.37%` (`95%` speaker-clustered CI `[72.54%, 81.82%]`, `p = 0.000088` over `M1`'s `64.87%` `[60.42%, 69.60%]`, and parity with heavier `M4` `76.70%` at `p = 0.6836`). **Not yet generalized across external multi-accent corpora (`CREMA-D`) or Sinhala elderly speakers (`n = 0`).**
5. **Are RIR improvements reproducible?**
   **Yes on controlled synthetic RIR benchmarks.** Both `M1` (`+14.78%` moderate / `+15.34%` severe) and `M3_ONNX_INT8` (`+21.03%` / `+29.55%`) cleanly reproduced reverberation gains across unseen rooms (`Actors 21–24`), and the Val-tuned blind reverb gate resolved the dry clean (`84.66%`) and quiet `-18 dB` (`+7.96%` recovery to `66.48%`) trade-offs. Remaining caveat: stationary `15 dB` pink noise triggers the simple envelope-persistence gate (`94.89%`), and real care-home RIR testing remains unverified.
6. **Is Sinhala elderly data collection ready for ethics review?**
   **Yes.** All seven V3.4 `[DRAFT]` protocol, PIS, consent, recording QC, blinded double annotation, schema, and `72h`-erasure ethics governance documents remain intact (`0` clips collected prematurely) and await IRB/ERC review.
7. **Is CAREVORA ready for the next research stage?**
   **Yes — for IRB/ERC ethics submission, offline pre-staging of full `CREMA-D` and `wav2vec2-xls-r-300m`, and consented Stage 1 Sinhala elderly audio collection**, with **NO production model changes or pilot rollout permitted yet**.
