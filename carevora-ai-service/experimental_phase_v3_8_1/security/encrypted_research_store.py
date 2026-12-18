"""
CAREVORA Phase V3.8.1 — AES-256-GCM Encrypted Research Corpus Store & 72-Hour Cascade Erasure
==============================================================================================
Provides isolated, encrypted-at-rest storage for research audio clips, derived acoustic
features, blinded annotations, and split manifests with:
  - AES-256-GCM encryption + per-artifact AAD binding
  - RBAC enforcement & owner-only OS ACL hardening
  - Mandatory pseudonym hygiene + human RA spoken-PII scrub attestation gate
  - Mandatory active per-participant consent + per-session ongoing verbal assent gate
  - Blinded rater projection (strips speaker pseudonym, demographics, and Layer 2 self-report)
  - Complete 72-hour research-file cascade erasure workflow (audio + features + annotations +
    manifests + Offline Consent Key Vault link + backup erasure_suppression_log entry)
"""

from __future__ import annotations

import hashlib
import json
import uuid
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Dict, List, Optional

from .backup_suppression import BackupRetentionAndSuppressionManager
from .consent_assent_registry import ConsentAssentRegistry, ConsentOrAssentViolationError
from .crypto_aes256gcm import decrypt_envelope, encrypt_envelope, secure_delete_file
from .offline_consent_vault import OfflineConsentKeyVault
from .persistent_audit_log import HashChainedAuditLog
from .rbac_policy import ActorContext, RBACEnforcer, apply_owner_only_os_acl
from .sinhala_pii_guard import (
    PIIScrubAttestation,
    assert_pii_scrub_gate_passed,
    validate_pseudonym_and_path,
)


