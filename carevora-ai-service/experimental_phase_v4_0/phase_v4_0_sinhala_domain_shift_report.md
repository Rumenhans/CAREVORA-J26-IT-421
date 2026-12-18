# CAREVORA — Phase V4.0: Sinhala vs. English Acoustic Domain-Shift Analysis Report

**Analysis Scope:** Complete population acoustic inspection across **`2,095` local WAV files** executed read-only via the frozen V3.9 reference feature/QC pipeline (`experimental_phase_v4_0/scripts/run_v4_0_freeze_and_domain_shift.py`; raw output at `outputs/phase_v4_0_domain_shift_metrics.json`).  
**Strict Provenance Separation & Honesty Notice:** Genuine multi-speaker Sinhala elderly speech currently available is **`n = 0` (`INSUFFICIENT_DATA`)**. Existing local Sinhala corpora are strictly quarantined and analyzed separately as **Single-Speaker Human (`n = 499`, 1 speaker)** and **Synthetic Edge-TTS + DSP (`n = 540`)**. **No Sinhala elderly emotion recognition validity is claimed.**

---

## 1. Provenance Inventory & Audio Format Compatibility (`n = 2,095`)

| Tier | Dataset | Provenance Class | Files | Unique Speakers | Sample Rate / Ch / Bits | Usable Speech | Clipped | Amplitude Tiers (Quiet / Normal / Loud) |
| :---: | :--- | :---: | :---: | :---: | :---: | :---: | :---: | :--- |
| **1** | `data/ravdess` (5C) | `ENGLISH_ACTED_HUMAN_24SPK` | `1,056` | `24` | `48 kHz` / `1,052` mono, `4` stereo / `16-bit` | `100.0%` | `0.0%` | `492` quiet / `554` normal / `10` loud |
| **2** | `data/sinhala_emotional` | `SINGLE_SPEAKER_QUARANTINED` | `499` | **`1`** (`SIN_01`) | `16 kHz` / `100%` mono / `16-bit` | `100.0%` | `0.0%` | `27` quiet / `472` normal / `0` loud |
| **3** | `data/sinhala_multispeaker` | `SYNTHETIC_EDGE_TTS_QUARANTINED` | `540` | `8` *(synthetic/DSP tags)* | `16 kHz` / `100%` mono / `16-bit` | `100.0%` | `0.0%` | **`0` quiet** / `540` normal / `0` loud |
| **4** | Genuine Sinhala Elderly | `GENUINE_SINHALA_ELDERLY_HUMAN` | **`0`** | **`0`** | N/A | **`INSUFFICIENT_DATA`** | N/A | Blocked pending V3.8.1 approvals |

---

## 2. Quantitative Acoustic, Prosody, Duration, Loudness & Pause Domain-Shift Matrix

