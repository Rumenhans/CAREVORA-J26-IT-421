"""
CAREVORA Phase V3.7 — Dataset Integrity, Ethics Gate, Duplicate Audit & Disjoint Split Builder
==============================================================================================
Enforces every V3.7 Section 2 & Section 5 safeguard in executable Python:
  1. Ethics & consent verification gate (`NOT_VERIFIED` halts real-participant ingestion).
  2. Provenance quarantine (rejects synthetic TTS, Gaussian PCA, single-speaker sets,
     and RAVDESS code 07 Disgust from Sinhala elderly evaluation).
  3. Exact SHA-256 and perceptual audio fingerprint duplicate blocking.
  4. Strict participant-disjoint AND session-disjoint train / val / locked_test splits.
  5. Locked-test single-use seal preventing test-set-informed model selection.
  6. Data-sufficiency gate returning `INSUFFICIENT_DATA` rather than misleading accuracy.
"""

from __future__ import annotations

import hashlib
import json
from collections import Counter, defaultdict
from dataclasses import dataclass, field
from typing import Any, Dict, List, Optional, Sequence, Set, Tuple

import numpy as np

CORE_5_CLASSES = ("ANG", "FEA", "HAP", "NEU", "SAD")
ANNOTATION_LABELS = ("ANG", "FEA", "HAP", "NEU", "SAD", "MIXED", "UNCERTAIN", "AMBIGUOUS")

DISALLOWED_PROVENANCE_FOR_SINHALA_HUMAN = {
    "SYNTHETIC_EDGE_TTS",
    "SYNTHETIC_TTS",
    "SYNTHETIC_GAUSSIAN_PCA",
    "SINGLE_SPEAKER_QUARANTINED",
    "RAVDESS_DEV_EXPOSED",
}


@dataclass
class EthicsApprovalRecord:
    erc_approval_verified: bool = False
    erc_protocol_id: Optional[str] = None
    erc_approval_date: Optional[str] = None
    care_home_site_authorization_verified: bool = False
    consent_form_version: Optional[str] = None

    def verification_status(self) -> str:
        if (
            self.erc_approval_verified
            and bool((self.erc_protocol_id or "").strip())
            and bool((self.erc_approval_date or "").strip())
            and self.care_home_site_authorization_verified
        ):
            return "VERIFIED"
        return "NOT_VERIFIED"


@dataclass
class ClipRecord:
    clip_id: str
    speaker_id: str
    session_id: str
    audio_sha256: str
    perceptual_hash: str
    expressed_label: str  # One of ANNOTATION_LABELS (core 5C or MIXED/UNCERTAIN/AMBIGUOUS)
    speaker_reported_state: Optional[str] = None
    observer_interpretation: Optional[str] = None
    provenance_tier: str = "GENUINE_SINHALA_ELDERLY_HUMAN"
    language: str = "si-LK"
    age_band: str = "60-74"
    sex: str = "unspecified"
    audio_path: Optional[str] = None
    inter_rater_kappa: Optional[float] = None


def compute_waveform_perceptual_hash(samples_16k: np.ndarray, n_bins: int = 32) -> str:
    """Coarse envelope-shape hash to catch trimmed/re-encoded near-duplicate audio clips."""
    if samples_16k is None or len(samples_16k) < n_bins:
        return "EMPTY"
    abs_y = np.abs(np.asarray(samples_16k, dtype=np.float64))
    peak = float(np.max(abs_y))
    if peak <= 1e-9:
        return "SILENCE"
    norm = abs_y / peak
    chunks = np.array_split(norm, n_bins)
    env = np.array([float(np.mean(c)) for c in chunks], dtype=np.float64)
    med = float(np.median(env))
    bits = "".join("1" if v >= med else "0" for v in env)
    return hashlib.sha256(bits.encode("ascii")).hexdigest()[:16]