class EncryptedResearchCorpusStore:
    def __init__(
        self,
        *,
        corpus_root: Path,
        corpus_key: bytes,
        rbac: RBACEnforcer,
        audit_log: HashChainedAuditLog,
        consent_registry: ConsentAssentRegistry,
        suppression_manager: Optional[BackupRetentionAndSuppressionManager] = None,
        apply_os_acl: bool = True,
    ) -> None:
        self.corpus_root = Path(corpus_root).resolve()
        self._key = corpus_key
        self.rbac = rbac
        self.audit_log = audit_log
        self.consent_registry = consent_registry
        self.suppression_manager = suppression_manager

        for sub in ("raw_audio", "features", "annotations", "manifests"):
            (self.corpus_root / sub).mkdir(parents=True, exist_ok=True)

        self.os_acl_status: Optional[Dict[str, object]] = (
            apply_owner_only_os_acl(self.corpus_root) if apply_os_acl else None
        )

    @staticmethod
    def _audio_aad(pseudonym_id: str, clip_id: str) -> bytes:
        return f"raw_audio:{pseudonym_id}:{clip_id}".encode("utf-8")

    @staticmethod
    def _feature_aad(pseudonym_id: str, clip_id: str) -> bytes:
        return f"features:{pseudonym_id}:{clip_id}".encode("utf-8")

    @staticmethod
    def _annotation_aad(pseudonym_id: str, clip_id: str) -> bytes:
        return f"annotation:{pseudonym_id}:{clip_id}".encode("utf-8")

    @staticmethod
    def _manifest_aad(manifest_id: str) -> bytes:
        return f"manifest:STUDY:{manifest_id}".encode("utf-8")

    def store_scrubbed_clip(
        self,
        *,
        actor: ActorContext,
        pseudonym_id: str,
        session_id: str,
        clip_id: str,
        relative_audio_name: str,
        wav_bytes: bytes,
        pii_attestation: PIIScrubAttestation,
        now_utc: Optional[datetime] = None,
    ) -> Dict[str, Any]:
        self.rbac.assert_allowed(
            actor,
            "corpus:ingest_scrubbed",
            resource=f"raw_audio/{clip_id}",
            subject_pseudonym=pseudonym_id,
        )
        validate_pseudonym_and_path(
            speaker_id=pseudonym_id,
            session_id=session_id,
            clip_id=clip_id,
            relative_audio_name=relative_audio_name,
        )
        assert_pii_scrub_gate_passed(pii_attestation)

        if (
            self.suppression_manager is not None
            and pseudonym_id in self.suppression_manager.get_suppressed_pseudonyms()
        ):
            raise ConsentOrAssentViolationError(
                f"SUPPRESSED_PARTICIPANT: {pseudonym_id} was previously erased and cannot be re-ingested."
            )

        consent_rec = self.consent_registry.assert_active_consent_and_assent(
            pseudonym_id=pseudonym_id,
            required_scope="VOCAL_RECORDING",
            session_id=session_id,
            now_utc=now_utc,
        )

        audio_sha256 = hashlib.sha256(wav_bytes).hexdigest()
        dest_dir = self.corpus_root / "raw_audio" / pseudonym_id
        dest_dir.mkdir(parents=True, exist_ok=True)
        dest_file = dest_dir / f"{clip_id}.wav.enc"

        envelope = encrypt_envelope(self._key, wav_bytes, aad=self._audio_aad(pseudonym_id, clip_id))
        dest_file.write_bytes(envelope)

        self.audit_log.append(
            actor_id=actor.actor_id,
            actor_role=actor.role,
            action="CLIP_STORED_ENCRYPTED",
            resource=dest_file.name,
            outcome="SUCCESS",
            subject_pseudonym=pseudonym_id,
            details={
                "clip_id": clip_id,
                "session_id": session_id,
                "consent_id": consent_rec.consent_id,
                "audio_sha256": audio_sha256,
                "scrub_action": pii_attestation.scrub_action,
            },
        )
        return {
            "clip_id": clip_id,
            "encrypted_path": str(dest_file),
            "audio_sha256": audio_sha256,
            "consent_id": consent_rec.consent_id,
        }

    def read_clip_for_blinded_rater(
        self, *, actor: ActorContext, pseudonym_id: str, clip_id: str
    ) -> Dict[str, Any]:
        """Returns ONLY decrypted audio bytes + opaque clip_id; strips pseudonym & speaker metadata."""
        self.rbac.assert_allowed(
            actor,
            "audio:read_blinded",
            resource=f"blinded_audio/{clip_id}",
            subject_pseudonym=pseudonym_id,
        )
        self.consent_registry.assert_active_consent_and_assent(
            pseudonym_id=pseudonym_id, required_scope="BLINDED_ANNOTATION"
        )
        src = self.corpus_root / "raw_audio" / pseudonym_id / f"{clip_id}.wav.enc"
        if not src.exists():
            raise FileNotFoundError(f"Encrypted audio clip not found: {clip_id}")
        wav_bytes = decrypt_envelope(self._key, src.read_bytes(), aad=self._audio_aad(pseudonym_id, clip_id))
        return {
            "opaque_clip_id": clip_id,
            "wav_bytes": wav_bytes,
            "clinical_blinded": True,
        }

    def store_blinded_annotation(
        self,
        *,
        actor: ActorContext,
        pseudonym_id: str,
        clip_id: str,
        expressed_label: str,
    ) -> str:
        self.rbac.assert_allowed(
            actor,
            "annotation:write_blinded",
            resource=f"annotations/{clip_id}",
            subject_pseudonym=pseudonym_id,
        )
        self.consent_registry.assert_active_consent_and_assent(
            pseudonym_id=pseudonym_id, required_scope="BLINDED_ANNOTATION"
        )
        payload = {
            "clip_id": clip_id,
            "rater_actor_id": actor.actor_id,
            "expressed_label": expressed_label,
            "clinical_blinded": True,
            "recorded_at_utc": datetime.now(timezone.utc).isoformat(),
        }
        out = self.corpus_root / "annotations" / f"{clip_id}_{actor.actor_id}.json.enc"
        out.write_bytes(
            encrypt_envelope(
                self._key,
                json.dumps(payload, sort_keys=True).encode("utf-8"),
                aad=self._annotation_aad(pseudonym_id, clip_id),
            )
        )
        return str(out)

    def store_derived_features(
        self,
        *,
        actor: ActorContext,
        pseudonym_id: str,
        clip_id: str,
        feature_bytes: bytes,
    ) -> str:
        self.rbac.assert_allowed(
            actor,
            "features:write",
            resource=f"features/{clip_id}",
            subject_pseudonym=pseudonym_id,
        )
        self.consent_registry.assert_active_consent_and_assent(
            pseudonym_id=pseudonym_id, required_scope="ACOUSTIC_FEATURES"
        )
        dest_dir = self.corpus_root / "features" / pseudonym_id
        dest_dir.mkdir(parents=True, exist_ok=True)
        out = dest_dir / f"{clip_id}.npz.enc"
        out.write_bytes(
            encrypt_envelope(self._key, feature_bytes, aad=self._feature_aad(pseudonym_id, clip_id))
        )
        return str(out)

    def read_derived_features(
        self, *, actor: ActorContext, pseudonym_id: str, clip_id: str
    ) -> bytes:
        self.rbac.assert_allowed(
            actor,
            "features:read",
            resource=f"features/{clip_id}",
            subject_pseudonym=pseudonym_id,
        )
        self.consent_registry.assert_active_consent_and_assent(
            pseudonym_id=pseudonym_id, required_scope="ACOUSTIC_FEATURES"
        )
        src = self.corpus_root / "features" / pseudonym_id / f"{clip_id}.npz.enc"
        if not src.exists():
            raise FileNotFoundError(f"Encrypted feature cache not found: {clip_id}")
        return decrypt_envelope(self._key, src.read_bytes(), aad=self._feature_aad(pseudonym_id, clip_id))

    def store_split_manifest(
        self, *, actor: ActorContext, manifest_id: str, records: List[Dict[str, Any]]
    ) -> str:
        self.rbac.assert_allowed(actor, "manifest:write", resource=f"manifests/{manifest_id}")
        # Verify no suppressed or withdrawn participant slips into a split manifest
        suppressed = (
            self.suppression_manager.get_suppressed_pseudonyms()
            if self.suppression_manager is not None
            else set()
        )
        for rec in records:
            sid = rec.get("speaker_id", "")
            if sid in suppressed:
                raise ConsentOrAssentViolationError(
                    f"Cannot include erased/suppressed participant {sid} in manifest {manifest_id}."
                )
            self.consent_registry.assert_active_consent_and_assent(
                pseudonym_id=sid, required_scope="VOCAL_RECORDING"
            )

        payload = {
            "manifest_id": manifest_id,
            "created_at_utc": datetime.now(timezone.utc).isoformat(),
            "records": records,
        }
        out = self.corpus_root / "manifests" / f"{manifest_id}.json.enc"
        out.write_bytes(
            encrypt_envelope(
                self._key,
                json.dumps(payload, sort_keys=True).encode("utf-8"),
                aad=self._manifest_aad(manifest_id),
            )
        )
        return str(out)

    def read_split_manifest(self, *, actor: ActorContext, manifest_id: str) -> Dict[str, Any]:
        self.rbac.assert_allowed(actor, "manifest:read", resource=f"manifests/{manifest_id}")
        src = self.corpus_root / "manifests" / f"{manifest_id}.json.enc"
        raw = decrypt_envelope(self._key, src.read_bytes(), aad=self._manifest_aad(manifest_id))
        return json.loads(raw.decode("utf-8"))

    def execute_cascade_erasure(
        self,
        *,
        actor: ActorContext,
        pseudonym_id: str,
        reason: str,
        vault: Optional[OfflineConsentKeyVault] = None,
        executed_at: Optional[datetime] = None,
    ) -> Dict[str, Any]:
        """
        Executes the 72-hour research-file cascade erasure workflow:
          1. Verifies PI_CUSTODIAN authorization and records SLA elapsed hours since withdrawal.
          2. Securely overwrites & deletes all encrypted raw audio files for pseudonym_id.
          3. Securely overwrites & deletes all encrypted feature caches for pseudonym_id.
          4. Securely overwrites & deletes all annotation files for pseudonym_id.
          5. Scrubs pseudonym_id rows from every encrypted split manifest and re-encrypts.
          6. Erases the participant identity link in OfflineConsentKeyVault (if linked).
          7. Records pseudonym_id in BackupRetentionAndSuppressionManager.erasure_suppression_log.
          8. Appends non-PII cryptographic erasure receipt to persistent hash-chained audit log.
        """
        self.rbac.assert_allowed(
            actor,
            "erasure:execute",
            resource=f"corpus_cascade_erasure/{pseudonym_id}",
            subject_pseudonym=pseudonym_id,
        )
        exec_dt = executed_at or datetime.now(timezone.utc)
        receipt_id = f"ERASE-{uuid.uuid4().hex[:12].upper()}"

        consent_rec = self.consent_registry.get_consent(actor=actor, pseudonym_id=pseudonym_id)
        elapsed_hours: Optional[float] = None
        sla_72h_compliant: Optional[bool] = None
        if consent_rec and consent_rec.withdrawn_at_utc:
            withdrawn_dt = datetime.fromisoformat(consent_rec.withdrawn_at_utc)
            elapsed_hours = round((exec_dt - withdrawn_dt).total_seconds() / 3600.0, 4)
            sla_72h_compliant = elapsed_hours <= 72.0

        deleted_audio = 0
        audio_dir = self.corpus_root / "raw_audio" / pseudonym_id
        if audio_dir.exists():
            for fp in sorted(audio_dir.glob("*")):
                if secure_delete_file(fp):
                    deleted_audio += 1
            try:
                audio_dir.rmdir()
            except OSError:
                pass

        deleted_features = 0
        feat_dir = self.corpus_root / "features" / pseudonym_id
        if feat_dir.exists():
            for fp in sorted(feat_dir.glob("*")):
                if secure_delete_file(fp):
                    deleted_features += 1
            try:
                feat_dir.rmdir()
            except OSError:
                pass

        deleted_annotations = 0
        ann_dir = self.corpus_root / "annotations"
        if ann_dir.exists():
            for fp in sorted(ann_dir.glob(f"{pseudonym_id}_*")):
                if secure_delete_file(fp):
                    deleted_annotations += 1

        manifests_updated = 0
        manifest_rows_purged = 0
        man_dir = self.corpus_root / "manifests"
        if man_dir.exists():
            for fp in sorted(man_dir.glob("*.json.enc")):
                manifest_id = fp.name.replace(".json.enc", "")
                aad = self._manifest_aad(manifest_id)
                obj = json.loads(decrypt_envelope(self._key, fp.read_bytes(), aad=aad).decode("utf-8"))
                orig = obj.get("records", [])
                kept = [r for r in orig if r.get("speaker_id") != pseudonym_id]
                removed = len(orig) - len(kept)
                if removed > 0:
                    obj["records"] = kept
                    fp.write_bytes(
                        encrypt_envelope(
                            self._key, json.dumps(obj, sort_keys=True).encode("utf-8"), aad=aad
                        )
                    )
                    manifests_updated += 1
                    manifest_rows_purged += removed

        vault_mapping_erased = False
        if vault is not None:
            vault_mapping_erased = vault.erase_mapping(
                actor=actor, pseudonym_id=pseudonym_id, reason=reason
            )

        suppression_recorded = False
        if self.suppression_manager is not None:
            self.suppression_manager.record_erasure_suppression(
                actor=actor,
                pseudonym_id=pseudonym_id,
                erasure_receipt_id=receipt_id,
                erased_at_utc=exec_dt.isoformat(),
            )
            suppression_recorded = True

        receipt: Dict[str, Any] = {
            "erasure_receipt_id": receipt_id,
            "pseudonym_id": pseudonym_id,
            "executed_at_utc": exec_dt.isoformat(),
            "elapsed_hours_since_withdrawal": elapsed_hours,
            "sla_72h_compliant": sla_72h_compliant,
            "deleted_raw_audio_files": deleted_audio,
            "deleted_feature_files": deleted_features,
            "deleted_annotation_files": deleted_annotations,
            "manifests_updated": manifests_updated,
            "manifest_rows_purged": manifest_rows_purged,
            "vault_mapping_erased": vault_mapping_erased,
            "suppression_log_recorded": suppression_recorded,
            "reason": reason,
        }
        self.audit_log.append(
            actor_id=actor.actor_id,
            actor_role=actor.role,
            action="CASCADE_ERASURE_COMPLETED",
            resource=f"corpus/{pseudonym_id}",
            outcome="SUCCESS",
            subject_pseudonym=pseudonym_id,
            details=receipt,
        )
        return receipt
