"""
CAREVORA Phase V3.8.1 — Persistent Hash-Chained Audit Log & Persistent LockedTestSeal
=====================================================================================
Remediates the V3.8 finding that V3.7 `LockedTestSeal.audit_log` was an ephemeral in-memory
list discarded on process exit and that no persistent tamper-evident audit trail existed.
"""

from __future__ import annotations

import hashlib
import json
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Dict, List, Optional, Sequence

GENESIS_HASH = "0" * 64
PROHIBITED_AUDIT_PII_KEYS = {
    "full_name",
    "participant_name",
    "guardian_name",
    "nic",
    "nic_number",
    "phone",
    "phone_number",
    "address",
    "room_number",
    "date_of_birth",
    "dob",
    "raw_transcript",
}


class AuditLogTamperError(RuntimeError):
    """Raised when SHA-256 hash-chain verification detects altered, removed, or inserted entries."""


class LockedTestViolationError(RuntimeError):
    """Raised when locked_test single-use or pre-freeze rules are violated."""


def _utc_now_iso() -> str:
    return datetime.now(timezone.utc).isoformat()


def _assert_no_prohibited_pii_keys(payload: Any, path: str = "") -> None:
    if isinstance(payload, dict):
        for k, v in payload.items():
            key_lower = str(k).strip().lower()
            if key_lower in PROHIBITED_AUDIT_PII_KEYS:
                raise ValueError(f"Audit log rejected prohibited PII field: {path}{k}")
            _assert_no_prohibited_pii_keys(v, path=f"{path}{k}.")
    elif isinstance(payload, list):
        for idx, item in enumerate(payload):
            _assert_no_prohibited_pii_keys(item, path=f"{path}[{idx}].")


class HashChainedAuditLog:
    """
    Append-only JSONL audit log persisted to disk with cryptographic SHA-256 hash chaining.
    Every entry binds to the previous entry's SHA-256 digest so any retrospective deletion,
    reordering, or byte edit invalidates `verify_chain()`.
    """

    def __init__(self, log_path: Path) -> None:
        self.log_path = Path(log_path)
        self.log_path.parent.mkdir(parents=True, exist_ok=True)

    def _last_hash_and_seq(self) -> tuple[str, int]:
        if not self.log_path.exists():
            return GENESIS_HASH, 0
        lines = [ln for ln in self.log_path.read_text(encoding="utf-8").splitlines() if ln.strip()]
        if not lines:
            return GENESIS_HASH, 0
        last_entry = json.loads(lines[-1])
        return str(last_entry["entry_hash"]), int(last_entry["seq"])

    @staticmethod
    def _compute_entry_hash(entry_without_hash: Dict[str, Any]) -> str:
        canonical = json.dumps(entry_without_hash, sort_keys=True, separators=(",", ":")).encode("utf-8")
        return hashlib.sha256(canonical).hexdigest()

    def append(
        self,
        *,
        actor_id: str,
        actor_role: str,
        action: str,
        resource: str,
        outcome: str,
        subject_pseudonym: Optional[str] = None,
        details: Optional[Dict[str, Any]] = None,
    ) -> Dict[str, Any]:
        clean_details = details or {}
        _assert_no_prohibited_pii_keys(clean_details)

        prev_hash, last_seq = self._last_hash_and_seq()
        entry_body: Dict[str, Any] = {
            "seq": last_seq + 1,
            "timestamp_utc": _utc_now_iso(),
            "actor_id": actor_id,
            "actor_role": actor_role,
            "action": action,
            "resource": resource,
            "outcome": outcome,
            "subject_pseudonym": subject_pseudonym,
            "details": clean_details,
            "prev_hash": prev_hash,
        }
        entry_hash = self._compute_entry_hash(entry_body)
        full_entry = dict(entry_body)
        full_entry["entry_hash"] = entry_hash

        with open(self.log_path, "a", encoding="utf-8") as fh:
            fh.write(json.dumps(full_entry, sort_keys=True) + "\n")
            fh.flush()
        return full_entry

    def read_entries(self) -> List[Dict[str, Any]]:
        if not self.log_path.exists():
            return []
        lines = [ln for ln in self.log_path.read_text(encoding="utf-8").splitlines() if ln.strip()]
        return [json.loads(ln) for ln in lines]

    def verify_chain(self) -> Dict[str, Any]:
        """Verifies every entry's sequence number, prev_hash link, and SHA-256 digest."""
        entries = self.read_entries()
        expected_prev = GENESIS_HASH
        for idx, entry in enumerate(entries, start=1):
            if int(entry.get("seq", -1)) != idx:
                raise AuditLogTamperError(f"Sequence mismatch at line {idx}: got {entry.get('seq')}")
            if entry.get("prev_hash") != expected_prev:
                raise AuditLogTamperError(f"Broken hash chain at seq {idx}")
            claimed_hash = entry.get("entry_hash")
            body = {k: v for k, v in entry.items() if k != "entry_hash"}
            recomputed = self._compute_entry_hash(body)
            if claimed_hash != recomputed:
                raise AuditLogTamperError(f"Tampered audit entry at seq {idx}: hash mismatch")
            expected_prev = recomputed
        return {
            "valid": True,
            "entry_count": len(entries),
            "head_hash": expected_prev,
        }


