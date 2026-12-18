"""
CAREVORA Phase V3.8.1 — Encrypted Backup Retention & Deletion Suppression Replay
================================================================================
Remediates the V3.8 gap where restoring an older backup snapshot could inadvertently
resurrect raw audio, feature caches, annotations, or manifests belonging to a withdrawn
participant.

Design:
  1. Encrypted backup snapshots bundle the AES-256-GCM corpus files inside a versioned,
     AES-256-GCM encrypted backup container with creation timestamp metadata.
  2. A separately stored, encrypted `erasure_suppression_log.enc` records ONLY
     `(pseudonym_id, erased_at_utc, erasure_receipt_id)` — zero PII.
  3. `restore_backup_with_suppression_replay` restores files into a target directory and
     AUTOMATICALLY replays every suppressed `pseudonym_id` (deleting audio/feature/annotation
     files and scrubbing split manifests) BEFORE releasing the restored corpus.
  4. `purge_expired_backups` destroys snapshots exceeding the configured retention window.
"""

from __future__ import annotations

import base64
import json
from datetime import datetime, timedelta, timezone
from pathlib import Path
from typing import Any, Dict, List, Optional, Set

from .crypto_aes256gcm import (
    decrypt_envelope,
    encrypt_envelope,
    secure_delete_file,
)
from .persistent_audit_log import HashChainedAuditLog
from .rbac_policy import ActorContext, RBACEnforcer

BACKUP_AAD = b"CAREVORA_V3_8_1_ENCRYPTED_CORPUS_BACKUP_V1"
SUPPRESSION_AAD = b"CAREVORA_V3_8_1_ERASURE_SUPPRESSION_LOG_V1"


