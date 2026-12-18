"""
CAREVORA Phase V3.8.1 — Isolated Synthetic Security Remediation Test Suite
========================================================================
Tests all 8 required Stage 3 security verification domains using 100% synthetic test data:
  1. Unauthorized access denial (RBAC + vault separation + OS ACLs + blinded rater isolation)
  2. Consent verification (ERC gate, missing/expired/scope consent, verbal assent, dissent override)
  3. Participant withdrawal (immediate access block + 72h SLA timestamping)
  4. Research-file deletion (72h cascade erasure of WAV, features, annotations, manifests, vault)
  5. Backup deletion replay & retention expiry (zero resurrection on restore + aged backup purge)
  6. Audit-log persistence (SHA-256 hash-chain tamper detection + PersistentLockedTestSeal across restarts)
  7. PII detection (pseudonym/path hygiene + Sinhala Unicode/English spoken PII + mandatory RA gate)
  8. Encryption/decryption integrity (NIST SP 800-38D AES-256-GCM vectors, AAD swap defense, bit-flip, dual-custody KDF)
"""

from __future__ import annotations

import json
import math
import struct
import sys
import tempfile
import unittest
from datetime import datetime, timedelta, timezone
from pathlib import Path

# Allow running both via `python -m unittest` and direct script execution
_V3_8_1_ROOT = Path(__file__).resolve().parent.parent
if str(_V3_8_1_ROOT) not in sys.path:
    sys.path.insert(0, str(_V3_8_1_ROOT))

from security.backup_suppression import BackupRetentionAndSuppressionManager
from security.consent_assent_registry import (
    ConsentAssentRegistry,
    ConsentOrAssentViolationError,
    StudyEthicsGate,
)
from security.crypto_aes256gcm import (
    CryptoIntegrityError,
    decrypt_aes256_gcm_raw,
    decrypt_envelope,
    encrypt_aes256_gcm_raw,
    encrypt_envelope,
    generate_aes256_key,
    get_crypto_backend_name,
)
from security.encrypted_research_store import EncryptedResearchCorpusStore
from security.offline_consent_vault import OfflineConsentKeyVault, VaultSeparationError
from security.persistent_audit_log import (
    AuditLogTamperError,
    HashChainedAuditLog,
    LockedTestViolationError,
    PersistentLockedTestSeal,
)
from security.rbac_policy import ActorContext, RBACEnforcer, UnauthorizedAccessError
from security.sinhala_pii_guard import (
    PIIGuardViolationError,
    PIIScrubAttestation,
    assert_pii_scrub_gate_passed,
    scan_sinhala_spoken_pii,
    validate_pseudonym_and_path,
)


def _make_synthetic_wav_bytes(freq_hz: float = 220.0, duration_sec: float = 0.25, sr: int = 16000) -> bytes:
    """Generates a tiny synthetic 16-bit mono PCM RIFF WAV purely for security testing."""
    n_samples = int(sr * duration_sec)
    pcm = bytearray()
    for i in range(n_samples):
        val = int(12000 * math.sin(2.0 * math.pi * freq_hz * (i / sr)))
        pcm.extend(struct.pack("<h", val))
    data_size = len(pcm)
    header = struct.pack(
        "<4sI4s4sIHHIIHH4sI",
        b"RIFF",
        36 + data_size,
        b"WAVE",
        b"fmt ",
        16,
        1,
        1,
        sr,
        sr * 2,
        2,
        16,
        b"data",
        data_size,
    )
    return header + bytes(pcm)