def validate_manifest_records(
    records: Sequence[ClipRecord],
    *,
    ethics_record: EthicsApprovalRecord,
    require_ethics_for_human_collection: bool = True,
) -> Dict[str, Any]:
    """
    Audits a candidate manifest for:
      - Verified ethics approval
      - Prohibited provenance tiers & RAVDESS DIS->Confusion mislabeling
      - Exact audio SHA-256 duplicates
      - Near-duplicate perceptual hash collisions across speakers/clips
      - Cross-speaker session_id collisions
    """
    ethics_status = ethics_record.verification_status()
    issues: List[str] = []
    quarantined_provenance: List[str] = []
    dis_prohibited_clips: List[str] = []
    exact_duplicates: List[Tuple[str, str]] = []
    near_duplicates: List[Tuple[str, str]] = []
    session_speaker_conflicts: List[Tuple[str, List[str]]] = []

    if require_ethics_for_human_collection and ethics_status != "VERIFIED":
        issues.append("ETHICS_NOT_VERIFIED: Participant-facing collection or real human ingestion is blocked.")

    seen_sha: Dict[str, str] = {}
    seen_phash: Dict[str, str] = {}
    session_to_speakers: Dict[str, Set[str]] = defaultdict(set)
    eligible_5c: List[ClipRecord] = []
    uncertain_or_mixed: List[ClipRecord] = []

    for rec in records:
        if rec.expressed_label == "DIS":
            dis_prohibited_clips.append(rec.clip_id)
            issues.append(f"PROHIBITED_DIS_MAPPING: Clip {rec.clip_id} uses DIS; RAVDESS Disgust must not be mapped to elderly Confusion.")
            continue

        if rec.provenance_tier in DISALLOWED_PROVENANCE_FOR_SINHALA_HUMAN:
            quarantined_provenance.append(rec.clip_id)
            continue

        if rec.audio_sha256 in seen_sha:
            exact_duplicates.append((seen_sha[rec.audio_sha256], rec.clip_id))
            continue
        seen_sha[rec.audio_sha256] = rec.clip_id

        if rec.perceptual_hash not in ("EMPTY", "SILENCE") and rec.perceptual_hash in seen_phash:
            near_duplicates.append((seen_phash[rec.perceptual_hash], rec.clip_id))
            continue
        if rec.perceptual_hash not in ("EMPTY", "SILENCE"):
            seen_phash[rec.perceptual_hash] = rec.clip_id

        session_to_speakers[rec.session_id].add(rec.speaker_id)

        if rec.expressed_label in CORE_5_CLASSES:
            eligible_5c.append(rec)
        elif rec.expressed_label in ("MIXED", "UNCERTAIN", "AMBIGUOUS"):
            uncertain_or_mixed.append(rec)
        else:
            issues.append(f"INVALID_LABEL: {rec.clip_id} has unrecognized label {rec.expressed_label!r}.")

    for sess_id, spks in session_to_speakers.items():
        if len(spks) > 1:
            session_speaker_conflicts.append((sess_id, sorted(spks)))

    return {
        "ethics_status": ethics_status,
        "total_submitted": len(records),
        "eligible_5c_count": len(eligible_5c),
        "uncertain_or_mixed_count": len(uncertain_or_mixed),
        "unique_eligible_speakers": len({r.speaker_id for r in eligible_5c}),
        "quarantined_provenance_count": len(quarantined_provenance),
        "prohibited_dis_count": len(dis_prohibited_clips),
        "exact_duplicate_pairs": exact_duplicates,
        "near_duplicate_pairs": near_duplicates,
        "session_speaker_conflicts": session_speaker_conflicts,
        "issues": issues,
        "eligible_5c_records": eligible_5c,
        "uncertain_or_mixed_records": uncertain_or_mixed,
    }


def check_data_sufficiency(
    splits: Dict[str, List[ClipRecord]],
    *,
    min_total_speakers: int = 20,
    min_speakers_per_split: Optional[Dict[str, int]] = None,
    min_clips_per_class_eval: int = 15,
) -> Dict[str, Any]:
    """
    Enforces minimum speaker and per-class support requirements.
    Returns `status = 'INSUFFICIENT_DATA'` whenever thresholds are not met.
    """
    req_spk = min_speakers_per_split or {"train": 10, "val": 5, "locked_test": 5}
    reasons: List[str] = []

    all_spks = {r.speaker_id for recs in splits.values() for r in recs}
    if len(all_spks) < min_total_speakers:
        reasons.append(
            f"total_independent_speakers={len(all_spks)} < required minimum {min_total_speakers}"
        )

    split_stats: Dict[str, Any] = {}
    for sp_name in ("train", "val", "locked_test"):
        recs = splits.get(sp_name, [])
        spks = sorted({r.speaker_id for r in recs})
        cls_counts = {c: sum(1 for r in recs if r.expressed_label == c) for c in CORE_5_CLASSES}
        split_stats[sp_name] = {
            "n_clips": len(recs),
            "n_speakers": len(spks),
            "class_counts": cls_counts,
        }
        if len(spks) < req_spk.get(sp_name, 1):
            reasons.append(
                f"{sp_name}_speakers={len(spks)} < required minimum {req_spk.get(sp_name, 1)}"
            )
        if sp_name in ("val", "locked_test"):
            for c in CORE_5_CLASSES:
                if cls_counts[c] < min_clips_per_class_eval:
                    reasons.append(
                        f"{sp_name}_class_{c}_clips={cls_counts[c]} < required minimum {min_clips_per_class_eval}"
                    )

    return {
        "status": "SUFFICIENT" if not reasons else "INSUFFICIENT_DATA",
        "total_independent_speakers": len(all_spks),
        "split_stats": split_stats,
        "reasons": reasons,
    }


