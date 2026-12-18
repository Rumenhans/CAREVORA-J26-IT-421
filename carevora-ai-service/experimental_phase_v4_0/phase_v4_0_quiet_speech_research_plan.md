# CAREVORA — Phase V4.0: Quiet-Speech & Far-Field Robustness Research Plan

**Design Constraints (Strictly Preserved from V3.6.1 & V3.9):**
- **NO** unconditional fixed-RMS gain matching in the primary inference pipeline (V3.6.1: dropped M3 clean accuracy `77.5% -> 65.0%`).
- **NO** 65 Hz high-pass filtering in the primary inference pipeline (V3.6.1: dropped M3 accuracy `77.5% -> 72.5%`).
- **NO** hand-crafted prosody override rules that collapse SAD recall.
- All synthetic audio perturbations are strictly labeled **`SYNTHETIC_DEV_ONLY`** (never presented as real elderly validation).

---

## 1. Empirical Evidence Motivating This Plan

1. **V3.9 Quiet-Amplitude Diagnostic (`20` clips, development-exposed Actors 21–24, out of `m3_head_6l` fit):**
   - Original `0 dB`: `20/20` usable, `75.0%` acc, `75.0%` SAD recall.
   - Quiet `-12 dB` & `-18 dB`: `20/20` usable (**0 false quiet rejections**), **`75.0%` SAD recall preserved**, but overall accuracy drops to `55.0%` because `superb/wav2vec2-base-superb-er` (`do_normalize=False`) treats raw waveform amplitude as an arousal cue.
2. **V3.5 RIR Trade-Off Evidence (`phase_v3_5_eval_and_rir.json`, Actors 21–24):**
   - Clean-trained `M3_ONNX_clean_base` collapses under room reverb (`Macro-F1`: `0.8079` clean -> `0.5360` at `0.25 s` RT60 -> `0.3871` at `0.45 s` -> `0.1976` at `0.72 s`).
   - V3.5 RIR-augmented `M3_ONNX_rir_gated_derev` recovers severe-reverb Macro-F1 massively (`0.1976 -> 0.5993`) and clean Macro-F1 (`0.8391`), **but** caused a severe **SAD recall regression** (`0.625 -> 0.125` at `0.25 s` reverb; `0.844 -> 0.344` at `0.45 s`; `0.781 -> 0.500` at `quiet_-18db`) due to aggressive dereverberation and uncalibrated augmentation ratios.

---

## 2. Four-Workstream Controlled Research Experimental Plan

### Workstream Q1 — Training-Time Gain Augmentation (Replacing Test-Time Gain Matching)
- **Hypothesis:** Exposing the classifier head (and future fine-tuned Sinhala SSL encoder) to continuous random gain scaling during **training only** teaches amplitude invariance while preserving natural original-audio inference without test-time loudness distortion.
- **Controlled Protocol (`SYNTHETIC_DEV_ONLY`):**
  - Sample per-utterance gain shifts uniformly across `[-20 dB, +3 dB]` (preserving `40%` clean `0 dB` anchor copies so clean accuracy never regresses).
  - Keep `raw_active_rms_log10` carefully ablated (`with` vs `without` absolute loudness feature) so quiet speakers are not systematically pushed into `SAD`.
  - Evaluate strictly across `0 dB`, `-6 dB`, `-12 dB`, and `-18 dB` on speaker-disjoint folds; require **`>= 75%` clean Macro-F1 AND `>= +10 pp` `-18 dB` Macro-F1 gain with `<= 2 pp` SAD recall drop**.

