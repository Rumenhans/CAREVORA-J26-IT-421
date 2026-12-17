"""
Dataset Integrity, Exposure Audit & Locked Evaluation Protocol (Workstream 2)
===========================================================================
Audits all local and cached audio corpora, explicitly flags every dataset / split
previously exposed during V1 model selection, enforces strict speaker-disjoint
partitions for Phase V2 model comparisons, and separates real human speech from
synthetic Edge-TTS and Gaussian PCA artifacts.
"""

import csv
import json
import os
from collections import Counter, defaultdict
from typing import Any, Dict, List, Tuple

CURRENT_DIR = os.path.dirname(os.path.abspath(__file__))
AI_DIR = os.path.dirname(CURRENT_DIR)
DATA_DIR = os.path.join(AI_DIR, "data")
EVAL_DATASETS_DIR = os.path.join(AI_DIR, "evaluation_datasets")

RAVDESS_5_MAP = {
    "01": "NEU",
    "02": "NEU",
    "03": "HAP",
    "04": "SAD",
    "05": "ANG",
    "06": "FEA",
}
RAVDESS_6_MAP = {**RAVDESS_5_MAP, "07": "DIS"}

CREMA_CODE_TO_5C = {
    "ANG": "ANG",
    "FEA": "FEA",
    "HAP": "HAP",
    "NEU": "NEU",
    "SAD": "SAD",
}


def load_ravdess_clean_records() -> List[Dict[str, Any]]:
    rav_dir = os.path.join(DATA_DIR, "ravdess", "audio_speech")
    records = []
    for root, _, files in os.walk(rav_dir):
        for fn in sorted(files):
            if not fn.lower().endswith(".wav"):
                continue
            parts = os.path.splitext(fn)[0].split("-")
            if len(parts) != 7 or parts[0] != "03" or parts[1] != "01":
                continue
            emo_code = parts[2]
            if emo_code not in RAVDESS_6_MAP:
                continue
            actor = parts[6]
            actor_int = int(actor)
            if actor_int <= 16:
                v2_split = "v2_train"
                v1_exposure = "V1_MODEL_2_AND_3_TRAIN_CV"
            elif actor_int <= 20:
                v2_split = "v2_dev"
                v1_exposure = "V1_MODEL_2_AND_3_TRAIN_CV"
            else:
                v2_split = "v2_quarantined_eval"
                v1_exposure = "DEVELOPMENT_EXPOSED_IN_V1_SELECTION"

            records.append({
                "corpus": "ravdess",
                "full_path": os.path.join(root, fn),
                "filename": fn,
                "speaker_id": f"RAV_{actor}",
                "gender": "female" if (actor_int % 2 == 0) else "male",
                "label_5c": RAVDESS_5_MAP.get(emo_code),
                "label_6c": RAVDESS_6_MAP[emo_code],
                "statement_id": parts[4],
                "v2_split": v2_split,
                "v1_exposure_status": v1_exposure,
                "provenance_tier": "TIER_A_REAL_HUMAN_ACTED",
            })
    return records


def load_cached_cremad_sample() -> List[Dict[str, Any]]:
    """
    Inspects the tiny local HuggingFace CREMA-D cache if present (`2` speakers, `10` clips).
    Strictly flagged as exploratory zero-shot sanity check ONLY (underpowered sample).
    """
    snap = os.path.join(
        os.environ.get("USERPROFILE", ""),
        ".cache",
        "huggingface",
        "hub",
        "datasets--razahtet--crema-d-audio",
        "snapshots",
        "164b280800009f80c91ead0cbd2570a6a0f5ab12",
        "AudioWAV",
    )
    items = []
    if not os.path.isdir(snap):
        return items
    for fn in sorted(os.listdir(snap)):
        if not fn.lower().endswith(".wav"):
            continue
        parts = os.path.splitext(fn)[0].split("_")
        if len(parts) < 3:
            continue
        spk, sent, emo = parts[0], parts[1], parts[2]
        items.append({
            "corpus": "crema_d_cached_sample",
            "full_path": os.path.join(snap, fn),
            "filename": fn,
            "speaker_id": f"CREMA_{spk}",
            "label_5c": CREMA_CODE_TO_5C.get(emo),
            "label_6c": emo,
            "statement_id": sent,
            "v2_split": "external_exploratory_unexposed_n10",
            "v1_exposure_status": "UNEXPOSED_EXTERNAL_REAL_HUMAN",
            "provenance_tier": "TIER_B_REAL_HUMAN_UNDERPOWERED_N10",
        })
    return items