*(Effect sizes compare each quarantined Sinhala bucket against `English RAVDESS [n = 1,056]` using Cohen's $d$ and two-sample Kolmogorov–Smirnov `KS` statistic.)*

| Domain Dimension | Feature | RAVDESS EN Mean (Med.) | Sinhala 1-Spk Human Mean (Med.) | Shift vs EN (`d` / `KS`) | Sinhala Synth TTS Mean (Med.) | Shift vs EN (`d` / `KS`) |
| :--- | :--- | :---: | :---: | :---: | :---: | :---: |
| **Duration** | Total Duration (`s`) | `3.70` (`3.67`) | `4.75` (`4.76`) | **`+3.55`** / `0.927` | `3.46` (`3.41`) | `-0.62` / `0.348` |
| **Duration** | Active Speech (`s`) | `1.61` (`1.58`) | `2.31` (`2.28`) | **`+2.28`** / `0.744` | `2.38` (`2.36`) | **`+2.51`** / `0.781` |
| **Pitch & Prosody** | F0 Mean (`Hz`) | `209.5` (`210.5`) | `238.6` (`227.1`) | `+0.53` / `0.348` | `162.5` (`159.3`) | `-0.90` / `0.458` |
| **Pitch & Prosody** | F0 Range (`semitones`) | `9.58` (`9.00`) | `8.59` (`8.58`) | `-0.29` / `0.127` | **`3.61`** (`3.47`) | **`-1.94`** / `0.865` |
| **Pitch & Prosody** | F0 IQR (`semitones`) | `4.49` (`4.14`) | `4.48` (`4.38`) | `-0.005` / `0.066` | **`1.52`** (`1.47`) | **`-1.89`** / `0.891` |
| **Pitch & Prosody** | F0 Jitter | `0.094` (`0.084`) | `0.037` (`0.034`) | `-1.42` / `0.656` | `0.041` (`0.037`) | `-1.32` / `0.589` |
| **Loudness** | Raw Active RMS | `0.0301` (`0.0134`) | `0.0205` (`0.0212`) | `-0.30` / `0.420` | **`0.0719`** (`0.0606`) | **`+1.10`** / `0.660` |
| **Loudness** | RMS Dynamic Range (`dB`) | `16.88` (`17.10`) | `14.12` (`14.34`) | `-1.34` / `0.527` | `12.80` (`12.97`) | `-1.86` / `0.633` |
| **Loudness** | Crest Factor | `7.88` (`7.58`) | **`3.98`** (`3.90`) | **`-2.27`** / `0.899` | `5.86` (`5.61`) | `-1.12` / `0.465` |
| **Loudness** | Shimmer (`dB`) | `1.53` (`1.53`) | `1.25` (`1.24`) | `-1.23` / `0.482` | `1.26` (`1.18`) | `-1.00` / `0.472` |
| **Silence & Pauses** | Pause Ratio | `0.577` (`0.580`) | `0.521` (`0.526`) | `-0.95` / `0.414` | **`0.318`** (`0.315`) | **`-5.96`** / `0.985` |
| **Silence & Pauses** | Mean Pause (`ms`) | `68.5` (`43.7`) | `83.5` (`75.0`) | `+0.16` / `0.403` | **`30.0`** (`30.0`) | `-0.44` / `0.202` |
| **Silence & Pauses** | Max Pause (`ms`) | `99.4` (`50.0`) | `132.7` (`110.0`) | `+0.24` / `0.400` | **`38.9`** (`30.0`) | `-0.47` / `0.197` |
| **Spectral / Timbre** | Spectral Centroid (`Hz`) | `1,594.9` (`1,583.6`) | **`895.0`** (`901.3`) | **`-3.08`** / `0.940` | `1,032.8` (`1,021.7`) | **`-2.48`** / `0.827` |
| **Spectral / Timbre** | Spectral Rolloff 85% (`Hz`) | `1,514.0` (`1,498.9`) | **`599.2`** (`561.9`) | **`-3.02`** / `0.923` | `636.1` (`601.8`) | **`-2.93`** / `0.899` |
| **Spectral / Timbre** | Low/High Ratio (`dB`) | `+4.92` (`+6.19`) | **`+15.59`** (`+15.30`) | **`+1.59`** / `0.646` | **`+18.19`** (`+18.01`) | **`+2.13`** / `0.913` |
| **Spectral / Timbre** | Spectral Tilt Slope | `-1.74` (`-1.92`) | **`-2.40`** (`-2.45`) | `-1.01` / `0.443` | `-2.78` (`-2.78`) | `-1.71` / `0.850` |
| **Spectral / Timbre** | Harmonicity Mean | `0.748` (`0.753`) | `0.908` (`0.917`) | **`+2.65`** / `0.839` | `0.855` (`0.858`) | `+1.91` / `0.730` |
| **Spectral / Timbre** | MFCC-1 Mean | `+0.04` (`+0.81`) | **`+9.04`** (`+9.04`) | **`+2.37`** / `0.902` | `+5.82` (`+5.77`) | `+1.45` / `0.559` |

---

## 3. Out-of-Domain Model Impact & Critical Research Implications

| Stratified 60-Clip Sample | V3.9 M3 `UNCERTAIN` Abstention Rate | Mean Calibrated Confidence | Mean Top-2 Margin | Observed Predicted Class Collapse |
| :--- | :---: | :---: | :---: | :--- |
| **RAVDESS EN (`n=60`)** | `6.67%` (`4/60`) | `0.8754` | `0.7962` | Balanced (`16 NEU, 11 HAP, 10 ANG, 10 SAD, 9 FEA, 4 UNCERTAIN`) |
| **Sinhala 1-Spk Human (`n=60`)** | **`46.67%`** (`28/60`) | `0.5483` | `0.3087` | **Complete collapse into `SAD` (`26`) + `NEU` (`6`) — `0 ANG`, `0 FEA`, `0 HAP`** |
| **Sinhala Synth TTS (`n=60`)** | **`61.67%`** (`37/60`) | `0.4825` | `0.2131` | **Collapsed into `HAP` (`20`) + `SAD` (`2`) + `FEA` (`1`) — `0 ANG`, `0 NEU`** |

### Key Conclusions
1. **Severe Cross-Domain Spectral & Channel Covariate Shift:** Even real studio Sinhala speech (`Tier 2`) exhibits `|d| > 2.2` shifts in spectral centroid (`-700 Hz`), rolloff (`-915 Hz`), MFCC-1 (`+9.0`), crest factor (`-3.9`), and low/high energy balance (`+10.7 dB`). Because English RAVDESS associates steep low-frequency tilt and low crest factor with sadness/calmness, the English-trained M3 classifier collapses non-abstained predictions entirely onto `SAD`/`NEU`.
2. **Quantitative Proof That Synthetic Edge-TTS Is Invalid as Elderly Human Speech:** `Tier 3` TTS artificially flattens pitch expressivity by `> 60%` (`f0_iqr_st = 1.52 st` vs `4.48–4.49 st` in real humans; `d = -1.89`), eliminates natural pauses (`pause_ratio = 0.318` vs `0.521–0.577`; `d = -5.96`), and compresses loudness into uniform `normal_conversational` (`0/540` quiet clips).
3. **Additional Unmeasured Elderly Presbyphonia Shift Expected:** Real Sri Lankan older adults (`60–85+`) will introduce further shifts beyond `Tier 2` (slower articulation, longer breathing pauses, breathier glottal noise / lower harmonicity, higher jitter/shimmer, dentures/hearing-aid covariates, and residential room reverberation) — reinforcing why genuine ERC-approved Sinhala elderly recordings are irreplaceable.
4. **Audio-Format Compatibility Confirmed:** All `1,039` local Sinhala clips (`16 kHz`, mono, 16-bit PCM) passed V3.9 decoding and speech-presence QC (`100.0%` usable, `0.0%` clipped), confirming zero pipeline format incompatibility.
