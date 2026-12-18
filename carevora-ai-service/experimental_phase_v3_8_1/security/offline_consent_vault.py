"""
CAREVORA Phase V3.8.1 — Separate Offline Consent Key Vault (AES-256-GCM + Dual-Custody KDF)
===========================================================================================
Stores `SIN_ELDER_XXX <-> Direct Participant Identity` strictly encrypted on disk in a
physically/logically isolated directory completely separated from audio/ML corpus storage.

Enforces:
  1. Path separation check against the research corpus directory (prevents co-location).
  2. Dual-custody passphrase key derivation (`scrypt`: PI + Ethics Officer shares).
  3. AES-256-GCM envelope encryption with AAD binding.
  4. Strict `PI_CUSTODIAN` RBAC enforcement & zero-PII persistent audit logging.
  5. Cryptographic identity erasure on withdrawal (`erase_mapping`).
"""

from __future__ import annotations

import json
import secrets
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Dict, Optional

from .crypto_aes256gcm import (
    CryptoIntegrityError,
    decrypt_envelope,
    derive_key_scrypt,
    encrypt_envelope,
)
from .persistent_audit_log import HashChainedAuditLog
from .rbac_policy import ActorContext, RBACEnforcer, apply_owner_only_os_acl

VAULT_AAD = b"CAREVORA_V3_8_1_OFFLINE_CONSENT_KEY_VAULT_V1"


class VaultSeparationError(ValueError):
    """Raised if the Offline Consent Key Vault is co-located inside the ML/audio corpus tree."""


class OfflineConsentKeyVault:
    def __init__(
        self,
        *,
        vault_dir: Path,
        corpus_root_dir: Path,
        pi_passphrase: str,
        ethics_officer_passphrase: str,
        rbac: RBACEnforcer,
        audit_log: HashChainedAuditLog,
        apply_os_acl: bool = True,
    ) -> None:
        self.vault_dir = Path(vault_dir).resolve()
        self.corpus_root_dir = Path(corpus_root_dir).resolve()
        self._assert_strict_directory_separation(self.vault_dir, self.corpus_root_dir)

        self.vault_dir.mkdir(parents=True, exist_ok=True)
        self.salt_file = self.vault_dir / "vault_kdf.salt"
        self.vault_file = self.vault_dir / "identity_mapping.vault.enc"
        self.rbac = rbac
        self.audit_log = audit_log

        if self.salt_file.exists():
            salt = self.salt_file.read_bytes()
        else:
            salt = secrets.token_bytes(32)
            self.salt_file.write_bytes(salt)

        combined_secret = f"PI::{pi_passphrase}||ETHICS::{ethics_officer_passphrase}"
        self._vault_key = derive_key_scrypt(combined_secret, salt)

        if not self.vault_file.exists():
            self._write_encrypted_map({"schema_version": "v3_8_1", "mappings": {}})
        else:
            # Verify passphrase/integrity immediately on open
            self._read_encrypted_map()

        self.os_acl_status: Optional[Dict[str, object]] = (
            apply_owner_only_os_acl(self.vault_dir) if apply_os_acl else None
        )

    @staticmethod
    def _assert_strict_directory_separation(vault_dir: Path, corpus_root_dir: Path) -> None:
        if vault_dir == corpus_root_dir:
            raise VaultSeparationError("Offline Consent Key Vault cannot share directory with research corpus.")
        if corpus_root_dir in vault_dir.parents or vault_dir in corpus_root_dir.parents:
            raise VaultSeparationError(
                f"Offline Consent Key Vault ({vault_dir}) must not be nested inside or wrap corpus ({corpus_root_dir})."
            )

    def _write_encrypted_map(self, payload: Dict[str, Any]) -> None:
        raw = json.dumps(payload, sort_keys=True, ensure_ascii=False).encode("utf-8")
        envelope = encrypt_envelope(self._vault_key, raw, aad=VAULT_AAD)
        self.vault_file.write_bytes(envelope)

    def _read_encrypted_map(self) -> Dict[str, Any]:
        envelope = self.vault_file.read_bytes()
        try:
            raw = decrypt_envelope(self._vault_key, envelope, aad=VAULT_AAD)
        except CryptoIntegrityError as exc:
            raise CryptoIntegrityError(
                "Offline Consent Key Vault decryption failed: wrong dual-custody passphrases or tampered vault file."
            ) from exc
        return json.loads(raw.decode("utf-8"))

    def register_identity(
        self,
        *,
        actor: ActorContext,
        pseudonym_id: str,
        full_name: str,
        site_code: str,
        authorized_by: str,
        guardian_name: Optional[str] = None,
        proxy_document_type: Optional[str] = None,
    ) -> None:
        self.rbac.assert_allowed(
            actor,
            "vault:write",
            resource="offline_consent_key_vault",
            subject_pseudonym=pseudonym_id,
        )
        data = self._read_encrypted_map()
        data["mappings"][pseudonym_id] = {
            "full_name": full_name,
            "site_code": site_code,
            "authorized_by": authorized_by,
            "guardian_name": guardian_name,
            "proxy_document_type": proxy_document_type,
            "registered_at_utc": datetime.now(timezone.utc).isoformat(),
        }
        self._write_encrypted_map(data)
        self.audit_log.append(
            actor_id=actor.actor_id,
            actor_role=actor.role,
            action="VAULT_IDENTITY_REGISTERED",
            resource="offline_consent_key_vault",
            outcome="SUCCESS",
            subject_pseudonym=pseudonym_id,
            details={"site_code": site_code, "authorized_by": authorized_by},
        )

    def lookup_identity(self, *, actor: ActorContext, pseudonym_id: str) -> Optional[Dict[str, Any]]:
        self.rbac.assert_allowed(
            actor,
            "vault:read",
            resource="offline_consent_key_vault",
            subject_pseudonym=pseudonym_id,
        )
        data = self._read_encrypted_map()
        rec = data["mappings"].get(pseudonym_id)
        self.audit_log.append(
            actor_id=actor.actor_id,
            actor_role=actor.role,
            action="VAULT_IDENTITY_LOOKUP",
            resource="offline_consent_key_vault",
            outcome="SUCCESS" if rec is not None else "NOT_FOUND",
            subject_pseudonym=pseudonym_id,
        )
        return rec

    def erase_mapping(self, *, actor: ActorContext, pseudonym_id: str, reason: str) -> bool:
        self.rbac.assert_allowed(
            actor,
            "vault:erase",
            resource="offline_consent_key_vault",
            subject_pseudonym=pseudonym_id,
        )
        data = self._read_encrypted_map()
        existed = pseudonym_id in data["mappings"]
        if existed:
            del data["mappings"][pseudonym_id]
            self._write_encrypted_map(data)
        self.audit_log.append(
            actor_id=actor.actor_id,
            actor_role=actor.role,
            action="VAULT_IDENTITY_ERASED",
            resource="offline_consent_key_vault",
            outcome="SUCCESS",
            subject_pseudonym=pseudonym_id,
            details={"mapping_existed": existed, "reason": reason},
        )
        return existed