def build_disjoint_splits(
    records: Sequence[ClipRecord],
    *,
    train_frac: float = 0.60,
    val_frac: float = 0.20,
    seed: int = 42,
) -> Dict[str, Any]:
    """
    Builds deterministic participant-disjoint and session-disjoint train / val / locked_test
    splits stratified by speaker demographic bucket (`age_band`, `sex`), asserting zero:
      - speaker overlap
      - session overlap
      - audio SHA-256 overlap
    """
    # Group clips by speaker; verify session_id never spans two speakers
    by_speaker: Dict[str, List[ClipRecord]] = defaultdict(list)
    sess_owner: Dict[str, str] = {}
    for r in records:
        if r.session_id in sess_owner and sess_owner[r.session_id] != r.speaker_id:
            raise ValueError(
                f"Session leakage detected: session_id={r.session_id} shared between "
                f"{sess_owner[r.session_id]} and {r.speaker_id}."
            )
        sess_owner[r.session_id] = r.speaker_id
        by_speaker[r.speaker_id].append(r)

    # Stratify speakers by (age_band, sex) and assign deterministically
    strata: Dict[Tuple[str, str], List[str]] = defaultdict(list)
    for sid in sorted(by_speaker.keys()):
        first = by_speaker[sid][0]
        strata[(first.age_band, first.sex)].append(sid)

    rng = np.random.default_rng(seed)
    ordered_spks: List[str] = []
    for k in sorted(strata.keys()):
        grp = list(strata[k])
        rng.shuffle(grp)
        ordered_spks.extend(grp)

    n_spk = len(ordered_spks)
    n_train = int(round(n_spk * train_frac))
    n_val = int(round(n_spk * val_frac))
    if n_spk >= 3:
        n_train = max(1, min(n_spk - 2, n_train))
        n_val = max(1, min(n_spk - n_train - 1, n_val))

    sp_train = set(ordered_spks[:n_train])
    sp_val = set(ordered_spks[n_train : n_train + n_val])
    sp_test = set(ordered_spks[n_train + n_val :])

    splits: Dict[str, List[ClipRecord]] = {
        "train": [r for sid in sorted(sp_train) for r in by_speaker[sid]],
        "val": [r for sid in sorted(sp_val) for r in by_speaker[sid]],
        "locked_test": [r for sid in sorted(sp_test) for r in by_speaker[sid]],
    }

    # Hard leak assertions across all split pairs
    for a, b in (("train", "val"), ("train", "locked_test"), ("val", "locked_test")):
        sa = {r.speaker_id for r in splits[a]}
        sb = {r.speaker_id for r in splits[b]}
        assert sa.isdisjoint(sb), f"Speaker leakage between {a} and {b}: {sa & sb}"
        sessa = {r.session_id for r in splits[a]}
        sessb = {r.session_id for r in splits[b]}
        assert sessa.isdisjoint(sessb), f"Session leakage between {a} and {b}: {sessa & sessb}"
        shaa = {r.audio_sha256 for r in splits[a]}
        shab = {r.audio_sha256 for r in splits[b]}
        assert shaa.isdisjoint(shab), f"Duplicate audio SHA leakage between {a} and {b}"

    locked_manifest = [
        {"clip_id": r.clip_id, "speaker_id": r.speaker_id, "audio_sha256": r.audio_sha256}
        for r in splits["locked_test"]
    ]
    locked_hash = hashlib.sha256(json.dumps(locked_manifest, sort_keys=True).encode("utf-8")).hexdigest()

    return {
        "splits": splits,
        "zero_speaker_overlap_verified": True,
        "zero_session_overlap_verified": True,
        "zero_duplicate_sha_overlap_verified": True,
        "locked_test_manifest_sha256": locked_hash,
    }


@dataclass
class LockedTestSeal:
    """
    Guards the locked test split so it cannot be touched before model selection,
    feature normalization, and calibration are frozen.
    """
    locked_test_manifest_sha256: str
    model_selection_frozen: bool = False
    frozen_model_config_sha256: Optional[str] = None
    unsealed_count: int = 0
    audit_log: List[str] = field(default_factory=list)

    def freeze_model_selection(self, config_payload: Dict[str, Any]) -> str:
        digest = hashlib.sha256(json.dumps(config_payload, sort_keys=True).encode("utf-8")).hexdigest()
        self.model_selection_frozen = True
        self.frozen_model_config_sha256 = digest
        self.audit_log.append(f"MODEL_SELECTION_FROZEN:{digest}")
        return digest

    def access_locked_test(self, locked_records: Sequence[ClipRecord]) -> Sequence[ClipRecord]:
        if not self.model_selection_frozen or not self.frozen_model_config_sha256:
            raise RuntimeError(
                "LOCKED_TEST_VIOLATION: Cannot evaluate locked_test before model selection, "
                "normalization, and calibration are frozen."
            )
        if self.unsealed_count >= 1:
            raise RuntimeError(
                "LOCKED_TEST_VIOLATION: locked_test was already unsealed once; repeated "
                "tuning or re-selection on locked_test is prohibited."
            )
        self.unsealed_count += 1
        self.audit_log.append(f"LOCKED_TEST_UNSEALED_ONCE:{self.locked_test_manifest_sha256}")
        return locked_records
