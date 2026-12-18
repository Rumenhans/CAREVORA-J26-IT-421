"""
CAREVORA Phase V3.8.1 — Pseudonym Hygiene & Sinhala Spoken-PII Detection / Review Gate
=======================================================================================
Remediates two V3.8 gaps:
  1. Runtime enforcement of strict `^SIN_ELDER_[0-9]{3}$` pseudonym hygiene on IDs & file paths.
  2. Automated Sinhala Unicode + English/code-switched spoken-PII screening paired with a
     mandatory human bilingual Research Assistant (RA) scrubbing attestation gate.

IMPORTANT LIMITATION: Automated text/transcript regex scanning is a decision-support safeguard
only; it cannot guarantee 100% recall on arbitrary spoken Sinhala names. Therefore, human
bilingual audio listen-through (`human_ra_scrub_verified=True`) remains mandatory before archival.
"""

from __future__ import annotations

import re
from dataclasses import dataclass, field
from typing import Dict, List, Optional, Sequence

SPEAKER_ID_RE = re.compile(r"^SIN_ELDER_[0-9]{3}$")
SESSION_ID_RE = re.compile(r"^SIN_ELDER_[0-9]{3}_S[0-9]{2}$")
CLIP_ID_RE = re.compile(r"^SIN_ELDER_[0-9]{3}_U[0-9]{4}$")

# Direct PII indicators forbidden in paths, filenames, or metadata identifiers
_PATH_PII_PATTERNS: Sequence[tuple[str, re.Pattern[str]]] = (
    ("SRI_LANKAN_NIC", re.compile(r"(?<!\d)(?:\d{9}[VvXx]|\d{12})(?!\d)")),
    ("SRI_LANKAN_PHONE", re.compile(r"(?:\+94|(?<!\d)0)(?:\s|-)?(?:7\d|11|[2-689]\d)(?:\s|-)?\d{3}(?:\s|-)?\d{4}(?!\d)")),
    ("ROOM_NUMBER", re.compile(r"\broom[_\-\s#]*\d+\b", re.IGNORECASE)),
    ("EMAIL_ADDRESS", re.compile(r"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}")),
    ("DOB_ISO", re.compile(r"\b(?:19|20)\d{2}[-/]\d{2}[-/]\d{2}\b")),
)

# Sinhala Unicode & English spoken-PII cue patterns (screening aid for RA review)
_SPOKEN_PII_PATTERNS: Sequence[tuple[str, re.Pattern[str]]] = (
    ("SI_SELF_NAME_CUE", re.compile(r"(?:මගේ\s+නම|මට\s+කියන්නේ|නම\s+තමයි|මම\s+[\u0D80-\u0DFF]{2,}\s+කියලා)")),
    ("SI_FAMILY_MEMBER_CUE", re.compile(r"(?:මගේ\s+(?:පුතා|දුව|බිරිඳ|සැමියා|මුණුබුරා|මිණිබිරිය)\s+[\u0D80-\u0DFF]{2,})")),
    ("SI_LOCATION_ADDRESS_CUE", re.compile(r"(?:මගේ\s+ගම|ලිපිනය|කාමර\s*අංක|වැඩිහිටි\s*නිවාස|පාරේ\s+පදිංචි|රෝහලේ)")),
    ("SI_ID_OR_PHONE_CUE", re.compile(r"(?:හැඳුනුම්පත්|ජාතික\s*හැඳුනුම්|දුරකථන\s*අංක)")),
    ("EN_SELF_NAME_CUE", re.compile(r"\b(?:my\s+name\s+is|call\s+me|i\s+am\s+[A-Z][a-z]{2,})\b", re.IGNORECASE)),
    ("EN_LOCATION_ROOM_CUE", re.compile(r"\b(?:room\s*(?:number|no\.?|#)?\s*\d+|ward\s*\d+|my\s+address\s+is|care\s*home)\b", re.IGNORECASE)),
    ("SRI_LANKAN_NIC", re.compile(r"(?<!\d)(?:\d{9}[VvXx]|\d{12})(?!\d)")),
    ("SRI_LANKAN_PHONE", re.compile(r"(?:\+94|(?<!\d)0)(?:\s|-)?(?:7\d|11|[2-689]\d)(?:\s|-)?\d{3}(?:\s|-)?\d{4}(?!\d)")),
    ("EMAIL_ADDRESS", re.compile(r"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}")),
)


class PIIGuardViolationError(ValueError):
    """Raised when pseudonym hygiene, spoken-PII review, or RA scrub attestation fails."""


@dataclass(frozen=True)
class SpokenPIIFinding:
    category: str
    matched_span_length: int
    char_start: int
    char_end: int


@dataclass
class SpokenPIIScanResult:
    pii_detected: bool
    findings: List[SpokenPIIFinding] = field(default_factory=list)
    categories: List[str] = field(default_factory=list)
    requires_human_ra_review: bool = True


@dataclass(frozen=True)
class PIIScrubAttestation:
    clip_id: str
    reviewer_actor_id: str
    human_ra_scrub_verified: bool
    scrub_action: str  # NO_PII_CONFIRMED | TRIMMED_AND_REVERIFIED | FALSE_POSITIVE_VERIFIED | DELETED
    automated_scan_flagged: bool
    rationale: Optional[str] = None


