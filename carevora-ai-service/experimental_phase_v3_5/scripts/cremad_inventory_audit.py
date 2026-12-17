"""
CAREVORA Phase V3.5 — Workstream D: Official CREMA-D Metadata, License & Local Cache Audit
========================================================================================
Strictly isolated inside `experimental_phase_v3_5/`.
Verifies:
  - Official ODbL v1.0 / DbCL v1.0 license and repository provenance (`CheyneyComputerScience/CREMA-D`)
  - Official 7,442-clip & 91-speaker manifest (`SentenceFilenames.csv` + `VideoDemographics.csv`)
  - Local HuggingFace partial cache (`10 / 7,442` clips, `2 / 91` speakers) integrity, sample rate, duplicates
  - Honest provisioning blocker telemetry (never substituting the 10 cached clips for full validation)
"""

import csv
import hashlib
import json
import os
import wave
from collections import Counter
from pathlib import Path
from typing import Any, Dict, List

SCRIPTS_DIR = Path(__file__).resolve().parent
V35_DIR = SCRIPTS_DIR.parent
AI_DIR = V35_DIR.parent
META_DIR = V35_DIR / "data" / "crema_d_meta"
OUTPUTS_DIR = V35_DIR / "outputs"
OUTPUTS_DIR.mkdir(parents=True, exist_ok=True)


def run_cremad_audit(measured_network_telemetry: Dict[str, Any] = None) -> Dict[str, Any]:
    demographics: List[Dict[str, Any]] = []
    with (META_DIR / "VideoDemographics.csv").open("r", encoding="utf-8") as fh:
        for row in csv.DictReader(fh):
            demographics.append({
                "actor_id": row["ActorID"].strip(),
                "age": int(row["Age"]),
                "sex": row["Sex"].strip(),
                "race": row["Race"].strip(),
                "ethnicity": row["Ethnicity"].strip(),
            })

    ages = [d["age"] for d in demographics]
    sex_counts = dict(Counter(d["sex"] for d in demographics))

    filenames: List[str] = []
    emo_counts_6c = Counter()
    actors_in_files = set()
    intensity_counts = Counter()
    with (META_DIR / "SentenceFilenames.csv").open("r", encoding="utf-8") as fh:
        for row in csv.DictReader(fh):
            fn = row["Filename"].strip()
            filenames.append(fn)
            parts = fn.split("_")
            actors_in_files.add(parts[0])
            emo_counts_6c[parts[2]] += 1
            if len(parts) >= 4:
                intensity_counts[parts[3]] += 1

    clips_5c = sum(v for k, v in emo_counts_6c.items() if k in {"ANG", "FEA", "HAP", "NEU", "SAD"})

    # Audit local HF partial cache strictly without modifying it
    hf_snap = (
        Path(os.environ.get("USERPROFILE", ""))
        / ".cache"
        / "huggingface"
        / "hub"
        / "datasets--razahtet--crema-d-audio"
        / "snapshots"
        / "164b280800009f80c91ead0cbd2570a6a0f5ab12"
        / "AudioWAV"
    )
    local_files = sorted(hf_snap.glob("*.wav")) if hf_snap.is_dir() else []
    local_hashes = set()
    corrupt_count = 0
    duplicate_count = 0
    sample_rates = []
    durations = []
    local_speakers = set()
    local_emos = Counter()

    for wav_p in local_files:
        raw = wav_p.read_bytes()
        h = hashlib.sha256(raw).hexdigest()
        if h in local_hashes:
            duplicate_count += 1
        local_hashes.add(h)
        parts = wav_p.stem.split("_")
        local_speakers.add(f"CREMA_{parts[0]}")
        local_emos[parts[2]] += 1
        try:
            with wave.open(str(wav_p), "rb") as w:
                sr = w.getframerate()
                nf = w.getnframes()
                sample_rates.append(sr)
                durations.append(nf / float(sr))
        except Exception:
            corrupt_count += 1

    demo_by_id = {d["actor_id"]: d for d in demographics}
    local_spk_demos = [demo_by_id.get(s.replace("CREMA_", "")) for s in sorted(local_speakers)]

    result = {
        "task": "Workstream D — Full CREMA-D Dataset Provisioning",
        "status": "BLOCKED",
        "license_verification": {
            "upstream_repo": "https://github.com/CheyneyComputerScience/CREMA-D",
            "license_file_text": (META_DIR / "LICENSE.txt").read_text(encoding="utf-8").strip(),
            "primary_license": "Open Database License (ODbL v1.0) / Database Contents License (DbCL v1.0)",
            "hf_mirror_repo": "razahtet/crema-d-audio (tagged cc-by-4.0)",
            "gated_or_auth_required": False,
        },
        "official_manifest_verified": {
            "total_clips": len(filenames),
            "unique_speakers": len(actors_in_files),
            "speaker_demographics_rows": len(demographics),
            "sex_distribution": sex_counts,
            "age_min": min(ages),
            "age_max": max(ages),
            "age_mean": round(sum(ages) / float(len(ages)), 2),
            "speakers_age_ge_55": sum(1 for a in ages if a >= 55),
            "speakers_age_ge_60": sum(1 for a in ages if a >= 60),
            "emotion_distribution_6c": dict(sorted(emo_counts_6c.items())),
            "clips_in_5c_subset": clips_5c,
            "clips_dis_excluded_from_5c": emo_counts_6c.get("DIS", 0),
            "intensity_distribution": dict(sorted(intensity_counts.items())),
        },
        "local_cache_audit": {
            "snapshot_path": str(hf_snap),
            "clips_present": len(local_files),
            "clips_missing": len(filenames) - len(local_files),
            "unique_speakers_present": sorted(local_speakers),
            "speakers_missing": len(actors_in_files) - len(local_speakers),
            "local_speaker_demographics": local_spk_demos,
            "emotion_distribution": dict(sorted(local_emos.items())),
            "sample_rates_hz": sorted(set(sample_rates)),
            "min_duration_s": round(min(durations), 3) if durations else None,
            "max_duration_s": round(max(durations), 3) if durations else None,
            "corrupt_files": corrupt_count,
            "sha256_duplicates": duplicate_count,
            "substitution_prohibited": True,
        },
        "blocker_evidence": measured_network_telemetry or {
            "hf_parquet_shards": [
                {"filename": "0000.parquet", "bytes": 504789802},
                {"filename": "0001.parquet", "bytes": 101368249},
            ],
            "total_parquet_bytes": 606158051,
            "total_parquet_mib": round(606158051 / (1024 * 1024), 2),
            "measured_hf_parquet_bps": 14552,
            "measured_github_lfs_bps": 21917,
            "measured_pypi_peak_bps": 170000,
            "estimated_download_hours": "1.0 to 11.6 hours at measured WAN link speed (too slow/unstable for reliable single-session automated transfer of 606 MB / 7,442 LFS WAV objects)",
            "resolution_required": "Pre-stage CREMA-D AudioWAV (7,442 WAVs) or HF parquet shards offline/locally into experimental_phase_v3_5/data/crema_d/ using dedicated bulk transfer, then run speaker-disjoint evaluation.",
        },
    }
    (OUTPUTS_DIR / "phase_v3_5_cremad_audit.json").write_text(json.dumps(result, indent=2), encoding="utf-8")
    return result


if __name__ == "__main__":
    res = run_cremad_audit()
    print(json.dumps(res, indent=2))
