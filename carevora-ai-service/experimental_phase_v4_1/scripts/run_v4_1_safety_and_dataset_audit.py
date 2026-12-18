"""
CAREVORA Phase V4.1 — Safety Manifest & Complete Dataset Eligibility / Duplicate Audit
======================================================================================
Strictly isolated inside `carevora-ai-service/experimental_phase_v4_1/`.
Performs:
  1. Pre-run & post-run SHA-256 verification of all 16 protected production files AND all
     13 frozen V3.9 baseline artifacts + confirms DEFAULT_VOICE_PIPELINE == "legacy" & pilot_enabled == False.
  2. Complete dataset eligibility audit classifying every local & external dataset into
     Categories A, B, C, D, E with exact SHA-256 and coarse perceptual-hash duplicate detection.
"""

from __future__ import annotations

import csv
import hashlib
import json
import os
import sys
import wave
from collections import Counter
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Dict, List

os.environ["OPENBLAS_NUM_THREADS"] = "1"
os.environ["MKL_NUM_THREADS"] = "1"
os.environ["OMP_NUM_THREADS"] = "1"

import numpy as np

SCRIPTS_DIR = Path(__file__).resolve().parent
V41_DIR = SCRIPTS_DIR.parent
AI_DIR = V41_DIR.parent
REPO_ROOT = AI_DIR.parent
V35_DIR = AI_DIR / "experimental_phase_v3_5"
V37_DIR = AI_DIR / "experimental_phase_v3_7"
V381_DIR = AI_DIR / "experimental_phase_v3_8_1"
V39_DIR = AI_DIR / "experimental_phase_v3_9"
V40_DIR = AI_DIR / "experimental_phase_v4_0"

MANIFESTS_DIR = V41_DIR / "manifests"
OUTPUTS_DIR = V41_DIR / "outputs"
MANIFESTS_DIR.mkdir(parents=True, exist_ok=True)
OUTPUTS_DIR.mkdir(parents=True, exist_ok=True)

for p in (str(AI_DIR), str(V37_DIR), str(V39_DIR)):
    if p not in sys.path:
        sys.path.insert(0, p)

from framework.dataset_validator import compute_waveform_perceptual_hash
from phase_v3_9_fast_voice_engine import decode_wav_bytes_fast, prepare_reference_16k_audio


