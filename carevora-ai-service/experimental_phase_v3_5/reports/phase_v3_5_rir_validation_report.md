# CAREVORA Phase V3.5 — Synthetic RIR Robustness & Clean/Quiet Trade-Off Validation Report

**Status:** **`VERIFIED` *(On Controlled Synthetic RIR Benchmark; Real Far-Field Elderly Validation Pending IRB)* **  
**Strict Isolation & Non-Leakage:** Synthetic Room Impulse Responses (Allen–Berkley image-source + late exponential decay) were applied strictly to `Actors 01–16` training (`704` clean + `704` RIR copies = `1,408`), blind dereverb-gate thresholding (`0.21524`) was tuned exclusively on `Actors 17–20` validation (`dry median = 0.0094` vs `0.42 s reverb median = 0.4211`), and all 6 stress regimes were evaluated on disjoint `Actors 21–24` (`n = 176`) rooms/distances.

---

## 1. Comprehensive 6-Regime Results: Clean vs. Unconditional Dereverb vs. Blind Reverb Gate

| Condition (`Actors 21–24`, `n = 176`) | Gate Trigger Rate | `M1_Base` All-Acc (`MF1`) | `M1_RIR + Uncond.` (`ECE`) | `M1_RIR + Gate` (`ECE`) | `M3_ONNX_Base` All-Acc (`MF1`) | `M3_ONNX_RIR + Uncond.` (`ECE`) | `M3_ONNX_RIR + Gate` (`ECE`) |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **`clean_speech` (`0 dB`)** | `2.27%` | 56.82% (`0.552`) | 59.09% (`0.0662`) | **60.23%** (`0.0722`) | 80.68% (`0.808`) | 81.25% (`0.1554`) | **84.66%** (`0.1358`) |
| **`mild_reverb_025s`** | `79.55%` | 47.73% (`0.408`) | **57.39%** (`0.0735`) | 56.82% (`0.0741`) | 59.09% (`0.536`) | **65.91%** (`0.0613`) | 65.34% (`0.0797`) |
| **`moderate_reverb_045s`** | `100.00%` | 42.61% (`0.328`) | **57.39%** (`0.0926`) | **57.39%** (`0.0926`) | 46.02% (`0.387`) | **67.05%** (`0.0617`) | **67.05%** (`0.0617`) |
| **`severe_reverb_072s`** | `100.00%` | 37.50% (`0.284`) | **52.84%** (`0.1686`) | **52.84%** (`0.1686`) | 32.95% (`0.198`) | **62.50%** (`0.0944`) | **62.50%** (`0.0944`) |
| **`quiet_-18db`** | `2.27%` | **51.14%** (`0.473`) | 49.43% (`0.0852`) | **51.14%** (`0.1325`) | **71.02%** (`0.690`) | 58.52% (`0.1106`) | **66.48%** (`0.0761`) |
| **`pink_noise_15db_snr`** | `94.89%` | 32.39% (`0.254`) | **44.89%** (`0.1933`) | **44.89%** (`0.1906`) | **66.48%** (`0.635`) | 64.77% (`0.0662`) | 64.77% (`0.0780`) |

---

## 2. Investigation of Clean-Speech & Quiet-Speech Trade-Offs

1. **Reverberation Robustness Reproduced Cleanly on `M3_ONNX_INT8_6L` & `M1`:**
   - Under unseen **`moderate_reverb_045s`**, `M3_ONNX` jumped **`+21.03%` (`46.02% → 67.05%`, `ECE 0.0904 → 0.0617`)** and `M1` jumped **`+14.78%` (`42.61% → 57.39%`)**.
   - Under unseen **`severe_reverb_072s`**, `M3_ONNX` jumped **`+29.55%` (`32.95% → 62.50%`, `ECE 0.2085 → 0.0944`)** and `M1` jumped **`+15.34%` (`37.50% → 52.84%`)**.
2. **Dry Clean & Quiet Trade-Off Mitigation via Blind Reverb Gate:**
   - **On `clean_speech` (`0 dB`):** The Val-tuned envelope-persistence gate fired on only **`2.27%`** of dry utterances, lifting `M3_ONNX` to **`84.66%` (`+3.98%` over Clean Base `80.68%` and `+3.41%` over Uncond. `81.25%`)**, and `M1` to **`60.23%`** (`+3.41%` over Clean Base).
   - **On `quiet_-18db`:** Applying `spectral_dereverb_tail_suppress` unconditionally dropped `M3_ONNX` by **`-12.50%` (`71.02% → 58.52%`)** and `M1` by `-1.71%` (`51.14% → 49.43%`). Gating dereverberation behind the blind tail detector (`2.27%` false trigger) **recovered `+7.96%` on `M3_ONNX` (`58.52% → 66.48%`, `ECE 0.0761`)** and **100% of the loss on `M1` (`51.14%`)**.
3. **Identified Remaining Limitations:**
   - **Broadband Stationary Noise False-Gating:** Under `pink_noise_15db_snr`, stationary noise floor lifts the 25th-percentile RMS envelope, triggering the dereverberation gate on `94.89%` of clips (`M3_ONNX` `-1.71%` vs Clean Base, while `M1` still improves `+12.50%` via RIR/noise mix training). A future SNR-aware spectral-flatness discriminator should suppress dereverberation when stationary noise exceeds room-tail decay.
   - **Reverb vs. `SAD` Recall Sensitivity:** Under moderate/severe reverberation, `M3_ONNX` `SAD` recall drops from `84.38%` (clean) to `34.38%–37.50%` because late-tail attenuation softens quiet sadness pauses.
   - **Synthetic Scope Boundary:** Synthetic RIR simulation does not represent real recorded Sinhala elderly care-home acoustics or microphone-hardware transfer functions.
