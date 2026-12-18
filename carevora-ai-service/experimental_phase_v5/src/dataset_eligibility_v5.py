"""
CAREVORA Phase V5 — Dataset Eligibility, Krippendorff's Alpha, Taxonomy & Leakage Gate
=======================================================================================
Enforces EVERY Phase V5 Section 3 & Section 6 scientific, linguistic, and ethical constraint:
  1. Strict 5-class target taxonomy: `("HAPPY", "SAD", "ANGRY", "FEAR", "CALM")`.
  2. Explicit separation of:
     - Vocal emotional expression (`vocal_expression_label`)
     - Self-reported emotional state (`self_reported_state`)
     - Neutral baseline speech (`NEUTRAL` / `NEU`)
     - Calm emotional speech (`CALM`)
     **NEVER auto-maps `NEU` -> `CALM` (`allow_neu_as_calm=False` by default).**
  3. Exact nominal **Krippendorff's Alpha** (`compute_krippendorff_alpha`) across `>= 3`
     independent native-Sinhala annotators, natively supporting missing ratings (`None`)
     and `UNCERTAIN` / `MIXED` labels.
  4. Mandatory quarantine of single-speaker corpora (`data/sinhala_emotional`), synthetic TTS
     (`data/sinhala_multispeaker`), and unapproved/non-elderly corpora.
  5. Speaker-independent `train / val / locked_test` splitting with hard zero-leakage assertions
     across speaker IDs, session IDs, and exact audio SHA-256 hashes.
"""

from __future__ import annotations

from collections import Counter
from dataclasses import dataclass, field
from typing import Any, Dict, List, Optional, Sequence, Tuple

import numpy as np

V5_CORE_CLASSES: Tuple[str, ...] = ("HAPPY", "SAD", "ANGRY", "FEAR", "CALM")
FORBIDDEN_AUTO_CALM_LABELS = frozenset({"NEU", "NEUTRAL", "FLAT_NEUTRAL"})
VALID_NON_CORE_ANNOTATION_STATES = frozenset({"NEUTRAL", "MIXED", "UNCERTAIN"})


def compute_krippendorff_alpha(
    ratings_matrix: Sequence[Sequence[Optional[str]]],
    *,
    min_raters_per_item: int = 2,
) -> Dict[str, Any]:
    """
    Computes exact nominal Krippendorff's Alpha across `R` independent annotators
    and `N` utterances (`ratings_matrix` has shape `[n_raters][n_items]`, with `None`
    indicating missing ratings).

    Formula (Krippendorff 2011):
        alpha = 1 - D_o / D_e
    where D_o is observed within-unit disagreement and D_e is expected disagreement
    from pooled marginal category frequencies over all pairable ratings.
    """
    if not ratings_matrix or len(ratings_matrix) < 2:
        raise ValueError("Krippendorff's Alpha requires ratings from at least 2 annotators (3 required for V5).")
    n_raters = len(ratings_matrix)
    n_items = len(ratings_matrix[0])
    if any(len(row) != n_items for row in ratings_matrix):
        raise ValueError("All annotator rating rows must have identical length.")

    total_pairable_vals = 0
    marginal_counts: Counter[str] = Counter()
    observed_disagree_num = 0.0
    items_used = 0

    for j in range(n_items):
        vals = [ratings_matrix[r][j] for r in range(n_raters) if ratings_matrix[r][j] is not None]
        m_u = len(vals)
        if m_u < min_raters_per_item:
            continue
        items_used += 1
        total_pairable_vals += m_u
        unit_counts = Counter(vals)
        for cat, cnt in unit_counts.items():
            marginal_counts[cat] += cnt
        # Within-unit nominal disagreement: sum_{c != k} n_uc * n_uk / (m_u - 1)
        # Equivalent to: (m_u^2 - sum(n_uc^2)) / (m_u - 1)
        sq_sum = sum(cnt * cnt for cnt in unit_counts.values())
        observed_disagree_num += (m_u * m_u - sq_sum) / float(m_u - 1)

    if items_used == 0 or total_pairable_vals < 2:
        return {
            "alpha": float("nan"),
            "n_raters": n_raters,
            "n_items_total": n_items,
            "n_items_pairable": items_used,
            "status": "INSUFFICIENT_PAIRABLE_ITEMS",
        }

    # If every pairable value across the entire dataset is identical -> trivial degenerate agreement
    if len(marginal_counts) <= 1:
        return {
            "alpha": 1.0,
            "n_raters": n_raters,
            "n_items_total": n_items,
            "n_items_pairable": items_used,
            "status": "DEGENERATE_SINGLE_CATEGORY",
        }

    d_o = observed_disagree_num / float(total_pairable_vals)
    # Expected disagreement: (N^2 - sum(n_c^2)) / (N * (N - 1))
    n_tot = float(total_pairable_vals)
    marg_sq = sum(cnt * cnt for cnt in marginal_counts.values())
    d_e = (n_tot * n_tot - marg_sq) / (n_tot * (n_tot - 1.0))

    alpha = 1.0 - (d_o / d_e) if d_e > 0.0 else 1.0
    return {
        "alpha": round(float(alpha), 5),
        "observed_disagreement_Do": round(float(d_o), 5),
        "expected_disagreement_De": round(float(d_e), 5),
        "n_raters": n_raters,
        "n_items_total": n_items,
        "n_items_pairable": items_used,
        "categories_observed": sorted(marginal_counts.keys()),
        "meets_v5_minimum_0_667": bool(alpha >= 0.667),
        "meets_v5_target_0_800": bool(alpha >= 0.800),
    }


