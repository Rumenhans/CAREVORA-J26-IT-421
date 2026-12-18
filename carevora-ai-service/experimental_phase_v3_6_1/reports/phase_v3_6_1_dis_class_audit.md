# CAREVORA — Phase V3.6.1: DIS / Confused Class Audit

**Audit Scope:** Isolated evaluation of the 8 RAVDESS code-`07` (`DIS`) clips from `Actor_21..Actor_24` (2 clips per actor), evaluated separately from the 40 5-class clips (`n = 8` primary audit; supplementary `n = 32` full Actors 21–24 `DIS` context reported with explicit separate denominator).  
**Source Evidence JSON:** `carevora-ai-service/experimental_phase_v3_6_1/outputs/phase_v3_6_1_audit_results.json`

---

## 1. Direct Answers to the Four Audit Questions

| Investigation Question | Empirical Finding |
| :--- | :--- |
| **1. Does M3 support `DIS`?** | **NO.** `m3_head_6l.joblib` (`classes = ['ANG', 'FEA', 'HAP', 'NEU', 'SAD']`) is strictly a **5-class classifier**. It has zero `DIS` output neuron and was trained exclusively on 5-class RAVDESS (`01/02 -> NEU, 03 -> HAP, 04 -> SAD, 05 -> ANG, 06 -> FEA`; code `07` excluded). |
| **2. Are `voice_engine_v3_5_live.py`'s DIS rules responsible for incorrect predictions?** | **YES — BOTH structurally broken AND mismatched.** At `1.0x`, `voice_engine_v3_5_live.py` predicts **`0/8` (0.0%)** of the 8 `DIS` clips as `DIS` (and **`0/32` (0.0%)** across all 32 Actors 21–24 `DIS` clips!). At `0.08x`, it predicts only **`1/8` (12.5%)** as `DIS`, purely by accident on a clip where legacy RAVDESS gave `DIS = 0.02` (`03-01-07-01-01-02-22.wav`) while its own hesitation heuristic (`prosDIS = 0.307`) fired. Meanwhile, on the two clips where legacy 6-class RAVDESS actually detected `DIS` (`0.84` and `0.81`), the new engine overrode them to **`ANG`** (`1.0x`) and **`NEU`/`ANG`** (`0.08x`) because M3's internal `ANG` confidence (`0.76`) blocked `m3_entropy_high` and `prosDIS` was `0.079–0.106 < 0.21`. |
| **3. Is `DIS` being incorrectly mapped to `ANG`?** | **YES — predominantly mapped to `ANG` by BOTH M3 and the new engine.** At `1.0x`, pure M3 maps **5/8 (62.5%)** of the 8 `DIS` clips to `ANG` (and **20/32 = 62.5%** on all 32 `DIS` clips). `voice_engine_v3_5_live.py` worsens this further, mapping **7/8 (87.5%)** to `ANG` at `1.0x` (**23/32 = 71.9%** across all 32 clips) and **6/8 (75.0%)** to `ANG` at `0.08x`. |
| **4. Is a separate `DIS` / Confused model technically justified?** | **NO — NOT from RAVDESS code `07`, and NOT without genuinely labeled confusion speech data.** See Section 4 (Critical Label-Semantics Mismatch). |

---

## 2. Per-Clip Trace on the 8 `DIS` Clips (`Actor_21..Actor_24`, Code `07`)

### 2.1 Original Studio Audio (`1.0x`, `n = 8`)

