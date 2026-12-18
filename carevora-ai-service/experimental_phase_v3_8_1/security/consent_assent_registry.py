"""
CAREVORA Phase V3.8.1 — Per-Participant Consent & Ongoing Verbal Assent Registry
================================================================================
Remediates the V3.8 gap where V3.7 tracked only study-level `EthicsApprovalRecord` and
lacked per-participant consent status, scope, expiry, withdrawal SLA tracking, and
per-session verbal assent / dissent override enforcement.

Composes V3.7 study-level ethics gating without modifying `experimental_phase_v3_7/`.
"""

from __future__ import annotations

import json
from dataclasses import asdict, dataclass, field
from datetime import datetime, timedelta, timezone
from pathlib import Path
from typing import Dict, List, Optional, Sequence

from .crypto_aes256gcm import decrypt_envelope, encrypt_envelope
from .persistent_audit_log import HashChainedAuditLog
from .rbac_policy import ActorContext, RBACEnforcer
from .sinhala_pii_guard import SPEAKER_ID_RE, SESSION_ID_RE

VALID_CONSENT_SCOPES = frozenset(
    {"VOCAL_RECORDING", "BLINDED_ANNOTATION", "ACOUSTIC_FEATURES", "HESITATION_TRACK"}
)
VALID_AUTHORIZED_BY = frozenset({"RESIDENT", "LEGAL_GUARDIAN", "POWER_OF_ATTORNEY"})
CONSENT_REGISTRY_AAD = b"CAREVORA_V3_8_1_CONSENT_ASSENT_REGISTRY_V1"


class ConsentOrAssentViolationError(PermissionError):
    """Raised when study ethics, participant consent, or session verbal assent checks fail."""


@dataclass(frozen=True)
class StudyEthicsGate:
    erc_approval_verified: bool = False
    erc_protocol_id: Optional[str] = None
    erc_approval_date: Optional[str] = None
    care_home_site_authorization_verified: bool = False

    def is_verified(self) -> bool:
        return (
            self.erc_approval_verified
            and bool((self.erc_protocol_id or "").strip())
            and bool((self.erc_approval_date or "").strip())
            and self.care_home_site_authorization_verified
        )


@dataclass
class ParticipantConsentRecord:
    pseudonym_id: str
    consent_id: str
    consent_version: str
    consent_scopes: List[str]
    authorized_by: str  # RESIDENT | LEGAL_GUARDIAN | POWER_OF_ATTORNEY
    status: str = "GRANTED"  # GRANTED | WITHDRAWN | EXPIRED
    erc_protocol_id: Optional[str] = None
    granted_at_utc: str = field(default_factory=lambda: datetime.now(timezone.utc).isoformat())
    expires_at_utc: Optional[str] = None
    withdrawn_at_utc: Optional[str] = None
    withdrawal_reason: Optional[str] = None
    erasure_due_by_utc: Optional[str] = None


@dataclass
class SessionAssentRecord:
    session_id: str
    pseudonym_id: str
    verbal_assent_verified: bool
    dissent_observed: bool
    recorded_by_actor_id: str
    recorded_at_utc: str = field(default_factory=lambda: datetime.now(timezone.utc).isoformat())
    notes: Optional[str] = None