@dataclass(frozen=True)
class UtteranceMetadataRecord:
    clip_id: str
    speaker_id: str
    session_id: str
    audio_sha256: str
    language: str                         # e.g. "si-LK"
    speaker_age_years: Optional[int]      # must be >= 60 for elderly cohort
    is_synthetic: bool                    # True -> QUARANTINED
    erc_protocol_id: Optional[str]
    consent_verified: bool
    verbal_assent_verified: bool
    vocal_expression_label: str           # Consensus from >=3 blinded native-Sinhala raters
    self_reported_state: Optional[str]    # Kept SEPARATE from vocal_expression_label!
    annotator_ratings: Tuple[Optional[str], ...]  # >=3 independent native-Sinhala annotators
    audio_qc_passed: bool
    recording_condition: str = "unspecified"      # e.g. "near_field_quiet", "far_field_care_home"
    dialect_region: str = "unspecified"
    duration_sec: float = 0.0


@dataclass(frozen=True)
class V5EligibilityRequirements:
    min_independent_speakers: int = 20
    target_independent_speakers: int = 40
    min_elderly_age_years: int = 60
    min_independent_annotators: int = 3
    min_krippendorff_alpha: float = 0.667
    min_clips_per_core_class: int = 50
    max_class_imbalance_ratio: float = 3.0
    min_audio_qc_pass_rate: float = 0.95
    allow_neu_as_calm: bool = False  # Phase V5 rule: NEVER auto-treat NEU as CALM