| Clip Filename | Actor | Pure M3 (5C, no DIS) | Legacy RAVDESS 6C (`DIS` Prob) | New Engine (`voice_engine_v3_5_live`) | Internal `ve_m3` Top (`Conf`) | `ent < 0.54`? | `prosDIS` (`>= 0.21`?) |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| `03-01-07-01-01-01-21.wav` | `Actor_21` | `ANG` (`0.95`) | `ANG` (`0.24`) | **`ANG`** | `ANG` (`0.90`) | No | `0.051` (No) |
| `03-01-07-01-01-02-21.wav` | `Actor_21` | `ANG` (`0.96`) | `ANG` (`0.24`) | **`ANG`** | `ANG` (`0.96`) | No | `0.061` (No) |
| `03-01-07-01-01-01-22.wav` | `Actor_22` | `HAP` (`0.44`) | `HAP` (`0.02`) | **`HAP`** | `SAD` (`0.44`) | Yes | `0.307` (Yes) |
| `03-01-07-01-01-02-22.wav` | `Actor_22` | `HAP` (`0.51`) | `HAP` (`0.00`) | **`ANG`** | `ANG` (`0.36`) | Yes | `0.106` (No) |
| `03-01-07-01-01-01-23.wav` | `Actor_23` | `ANG` (`0.63`) | `FEA` (`0.00`) | **`ANG`** | `ANG` (`0.74`) | No | `0.104` (No) |
| `03-01-07-01-01-02-23.wav` | `Actor_23` | `SAD` (`0.59`) | **`DIS` (`0.84`)** | **`ANG`** | `ANG` (`0.41`) | Yes | `0.104` (No) |
| `03-01-07-01-01-01-24.wav` | `Actor_24` | `ANG` (`0.68`) | `ANG` (`0.24`) | **`ANG`** | `ANG` (`0.71`) | No | `0.106` (No) |
| `03-01-07-01-01-02-24.wav` | `Actor_24` | `ANG` (`0.62`) | **`DIS` (`0.81`)** | **`ANG`** | `ANG` (`0.76`) | No | `0.079` (No) |

**Summary (`1.0x`, `n = 8`):**
- Pure M3 (5C): `ANG = 5`, `HAP = 2`, `SAD = 1` (`0/8 DIS` — class unsupported).
- New Engine (`voice_engine_v3_5_live`): `ANG = 7`, `HAP = 1`, **`DIS = 0/8 (0.0%)`**.
- Legacy RAVDESS 6C (`carevora_vocal_ravdess_model.joblib`): `ANG = 3`, `HAP = 2`, **`DIS = 2/8 (25.0%)`**, `FEA = 1`.

### 2.2 Attenuated Quiet Audio (`0.08x` = `-21.94 dB`, `n = 8`)

| Clip Filename | Actor | Pure M3 (`0.08x`) | Legacy RAVDESS 6C (`DIS` Prob) | New Engine (`0.08x`) | Internal `ve_m3` Top (`Conf`) | `ent < 0.54`? | `prosDIS` (`>= 0.21`?) |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| `03-01-07-01-01-01-21.wav` | `Actor_21` | `ANG` (`0.74`) | `ANG` (`0.24`) | **`ANG`** | `ANG` (`0.90`) | No | `0.061` (No) |
| `03-01-07-01-01-02-21.wav` | `Actor_21` | `ANG` (`0.82`) | `ANG` (`0.24`) | **`ANG`** | `ANG` (`0.96`) | No | `0.080` (No) |
| `03-01-07-01-01-01-22.wav` | `Actor_22` | `SAD` (`0.70`) | `HAP` (`0.02`) | **`ANG`** | `SAD` (`0.39`) | Yes | `0.307` (Yes) |
| `03-01-07-01-01-02-22.wav` | `Actor_22` | `ANG` (`0.41`) | `HAP` (`0.02`) | **`DIS`** | `HAP` (`0.36`) | Yes | `0.307` (Yes) |
| `03-01-07-01-01-01-23.wav` | `Actor_23` | `SAD` (`0.55`) | `FEA` (`0.00`) | **`ANG`** | `ANG` (`0.78`) | No | `0.301` (Yes) |
| `03-01-07-01-01-02-23.wav` | `Actor_23` | `SAD` (`0.53`) | **`DIS` (`0.84`)** | **`NEU`** | `ANG` (`0.44`) | Yes | `0.106` (No) |
| `03-01-07-01-01-01-24.wav` | `Actor_24` | `NEU` (`0.59`) | `ANG` (`0.24`) | **`ANG`** | `ANG` (`0.71`) | No | `0.106` (No) |
| `03-01-07-01-01-02-24.wav` | `Actor_24` | `NEU` (`0.38`) | **`DIS` (`0.81`)** | **`ANG`** | `ANG` (`0.76`) | No | `0.106` (No) |