### Workstream Q2 — Disjoint Room Impulse Response (RIR) Augmentation Without SAD Collapse
- **Hypothesis:** V3.5's SAD recall drop under mild/moderate reverb came from combining heavy late-tail spectral dereverberation (`strength=0.65`) with small RIR diversity. Training with diverse care-home RIRs **without** destructive test-time dereverberation (or strictly gentle dereverb ablated separately) will recover reverb accuracy while preserving SAD recall.
- **Controlled Protocol (`SYNTHETIC_DEV_ONLY`):**
  - **Training RIR bank:** Disjoint bedrooms & lounges (`RT60 ∈ [0.20, 0.65 s]`, `1.0–2.5 m` distance, `30%` probability per training copy; never overlapping test room dimensions/seeds).
  - **Paired Ablation:** Compare (i) `RIR-train only (raw original inference)`, (ii) `RIR-train + mild gated dereverb (strength=0.30)`, and (iii) `Clean baseline` on identical speaker-disjoint `clean`, `0.25 s`, `0.45 s`, and `0.72 s` test sets — enforcing a **hard per-class SAD recall floor** during model selection.

### Workstream Q3 — Care-Home Acoustic Noise Augmentation
- **Hypothesis:** Realistic indoor Sri Lankan care-home noise (ceiling fan hum `50 Hz` harmonics, distant hallway murmur, soft pink/brown room ambience) degrades clean-trained classifiers (`M3_ONNX_clean_base` dropped to `0.6348` Macro-F1 and `0.4062` SAD recall at `15 dB` pink noise in V3.5).
- **Controlled Protocol (`SYNTHETIC_DEV_ONLY`):**
  - Mix disjoint noise tracks at `SNR ∈ [10 dB, 25 dB]` (`25%` training probability): stationary pink/brown noise, `50 Hz` Sri Lankan mains/fan hum, and low-level ambient room murmur.
  - Evaluate across `clean`, `20 dB`, `15 dB`, and `10 dB` SNR, verifying that pure noise (no speech) continues to trigger `status = "no_speech"` (`0%` false emotion hallucinations).

### Workstream Q4 — Speaker-Baseline Calibration (Zero Waveform Distortion!)
- **Hypothesis:** Elderly speakers with presbyphonia (habitually soft, breathy, slower voices) exhibit lower baseline `RMS`, lower `harmonicity`, and higher `pause_ratio` even when **calm (`NEU`)**. Global thresholds misclassify their calm baseline as `SAD`.
- **Controlled Protocol (Requires Multi-Session Real Elderly Data + Separate Synthetic Proof-of-Concept):**
  - Maintain a **per-speaker rolling neutral baseline** (computed strictly from the speaker's own enrolled neutral reference or past `NEU`-confirmed utterances — zero cross-speaker leakage!):
    $$\Delta \text{RMS}_{\text{dB}} = 20 \log_{10}(\text{RMS}_{\text{utt}} / \text{RMS}_{\text{base}}), \quad \Delta F_{0,\text{st}} = 12 \log_2(F_{0,\text{utt}} / F_{0,\text{base}}), \quad \Delta \text{Pause} = \text{Pause}_{\text{utt}} - \text{Pause}_{\text{base}}$$
  - Append speaker-relative delta features alongside absolute acoustic features (or apply per-speaker z-normalization of prosodic features inside the classifier head) **without altering the raw waveform fed to the SSL backbone**.
  - Evaluate strictly under **unseen-speaker + multi-session** splits comparing cold-start (no baseline) vs. 1-utterance neutral enrollment calibration (`3 s` neutral Sinhala phrase).

---

## 3. Acceptance Gates for Quiet-Speech Experiments

No quiet-speech modification may advance unless ALL four conditions hold on speaker-disjoint validation:
1. Clean `0 dB` Macro-F1 and UAR degrade by **`<= 1.0 pp`** relative to frozen V3.9 baseline.
2. Quiet `-18 dB`, `0.45 s` reverb, and `15 dB` noise Macro-F1 improve measurably without collapsing `SAD` or `FEA` recall (`SAD Recall >= 65%` on English dev benchmark; per-class floors re-verified on real Sinhala elderly data once collected).
3. `UNCERTAIN` calibration (`ECE <= 0.05`) remains intact across both clean and degraded conditions.
4. Warm CPU latency stays within V3.9 budgets (`median < 200 ms`, `P95 < 400 ms` on 3.6 s clips).