def audit_dataset_eligibility_v5(
    records: Sequence[UtteranceMetadataRecord],
    *,
    dataset_name: str,
    requirements: V5EligibilityRequirements = V5EligibilityRequirements(),
) -> Dict[str, Any]:
    """
    Audits a candidate corpus against ALL Phase V5 Sinhala elderly research gates.
    Returns `eligible_for_training_and_validation = False` and explicit failure reasons
    if ANY ethical, demographic, taxonomic, inter-annotator, or provenance gate fails.
    """
    blockers: List[str] = []

    if len(records) == 0:
        return {
            "dataset_name": dataset_name,
            "n_records": 0,
            "n_unique_speakers": 0,
            "eligible_for_training_and_validation": False,
            "decision": "INSUFFICIENT_DATA_FOR_SINHALA_ELDERLY_VALIDATION",
            "blockers": ["ZERO_RECORDINGS_AVAILABLE"],
        }

    # 1. Provenance & synthetic quarantine
    n_synth = sum(1 for r in records if r.is_synthetic)
    if n_synth > 0:
        blockers.append(f"SYNTHETIC_AUDIO_CONTAMINATION (n_synthetic={n_synth})")

    # 2. Language & Elderly age verification
    non_sinhala = sum(1 for r in records if not r.language.lower().startswith("si"))
    if non_sinhala > 0:
        blockers.append(f"NON_SINHALA_AUDIO_PRESENT (n_non_sinhala={non_sinhala})")

    non_elderly = sum(
        1 for r in records if r.speaker_age_years is None or r.speaker_age_years < requirements.min_elderly_age_years
    )
    if non_elderly > 0:
        blockers.append(f"NON_ELDERLY_OR_UNDOCUMENTED_AGE (n_lt_60_or_missing={non_elderly})")

    # 3. Ethics & consent verification
    missing_ethics = sum(
        1 for r in records if not (r.consent_verified and r.verbal_assent_verified and bool((r.erc_protocol_id or "").strip()))
    )
    if missing_ethics > 0:
        blockers.append(f"UNVERIFIED_ETHICS_CONSENT_OR_ASSENT (n_unverified={missing_ethics})")

    # 4. Speaker diversity gate
    speakers = sorted({r.speaker_id for r in records})
    if len(speakers) < requirements.min_independent_speakers:
        blockers.append(
            f"INSUFFICIENT_SPEAKER_DIVERSITY (n_speakers={len(speakers)} < {requirements.min_independent_speakers} minimum)"
        )

    # 5. Cross-speaker duplicate audio SHA-256 check
    sha_to_spks: Dict[str, set[str]] = {}
    for r in records:
        sha_to_spks.setdefault(r.audio_sha256, set()).add(r.speaker_id)
    cross_spk_dups = sum(1 for spk_set in sha_to_spks.values() if len(spk_set) > 1)
    if cross_spk_dups > 0:
        blockers.append(f"CROSS_SPEAKER_EXACT_AUDIO_DUPLICATES (count={cross_spk_dups})")

    # 6. Strict NEU vs CALM taxonomy check (NEVER auto-treat NEU as CALM)
    raw_labels = [r.vocal_expression_label.upper().strip() for r in records]
    neu_labels_present = sum(1 for lbl in raw_labels if lbl in FORBIDDEN_AUTO_CALM_LABELS)
    if neu_labels_present > 0 and not requirements.allow_neu_as_calm:
        blockers.append(
            f"NEUTRAL_NOT_DISTINGUISHED_FROM_CALM (n_neutral_labels={neu_labels_present}; "
            "auto-mapping NEU->CALM is strictly prohibited in Phase V5)"
        )

    # 7. Core 5-class balance check
    core_counts = Counter(lbl for lbl in raw_labels if lbl in V5_CORE_CLASSES)
    missing_classes = [c for c in V5_CORE_CLASSES if core_counts.get(c, 0) < requirements.min_clips_per_core_class]
    if missing_classes:
        blockers.append(
            f"INSUFFICIENT_PER_CLASS_SUPPORT (classes_below_{requirements.min_clips_per_core_class}={missing_classes})"
        )
    if all(core_counts.get(c, 0) > 0 for c in V5_CORE_CLASSES):
        imb_ratio = max(core_counts[c] for c in V5_CORE_CLASSES) / float(min(core_counts[c] for c in V5_CORE_CLASSES))
        if imb_ratio > requirements.max_class_imbalance_ratio:
            blockers.append(
                f"SEVERE_CLASS_IMBALANCE (max_min_ratio={imb_ratio:.2f} > {requirements.max_class_imbalance_ratio:.2f})"
            )
    else:
        imb_ratio = float("inf")

    # 8. 3-Annotator Krippendorff's Alpha check
    min_raters = min((len(r.annotator_ratings) for r in records), default=0)
    alpha_res: Dict[str, Any] = {"alpha": None, "status": "NOT_COMPUTED"}
    if min_raters < requirements.min_independent_annotators:
        blockers.append(
            f"INSUFFICIENT_INDEPENDENT_ANNOTATORS (min_raters={min_raters} < {requirements.min_independent_annotators})"
        )
    else:
        max_raters = max(len(r.annotator_ratings) for r in records)
        matrix: List[List[Optional[str]]] = [
            [
                r.annotator_ratings[k] if k < len(r.annotator_ratings) else None
                for r in records
            ]
            for k in range(max_raters)
        ]
        alpha_res = compute_krippendorff_alpha(matrix)
        if not alpha_res.get("meets_v5_minimum_0_667", False):
            blockers.append(
                f"LOW_INTER_ANNOTATOR_AGREEMENT (krippendorff_alpha={alpha_res.get('alpha')} < {requirements.min_krippendorff_alpha})"
            )

    # 9. Audio QC pass rate check
    qc_rate = float(np.mean([r.audio_qc_passed for r in records]))
    if qc_rate < requirements.min_audio_qc_pass_rate:
        blockers.append(f"LOW_AUDIO_QC_PASS_RATE ({qc_rate:.3f} < {requirements.min_audio_qc_pass_rate:.2f})")

    eligible = len(blockers) == 0
    return {
        "dataset_name": dataset_name,
        "n_records": len(records),
        "n_unique_speakers": len(speakers),
        "core_class_counts": {c: int(core_counts.get(c, 0)) for c in V5_CORE_CLASSES},
        "neutral_labels_detected": int(neu_labels_present),
        "class_imbalance_ratio": round(float(imb_ratio), 3) if np.isfinite(imb_ratio) else None,
        "audio_qc_pass_rate": round(qc_rate, 4),
        "krippendorff_alpha": alpha_res,
        "cross_speaker_exact_duplicates": int(cross_spk_dups),
        "eligible_for_training_and_validation": eligible,
        "decision": (
            "ELIGIBLE_FOR_V5_SPEAKER_INDEPENDENT_EVALUATION"
            if eligible
            else "INSUFFICIENT_DATA_FOR_SINHALA_ELDERLY_VALIDATION"
        ),
        "blockers": blockers,
    }