class TestV381SecurityRemediation(unittest.TestCase):
    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory(prefix="carevora_v3_8_1_sec_")
        self.base = Path(self._tmp.name)
        self.vault_dir = self.base / "offline_vault_isolated"
        self.corpus_dir = self.base / "encrypted_corpus_store"
        self.backup_dir = self.base / "encrypted_backups"
        self.suppression_file = self.base / "suppression_ledger" / "erasure_suppression_log.enc"
        self.audit_log_path = self.base / "audit" / "security_audit.jsonl"
        self.registry_file = self.base / "governance" / "consent_assent.enc"

        self.corpus_key = generate_aes256_key()
        self.backup_key = generate_aes256_key()
        self.registry_key = generate_aes256_key()

        self.audit_log = HashChainedAuditLog(self.audit_log_path)
        self.rbac = RBACEnforcer(self.audit_log)

        self.pi_actor = ActorContext("pi_synth_01", "PI_CUSTODIAN")
        self.ra_actor = ActorContext("ra_synth_01", "FIELD_RA_SCRUBBER")
        self.rater_actor = ActorContext("rater_synth_a", "BLINDED_RATER")
        self.ml_actor = ActorContext("ml_synth_01", "ML_RESEARCHER")
        self.dpo_actor = ActorContext("dpo_synth_01", "DPO_AUDITOR")

        # Synthetic-only ethics gate (explicitly labeled SYNTHETIC_UNIT_TEST, NEVER real approval)
        self.synthetic_verified_gate = StudyEthicsGate(
            erc_approval_verified=True,
            erc_protocol_id="SYNTHETIC_UNIT_TEST_ONLY",
            erc_approval_date="2026-01-01",
            care_home_site_authorization_verified=True,
        )
        self.consent_registry = ConsentAssentRegistry(
            registry_file=self.registry_file,
            encryption_key=self.registry_key,
            study_ethics_gate=self.synthetic_verified_gate,
            rbac=self.rbac,
            audit_log=self.audit_log,
        )
        self.vault = OfflineConsentKeyVault(
            vault_dir=self.vault_dir,
            corpus_root_dir=self.corpus_dir,
            pi_passphrase="SYNTH-PI-SHARE-ALPHA",
            ethics_officer_passphrase="SYNTH-ETHICS-SHARE-BETA",
            rbac=self.rbac,
            audit_log=self.audit_log,
            apply_os_acl=True,
        )
        self.backup_mgr = BackupRetentionAndSuppressionManager(
            backup_dir=self.backup_dir,
            suppression_log_file=self.suppression_file,
            backup_key=self.backup_key,
            corpus_key=self.corpus_key,
            rbac=self.rbac,
            audit_log=self.audit_log,
            retention_days=30,
        )
        self.store = EncryptedResearchCorpusStore(
            corpus_root=self.corpus_dir,
            corpus_key=self.corpus_key,
            rbac=self.rbac,
            audit_log=self.audit_log,
            consent_registry=self.consent_registry,
            suppression_manager=self.backup_mgr,
            apply_os_acl=True,
        )

    def tearDown(self) -> None:
        self._tmp.cleanup()

    def _enroll_and_store_synthetic_participant(
        self,
        pseudonym_id: str,
        synthetic_name: str,
        scopes=("VOCAL_RECORDING", "BLINDED_ANNOTATION", "ACOUSTIC_FEATURES"),
        authorized_by: str = "RESIDENT",
    ) -> dict:
        session_id = f"{pseudonym_id}_S01"
        clip_id = f"{pseudonym_id}_U0001"
        self.vault.register_identity(
            actor=self.pi_actor,
            pseudonym_id=pseudonym_id,
            full_name=synthetic_name,
            site_code="SYNTH_SITE_01",
            authorized_by=authorized_by,
        )
        self.consent_registry.record_participant_consent(
            actor=self.pi_actor,
            pseudonym_id=pseudonym_id,
            consent_id=f"CID_{pseudonym_id}",
            consent_version="DRAFT_SYNTH_v0.1",
            consent_scopes=scopes,
            authorized_by=authorized_by,
            expires_at_utc=(datetime.now(timezone.utc) + timedelta(days=365)).isoformat(),
        )
        self.consent_registry.record_session_assent(
            actor=self.ra_actor,
            session_id=session_id,
            pseudonym_id=pseudonym_id,
            verbal_assent_verified=True,
            dissent_observed=False,
        )
        wav = _make_synthetic_wav_bytes()
        att = PIIScrubAttestation(
            clip_id=clip_id,
            reviewer_actor_id=self.ra_actor.actor_id,
            human_ra_scrub_verified=True,
            scrub_action="NO_PII_CONFIRMED",
            automated_scan_flagged=False,
        )
        stored = self.store.store_scrubbed_clip(
            actor=self.ra_actor,
            pseudonym_id=pseudonym_id,
            session_id=session_id,
            clip_id=clip_id,
            relative_audio_name=f"{clip_id}.wav",
            wav_bytes=wav,
            pii_attestation=att,
        )
        self.store.store_derived_features(
            actor=self.ml_actor,
            pseudonym_id=pseudonym_id,
            clip_id=clip_id,
            feature_bytes=b"SYNTHETIC_NPZ_FEATURE_BLOB_198D",
        )
        self.store.store_blinded_annotation(
            actor=self.rater_actor,
            pseudonym_id=pseudonym_id,
            clip_id=clip_id,
            expressed_label="NEU",
        )
        return {"session_id": session_id, "clip_id": clip_id, "wav_bytes": wav, "stored": stored}

    # ------------------------------------------------------------------
    # 1. ENCRYPTION / DECRYPTION INTEGRITY (NIST SP 800-38D + AAD + KDF)
    # ------------------------------------------------------------------
    def test_08_encryption_decryption_integrity_and_nist_aes256gcm_vectors(self) -> None:
        # Official NIST SP 800-38D Test Case 13 (empty plaintext)
        ct13, tag13 = encrypt_aes256_gcm_raw(b"\x00" * 32, b"\x00" * 12, b"")
        self.assertEqual(ct13, b"")
        self.assertEqual(tag13.hex(), "530f8afbc74536b9a963b4f1c4cb738b")
        self.assertEqual(decrypt_aes256_gcm_raw(b"\x00" * 32, b"\x00" * 12, ct13, tag13), b"")

        # Official NIST SP 800-38D Test Case 14 (16 zero bytes)
        ct14, tag14 = encrypt_aes256_gcm_raw(b"\x00" * 32, b"\x00" * 12, b"\x00" * 16)
        self.assertEqual(ct14.hex(), "cea7403d4d606b6e074ec5d3baf39d18")
        self.assertEqual(tag14.hex(), "d0d1c8a799996bf0265b98b5d48ab919")
        self.assertEqual(decrypt_aes256_gcm_raw(b"\x00" * 32, b"\x00" * 12, ct14, tag14), b"\x00" * 16)

        # Envelope round-trip, nonce freshness, bit-flip detection, AAD swap defense
        key = generate_aes256_key()
        wav = _make_synthetic_wav_bytes()
        aad = b"raw_audio:SIN_ELDER_901:SIN_ELDER_901_U0001"
        env1 = encrypt_envelope(key, wav, aad=aad)
        env2 = encrypt_envelope(key, wav, aad=aad)
        self.assertNotEqual(env1, env2)  # Fresh random 96-bit CSPRNG nonces
        self.assertNotIn(b"RIFF", env1)  # Plaintext WAV header is encrypted
        self.assertEqual(decrypt_envelope(key, env1, aad=aad), wav)

        # Flip 1 bit in ciphertext
        tampered = bytearray(env1)
        tampered[-1] ^= 0x01
        with self.assertRaises(CryptoIntegrityError):
            decrypt_envelope(key, bytes(tampered), aad=aad)

        # Wrong AAD (prevents file swapping across clips)
        with self.assertRaises(CryptoIntegrityError):
            decrypt_envelope(key, env1, aad=b"raw_audio:SIN_ELDER_902:SIN_ELDER_902_U0001")

        # Wrong key
        with self.assertRaises(CryptoIntegrityError):
            decrypt_envelope(generate_aes256_key(), env1, aad=aad)

        # Offline vault rejects wrong dual-custody passphrase & stores zero plaintext name on disk
        self.vault.register_identity(
            actor=self.pi_actor,
            pseudonym_id="SIN_ELDER_901",
            full_name="Synthetic Placeholder Elder One",
            site_code="SYNTH_SITE_01",
            authorized_by="RESIDENT",
        )
        raw_vault_disk = (self.vault_dir / "identity_mapping.vault.enc").read_bytes()
        self.assertNotIn(b"Synthetic Placeholder Elder One", raw_vault_disk)
        with self.assertRaises(CryptoIntegrityError):
            OfflineConsentKeyVault(
                vault_dir=self.vault_dir,
                corpus_root_dir=self.corpus_dir,
                pi_passphrase="WRONG-PI-PASSPHRASE",
                ethics_officer_passphrase="SYNTH-ETHICS-SHARE-BETA",
                rbac=self.rbac,
                audit_log=self.audit_log,
                apply_os_acl=False,
            )

    # ------------------------------------------------------------------
    # 2. UNAUTHORIZED ACCESS DENIAL (RBAC + VAULT ISOLATION + OS ACL)
    # ------------------------------------------------------------------
    def test_01_unauthorized_access_denial_and_role_isolation(self) -> None:
        self._enroll_and_store_synthetic_participant("SIN_ELDER_901", "Synthetic Elder One")

        # Unknown role rejected immediately
        with self.assertRaises(UnauthorizedAccessError):
            ActorContext("intruder_01", "UNTRUSTED_GUEST")

        # Non-PI roles strictly denied Offline Consent Key Vault access
        for non_pi in (self.ra_actor, self.rater_actor, self.ml_actor, self.dpo_actor):
            with self.assertRaises(UnauthorizedAccessError):
                self.vault.lookup_identity(actor=non_pi, pseudonym_id="SIN_ELDER_901")

        # Blinded rater receives audio + opaque clip_id ONLY (no pseudonym, no name)
        blinded = self.store.read_clip_for_blinded_rater(
            actor=self.rater_actor, pseudonym_id="SIN_ELDER_901", clip_id="SIN_ELDER_901_U0001"
        )
        self.assertEqual(blinded["opaque_clip_id"], "SIN_ELDER_901_U0001")
        self.assertTrue(blinded["clinical_blinded"])
        self.assertNotIn("pseudonym_id", blinded)
        self.assertNotIn("full_name", blinded)

        # Blinded rater denied features, manifests, and erasure
        with self.assertRaises(UnauthorizedAccessError):
            self.store.read_derived_features(
                actor=self.rater_actor, pseudonym_id="SIN_ELDER_901", clip_id="SIN_ELDER_901_U0001"
            )
        with self.assertRaises(UnauthorizedAccessError):
            self.store.execute_cascade_erasure(
                actor=self.rater_actor, pseudonym_id="SIN_ELDER_901", reason="unauthorized"
            )

        # ML researcher denied consent withdrawal & cascade erasure
        with self.assertRaises(UnauthorizedAccessError):
            self.consent_registry.withdraw_participant(
                actor=self.ml_actor, pseudonym_id="SIN_ELDER_901", reason="unauthorized"
            )

        # Co-locating vault inside corpus directory raises VaultSeparationError
        with self.assertRaises(VaultSeparationError):
            OfflineConsentKeyVault(
                vault_dir=self.corpus_dir / "nested_vault_illegal",
                corpus_root_dir=self.corpus_dir,
                pi_passphrase="A",
                ethics_officer_passphrase="B",
                rbac=self.rbac,
                audit_log=self.audit_log,
                apply_os_acl=False,
            )

        # Owner-only OS ACL helper confirmed applied
        self.assertTrue(self.vault.os_acl_status and self.vault.os_acl_status.get("applied"))
        self.assertTrue(self.store.os_acl_status and self.store.os_acl_status.get("applied"))

        # Audit log captured DENY events and hash chain remains intact
        entries = self.audit_log.read_entries()
        deny_events = [e for e in entries if e["outcome"] == "DENY"]
        self.assertGreaterEqual(len(deny_events), 7)
        self.assertTrue(self.audit_log.verify_chain()["valid"])

    # ------------------------------------------------------------------
    # 3. CONSENT VERIFICATION & DISSENT OVERRIDES PROXY CONSENT
    # ------------------------------------------------------------------
    def test_02_consent_verification_expiry_scope_and_dissent_override(self) -> None:
        # Unverified study ERC gate blocks consent recording & ingestion
        unverified_reg = ConsentAssentRegistry(
            registry_file=self.base / "governance" / "unverified_reg.enc",
            encryption_key=self.registry_key,
            study_ethics_gate=StudyEthicsGate(erc_approval_verified=False),
            rbac=self.rbac,
            audit_log=self.audit_log,
        )
        with self.assertRaises(ConsentOrAssentViolationError):
            unverified_reg.record_participant_consent(
                actor=self.pi_actor,
                pseudonym_id="SIN_ELDER_909",
                consent_id="CID_909",
                consent_version="v0.1",
                consent_scopes=["VOCAL_RECORDING"],
                authorized_by="RESIDENT",
            )

        # Missing consent blocks clip storage
        wav = _make_synthetic_wav_bytes()
        att_missing = PIIScrubAttestation("SIN_ELDER_905_U0001", self.ra_actor.actor_id, True, "NO_PII_CONFIRMED", False)
        with self.assertRaises(ConsentOrAssentViolationError):
            self.store.store_scrubbed_clip(
                actor=self.ra_actor,
                pseudonym_id="SIN_ELDER_905",
                session_id="SIN_ELDER_905_S01",
                clip_id="SIN_ELDER_905_U0001",
                relative_audio_name="SIN_ELDER_905_U0001.wav",
                wav_bytes=wav,
                pii_attestation=att_missing,
            )

        # Expired consent blocks ingestion
        self.consent_registry.record_participant_consent(
            actor=self.pi_actor,
            pseudonym_id="SIN_ELDER_906",
            consent_id="CID_906",
            consent_version="v0.1",
            consent_scopes=["VOCAL_RECORDING"],
            authorized_by="RESIDENT",
            expires_at_utc=(datetime.now(timezone.utc) - timedelta(hours=1)).isoformat(),
        )
        self.consent_registry.record_session_assent(
            actor=self.ra_actor,
            session_id="SIN_ELDER_906_S01",
            pseudonym_id="SIN_ELDER_906",
            verbal_assent_verified=True,
            dissent_observed=False,
        )
        with self.assertRaises(ConsentOrAssentViolationError):
            self.consent_registry.assert_active_consent_and_assent(
                pseudonym_id="SIN_ELDER_906",
                required_scope="VOCAL_RECORDING",
                session_id="SIN_ELDER_906_S01",
            )

        # Scope check: Participant opted into VOCAL_RECORDING only (NOT ACOUSTIC_FEATURES)
        self.consent_registry.record_participant_consent(
            actor=self.pi_actor,
            pseudonym_id="SIN_ELDER_907",
            consent_id="CID_907",
            consent_version="v0.1",
            consent_scopes=["VOCAL_RECORDING"],
            authorized_by="RESIDENT",
        )
        with self.assertRaises(ConsentOrAssentViolationError):
            self.store.store_derived_features(
                actor=self.ml_actor,
                pseudonym_id="SIN_ELDER_907",
                clip_id="SIN_ELDER_907_U0001",
                feature_bytes=b"SHOULD_BE_BLOCKED",
            )

        # Dissent ALWAYS overrides active LEGAL_GUARDIAN proxy consent
        self.consent_registry.record_participant_consent(
            actor=self.pi_actor,
            pseudonym_id="SIN_ELDER_908",
            consent_id="CID_908",
            consent_version="v0.1",
            consent_scopes=["VOCAL_RECORDING", "BLINDED_ANNOTATION"],
            authorized_by="LEGAL_GUARDIAN",
        )
        assent_rec = self.consent_registry.record_session_assent(
            actor=self.ra_actor,
            session_id="SIN_ELDER_908_S01",
            pseudonym_id="SIN_ELDER_908",
            verbal_assent_verified=True,
            dissent_observed=True,  # Participant expressed non-verbal/verbal dissent
        )
        self.assertFalse(assent_rec.verbal_assent_verified)
        with self.assertRaises(ConsentOrAssentViolationError):
            self.consent_registry.assert_active_consent_and_assent(
                pseudonym_id="SIN_ELDER_908",
                required_scope="VOCAL_RECORDING",
                session_id="SIN_ELDER_908_S01",
            )

    # ------------------------------------------------------------------
    # 3. PARTICIPANT WITHDRAWAL (IMMEDIATE ACCESS BLOCK & 72H SLA DEADLINE)
    # ------------------------------------------------------------------
    def test_03_participant_withdrawal_immediate_block_and_sla(self) -> None:
        self._enroll_and_store_synthetic_participant("SIN_ELDER_901", "Synthetic Elder One")
        self._enroll_and_store_synthetic_participant("SIN_ELDER_902", "Synthetic Elder Two")

        t_withdraw = datetime.now(timezone.utc)
        withdrawn_rec = self.consent_registry.withdraw_participant(
            actor=self.pi_actor,
            pseudonym_id="SIN_ELDER_901",
            reason="Synthetic participant requested withdrawal",
            withdrawn_at=t_withdraw,
        )
        self.assertEqual(withdrawn_rec.status, "WITHDRAWN")
        self.assertIsNotNone(withdrawn_rec.erasure_due_by_utc)
        due_dt = datetime.fromisoformat(withdrawn_rec.erasure_due_by_utc)
        self.assertAlmostEqual((due_dt - t_withdraw).total_seconds() / 3600.0, 72.0, places=4)

        # Immediate access block across rater, ML feature, and manifest creation
        with self.assertRaises(ConsentOrAssentViolationError):
            self.store.read_clip_for_blinded_rater(
                actor=self.rater_actor, pseudonym_id="SIN_ELDER_901", clip_id="SIN_ELDER_901_U0001"
            )
        with self.assertRaises(ConsentOrAssentViolationError):
            self.store.read_derived_features(
                actor=self.ml_actor, pseudonym_id="SIN_ELDER_901", clip_id="SIN_ELDER_901_U0001"
            )
        with self.assertRaises(ConsentOrAssentViolationError):
            self.store.store_split_manifest(
                actor=self.ml_actor,
                manifest_id="blocked_manifest",
                records=[{"clip_id": "SIN_ELDER_901_U0001", "speaker_id": "SIN_ELDER_901", "split": "train"}],
            )

        # Non-withdrawn participant SIN_ELDER_902 remains accessible
        self.assertEqual(
            self.store.read_derived_features(
                actor=self.ml_actor, pseudonym_id="SIN_ELDER_902", clip_id="SIN_ELDER_902_U0001"
            ),
            b"SYNTHETIC_NPZ_FEATURE_BLOB_198D",
        )

    # ------------------------------------------------------------------
    # 4. RESEARCH-FILE DELETION (72-HOUR CASCADE ERASURE & RE-INGESTION BLOCK)
    # ------------------------------------------------------------------
    def test_04_research_file_72h_cascade_deletion_and_resuppression(self) -> None:
        self._enroll_and_store_synthetic_participant("SIN_ELDER_901", "Synthetic Elder One")
        self._enroll_and_store_synthetic_participant("SIN_ELDER_902", "Synthetic Elder Two")

        self.store.store_split_manifest(
            actor=self.ml_actor,
            manifest_id="split_v1",
            records=[
                {"clip_id": "SIN_ELDER_901_U0001", "speaker_id": "SIN_ELDER_901", "split": "train"},
                {"clip_id": "SIN_ELDER_902_U0001", "speaker_id": "SIN_ELDER_902", "split": "val"},
            ],
        )

        t_withdraw = datetime.now(timezone.utc)
        self.consent_registry.withdraw_participant(
            actor=self.pi_actor,
            pseudonym_id="SIN_ELDER_901",
            reason="Synthetic withdrawal test",
            withdrawn_at=t_withdraw,
        )

        # Execute cascade erasure 2 hours after withdrawal (within 72h SLA)
        receipt = self.store.execute_cascade_erasure(
            actor=self.pi_actor,
            pseudonym_id="SIN_ELDER_901",
            reason="Synthetic withdrawal erasure",
            vault=self.vault,
            executed_at=t_withdraw + timedelta(hours=2),
        )
        self.assertTrue(receipt["sla_72h_compliant"])
        self.assertEqual(receipt["deleted_raw_audio_files"], 1)
        self.assertEqual(receipt["deleted_feature_files"], 1)
        self.assertEqual(receipt["deleted_annotation_files"], 1)
        self.assertEqual(receipt["manifest_rows_purged"], 1)
        self.assertTrue(receipt["vault_mapping_erased"])
        self.assertTrue(receipt["suppression_log_recorded"])

        # Confirm zero leftover files for SIN_ELDER_901 & vault lookup returns None
        self.assertFalse((self.corpus_dir / "raw_audio" / "SIN_ELDER_901").exists())
        self.assertFalse((self.corpus_dir / "features" / "SIN_ELDER_901").exists())
        self.assertEqual(list((self.corpus_dir / "annotations").glob("SIN_ELDER_901_*")), [])
        self.assertIsNone(self.vault.lookup_identity(actor=self.pi_actor, pseudonym_id="SIN_ELDER_901"))

        # Confirm re-ingestion of erased pseudonym is permanently blocked
        with self.assertRaises(ConsentOrAssentViolationError):
            self.store.store_scrubbed_clip(
                actor=self.ra_actor,
                pseudonym_id="SIN_ELDER_901",
                session_id="SIN_ELDER_901_S01",
                clip_id="SIN_ELDER_901_U0002",
                relative_audio_name="SIN_ELDER_901_U0002.wav",
                wav_bytes=_make_synthetic_wav_bytes(),
                pii_attestation=PIIScrubAttestation(
                    "SIN_ELDER_901_U0002", self.ra_actor.actor_id, True, "NO_PII_CONFIRMED", False
                ),
            )

        # Confirm SIN_ELDER_902 remains intact in manifest & storage
        manifest = self.store.read_split_manifest(actor=self.ml_actor, manifest_id="split_v1")
        self.assertEqual([r["speaker_id"] for r in manifest["records"]], ["SIN_ELDER_902"])

    # ------------------------------------------------------------------
    # 5. BACKUP DELETION SUPPRESSION REPLAY & RETENTION EXPIRY
    # ------------------------------------------------------------------
    def test_05_backup_deletion_suppression_replay_and_retention_expiry(self) -> None:
        p2 = self._enroll_and_store_synthetic_participant("SIN_ELDER_902", "Synthetic Elder Two")
        self._enroll_and_store_synthetic_participant("SIN_ELDER_901", "Synthetic Elder One")
        self.store.store_split_manifest(
            actor=self.ml_actor,
            manifest_id="split_backup_test",
            records=[
                {"clip_id": "SIN_ELDER_901_U0001", "speaker_id": "SIN_ELDER_901", "split": "train"},
                {"clip_id": "SIN_ELDER_902_U0001", "speaker_id": "SIN_ELDER_902", "split": "val"},
            ],
        )

        # Take encrypted backup BEFORE SIN_ELDER_901 withdraws
        now_dt = datetime.now(timezone.utc)
        self.backup_mgr.create_encrypted_backup(
            actor=self.pi_actor,
            corpus_root=self.corpus_dir,
            backup_id="snap_pre_withdrawal",
            created_at=now_dt - timedelta(days=5),
        )
        # Also create an expired backup (45 days old > 30-day retention)
        self.backup_mgr.create_encrypted_backup(
            actor=self.pi_actor,
            corpus_root=self.corpus_dir,
            backup_id="snap_expired_45d",
            created_at=now_dt - timedelta(days=45),
        )

        # Now SIN_ELDER_901 withdraws and is cascade-erased (recorded in suppression log)
        self.consent_registry.withdraw_participant(
            actor=self.pi_actor, pseudonym_id="SIN_ELDER_901", reason="Withdraw after backup"
        )
        self.store.execute_cascade_erasure(
            actor=self.pi_actor,
            pseudonym_id="SIN_ELDER_901",
            reason="Post-backup erasure",
            vault=self.vault,
        )

        # DPO auditor verifies suppression log contains SIN_ELDER_901 (zero PII)
        supp_view = self.backup_mgr.inspect_suppression_log(actor=self.dpo_actor)
        self.assertIn("SIN_ELDER_901", supp_view["suppressed"])

        # Restore the pre-withdrawal snapshot into a clean recovery directory
        restore_dir = self.base / "restored_corpus"
        restore_report = self.backup_mgr.restore_backup_with_suppression_replay(
            actor=self.pi_actor,
            backup_id="snap_pre_withdrawal",
            target_corpus_dir=restore_dir,
        )
        self.assertEqual(len(restore_report["suppressed_files_blocked"]), 3)  # raw_audio, features, annotation
        self.assertEqual(restore_report["manifests_scrubbed"], 1)
        self.assertEqual(restore_report["manifest_rows_removed"], 1)

        # Verify ZERO resurrected files or manifest entries for SIN_ELDER_901
        self.assertFalse((restore_dir / "raw_audio" / "SIN_ELDER_901").exists())
        self.assertFalse((restore_dir / "features" / "SIN_ELDER_901").exists())
        self.assertEqual(list((restore_dir / "annotations").glob("SIN_ELDER_901_*")), [])

        # Verify restored corpus still cleanly serves non-withdrawn SIN_ELDER_902
        restored_store = EncryptedResearchCorpusStore(
            corpus_root=restore_dir,
            corpus_key=self.corpus_key,
            rbac=self.rbac,
            audit_log=self.audit_log,
            consent_registry=self.consent_registry,
            suppression_manager=self.backup_mgr,
            apply_os_acl=False,
        )
        restored_manifest = restored_store.read_split_manifest(
            actor=self.ml_actor, manifest_id="split_backup_test"
        )
        self.assertEqual([r["speaker_id"] for r in restored_manifest["records"]], ["SIN_ELDER_902"])
        self.assertTrue(restored_manifest.get("suppression_replay_applied"))
        restored_audio = restored_store.read_clip_for_blinded_rater(
            actor=self.rater_actor, pseudonym_id="SIN_ELDER_902", clip_id="SIN_ELDER_902_U0001"
        )
        self.assertEqual(restored_audio["wav_bytes"], p2["wav_bytes"])

        # Verify retention expiry purges 45-day-old backup while keeping 5-day-old backup
        purge_res = self.backup_mgr.purge_expired_backups(actor=self.pi_actor, now_utc=now_dt)
        self.assertEqual(purge_res["purged_backups"], ["snap_expired_45d"])
        self.assertEqual(purge_res["retained_backups"], ["snap_pre_withdrawal"])
        self.assertFalse((self.backup_dir / "snap_expired_45d.backup.enc").exists())
        self.assertTrue((self.backup_dir / "snap_pre_withdrawal.backup.enc").exists())

    # ------------------------------------------------------------------
    # 6. AUDIT-LOG PERSISTENCE, TAMPER DETECTION & PERSISTENT LOCKED SEAL
    # ------------------------------------------------------------------
    def test_06_audit_log_persistence_tamper_detection_and_locked_test_seal(self) -> None:
        # Audit log rejects prohibited PII fields
        with self.assertRaises(ValueError):
            self.audit_log.append(
                actor_id="test",
                actor_role="SYSTEM",
                action="BAD_PII_LOG",
                resource="test",
                outcome="DENY",
                details={"full_name": "Should Never Be Logged"},
            )

        seal_path = self.base / "governance" / "locked_test_seal.json"
        seal_1 = PersistentLockedTestSeal(
            seal_state_path=seal_path,
            audit_log=self.audit_log,
            locked_test_manifest_sha256="a" * 64,
        )

        # Unseal before freeze must fail
        with self.assertRaises(LockedTestViolationError):
            seal_1.access_locked_test(
                actor_id=self.ml_actor.actor_id,
                actor_role=self.ml_actor.role,
                locked_records=["clip_1"],
            )

        # Freeze model selection, then unseal once succeeds
        seal_1.freeze_model_selection(
            actor_id=self.ml_actor.actor_id,
            actor_role=self.ml_actor.role,
            config_payload={"model": "XLS_R_300M_SYNTH", "seed": 42},
        )
        unsealed = seal_1.access_locked_test(
            actor_id=self.ml_actor.actor_id,
            actor_role=self.ml_actor.role,
            locked_records=["clip_1", "clip_2"],
        )
        self.assertEqual(len(unsealed), 2)

        # Simulate fresh process restart by loading seal from disk -> second unseal strictly blocked!
        seal_reloaded = PersistentLockedTestSeal(
            seal_state_path=seal_path,
            audit_log=self.audit_log,
        )
        with self.assertRaises(LockedTestViolationError):
            seal_reloaded.access_locked_test(
                actor_id=self.ml_actor.actor_id,
                actor_role=self.ml_actor.role,
                locked_records=["clip_1", "clip_2"],
            )

        # Tampering with persisted seal file (trying to reset unsealed_count to 0) detected
        tampered_seal = json.loads(seal_path.read_text(encoding="utf-8"))
        tampered_seal["unsealed_count"] = 0
        seal_path.write_text(json.dumps(tampered_seal), encoding="utf-8")
        with self.assertRaises(AuditLogTamperError):
            PersistentLockedTestSeal(seal_state_path=seal_path, audit_log=self.audit_log)

        # Reload audit log from disk & confirm valid chain before tampering
        audit_reloaded = HashChainedAuditLog(self.audit_log_path)
        chain_ok = audit_reloaded.verify_chain()
        self.assertTrue(chain_ok["valid"])
        self.assertGreaterEqual(chain_ok["entry_count"], 5)

        # Tamper with 1 field in persisted JSONL audit log -> verify_chain MUST fail
        lines = self.audit_log_path.read_text(encoding="utf-8").splitlines()
        first = json.loads(lines[0])
        first["outcome"] = "TAMPERED_OUTCOME"
        lines[0] = json.dumps(first, sort_keys=True)
        self.audit_log_path.write_text("\n".join(lines) + "\n", encoding="utf-8")
        with self.assertRaises(AuditLogTamperError):
            audit_reloaded.verify_chain()

    # ------------------------------------------------------------------
    # 7. SINHALA & ENGLISH SPOKEN-PII DETECTION & PSEUDONYM HYGIENE
    # ------------------------------------------------------------------
    def test_07_sinhala_spoken_pii_detection_pseudonym_hygiene_and_ra_gate(self) -> None:
        # Strict pseudonym validation
        validate_pseudonym_and_path(
            speaker_id="SIN_ELDER_901",
            session_id="SIN_ELDER_901_S01",
            clip_id="SIN_ELDER_901_U0001",
            relative_audio_name="SIN_ELDER_901_U0001.wav",
        )
        # Reject real name in speaker ID or filename
        with self.assertRaises(PIIGuardViolationError):
            validate_pseudonym_and_path(
                speaker_id="Kamal_Perera",
                session_id="SIN_ELDER_901_S01",
                clip_id="SIN_ELDER_901_U0001",
            )
        with self.assertRaises(PIIGuardViolationError):
            validate_pseudonym_and_path(
                speaker_id="SIN_ELDER_901",
                session_id="SIN_ELDER_901_S01",
                clip_id="SIN_ELDER_901_U0001",
                relative_audio_name="kamal_room101_0771234567.wav",
            )

        # Sinhala Unicode spoken PII detection
        si_pii_scan = scan_sinhala_spoken_pii(
            "මගේ නම සුනිල් පෙරේරා, මගේ ගම ගාල්ල, දුරකථන අංකය 077-1234567, හැඳුනුම්පත් අංකය 195112345678."
        )
        self.assertTrue(si_pii_scan.pii_detected)
        self.assertIn("SI_SELF_NAME_CUE", si_pii_scan.categories)
        self.assertIn("SI_LOCATION_ADDRESS_CUE", si_pii_scan.categories)
        self.assertIn("SRI_LANKAN_PHONE", si_pii_scan.categories)
        self.assertIn("SRI_LANKAN_NIC", si_pii_scan.categories)

        # English/code-switched spoken PII + custom care-home name detection
        en_pii_scan = scan_sinhala_spoken_pii(
            "My name is Nimal from Room 104, NIC 541234567V, staying at Serene Valley.",
            known_sensitive_terms=["Serene Valley"],
        )
        self.assertTrue(en_pii_scan.pii_detected)
        self.assertIn("EN_SELF_NAME_CUE", en_pii_scan.categories)
        self.assertIn("EN_LOCATION_ROOM_CUE", en_pii_scan.categories)
        self.assertIn("SRI_LANKAN_NIC", en_pii_scan.categories)
        self.assertIn("KNOWN_SENSITIVE_TERM_MATCH", en_pii_scan.categories)

        # Clean natural Sinhala speech passes automated scan, still requires human RA check
        clean_scan = scan_sinhala_spoken_pii("අද උදේ තේ බීලා මල් වත්තේ ඇවිද්දා, කාලගුණය හරිම සන්සුන්.")
        self.assertFalse(clean_scan.pii_detected)
        self.assertTrue(clean_scan.requires_human_ra_review)

        # Human RA review gate enforcement
        with self.assertRaises(PIIGuardViolationError):
            assert_pii_scrub_gate_passed(
                PIIScrubAttestation("SIN_ELDER_901_U0001", "ra_01", False, "NO_PII_CONFIRMED", False)
            )
        with self.assertRaises(PIIGuardViolationError):
            assert_pii_scrub_gate_passed(
                PIIScrubAttestation("SIN_ELDER_901_U0001", "ra_01", True, "NO_PII_CONFIRMED", True)
            )
        with self.assertRaises(PIIGuardViolationError):
            assert_pii_scrub_gate_passed(
                PIIScrubAttestation("SIN_ELDER_901_U0001", "ra_01", True, "DELETED", True)
            )
        ok_trimmed = assert_pii_scrub_gate_passed(
            PIIScrubAttestation("SIN_ELDER_901_U0001", "ra_01", True, "TRIMMED_AND_REVERIFIED", True)
        )
        self.assertTrue(ok_trimmed["pii_gate_passed"])


def run_and_export_json(output_json_path: Path) -> int:
    suite = unittest.defaultTestLoader.loadTestsFromTestCase(TestV381SecurityRemediation)
    test_names = [t._testMethodName for t in suite]
    runner = unittest.TextTestRunner(verbosity=2)
    result = runner.run(suite)

    summary = {
        "phase_id": "CAREVORA_PHASE_V3_8_1_SECURITY_TESTS",
        "synthetic_data_only": True,
        "real_participant_audio_used": False,
        "crypto_backend": get_crypto_backend_name(),
        "tests_run": result.testsRun,
        "failures": len(result.failures),
        "errors": len(result.errors),
        "all_passed": result.wasSuccessful(),
        "test_names": test_names,
        "executed_at_utc": datetime.now(timezone.utc).isoformat(),
    }
    output_json_path.parent.mkdir(parents=True, exist_ok=True)
    output_json_path.write_text(json.dumps(summary, indent=2), encoding="utf-8")
    return 0 if result.wasSuccessful() else 1


if __name__ == "__main__":
    out_file = _V3_8_1_ROOT / "outputs" / "phase_v3_8_1_security_test_results.json"
    raise SystemExit(run_and_export_json(out_file))
