# CAREVORA — Phase V4.1: Sinhala Acoustic Feature Engineering, SAD-vs-NEU Investigation & Synthetic Quiet/RIR Ablation

**Feature Module:** [sinhala_acoustic_features_v4_1.py](file:///c:/Users/HP/Downloads/CAREVORA-J26-IT-421-main%20(1)/CAREVORA-J26-IT-421-main/carevora-ai-service/experimental_phase_v4_1/engine/sinhala_acoustic_features_v4_1.py)  
**Source Metrics JSON:** [phase_v4_1_evaluation_results.json](file:///c:/Users/HP/Downloads/CAREVORA-J26-IT-421-main%20(1)/CAREVORA-J26-IT-421-main/carevora-ai-service/experimental_phase_v4_1/outputs/phase_v4_1_evaluation_results.json)  
**Audio Policy Compliance:** Exact `0.0`-drift parity on the base 198D V3.9 vector (`test_01` verified), single-channel `16 kHz` PCM reference preprocessing with DC-offset removal only, **zero test-time fixed-RMS gain matching**, **zero 65 Hz high-pass filtering**, and **zero aggressive test-time dereverberation**.

---

## 1. The 18 New Phase V4.1 Sinhala-Aware & SAD-vs-NEU Acoustic Features (`198D -> 216D`)

To preserve backward comparability with V3.9 while targeting Sinhala vowel-formant dynamics, glottal breathiness (relevant both to sadness and future elderly presbyphonia), speech tempo, and second-half utterance energy decay, Phase V4.1 appends `18` principled features directly onto the `198D` vector (`216D` total):

1. **Formant-Band Centroid Proxies (`6` dims):** `f1_proxy_mean_hz`, `f1_proxy_std_hz`, `f2_proxy_mean_hz`, `f2_proxy_std_hz`, `f3_proxy_mean_hz`, and vowel-articulation contrast `f2_f1_ratio_mean`.
2. **Glottal Voice Quality (`1` dim):** `h1_h2_glottal_proxy_db` (log-power ratio of first-to-second harmonic bands around utterance median $F_0$ — tracks breathy vs. pressed phonation).
3. **Speech Tempo (`2` dims):** `syllable_nucleus_rate_hz` (smoothed loudness-envelope peaks spaced $\ge 120\text{ ms}$ over total clip duration) and `speech_articulation_rate_hz` (nuclei per active speech second).
4. **Temporal Utterance-Half Trajectories (`3` dims):** `energy_half_delta_db`, `f0_half_delta_st`, and `centroid_half_delta_hz` (second half minus first half of voiced frames — tracks late-utterance drooping/decay).
5. **Voiced Continuity & Spectral Shape (`6` dims):** `voiced_seg_mean_ms`, `voiced_seg_max_ms`, `frame_energy_entropy`, `spectral_kurtosis_mean`, `zcr_iqr`, and `low_energy_voiced_ratio`.

---

## 2. Quantitative SAD vs. NEU Separability & Cross-Domain Sinhala Acoustic Shift

*(RAVDESS `SAD [n=192]` vs. `NEU [n=288]` separability; plus quarantined `Sinhala 1-Spk Human [n=100 sample]` and `Sinhala Synth Edge-TTS [n=100 sample]` vs. `RAVDESS EN [n=1,056]`.)*

| # | V4.1 New Feature | RAVDESS `SAD` Med. | RAVDESS `NEU` Med. | `SAD vs NEU` Cohen's $d$ (`KS`) | RAVDESS All Med. | Sinhala 1-Spk Med. (`d` vs EN) | Sinhala TTS Med. (`d` vs EN) |
| :-: | :--- | :---: | :---: | :---: | :---: | :---: | :---: |
| 1 | `h1_h2_glottal_proxy_db` | `-1.012` | `+1.041` | **`-0.6823`** (`0.3056`) | `-0.584` | `+11.167` (**`+1.703`**) | `+1.730` (`+0.537`) |
| 2 | `energy_half_delta_db` | `-0.420` | `-1.591` | **`+0.5424`** (`0.3090`) | `-0.250` | `-0.289` (`-0.057`) | `-2.508` (`-0.969`) |
| 3 | `speech_articulation_rate_hz` | `5.103` | `4.762` | **`+0.4430`** (`0.2517`) | `5.096` | `5.392` (`+0.368`) | `4.962` (`-0.051`) |
| 4 | `spectral_kurtosis_mean` | `29.685` | `31.497` | **`-0.4420`** (`0.1840`) | `26.934` | `34.920` (`+0.984`) | `42.775` (**`+2.154`**) |
| 5 | `frame_energy_entropy` | `0.760` | `0.770` | **`-0.4261`** (`0.1997`) | `0.757` | `0.823` (**`+1.874`**) | `0.873` (**`+3.322`**) |
| 6 | `zcr_iqr` | `0.055` | `0.047` | **`+0.3822`** (`0.1962`) | `0.061` | `0.039` (`-0.688`) | `0.029` (`-1.046`) |
| 7 | `syllable_nucleus_rate_hz` | `2.215` | `2.101` | `+0.3014` (`0.1806`) | `2.189` | `2.423` (`+0.743`) | `3.425` (**`+3.387`**) |
| 8 | `low_energy_voiced_ratio` | `0.134` | `0.108` | `+0.2878` (`0.1510`) | `0.153` | `0.136` (`-0.117`) | `0.109` (`-0.386`) |
| 9 | `f3_proxy_mean_hz` | `3002.5` | `2993.6` | `+0.1985` (`0.1510`) | `2998.3` | `3097.7` (`+0.587`) | `2933.3` (`-0.613`) |
| 10 | `f2_proxy_std_hz` | `315.4` | `319.5` | `-0.1965` (`0.1059`) | `328.7` | `369.1` (`+0.811`) | `285.6` (`-0.782`) |
| 11 | `f0_half_delta_st` | `1.839` | `1.529` | `+0.1950` (`0.1424`) | `1.947` | `0.846` (`-0.329`) | `0.353` (`-0.687`) |
| 12 | `voiced_seg_max_ms` | `510.0` | `540.0` | `-0.1754` (`0.0990`) | `560.0` | `780.0` (`+0.512`) | `1235.0` (**`+1.850`**) |
| 13 | `voiced_seg_mean_ms` | `282.3` | `277.1` | `-0.1445` (`0.0747`) | `312.3` | `425.2` (`+0.254`) | `675.8` (**`+1.625`**) |
| 14 | `f1_proxy_std_hz` | `103.5` | `105.7` | `-0.1176` (`0.0938`) | `114.5` | `126.6` (`+0.152`) | `74.9` (**`-1.631`**) |
| 15 | `centroid_half_delta_hz` | `-813.2` | `-834.1` | `+0.1092` (`0.1302`) | `-755.6` | `-13.2` (**`+1.989`**) | `+49.7` (**`+2.098`**) |
| 16 | `f1_proxy_mean_hz` | `443.4` | `448.5` | `+0.0445` (`0.0816`) | `462.3` | `394.4` (**`-1.355`**) | `405.0` (`-1.206`) |
| 17 | `f2_f1_ratio_mean` | `3.905` | `3.881` | `-0.0311` (`0.0955`) | `3.856` | `4.590` (**`+1.823`**) | `4.015` (`+0.644`) |
| 18 | `f2_proxy_mean_hz` | `1604.2` | `1601.3` | `+0.0264` (`0.0625`) | `1615.7` | `1624.4` (`+0.265`) | `1563.7` (`-0.617`) |

### Key Acoustic Findings
1. **Glottal Voice Quality (`H1-H2`) & Temporal Energy Contour Drive `SAD vs. NEU` Separation:**
   - `h1_h2_glottal_proxy_db` (`|d| = 0.682`, `KS = 0.306`) and `energy_half_delta_db` (`|d| = 0.542`, `KS = 0.309`) show moderate-to-strong statistical separation between `SAD` and `NEU`, followed by articulation rate (`0.443`), spectral kurtosis (`-0.442`), energy entropy (`-0.426`), and `zcr_iqr` (`+0.382`).
   - Downstream classification impact (Section 3 & Section 5 reports): Including these 18 features plus a dedicated `SAD`-focused HGB sub-estimator lifted 100%-coverage **`SAD` Recall from `64.06%` (`Arch_1`) to `66.15%` (`Arch_4`, `+2.09 pp`)**, cutting `SAD -> NEU` misses from **`39 -> 32` (`-17.9%`)**, though at a modest trade-off in `NEU -> SAD` false positives (`44 -> 55`).
2. **Severe Cross-Language & Recording-Channel Shift Confirmed in New Formant/Glottal Space:**
   - Even genuine studio Sinhala speech (`data/sinhala_emotional`, 1 speaker) shifts by `|d| > 1.35` on five of the 18 new features (`centroid_half_delta_hz` `+1.99`, `frame_energy_entropy` `+1.87`, `f2_f1_ratio_mean` `+1.82`, `h1_h2_glottal_proxy_db` `+1.70`, `f1_proxy_mean_hz` `-1.36`), reinforcing why an English-trained classifier MUST trigger `OUT_OF_DOMAIN` rather than emit uncalibrated Sinhala emotion predictions.
3. **Further Proof Against Synthetic Edge-TTS:**
   - Synthetic Sinhala Edge-TTS produces unnaturally long uninterrupted voiced segments (`voiced_seg_max_ms = 1,235 ms` vs. `560–780 ms` in humans, `d = +1.85`), robotic syllable rate (`3.42 Hz`, `d = +3.39`), compressed F1 variation (`74.9 Hz`, `d = -1.63`), and hyper-uniform energy entropy (`0.873`, `d = +3.32`).

---

## 3. Separate `SYNTHETIC_DEV_ONLY` Quiet, Reverb & Noise Training-Only Augmentation Ablation

> **STRICT PROVENANCE WARNING (`SYNTHETIC_DEV_ONLY`):** Trained strictly on RAVDESS Actors `01–16` (`n = 704` clean vs. `704 clean + 704 synthetic RIR/quiet/noise` copies reused from V3.5 cached chunks) and evaluated on **development-exposed RAVDESS Actors `21–24`** (`n = 176` clips per condition) using **raw unmodified test audio** (zero test-time gain matching, zero 65 Hz HPF, zero test-time dereverberation). **NOT virgin external test and NOT real elderly speech.**

| Stress Condition (`n = 176` each, Raw Test Audio) | Clean-Trained Acc. | Clean-Trained Macro-F1 | Clean-Trained `SAD` Recall | Train-Only RIR-Aug Acc. | Train-Only RIR-Aug Macro-F1 | Train-Only RIR-Aug `SAD` Recall | Accuracy $\Delta$ | `SAD` Recall $\Delta$ |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| `clean_speech` | `80.68%` | `0.8079` | `84.38%` | **`85.80%`** | **`0.8516`** | `75.00%` | `+5.12 pp` | `-9.38 pp` |
| `quiet_-18db` | **`70.45%`** | **`0.6849`** | **`78.12%`** | `67.05%` | `0.6536` | `50.00%` | `-3.40 pp` | `-28.12 pp` |
| `mild_reverb_025s` | `58.52%` | `0.5322` | **`62.50%`** | **`66.48%`** | **`0.6024`** | **`9.38%`** | `+7.96 pp` | **`-53.12 pp`** |
| `moderate_reverb_045s` | `45.45%` | `0.3833` | **`84.38%`** | **`61.93%`** | **`0.5627`** | **`12.50%`** | `+16.48 pp` | **`-71.88 pp`** |
| `severe_reverb_072s` | `32.95%` | `0.1971` | **`62.50%`** | **`55.68%`** | **`0.4873`** | **`3.12%`** | `+22.73 pp` | **`-59.38 pp`** |
| `pink_noise_15db_snr` | **`66.48%`** | **`0.6348`** | **`40.62%`** | `63.64%` | `0.5797` | `18.75%` | `-2.84 pp` | `-21.87 pp` |

### Critical Engineering Lesson Discovered
- **Why Aggregate Metrics Alone Would Have Misled Us:** Training-time RIR augmentation yielded dramatic overall accuracy & Macro-F1 gains under reverberation (`+7.96 pp` mild, `+16.48 pp` moderate, `+22.73 pp` severe) and even `+5.12 pp` on clean speech.
- **Hidden Per-Class Safety Failure Exposed:** However, because V3.5's cached RIR training chunks had spectral-subtraction dereverberation applied during training augmentation while test audio remained raw (`dereverb=False`), the resulting spectral-envelope mismatch caused **`SAD` recall to collapse to `3.12%–12.50%` under reverb**, and unaugmented `-18 dB` quiet speech dropped `-3.40 pp`.
- **Actionable Design Rule for Post-ERC Sinhala Elderly Research:** Any future training-time quiet/RIR/noise augmentation MUST: (1) include pure anechoic quiet-gain (`-18 dB`) copies without dereverberation, (2) keep training and test preprocessing strictly identical (no train-only dereverb mismatch), and (3) enforce per-class `SAD` and `FEA` recall floors during validation selection.