def create_speaker_independent_splits(
    records: Sequence[UtteranceMetadataRecord],
    *,
    train_frac: float = 0.60,
    val_frac: float = 0.20,
    seed: int = 42,
) -> Dict[str, List[UtteranceMetadataRecord]]:
    """
    Creates strictly speaker-disjoint `train / val / locked_test` partitions and asserts
    ZERO speaker overlap, ZERO session overlap, and ZERO exact audio SHA-256 overlap.
    """
    speakers = sorted({r.speaker_id for r in records})
    if len(speakers) < 3:
        raise ValueError(f"Need at least 3 distinct speakers to create train/val/test splits (got {len(speakers)}).")

    rng = np.random.default_rng(seed)
    perm = rng.permutation(speakers).tolist()
    n_tr = max(1, int(round(len(perm) * train_frac)))
    n_va = max(1, int(round(len(perm) * val_frac)))
    if n_tr + n_va >= len(perm):
        n_tr = max(1, len(perm) - 2)
        n_va = 1

    tr_spks = set(perm[:n_tr])
    va_spks = set(perm[n_tr : n_tr + n_va])
    te_spks = set(perm[n_tr + n_va :])

    splits = {
        "train": [r for r in records if r.speaker_id in tr_spks],
        "val": [r for r in records if r.speaker_id in va_spks],
        "locked_test": [r for r in records if r.speaker_id in te_spks],
    }
    assert_zero_leakage(splits)
    return splits


def assert_zero_leakage(splits: Dict[str, Sequence[UtteranceMetadataRecord]]) -> Dict[str, Any]:
    """Hard assertion guaranteeing zero speaker, session, or audio SHA-256 overlap across splits."""
    names = list(splits.keys())
    for i in range(len(names)):
        for j in range(i + 1, len(names)):
            a, b = names[i], names[j]
            spk_ov = {r.speaker_id for r in splits[a]} & {r.speaker_id for r in splits[b]}
            ses_ov = {r.session_id for r in splits[a]} & {r.session_id for r in splits[b]}
            sha_ov = {r.audio_sha256 for r in splits[a]} & {r.audio_sha256 for r in splits[b]}
            if spk_ov:
                raise AssertionError(f"SPEAKER_LEAKAGE between {a} and {b}: {sorted(spk_ov)[:5]}")
            if ses_ov:
                raise AssertionError(f"SESSION_LEAKAGE between {a} and {b}: {sorted(ses_ov)[:5]}")
            if sha_ov:
                raise AssertionError(f"AUDIO_DUPLICATE_LEAKAGE between {a} and {b}: {len(sha_ov)} hashes")
    return {
        "zero_speaker_overlap": True,
        "zero_session_overlap": True,
        "zero_audio_sha256_overlap": True,
        "split_sizes": {k: len(v) for k, v in splits.items()},
        "split_speaker_counts": {k: len({r.speaker_id for r in v}) for k, v in splits.items()},
    }