def validate_pseudonym_and_path(
    *,
    speaker_id: str,
    session_id: str,
    clip_id: str,
    relative_audio_name: Optional[str] = None,
) -> None:
    """Enforces strict pseudonym regexes and rejects embedded direct PII in IDs or filenames."""
    if not SPEAKER_ID_RE.match(speaker_id or ""):
        raise PIIGuardViolationError(
            f"Invalid speaker pseudonym format: {speaker_id!r}. Required pattern: ^SIN_ELDER_[0-9]{{3}}$."
        )
    if not SESSION_ID_RE.match(session_id or "") or not session_id.startswith(f"{speaker_id}_S"):
        raise PIIGuardViolationError(
            f"Invalid session_id {session_id!r} for speaker {speaker_id!r}. Required pattern: {speaker_id}_S[0-9]{{2}}."
        )
    if not CLIP_ID_RE.match(clip_id or "") or not clip_id.startswith(f"{speaker_id}_U"):
        raise PIIGuardViolationError(
            f"Invalid clip_id {clip_id!r} for speaker {speaker_id!r}. Required pattern: {speaker_id}_U[0-9]{{4}}."
        )
    if relative_audio_name is not None:
        # Filenames must be strictly pseudonymous (no real names, room numbers, NICs, or phones)
        expected_base = f"{clip_id}.wav"
        if relative_audio_name not in (expected_base, f"{expected_base}.enc"):
            raise PIIGuardViolationError(
                f"Audio filename {relative_audio_name!r} rejected; only strict pseudonym filename {expected_base!r} is allowed."
            )
        for cat, pat in _PATH_PII_PATTERNS:
            if pat.search(relative_audio_name):
                raise PIIGuardViolationError(f"Prohibited PII pattern ({cat}) detected in audio path.")


def scan_sinhala_spoken_pii(
    transcript_text: str,
    *,
    known_sensitive_terms: Optional[Sequence[str]] = None,
) -> SpokenPIIScanResult:
    """
    Screens Sinhala Unicode and English/code-switched transcripts for spoken PII indicators.
    Notice: Returns matched span positions/categories ONLY — never copies the raw PII string
    into logs or audit payloads.
    """
    text = transcript_text or ""
    findings: List[SpokenPIIFinding] = []

    for category, pattern in _SPOKEN_PII_PATTERNS:
        for m in pattern.finditer(text):
            findings.append(
                SpokenPIIFinding(
                    category=category,
                    matched_span_length=m.end() - m.start(),
                    char_start=m.start(),
                    char_end=m.end(),
                )
            )

    if known_sensitive_terms:
        lowered = text.lower()
        for term in known_sensitive_terms:
            clean_term = (term or "").strip()
            if len(clean_term) < 2:
                continue
            idx = lowered.find(clean_term.lower())
            if idx != -1:
                findings.append(
                    SpokenPIIFinding(
                        category="KNOWN_SENSITIVE_TERM_MATCH",
                        matched_span_length=len(clean_term),
                        char_start=idx,
                        char_end=idx + len(clean_term),
                    )
                )

    categories = sorted({f.category for f in findings})
    return SpokenPIIScanResult(
        pii_detected=len(findings) > 0,
        findings=findings,
        categories=categories,
        requires_human_ra_review=True,
    )


def assert_pii_scrub_gate_passed(attestation: PIIScrubAttestation) -> Dict[str, object]:
    """
    Enforces the mandatory human-in-the-loop spoken-PII review gate before any audio clip
    can be written to encrypted research storage.
    """
    if not attestation.human_ra_scrub_verified:
        raise PIIGuardViolationError(
            f"Clip {attestation.clip_id} rejected: mandatory bilingual human RA spoken-PII review not completed."
        )
    valid_actions = {
        "NO_PII_CONFIRMED",
        "TRIMMED_AND_REVERIFIED",
        "FALSE_POSITIVE_VERIFIED",
        "DELETED",
    }
    if attestation.scrub_action not in valid_actions:
        raise PIIGuardViolationError(f"Unrecognized scrub_action: {attestation.scrub_action!r}")

    if attestation.scrub_action == "DELETED":
        raise PIIGuardViolationError(
            f"Clip {attestation.clip_id} marked DELETED during spoken-PII scrubbing and cannot be archived."
        )

    if attestation.automated_scan_flagged and attestation.scrub_action == "NO_PII_CONFIRMED":
        raise PIIGuardViolationError(
            f"Clip {attestation.clip_id} triggered automated spoken-PII detection; RA must either trim & reverify "
            f"(TRIMMED_AND_REVERIFIED), delete clip (DELETED), or document false-positive rationale (FALSE_POSITIVE_VERIFIED)."
        )

    if attestation.scrub_action == "FALSE_POSITIVE_VERIFIED" and not (attestation.rationale or "").strip():
        raise PIIGuardViolationError(
            f"Clip {attestation.clip_id} requires non-empty rationale when overriding an automated spoken-PII flag."
        )

    return {
        "clip_id": attestation.clip_id,
        "pii_gate_passed": True,
        "scrub_action": attestation.scrub_action,
        "automated_scan_flagged": attestation.automated_scan_flagged,
        "reviewer_actor_id": attestation.reviewer_actor_id,
    }