class ConsentAssentRegistry:
    """
    Encrypted-at-rest registry tracking per-participant consent scopes, expiry, withdrawal
    72-hour erasure deadlines, and per-session ongoing verbal assent / dissent stops.
    """

    def __init__(
        self,
        *,
        registry_file: Path,
        encryption_key: bytes,
        study_ethics_gate: StudyEthicsGate,
        rbac: RBACEnforcer,
        audit_log: HashChainedAuditLog,
    ) -> None:
        self.registry_file = Path(registry_file)
        self.registry_file.parent.mkdir(parents=True, exist_ok=True)
        self._key = encryption_key
        self.study_ethics_gate = study_ethics_gate
        self.rbac = rbac
        self.audit_log = audit_log

        if not self.registry_file.exists():
            self._save({"consents": {}, "sessions": {}})
        else:
            self._load()

    def _save(self, payload: Dict[str, object]) -> None:
        raw = json.dumps(payload, sort_keys=True).encode("utf-8")
        self.registry_file.write_bytes(encrypt_envelope(self._key, raw, aad=CONSENT_REGISTRY_AAD))

    def _load(self) -> Dict[str, Dict[str, dict]]:
        raw = decrypt_envelope(self._key, self.registry_file.read_bytes(), aad=CONSENT_REGISTRY_AAD)
        return json.loads(raw.decode("utf-8"))

    def record_participant_consent(
        self,
        *,
        actor: ActorContext,
        pseudonym_id: str,
        consent_id: str,
        consent_version: str,
        consent_scopes: Sequence[str],
        authorized_by: str,
        expires_at_utc: Optional[str] = None,
    ) -> ParticipantConsentRecord:
        self.rbac.assert_allowed(
            actor, "consent:record", resource="consent_assent_registry", subject_pseudonym=pseudonym_id
        )
        if not self.study_ethics_gate.is_verified():
            raise ConsentOrAssentViolationError(
                "ETHICS_NOT_VERIFIED: Cannot record live participant consent while ERC/site approval is unverified."
            )
        if not SPEAKER_ID_RE.match(pseudonym_id):
            raise ValueError(f"Invalid pseudonym_id: {pseudonym_id!r}")
        if authorized_by not in VALID_AUTHORIZED_BY:
            raise ValueError(f"Invalid authorized_by: {authorized_by!r}")
        scopes = sorted(set(consent_scopes))
        if not scopes or not set(scopes).issubset(VALID_CONSENT_SCOPES):
            raise ValueError(f"Invalid consent_scopes: {scopes!r}")

        rec = ParticipantConsentRecord(
            pseudonym_id=pseudonym_id,
            consent_id=consent_id,
            consent_version=consent_version,
            consent_scopes=scopes,
            authorized_by=authorized_by,
            status="GRANTED",
            erc_protocol_id=self.study_ethics_gate.erc_protocol_id,
            expires_at_utc=expires_at_utc,
        )
        data = self._load()
        data["consents"][pseudonym_id] = asdict(rec)
        self._save(data)
        self.audit_log.append(
            actor_id=actor.actor_id,
            actor_role=actor.role,
            action="CONSENT_RECORDED",
            resource="consent_assent_registry",
            outcome="SUCCESS",
            subject_pseudonym=pseudonym_id,
            details={
                "consent_id": consent_id,
                "consent_version": consent_version,
                "authorized_by": authorized_by,
                "scopes": scopes,
            },
        )
        return rec

    def record_session_assent(
        self,
        *,
        actor: ActorContext,
        session_id: str,
        pseudonym_id: str,
        verbal_assent_verified: bool,
        dissent_observed: bool = False,
        notes: Optional[str] = None,
    ) -> SessionAssentRecord:
        self.rbac.assert_allowed(
            actor, "assent:record", resource="consent_assent_registry", subject_pseudonym=pseudonym_id
        )
        if not SESSION_ID_RE.match(session_id) or not session_id.startswith(f"{pseudonym_id}_S"):
            raise ValueError(f"Invalid session_id {session_id!r} for pseudonym {pseudonym_id!r}")

        effective_assent = bool(verbal_assent_verified) and not bool(dissent_observed)
        rec = SessionAssentRecord(
            session_id=session_id,
            pseudonym_id=pseudonym_id,
            verbal_assent_verified=effective_assent,
            dissent_observed=bool(dissent_observed),
            recorded_by_actor_id=actor.actor_id,
            notes=notes,
        )
        data = self._load()
        data["sessions"][session_id] = asdict(rec)
        self._save(data)
        self.audit_log.append(
            actor_id=actor.actor_id,
            actor_role=actor.role,
            action="SESSION_ASSENT_RECORDED",
            resource=session_id,
            outcome="ALLOW" if effective_assent else "DISSENT_HALT",
            subject_pseudonym=pseudonym_id,
            details={
                "verbal_assent_verified": effective_assent,
                "dissent_observed": bool(dissent_observed),
            },
        )
        return rec

    def withdraw_participant(
        self,
        *,
        actor: ActorContext,
        pseudonym_id: str,
        reason: str,
        withdrawn_at: Optional[datetime] = None,
    ) -> ParticipantConsentRecord:
        self.rbac.assert_allowed(
            actor, "consent:withdraw", resource="consent_assent_registry", subject_pseudonym=pseudonym_id
        )
        data = self._load()
        raw_rec = data["consents"].get(pseudonym_id)
        if not raw_rec:
            raise KeyError(f"No consent record found for pseudonym {pseudonym_id!r}")

        now_dt = withdrawn_at or datetime.now(timezone.utc)
        due_dt = now_dt + timedelta(hours=72)
        raw_rec["status"] = "WITHDRAWN"
        raw_rec["withdrawn_at_utc"] = now_dt.isoformat()
        raw_rec["withdrawal_reason"] = reason
        raw_rec["erasure_due_by_utc"] = due_dt.isoformat()
        data["consents"][pseudonym_id] = raw_rec
        self._save(data)

        self.audit_log.append(
            actor_id=actor.actor_id,
            actor_role=actor.role,
            action="CONSENT_WITHDRAWN",
            resource="consent_assent_registry",
            outcome="SUCCESS",
            subject_pseudonym=pseudonym_id,
            details={
                "consent_id": raw_rec["consent_id"],
                "erasure_due_by_utc": raw_rec["erasure_due_by_utc"],
                "reason": reason,
            },
        )
        return ParticipantConsentRecord(**raw_rec)

    def get_consent(self, *, actor: ActorContext, pseudonym_id: str) -> Optional[ParticipantConsentRecord]:
        self.rbac.assert_allowed(
            actor, "consent:read", resource="consent_assent_registry", subject_pseudonym=pseudonym_id
        )
        data = self._load()
        raw = data["consents"].get(pseudonym_id)
        return ParticipantConsentRecord(**raw) if raw else None

    def assert_active_consent_and_assent(
        self,
        *,
        pseudonym_id: str,
        required_scope: str,
        session_id: Optional[str] = None,
        now_utc: Optional[datetime] = None,
    ) -> ParticipantConsentRecord:
        """
        Strict fail-closed gate verifying:
          1. Study-level ERC + site authorization gate is verified.
          2. Participant consent exists, status == GRANTED, covers required_scope, and is unexpired.
          3. When session_id is provided, affirmative verbal_assent_verified == True AND dissent_observed == False.
        """
        if not self.study_ethics_gate.is_verified():
            raise ConsentOrAssentViolationError(
                "ETHICS_NOT_VERIFIED: Study ERC/IRB approval and site authorization are not verified."
            )

        data = self._load()
        raw_rec = data["consents"].get(pseudonym_id)
        if not raw_rec:
            raise ConsentOrAssentViolationError(f"CONSENT_MISSING: No consent record for {pseudonym_id}.")

        rec = ParticipantConsentRecord(**raw_rec)
        if rec.status == "WITHDRAWN":
            raise ConsentOrAssentViolationError(
                f"CONSENT_WITHDRAWN: Participant {pseudonym_id} withdrew consent at {rec.withdrawn_at_utc}."
            )
        if rec.status != "GRANTED":
            raise ConsentOrAssentViolationError(
                f"CONSENT_INACTIVE: Participant {pseudonym_id} has status={rec.status}."
            )

        now_dt = now_utc or datetime.now(timezone.utc)
        if rec.expires_at_utc:
            exp_dt = datetime.fromisoformat(rec.expires_at_utc)
            if exp_dt <= now_dt:
                raise ConsentOrAssentViolationError(
                    f"CONSENT_EXPIRED: Consent {rec.consent_id} for {pseudonym_id} expired at {rec.expires_at_utc}."
                )

        if required_scope not in rec.consent_scopes:
            raise ConsentOrAssentViolationError(
                f"CONSENT_SCOPE_DENIED: Participant {pseudonym_id} did not opt into scope {required_scope!r}."
            )

        if session_id is not None:
            raw_sess = data["sessions"].get(session_id)
            if not raw_sess:
                raise ConsentOrAssentViolationError(
                    f"SESSION_ASSENT_MISSING: No ongoing verbal assent record for session {session_id}."
                )
            sess = SessionAssentRecord(**raw_sess)
            if sess.dissent_observed or not sess.verbal_assent_verified:
                raise ConsentOrAssentViolationError(
                    f"PARTICIPANT_DISSENT_OR_NO_ASSENT: Recording/ingestion blocked for session {session_id} "
                    f"(dissent unconditionally overrides proxy consent)."
                )

        return rec