def _sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as fh:
        for chunk in iter(lambda: fh.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def verify_and_write_safety_manifest(stage: str = "pre") -> Dict[str, Any]:
    """Verifies 16 protected production files + 13 frozen V3.9 artifacts + runtime defaults."""
    import audio_analyzer

    # 1. Verify production defaults
    pilot_cfg_path = AI_DIR / "pilot_voice_config.json"
    pilot_cfg = json.loads(pilot_cfg_path.read_text(encoding="utf-8"))
    default_pipeline = getattr(audio_analyzer, "DEFAULT_VOICE_PIPELINE", "UNKNOWN")
    pilot_enabled = bool(pilot_cfg.get("pilot_enabled", True))

    # 2. Verify 16 protected production SHA-256 hashes via V3.5 reference digests
    ref_v35_safety = json.loads(
        (V35_DIR / "outputs" / "phase_v3_5_safety_verification.json").read_text(encoding="utf-8")
    )
    prod_checks = []
    prod_all_ok = True
    for rel, expected in ref_v35_safety.get("hashes", {}).items():
        target = REPO_ROOT / rel
        actual = _sha256_file(target) if target.is_file() else "MISSING"
        matched = actual.lower() == str(expected).lower()
        if not matched:
            prod_all_ok = False
        prod_checks.append({"file": rel, "expected_sha256": expected, "actual_sha256": actual, "match": matched})

    # 3. Verify all 13 frozen V3.9 baseline artifacts
    v40_freeze = json.loads(
        (V40_DIR / "outputs" / "phase_v4_0_v3_9_freeze_manifest.json").read_text(encoding="utf-8")
    )
    v39_checks = []
    v39_all_ok = True
    for art in v40_freeze["artifacts"]:
        fp = AI_DIR / art["relative_path"]
        actual = _sha256_file(fp) if fp.is_file() else "MISSING"
        matched = actual == art["sha256"]
        if not matched:
            v39_all_ok = False
        v39_checks.append({
            "relative_path": art["relative_path"],
            "expected_sha256": art["sha256"],
            "actual_sha256": actual,
            "match": matched,
        })

    # 4. Ethics gate live check
    signed_docs = [
        p for p in REPO_ROOT.rglob("*")
        if p.is_file() and p.suffix.lower() in (".pdf", ".doc", ".docx")
        and ".venv" not in p.parts and "build" not in p.parts
    ]
    v37_cfg = json.loads((V37_DIR / "config" / "phase_v3_7_config.json").read_text(encoding="utf-8"))

    manifest = {
        "phase_id": "CAREVORA_PHASE_V4_1_SAFETY_MANIFEST",
        "stage": stage,
        "timestamp_utc": datetime.now(timezone.utc).isoformat(),
        "production_config": {
            "DEFAULT_VOICE_PIPELINE": default_pipeline,
            "pilot_enabled": pilot_enabled,
            "defaults_safe": (default_pipeline == "legacy") and (pilot_enabled is False),
        },
        "protected_production_files_checked": len(prod_checks),
        "all_protected_production_hashes_match": prod_all_ok and len(prod_checks) >= 16,
        "v3_9_frozen_files_checked": len(v39_checks),
        "all_v3_9_frozen_hashes_match": v39_all_ok and len(v39_checks) == 13,
        "ethics_gate": {
            "erc_irb_approval_status": v37_cfg["ethics_readiness"]["erc_irb_approval_status"],
            "signed_approval_docs_found": len(signed_docs),
            "genuine_sinhala_elderly_clips": 0,
            "participant_collection_permitted": False,
        },
        "protected_checks": prod_checks,
        "v3_9_checks": v39_checks,
    }
    out_file = OUTPUTS_DIR / f"phase_v4_1_safety_manifest_{stage}.json"
    out_file.write_text(json.dumps(manifest, indent=2), encoding="utf-8")
    return manifest


def _audit_wav_set(paths: List[Path], speakers: List[str], labels: List[str]) -> Dict[str, Any]:
    seen_sha: Dict[str, str] = {}
    seen_phash: Dict[str, str] = {}
    exact_dups = 0
    near_dups = 0
    cross_spk_dups = 0
    corrupt = 0
    srs = Counter()
    chs = Counter()
    sws = Counter()
    durs = []
    sha_to_spk: Dict[str, str] = {}

    for fp, spk in zip(paths, speakers):
        try:
            raw_b = fp.read_bytes()
            sha = hashlib.sha256(raw_b).hexdigest()
            with wave.open(fp.open("rb")) as wf:
                srs[wf.getframerate()] += 1
                chs[wf.getnchannels()] += 1
                sws[wf.getsampwidth() * 8] += 1
            s, sr = decode_wav_bytes_fast(raw_b)
            y16, prep = prepare_reference_16k_audio(s, sr)
            durs.append(float(prep["duration_sec"]))
            ph = compute_waveform_perceptual_hash(y16)

            if sha in seen_sha:
                exact_dups += 1
                if sha_to_spk[sha] != spk:
                    cross_spk_dups += 1
            else:
                seen_sha[sha] = fp.name
                sha_to_spk[sha] = spk

            if ph not in ("EMPTY", "SILENCE"):
                if ph in seen_phash:
                    near_dups += 1
                else:
                    seen_phash[ph] = fp.name
        except Exception:
            corrupt += 1

    return {
        "n_files": len(paths),
        "n_unique_speakers": len(set(speakers)),
        "label_counts": dict(Counter(labels)),
        "sample_rates_hz": {str(k): v for k, v in srs.items()},
        "channels": {str(k): v for k, v in chs.items()},
        "bit_depths": {str(k): v for k, v in sws.items()},
        "duration_sec_min_med_max": (
            [round(min(durs), 3), round(float(np.median(durs)), 3), round(max(durs), 3)]
            if durs else []
        ),
        "corrupt_files": corrupt,
        "exact_sha256_duplicates": exact_dups,
        "near_perceptual_hash_duplicates": near_dups,
        "cross_speaker_exact_duplicates": cross_spk_dups,
    }


def run_dataset_eligibility_audit() -> Dict[str, Any]:
    # 1. RAVDESS 5C
    rav_root = AI_DIR / "data" / "ravdess" / "audio_speech"
    rav_code = {"01": "NEU", "02": "NEU", "03": "HAP", "04": "SAD", "05": "ANG", "06": "FEA"}
    rav_p, rav_s, rav_l = [], [], []
    for p in sorted(rav_root.rglob("*.wav")):
        parts = p.stem.split("-")
        if len(parts) >= 7 and parts[2] in rav_code:
            rav_p.append(p)
            rav_s.append(f"RAV_{parts[6]}")
            rav_l.append(rav_code[parts[2]])

    # 2. Local Sinhala Single-Speaker (jithara)
    sin1_p, sin1_s, sin1_l = [], [], []
    with open(AI_DIR / "data" / "sinhala_emotional" / "sinhala_manifest.csv", encoding="utf-8") as fh:
        for row in csv.DictReader(fh):
            p = AI_DIR / row["rel_path"]
            if p.is_file():
                sin1_p.append(p)
                sin1_s.append(row["actor_id"])
                sin1_l.append(row["label"])

    # 3. Local Sinhala Synthetic Edge-TTS
    sintts_p, sintts_s, sintts_l = [], [], []
    with open(AI_DIR / "data" / "sinhala_multispeaker" / "sinhala_multispeaker_manifest.csv", encoding="utf-8") as fh:
        for row in csv.DictReader(fh):
            p = AI_DIR / row["rel_path"]
            if p.is_file():
                sintts_p.append(p)
                sintts_s.append(row["speaker_id"])
                sintts_l.append(row["label"])

    # 4. Local HF partial CREMA-D cache (10 clips only)
    crema_snap = (
        Path(os.environ.get("USERPROFILE", ""))
        / ".cache/huggingface/hub/datasets--razahtet--crema-d-audio/snapshots/164b280800009f80c91ead0cbd2570a6a0f5ab12/AudioWAV"
    )
    crema_p, crema_s, crema_l = [], [], []
    if crema_snap.is_dir():
        for p in sorted(crema_snap.glob("*.wav")):
            parts = p.stem.split("_")
            if len(parts) >= 3:
                crema_p.append(p)
                crema_s.append(f"CREMA_{parts[0]}")
                crema_l.append(parts[2])

    audit = {
        "phase_id": "CAREVORA_PHASE_V4_1_DATASET_ELIGIBILITY_MANIFEST",
        "audited_at_utc": datetime.now(timezone.utc).isoformat(),
        "sinhala_multi_speaker_labeled_eligibility_status": "INSUFFICIENT_DATA_FOR_SINHALA_EMOTION_ACCURACY_VALIDATION",
        "categories": {
            "A_genuine_human_sinhala_with_verified_labels": [
                {
                    "dataset_id": "local_sinhala_emotional_jithara",
                    "path": "data/sinhala_emotional",
                    "license": "CC BY 4.0",
                    "language": "si-LK",
                    "dialect": "Unspecified standard Sri Lankan Sinhala",
                    "age_info": "Single non-elderly speaker (exact age undocumented)",
                    "recording_environment": "Studio clean read/acted speech",
                    "speaker_independent_eligible": False,
                    "quarantine_reason": "SINGLE_SPEAKER_ONLY (n_speakers=1 < 20 minimum); strictly excluded from speaker-independent evaluation.",
                    "audit_stats": _audit_wav_set(sin1_p, sin1_s, sin1_l),
                },
                {
                    "dataset_id": "genuine_sinhala_elderly_care_home_corpus",
                    "path": "NONE_COLLECTED",
                    "license": "Pending ERC/IRB & participant consent (V3.8.1)",
                    "language": "si-LK",
                    "speaker_independent_eligible": False,
                    "quarantine_reason": "INSUFFICIENT_DATA (0 speakers, 0 clips; blocked pending institutional approvals B1-B8).",
                    "audit_stats": {"n_files": 0, "n_unique_speakers": 0},
                },
            ],
            "B_genuine_human_sinhala_without_emotion_labels": [
                {
                    "dataset_id": "OpenSLR_SLR52_Google_Sinhala_ASR",
                    "local_cached": False,
                    "license": "CC BY-SA 4.0",
                    "language": "si-LK",
                    "speakers_documented": 478,
                    "emotion_labels": False,
                    "permitted_use": "Unlabelled acoustic profiling / SSL pretraining ONLY — NEVER auto-labelled as emotion ground truth.",
                },
                {
                    "dataset_id": "Mozilla_Common_Voice_si",
                    "local_cached": False,
                    "license": "CC0 1.0 Public Domain",
                    "language": "si-LK",
                    "emotion_labels": False,
                    "permitted_use": "Unlabelled Sinhala speech / optional 60+ age-bracket acoustic profiling ONLY.",
                },
                {
                    "dataset_id": "Google_FLEURS_si_lk",
                    "local_cached": False,
                    "license": "CC-BY 4.0",
                    "language": "si-LK",
                    "emotion_labels": False,
                    "permitted_use": "Unlabelled Sinhala benchmark / ASR ONLY.",
                },
                {
                    "dataset_id": "OpenSLR_SLR30_Google_Sinhala_TTS",
                    "local_cached": False,
                    "license": "CC BY-SA 4.0",
                    "language": "si-LK",
                    "speakers_documented": 4,
                    "emotion_labels": False,
                    "permitted_use": "Neutral studio speech reference ONLY.",
                },
            ],
            "C_synthetic_sinhala_tts": [
                {
                    "dataset_id": "local_sinhala_multispeaker_edge_tts",
                    "path": "data/sinhala_multispeaker",
                    "license": "Internal synthetic artifact (Microsoft Edge-TTS + DSP)",
                    "language": "si-LK (synthetic)",
                    "age_info": "0 real humans (synthetic DSP elder simulation)",
                    "speaker_independent_eligible": False,
                    "quarantine_reason": "SYNTHETIC_TTS_QUARANTINED (never valid as genuine human elderly speech; pitch IQR flattened >60%).",
                    "audit_stats": _audit_wav_set(sintts_p, sintts_s, sintts_l),
                }
            ],
            "D_english_acted_emotion_datasets": [
                {
                    "dataset_id": "local_ravdess_speech_5c",
                    "path": "data/ravdess/audio_speech",
                    "license": "CC BY-NC-SA 4.0 (academic research)",
                    "language": "en-US / North American English",
                    "age_info": "24 young adult actors (non-elderly)",
                    "recording_environment": "Studio clean 48 kHz WAV",
                    "speaker_independent_eligible_for_offline_eng_benchmark": True,
                    "virgin_external_test_eligible": False,
                    "disclosure": "Development-exposed across V3.3-V3.5; valid ONLY for leakage-controlled nested GKF-24 offline engineering comparison, NEVER virgin external test or Sinhala validation.",
                    "audit_stats": _audit_wav_set(rav_p, rav_s, rav_l),
                },
                {
                    "dataset_id": "hf_partial_crema_d_cache",
                    "path": str(crema_snap),
                    "license": "ODbL v1.0 / DbCL v1.0 (upstream)",
                    "language": "en-US",
                    "age_info": "2 young actors present locally (ages 20 & 21); 89 actors missing",
                    "speaker_independent_eligible": False,
                    "quarantine_reason": "INCOMPLETE_CACHE (only 10 of 7,442 clips locally present -> INSUFFICIENT_DATA).",
                    "audit_stats": _audit_wav_set(crema_p, crema_s, crema_l),
                },
            ],
            "E_unknown_or_insufficiently_documented_datasets": [
                {
                    "dataset_id": "ehzawad_sinhala_emotion_dataset",
                    "local_cached_audio_files": 0,
                    "license": "Research/Educational only (no locked permissive commercial license; underlying source copyright/consent unverified)",
                    "speaker_independent_eligible": False,
                    "quarantine_reason": "UNKNOWN_SPEAKER_IDS_AND_LICENSE_UNVERIFIED (only README.md in local HF cache; 0 audio files).",
                },
                {
                    "dataset_id": "SASER_D_and_proprietary_university_corpora",
                    "local_cached_audio_files": 0,
                    "license": "Proprietary / institutional DUA required",
                    "speaker_independent_eligible": False,
                    "quarantine_reason": "UNAVAILABLE_PROPRIETARY_NO_ELDERLY_COHORT.",
                },
                {
                    "dataset_id": "local_data_vocal_legacy_pca",
                    "path": "data/vocal",
                    "local_cached_audio_files": 0,
                    "speaker_independent_eligible": False,
                    "quarantine_reason": "SYNTHETIC_GAUSSIAN_PCA_NORMS_ZERO_WAVS.",
                },
            ],
        },
    }
    (MANIFESTS_DIR / "phase_v4_1_dataset_eligibility_manifest.json").write_text(
        json.dumps(audit, indent=2), encoding="utf-8"
    )
    return audit


def main() -> None:
    stage = sys.argv[1] if len(sys.argv) >= 2 else "pre"
    safety = verify_and_write_safety_manifest(stage=stage)
    print(json.dumps({
        "stage": stage,
        "defaults_safe": safety["production_config"]["defaults_safe"],
        "protected_16_ok": safety["all_protected_production_hashes_match"],
        "v3_9_13_ok": safety["all_v3_9_frozen_hashes_match"],
        "ethics_status": safety["ethics_gate"]["erc_irb_approval_status"],
    }, indent=2))
    assert safety["production_config"]["defaults_safe"], "Production defaults violated!"
    assert safety["all_protected_production_hashes_match"], "Protected production SHA-256 mismatch!"
    assert safety["all_v3_9_frozen_hashes_match"], "Frozen V3.9 SHA-256 mismatch!"

    if stage == "pre":
        audit = run_dataset_eligibility_audit()
        for cat, items in audit["categories"].items():
            print(f"CATEGORY {cat}: {len(items)} dataset(s)")
            for it in items:
                st = it.get("audit_stats", {})
                if st:
                    print(
                        f"  - {it['dataset_id']}: n={st.get('n_files',0)}, spk={st.get('n_unique_speakers',0)}, "
                        f"exact_dups={st.get('exact_sha256_duplicates',0)}, near_dups={st.get('near_perceptual_hash_duplicates',0)}"
                    )


if __name__ == "__main__":
    main()