class PersistentLockedTestSeal:
    """
    Disk-persisted, audit-logged single-use LockedTestSeal.
    Survives process restarts and blocks repeated locked_test evaluation attempts.
    """

    def __init__(
        self,
        *,
        seal_state_path: Path,
        audit_log: HashChainedAuditLog,
        locked_test_manifest_sha256: Optional[str] = None,
    ) -> None:
        self.seal_state_path = Path(seal_state_path)
        self.seal_state_path.parent.mkdir(parents=True, exist_ok=True)
        self.audit_log = audit_log

        if self.seal_state_path.exists():
            state = self._load_and_verify_state()
            if (
                locked_test_manifest_sha256 is not None
                and state["locked_test_manifest_sha256"] != locked_test_manifest_sha256
            ):
                raise LockedTestViolationError(
                    "Persisted locked_test manifest SHA-256 differs from requested manifest."
                )
        else:
            if not locked_test_manifest_sha256:
                raise ValueError("locked_test_manifest_sha256 is required to initialize a new seal")
            self._save_state(
                {
                    "locked_test_manifest_sha256": locked_test_manifest_sha256,
                    "model_selection_frozen": False,
                    "frozen_model_config_sha256": None,
                    "unsealed_count": 0,
                    "created_at_utc": _utc_now_iso(),
                    "last_updated_utc": _utc_now_iso(),
                }
            )
            self.audit_log.append(
                actor_id="system",
                actor_role="SYSTEM",
                action="LOCKED_TEST_SEAL_INITIALIZED",
                resource=str(self.seal_state_path.name),
                outcome="SUCCESS",
                details={"locked_test_manifest_sha256": locked_test_manifest_sha256},
            )

    @staticmethod
    def _state_digest(body: Dict[str, Any]) -> str:
        raw = json.dumps(body, sort_keys=True, separators=(",", ":")).encode("utf-8")
        return hashlib.sha256(raw).hexdigest()

    def _save_state(self, body: Dict[str, Any]) -> None:
        persisted = dict(body)
        persisted["state_sha256"] = self._state_digest(body)
        self.seal_state_path.write_text(json.dumps(persisted, indent=2, sort_keys=True), encoding="utf-8")

    def _load_and_verify_state(self) -> Dict[str, Any]:
        raw = json.loads(self.seal_state_path.read_text(encoding="utf-8"))
        claimed = raw.get("state_sha256")
        body = {k: v for k, v in raw.items() if k != "state_sha256"}
        if claimed != self._state_digest(body):
            raise AuditLogTamperError("LockedTestSeal persisted state file failed SHA-256 integrity check.")
        return body

    def get_state(self) -> Dict[str, Any]:
        return self._load_and_verify_state()

    def freeze_model_selection(
        self, *, actor_id: str, actor_role: str, config_payload: Dict[str, Any]
    ) -> str:
        state = self._load_and_verify_state()
        if state["unsealed_count"] >= 1:
            self.audit_log.append(
                actor_id=actor_id,
                actor_role=actor_role,
                action="LOCKED_TEST_RE_FREEZE_ATTEMPT",
                resource=str(self.seal_state_path.name),
                outcome="DENY",
                details={"reason": "already_unsealed"},
            )
            raise LockedTestViolationError("Cannot re-freeze model selection after locked_test has been unsealed.")

        digest = hashlib.sha256(
            json.dumps(config_payload, sort_keys=True, separators=(",", ":")).encode("utf-8")
        ).hexdigest()
        state["model_selection_frozen"] = True
        state["frozen_model_config_sha256"] = digest
        state["last_updated_utc"] = _utc_now_iso()
        self._save_state(state)
        self.audit_log.append(
            actor_id=actor_id,
            actor_role=actor_role,
            action="MODEL_SELECTION_FROZEN",
            resource=str(self.seal_state_path.name),
            outcome="SUCCESS",
            details={"frozen_model_config_sha256": digest},
        )
        return digest

    def access_locked_test(
        self, *, actor_id: str, actor_role: str, locked_records: Sequence[Any]
    ) -> Sequence[Any]:
        state = self._load_and_verify_state()
        if not state["model_selection_frozen"] or not state["frozen_model_config_sha256"]:
            self.audit_log.append(
                actor_id=actor_id,
                actor_role=actor_role,
                action="LOCKED_TEST_UNSEAL",
                resource=str(self.seal_state_path.name),
                outcome="DENY",
                details={"reason": "model_selection_not_frozen"},
            )
            raise LockedTestViolationError(
                "LOCKED_TEST_VIOLATION: Cannot unseal locked_test before model selection is frozen."
            )
        if int(state["unsealed_count"]) >= 1:
            self.audit_log.append(
                actor_id=actor_id,
                actor_role=actor_role,
                action="LOCKED_TEST_UNSEAL",
                resource=str(self.seal_state_path.name),
                outcome="DENY",
                details={"reason": "already_unsealed_once"},
            )
            raise LockedTestViolationError(
                "LOCKED_TEST_VIOLATION: locked_test was already unsealed once; repeated tuning/evaluation is prohibited."
            )

        state["unsealed_count"] = 1
        state["last_updated_utc"] = _utc_now_iso()
        self._save_state(state)
        self.audit_log.append(
            actor_id=actor_id,
            actor_role=actor_role,
            action="LOCKED_TEST_UNSEAL",
            resource=str(self.seal_state_path.name),
            outcome="ALLOW",
            details={
                "locked_test_manifest_sha256": state["locked_test_manifest_sha256"],
                "frozen_model_config_sha256": state["frozen_model_config_sha256"],
                "record_count": len(locked_records),
            },
        )
        return locked_records
