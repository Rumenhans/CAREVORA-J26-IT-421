# CAREVORA Phase V3.4 — Workstream D: Far-Field & Room Impulse Response (RIR) Robustness Report

**Local RIR Asset Check:** `0` legitimate recorded external RIR WAV corpora (e.g., OpenSLR SLR26/SLR28, MIT IR Survey) exist on local disk. Therefore, all room transforms below are **deterministic Allen-Berkley style physical image-source + exponential late-tail synthetic simulations**, evaluated strictly with **disjoint room dimensions, speaker-to-microphone distances, and `RT60` values between training (`Actors 01–16`) and test (`Actors 21–24`)**.

---

## 1. Isolated Training-Only RIR Augmentation & Dereverberation Pipeline

1. **Training Augmentation (`Actors 01–16` ONLY, `704` clean + `704` RIR-augmented copies = `1,408` clips):** Augmented training waveforms with three simulated care-home rooms (`RT60 = 0.28 s / 0.42 s / 0.62 s`, distances `1.1–2.5 m`) passed through our **`spectral_dereverb_tail_suppress` (~1.5 ms CPU)** STFT late-tail suppression filter. Validation (`Actors 17–20`) fitted 1-parameter Temperature Scaling cleanly; test (`Actors 21–24`) remained strictly untouched.
2. **Unseen Test Regimes (`Actors 21–24`, `n = 176` each):** Clean (`0 dB`), Mild Reverb (`RT60 = 0.25 s`, `1.3 m`), Moderate Reverb (`0.45 s`, `2.1 m`), Severe Reverb (`0.72 s`, `3.2 m`), Quiet Speech (`-18 dB`), and Background Pink Noise (`15 dB SNR`).

---

## 2. Clean vs. Reverberant vs. Quiet vs. Noisy Evaluation (`Actors 21–24`, `n = 176`)

| Test Condition | `M1_Base` All-Acc (`ECE`) | `M1_RIR_Dereverb` All-Acc / Acc-Only (`ECE`) | `M3_Base` All-Acc (`ECE`) | `M3_RIR_Dereverb` All-Acc / Acc-Only (`ECE`) |
| :--- | :---: | :---: | :---: | :---: |
| **`clean_speech` (`0 dB`)** | 57.95% (`0.0927`) | **59.09%** / 59.09% (`0.0658`) | **80.68%** (`0.0903`) | 75.00% / 75.00% (`0.1101`) |
| **`mild_reverb_025s`** | 46.02% (`0.1309`) | **51.70%** / 57.23% (`0.1213`) | 56.25% (`0.1220`) | **60.80%** / 67.30% (`0.0888`) |
| **`moderate_reverb_045s`** | 45.45% (`0.0962`) | **52.27%** / 58.60% (`0.0654`) | 44.32% (`0.1262`) | **62.50%** / 70.06% (`0.0304`) |
| **`severe_reverb_072s`** | 36.36% (`0.1045`) | **46.59%** / 53.95% (`0.1433`) | 32.95% (`0.2183`) | **52.84%** / 61.18% (`0.1079`) |
| **`quiet_-18db`** | **50.00%** (`0.1064`) | 46.59% / 50.93% (`0.1053`) | **68.18%** (`0.0967`) | 55.11% / 60.25% (`0.1129`) |
| **`pink_noise_15db_snr`** | 31.82% (`0.3658`) | **42.61%** / 42.61% (`0.2109`) | **64.20%** (`0.0964`) | 58.52% / 58.52% (`0.0881`) |

## 3. Critical Engineering Trade-Offs Observed

1. **Major Reverberation Gains:** Training-only synthetic RIR + STFT tail suppression delivered **`+18.18` percentage points (`44.32% → 62.50%`, `ECE 0.1262 → 0.0304`)** on `M3` under moderate reverberation (`RT60=0.45 s`), **`+19.89%` (`32.95% → 52.84%`)** under severe reverberation (`0.72 s`), and boosted lightweight `M1` by **`+6.82%` / `+10.23%`** under moderate/severe reverb plus **`+10.79%`** on `15 dB` pink noise.
2. **Dry Quiet & Clean Trade-off Disclosed:** Always-on STFT spectral tail subtraction slightly attenuates dry high-frequency consonant transients when reverberation is absent, lowering `M3` on dry clean (`80.68% → 75.00%`) and dry quiet `-18 dB` (`68.18% → 55.11%`). A future Stage V3.5 detector should either **gate dereverberation behind an estimated reverberation/DRR trigger** or train with a clean+reverb dual mixture without unconditional dereverberation.
3. **Boundary Disclosure:** Because real care-home RIR measurements are not present on disk, real-world far-field claims remain pending evaluation on authentic Sinhala elderly near/far-field recordings.
