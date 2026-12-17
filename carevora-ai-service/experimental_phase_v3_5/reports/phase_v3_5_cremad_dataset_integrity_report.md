# CAREVORA Phase V3.5 — Full CREMA-D Dataset Provisioning & Integrity Audit Report

**Status:** **`BLOCKED`** *(Authorized license verified and complete official metadata/manifest acquired, but full 606.16 MB audio download is blocked by measured WAN transfer rate of `14.5–21.9 KB/s`)*  
**Strict Rule Compliance:** The 10 cached clips (`2` speakers) are **NOT substituted** as full CREMA-D validation. Zero synthetic clips were generated or mixed into CREMA-D.

---

## 1. Access & Licensing Verification

- **Upstream Repository:** `CheyneyComputerScience/CREMA-D` (publicly accessible, non-gated).
- **Verified License (`LICENSE.txt`):** **Open Database License (`ODbL v1.0`)** + **Database Contents License (`DbCL v1.0`)**. HuggingFace mirror `razahtet/crema-d-audio` is non-gated (`private: false`, `gated: false`) and carries full `7,442` audio files via Git/Parquet.

---

## 2. Complete Official Corpus Profile vs. Local Cache Audit

| Attribute | Official CREMA-D (`SentenceFilenames.csv` + `VideoDemographics.csv`) | Local HuggingFace Partial Snapshot (`datasets--razahtet--crema-d-audio`) | Gap |
| :--- | :---: | :---: | :---: |
| **Total Audio Clips** | **`7,442` WAV files** | `10` WAV files | **`7,432` missing** |
| **Unique Speakers** | **`91` actors** (`48 Male`, `43 Female`) | `2` speakers (`CREMA_1077`, `CREMA_1078`) | **`89` missing** |
| **Age Distribution** | **`20 – 74 yrs`** (mean `36.43`; **`12` actors `>= 55 yrs`**, **`6` actors `>= 60 yrs`**) | `20 yrs` (`1077`, M) & `21 yrs` (`1078`, F) | Zero older-adult coverage locally |
| **6-Class Emotion Counts** | `ANG: 1271`, `DIS: 1271`, `FEA: 1271`, `HAP: 1271`, `NEU: 1087`, `SAD: 1271` | `ANG: 1`, `DIS: 2`, `FEA: 2`, `HAP: 2`, `NEU: 2`, `SAD: 1` | Underpowered (`n=8` 5-class) |
| **5-Class Evaluation Target** | **`6,171` clips** (`DIS = 1,271` excluded cleanly in 5-class mode) | `8` clips (`DIS = 2`) | Cannot compute cross-speaker CI |
| **Audio Sample Rate / Corrupt / Dupes** | Canonical `16,000 Hz` PCM WAV | `16,000 Hz` (`10/10`), `0` corrupt, `0` SHA-256 duplicates (`1.869–2.970 s`) | Integrity verified on `10` clips only |

---

## 3. Documented Provisioning Blocker

1. **Archive Footprint:** HuggingFace auto-converted Parquet shards (`0000.parquet`: `504,789,802 B`; `0001.parquet`: `101,368,249 B`) total **`606,158,051` bytes (`578.08 MiB`)**; upstream GitHub `AudioWAV/*.wav` stores `7,442` separate Git LFS WAV blobs.
2. **Empirical Network Telemetry Measured in This Environment:**
   - HuggingFace Parquet (`curl` byte-range probe on `0001.parquet`): **`14,552 B/s` (`14.2 KB/s`)** → estimated `~11.6 hours` single-stream transfer for `606.2 MB`.
   - Upstream GitHub LFS WAV (`1001_DFA_ANG_XX.wav`): **`21,917 B/s` (`21.4 KB/s`)** (`3.32 s` per single WAV clip → `~6.8 hours` sequential across `7,442` files).
   - Peak PyPI wheel download measured (`onnxruntime` `15.92 MiB`): **`52,063 B/s` (`50.8 KB/s` average over `5m20s`)**.
3. **Verdict (`BLOCKED`):** Full CREMA-D download is physically blocked by multi-hour WAN bandwidth constraints and socket timeouts. Pre-staging the verified `7,442`-clip archive locally via dedicated bulk transfer into `experimental_phase_v3_5/data/crema_d/` is required before executing speaker-independent CREMA-D benchmarking.