class BackupRetentionAndSuppressionManager:
    def __init__(
        self,
        *,
        backup_dir: Path,
        suppression_log_file: Path,
        backup_key: bytes,
        corpus_key: bytes,
        rbac: RBACEnforcer,
        audit_log: HashChainedAuditLog,
        retention_days: int = 30,
    ) -> None:
        self.backup_dir = Path(backup_dir)
        self.backup_dir.mkdir(parents=True, exist_ok=True)
        self.suppression_log_file = Path(suppression_log_file)
        self.suppression_log_file.parent.mkdir(parents=True, exist_ok=True)
        self._backup_key = backup_key
        self._corpus_key = corpus_key
        self.rbac = rbac
        self.audit_log = audit_log
        self.retention_days = int(retention_days)

        if not self.suppression_log_file.exists():
            self._save_suppression_log({"schema_version": "v3_8_1", "suppressed": {}})
        else:
            self._load_suppression_log()

    def _save_suppression_log(self, payload: Dict[str, Any]) -> None:
        raw = json.dumps(payload, sort_keys=True).encode("utf-8")
        self.suppression_log_file.write_bytes(
            encrypt_envelope(self._backup_key, raw, aad=SUPPRESSION_AAD)
        )

    def _load_suppression_log(self) -> Dict[str, Any]:
        raw = decrypt_envelope(
            self._backup_key, self.suppression_log_file.read_bytes(), aad=SUPPRESSION_AAD
        )
        return json.loads(raw.decode("utf-8"))

    def record_erasure_suppression(
        self,
        *,
        actor: ActorContext,
        pseudonym_id: str,
        erasure_receipt_id: str,
        erased_at_utc: Optional[str] = None,
    ) -> Dict[str, Any]:
        self.rbac.assert_allowed(
            actor,
            "erasure:execute",
            resource="erasure_suppression_log",
            subject_pseudonym=pseudonym_id,
        )
        log_data = self._load_suppression_log()
        entry = {
            "pseudonym_id": pseudonym_id,
            "erasure_receipt_id": erasure_receipt_id,
            "erased_at_utc": erased_at_utc or datetime.now(timezone.utc).isoformat(),
        }
        log_data["suppressed"][pseudonym_id] = entry
        self._save_suppression_log(log_data)
        self.audit_log.append(
            actor_id=actor.actor_id,
            actor_role=actor.role,
            action="ERASURE_SUPPRESSION_RECORDED",
            resource="erasure_suppression_log",
            outcome="SUCCESS",
            subject_pseudonym=pseudonym_id,
            details={"erasure_receipt_id": erasure_receipt_id},
        )
        return entry

    def get_suppressed_pseudonyms(self) -> Set[str]:
        return set(self._load_suppression_log().get("suppressed", {}).keys())

    def inspect_suppression_log(self, *, actor: ActorContext) -> Dict[str, Any]:
        self.rbac.assert_allowed(
            actor, "backup:verify_suppression", resource="erasure_suppression_log"
        )
        return self._load_suppression_log()

    def create_encrypted_backup(
        self,
        *,
        actor: ActorContext,
        corpus_root: Path,
        backup_id: str,
        created_at: Optional[datetime] = None,
    ) -> Dict[str, Any]:
        self.rbac.assert_allowed(actor, "backup:create", resource=f"backup:{backup_id}")
        root = Path(corpus_root)
        created_dt = created_at or datetime.now(timezone.utc)

        files_payload: Dict[str, str] = {}
        for sub in ("raw_audio", "features", "annotations", "manifests"):
            sub_dir = root / sub
            if not sub_dir.exists():
                continue
            for fp in sorted(sub_dir.rglob("*.enc")):
                rel = fp.relative_to(root).as_posix()
                files_payload[rel] = base64.b64encode(fp.read_bytes()).decode("ascii")

        snapshot = {
            "backup_id": backup_id,
            "created_at_utc": created_dt.isoformat(),
            "retention_days": self.retention_days,
            "file_count": len(files_payload),
            "files_b64": files_payload,
        }
        raw = json.dumps(snapshot, sort_keys=True).encode("utf-8")
        out_path = self.backup_dir / f"{backup_id}.backup.enc"
        out_path.write_bytes(encrypt_envelope(self._backup_key, raw, aad=BACKUP_AAD))

        self.audit_log.append(
            actor_id=actor.actor_id,
            actor_role=actor.role,
            action="BACKUP_CREATED",
            resource=out_path.name,
            outcome="SUCCESS",
            details={"backup_id": backup_id, "file_count": len(files_payload)},
        )
        return {
            "backup_id": backup_id,
            "backup_path": str(out_path),
            "created_at_utc": snapshot["created_at_utc"],
            "file_count": len(files_payload),
        }

    def restore_backup_with_suppression_replay(
        self,
        *,
        actor: ActorContext,
        backup_id: str,
        target_corpus_dir: Path,
    ) -> Dict[str, Any]:
        """
        Restores an encrypted backup snapshot and IMMEDIATELY replays `erasure_suppression_log`
        so zero erased participants' files or manifest rows can ever be resurrected.
        """
        self.rbac.assert_allowed(
            actor, "backup:restore_with_suppression", resource=f"backup:{backup_id}"
        )
        backup_path = self.backup_dir / f"{backup_id}.backup.enc"
        if not backup_path.exists():
            raise FileNotFoundError(f"Backup snapshot not found: {backup_path}")

        raw = decrypt_envelope(self._backup_key, backup_path.read_bytes(), aad=BACKUP_AAD)
        snapshot = json.loads(raw.decode("utf-8"))
        suppressed_ids = self.get_suppressed_pseudonyms()

        target = Path(target_corpus_dir)
        for sub in ("raw_audio", "features", "annotations", "manifests"):
            (target / sub).mkdir(parents=True, exist_ok=True)

        restored_files = 0
        suppressed_files_blocked: List[str] = []
        manifests_scrubbed = 0
        manifest_rows_removed = 0

        for rel_posix, b64_content in snapshot["files_b64"].items():
            parts = Path(rel_posix).parts
            # Check if file belongs directly to a suppressed pseudonym (raw_audio/<id>/..., features/<id>/..., annotations/<id>_U....)
            belongs_to_suppressed = False
            for sid in suppressed_ids:
                if (len(parts) >= 2 and parts[1] == sid) or Path(rel_posix).name.startswith(f"{sid}_"):
                    belongs_to_suppressed = True
                    break
            if belongs_to_suppressed:
                suppressed_files_blocked.append(rel_posix)
                continue

            blob = base64.b64decode(b64_content.encode("ascii"))
            dest = target / rel_posix
            dest.parent.mkdir(parents=True, exist_ok=True)

            # For split manifests, decrypt, replay suppression removal, and re-encrypt cleanly
            if parts and parts[0] == "manifests" and rel_posix.endswith(".json.enc"):
                manifest_id = dest.name.replace(".json.enc", "")
                aad = f"manifest:STUDY:{manifest_id}".encode("utf-8")
                manifest_obj = json.loads(
                    decrypt_envelope(self._corpus_key, blob, aad=aad).decode("utf-8")
                )
                orig_records = manifest_obj.get("records", [])
                filtered_records = [
                    r for r in orig_records if r.get("speaker_id") not in suppressed_ids
                ]
                removed = len(orig_records) - len(filtered_records)
                if removed > 0:
                    manifest_obj["records"] = filtered_records
                    manifest_obj["suppression_replay_applied"] = True
                    blob = encrypt_envelope(
                        self._corpus_key,
                        json.dumps(manifest_obj, sort_keys=True).encode("utf-8"),
                        aad=aad,
                    )
                    manifests_scrubbed += 1
                    manifest_rows_removed += removed

            dest.write_bytes(blob)
            restored_files += 1

        self.audit_log.append(
            actor_id=actor.actor_id,
            actor_role=actor.role,
            action="BACKUP_RESTORED_WITH_SUPPRESSION_REPLAY",
            resource=backup_path.name,
            outcome="SUCCESS",
            details={
                "backup_id": backup_id,
                "restored_files": restored_files,
                "suppressed_pseudonym_count": len(suppressed_ids),
                "suppressed_files_blocked_count": len(suppressed_files_blocked),
                "manifests_scrubbed": manifests_scrubbed,
                "manifest_rows_removed": manifest_rows_removed,
            },
        )
        return {
            "backup_id": backup_id,
            "restored_files": restored_files,
            "suppressed_files_blocked": suppressed_files_blocked,
            "manifests_scrubbed": manifests_scrubbed,
            "manifest_rows_removed": manifest_rows_removed,
        }

    def purge_expired_backups(
        self, *, actor: ActorContext, now_utc: Optional[datetime] = None
    ) -> Dict[str, Any]:
        self.rbac.assert_allowed(actor, "backup:purge_expired", resource=str(self.backup_dir.name))
        ref_now = now_utc or datetime.now(timezone.utc)
        cutoff = ref_now - timedelta(days=self.retention_days)

        purged: List[str] = []
        retained: List[str] = []
        for bp in sorted(self.backup_dir.glob("*.backup.enc")):
            raw = decrypt_envelope(self._backup_key, bp.read_bytes(), aad=BACKUP_AAD)
            snap = json.loads(raw.decode("utf-8"))
            created_dt = datetime.fromisoformat(snap["created_at_utc"])
            if created_dt < cutoff:
                secure_delete_file(bp)
                purged.append(snap["backup_id"])
            else:
                retained.append(snap["backup_id"])

        self.audit_log.append(
            actor_id=actor.actor_id,
            actor_role=actor.role,
            action="EXPIRED_BACKUPS_PURGED",
            resource=str(self.backup_dir.name),
            outcome="SUCCESS",
            details={"purged_backups": purged, "retained_backups": retained},
        )
        return {"purged_backups": purged, "retained_backups": retained}