def build_and_save_locked_protocol() -> Dict[str, Any]:
    os.makedirs(EVAL_DATASETS_DIR, exist_ok=True)
    rav = load_ravdess_clean_records()
    rav_5c = [r for r in rav if r["label_5c"] is not None]
    crema = load_cached_cremad_sample()

    split_summary = {}
    for sp in ("v2_train", "v2_dev", "v2_quarantined_eval"):
        sub = [r for r in rav_5c if r["v2_split"] == sp]
        spks = sorted({r["speaker_id"] for r in sub})
        males = sorted({r["speaker_id"] for r in sub if r["gender"] == "male"})
        females = sorted({r["speaker_id"] for r in sub if r["gender"] == "female"})
        split_summary[sp] = {
            "clips_5c": len(sub),
            "clips_6c": len([r for r in rav if r["v2_split"] == sp]),
            "speaker_count": len(spks),
            "male_speakers": len(males),
            "female_speakers": len(females),
            "speaker_ids": spks,
            "class_counts_5c": dict(sorted(Counter(r["label_5c"] for r in sub).items())),
            "v1_exposure_status": sub[0]["v1_exposure_status"] if sub else None,
        }

    # Verify strict 0-overlap across V2 partitions
    s_tr = set(split_summary["v2_train"]["speaker_ids"])
    s_dev = set(split_summary["v2_dev"]["speaker_ids"])
    s_ev = set(split_summary["v2_quarantined_eval"]["speaker_ids"])
    assert len(s_tr & s_dev) == 0 and len(s_tr & s_ev) == 0 and len(s_dev & s_ev) == 0

    # Check Sinhala manifests
    sin_emo_path = os.path.join(DATA_DIR, "sinhala_emotional", "sinhala_manifest.csv")
    sin_multi_path = os.path.join(DATA_DIR, "sinhala_multispeaker", "sinhala_multispeaker_manifest.csv")
    sin_emo_cnt = 0
    if os.path.exists(sin_emo_path):
        with open(sin_emo_path, "r", encoding="utf-8") as f:
            sin_emo_cnt = sum(1 for _ in csv.DictReader(f))
    sin_multi_cnt = 0
    if os.path.exists(sin_multi_path):
        with open(sin_multi_path, "r", encoding="utf-8") as f:
            sin_multi_cnt = sum(1 for _ in csv.DictReader(f))

    protocol = {
        "protocol_name": "CAREVORA Phase V2 Speaker-Disjoint & Provenance-Separated Evaluation Protocol",
        "epistemic_disclosure": (
            "All 24 speakers in on-disk RAVDESS were exposed in Phase V1 (Actors 01-20 in training CV; "
            "Actors 21-24 in historical V1 test inspection). Consequently, NO zero-exposure internal "
            "locked multi-speaker human test set exists locally. Actors 01-16 (train) / 17-20 (dev) / "
            "21-24 (quarantined V2 comparison) isolate NEW V2 tuning from Actors 21-24, while future "
            "external validation MUST use untouched human speakers (full CREMA-D + IRB elderly Sinhala/English)."
        ),
        "quarantined_and_excluded_corpora": {
            "data_vocal_30pca": {
                "samples": 36000,
                "status": "EXCLUDED_SYNTHETIC_GAUSSIAN_PCA",
                "reason": "Generated Gaussian PCA vectors around centroids; 0 real audio waveforms.",
            },
            "data_sinhala_emotional_jithara": {
                "samples": sin_emo_cnt,
                "speakers": 1,
                "status": "EXCLUDED_FROM_CROSS_SPEAKER_EVAL_SINGLE_SPEAKER_LEAKAGE",
                "reason": "100% same-speaker (SIN_01) across random 80/20 clip split; V1 100.0% score is invalid.",
            },
            "data_sinhala_multispeaker_tts": {
                "samples": sin_multi_cnt,
                "underlying_tts_voices": ["si-LK-SameeraNeural", "si-LK-ThiliniNeural"],
                "status": "SEPARATED_SYNTHETIC_EDGE_TTS_ONLY",
                "reason": "100% Edge Neural TTS with fixed emotion SSML prosody + DSP gain/AM tremor; 2 TTS voices shared across splits.",
            },
        },
        "v2_ravdess_real_human_splits": split_summary,
        "external_cached_exploratory_sample": {
            "corpus": "crema_d_cached_sample",
            "clips_total": len(crema),
            "clips_5c": len([r for r in crema if r["label_5c"] is not None]),
            "unique_speakers": sorted({r["speaker_id"] for r in crema}),
            "v1_exposure_status": "UNEXPOSED_EXTERNAL_REAL_HUMAN",
            "statistical_power_note": "Strictly underpowered exploratory check (n=2 speakers, 10 clips); NOT statistically generalizable.",
        },
        "future_external_locked_test_requirements": {
            "english_public_target": "CREMA-D full 91 speakers (7,442 clips), held-out speaker stratum including older-adult actors >=55 yrs",
            "sinhala_elderly_target": "Consented multi-speaker Sinhala elderly & adult recordings (>=25 independent speakers, blinded double annotation)",
        },
    }

    out_path = os.path.join(EVAL_DATASETS_DIR, "voice_locked_protocol_v2.json")
    with open(out_path, "w", encoding="utf-8") as f:
        json.dump(protocol, f, indent=2)
    return protocol