**Summary (`0.08x`, `n = 8`):**
- Pure M3 (5C): `ANG = 3`, `SAD = 3`, `NEU = 2`.
- New Engine (`voice_engine_v3_5_live`): `ANG = 6`, `DIS = 1`, `NEU = 1` (**1/8 = 12.5% DIS**).

---

## 3. Supplementary Context: All 32 Actors 21–24 `DIS` Clips (`1.0x`) & False-Positive Rate

- **Supplementary `n = 32` `DIS` clips (`1.0x`, separate denominator):**
  - Pure M3 (5C): `ANG = 20 (62.5%)`, `SAD = 7 (21.9%)`, `HAP = 5 (15.6%)`.
  - New Engine (`voice_engine_v3_5_live`): `ANG = 23 (71.9%)`, `HAP = 5`, `SAD = 3`, `FEA = 1`, **`DIS = 0/32 (0.0%)`**.
  - Legacy RAVDESS 6C: `ANG = 13`, **`DIS = 11/32 (34.4%)`**, `HAP = 7`, `FEA = 1`.
- **Legacy RAVDESS 6C False-Positive `DIS` Rate on the 40 Non-`DIS` 5-Class Clips (`1.0x`):**
  - **`6 / 40 (15.0%)` false-positive `DIS` predictions** (`3 SAD`, `1 FEA`, `1 ANG`, `1 HAP`). That is, legacy RAVDESS 6C achieves only `25.0%` recall on `DIS` (`2/8`) at the cost of turning `37.5%` (`3/8`) of `SAD` clips into false `DIS` predictions.

---

## 4. Technical & Conceptual Analysis: Why `DIS -> Confused` Fails

1. **Critical Label-Semantics Mismatch (`RAVDESS 07 = Disgust != Confusion`):**
   - In the RAVDESS corpus, emotion code `07` is **Disgust** — acted with harsh vocal-tract constriction, high-effort negative valence, and sharp spectral energy. Acoustically, acted **Disgust** sits right next to **Anger (`ANG`)**, which is why BOTH M3 (`5/8` and `20/32`) and legacy RAVDESS 6C (`3/8` and `13/32`) map code `07` predominantly to `ANG`.
   - CAREVORA's UI (`audio_analyzer.py:33`, `emotional_wellness_page.dart:1866`) maps `DIS` to **"Confused" (`ව්‍යාකූල ගතිය`)** — a cognitive/pragmatic state characterized in elderly care by hesitant speech, word-finding pauses, disfluencies, and questioning intonation, NOT acted disgust.
   - `voice_engine_v3_5_live.py` attempted to bridge this incompatible mapping by gating a RAVDESS `Disgust` probability with hesitation-prosody rules — which failed on both counts (`0/8` at `1.0x` on acted disgust; zero labeled elderly confusion clips exist to validate confusion detection).
2. **Justification for a Separate `DIS` / Confused Model:**
   - **No technical justification exists today** to deploy or claim acoustic `Confused` recognition.
   - Building a valid **Confusion / Hesitation** detector for elderly care would require a **purpose-collected, IRB-approved dataset annotated specifically for cognitive hesitation / confusion** (distinct from RAVDESS `Disgust`), combining ASR/linguistic disfluency features with prosodic pause structure — NOT reusing RAVDESS code `07`. Until such independent data exists, CAREVORA should remain strictly **5-class (`ANG, FEA, HAP, NEU, SAD`)** acoustically and must NOT claim `DIS`/`Confused` vocal recognition capability.
