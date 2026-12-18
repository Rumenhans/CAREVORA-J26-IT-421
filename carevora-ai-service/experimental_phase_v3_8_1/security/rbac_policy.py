"""
CAREVORA Phase V3.8.1 — Role-Based Access Control (RBAC) Policy & OS ACL Helper
===============================================================================
Enforces strict least-privilege separation across the five Sinhala research study roles:
  - PI_CUSTODIAN       : Offline Consent Key Vault, consent/withdrawal governance, 72h erasure, backup control
  - FIELD_RA_SCRUBBER  : Intake scrubbing, spoken-PII review attestation, session verbal assent logging
  - BLINDED_RATER      : Blinded scrubbed audio playback + independent label submission ONLY
  - ML_RESEARCHER      : De-identified corpus, acoustic feature extraction, manifest splitting, sealed evaluation
  - DPO_AUDITOR        : Audit log verification, compliance inspection, backup suppression verification ONLY
"""

from __future__ import annotations

import getpass
import os
import stat
import subprocess
from dataclasses import dataclass
from pathlib import Path
from typing import Dict, FrozenSet, Optional

from .persistent_audit_log import HashChainedAuditLog


class UnauthorizedAccessError(PermissionError):
    """Raised whenever an actor attempts an action outside their assigned research role."""


ROLE_PERMISSIONS: Dict[str, FrozenSet[str]] = {
    "PI_CUSTODIAN": frozenset(
        {
            "vault:write",
            "vault:read",
            "vault:erase",
            "consent:record",
            "consent:withdraw",
            "consent:read",
            "erasure:execute",
            "backup:create",
            "backup:restore_with_suppression",
            "backup:purge_expired",
            "audit:read_verify",
        }
    ),
    "FIELD_RA_SCRUBBER": frozenset(
        {
            "assent:record",
            "pii:review_scrub",
            "corpus:ingest_scrubbed",
            "consent:read",
        }
    ),
    "BLINDED_RATER": frozenset(
        {
            "audio:read_blinded",
            "annotation:write_blinded",
        }
    ),
    "ML_RESEARCHER": frozenset(
        {
            "corpus:read_deidentified",
            "features:write",
            "features:read",
            "manifest:write",
            "manifest:read",
            "locked_test:freeze",
            "locked_test:unseal",
        }
    ),
    "DPO_AUDITOR": frozenset(
        {
            "audit:read_verify",
            "consent:read",
            "backup:verify_suppression",
        }
    ),
}


@dataclass(frozen=True)
class ActorContext:
    actor_id: str
    role: str

    def __post_init__(self) -> None:
        if not self.actor_id or not self.actor_id.strip():
            raise ValueError("actor_id must be non-empty")
        if self.role not in ROLE_PERMISSIONS:
            raise UnauthorizedAccessError(f"Unknown research role: {self.role!r}")


class RBACEnforcer:
    """Central RBAC policy gate that logs every ALLOW and DENY decision to the persistent audit log."""

    def __init__(self, audit_log: HashChainedAuditLog) -> None:
        self.audit_log = audit_log

    def assert_allowed(
        self,
        actor: ActorContext,
        permission: str,
        *,
        resource: str,
        subject_pseudonym: Optional[str] = None,
    ) -> None:
        allowed = ROLE_PERMISSIONS.get(actor.role, frozenset())
        if permission not in allowed:
            self.audit_log.append(
                actor_id=actor.actor_id,
                actor_role=actor.role,
                action=f"RBAC_CHECK:{permission}",
                resource=resource,
                outcome="DENY",
                subject_pseudonym=subject_pseudonym,
                details={"required_permission": permission},
            )
            raise UnauthorizedAccessError(
                f"Access denied: role={actor.role} (actor={actor.actor_id}) lacks permission={permission!r} on {resource}."
            )
        self.audit_log.append(
            actor_id=actor.actor_id,
            actor_role=actor.role,
            action=f"RBAC_CHECK:{permission}",
            resource=resource,
            outcome="ALLOW",
            subject_pseudonym=subject_pseudonym,
            details={"required_permission": permission},
        )


def apply_owner_only_os_acl(path: Path) -> Dict[str, object]:
    """
    Applies restrictive owner-only filesystem ACLs to a research vault or storage directory/file.
    - On Windows: invokes `icacls` to disable inheritance and grant access exclusively to current OS user.
    - On POSIX: enforces `chmod 0700` (directory) or `0600` (file).
    Note: Multi-role institutional deployments must map each research role to a dedicated OS/AD account.
    """
    target = Path(path)
    if not target.exists():
        raise FileNotFoundError(f"Cannot apply OS ACL to non-existent path: {target}")

    if os.name == "nt":
        user = os.environ.get("USERNAME") or getpass.getuser()
        grant_spec = f"{user}:(OI)(CI)F" if target.is_dir() else f"{user}:F"
        proc = subprocess.run(
            ["icacls", str(target), "/inheritance:r", "/grant:r", grant_spec],
            capture_output=True,
            text=True,
            check=False,
        )
        return {
            "platform": "windows_ntfs_icacls",
            "applied": proc.returncode == 0,
            "owner": user,
            "returncode": proc.returncode,
            "note": "Owner-only NTFS ACL applied; institutional deployment requires per-role AD/OS accounts.",
        }

    mode = stat.S_IRWXU if target.is_dir() else (stat.S_IRUSR | stat.S_IWUSR)
    os.chmod(target, mode)
    return {
        "platform": "posix_chmod",
        "applied": True,
        "mode_octal": oct(mode),
        "note": "Owner-only POSIX mode applied; institutional deployment requires per-role OS accounts.",
    }
