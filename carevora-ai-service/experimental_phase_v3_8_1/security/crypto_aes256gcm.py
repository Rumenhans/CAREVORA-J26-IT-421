"""
CAREVORA Phase V3.8.1 — Genuine AES-256-GCM Encryption & Key Derivation Module
===============================================================================
Uses `cryptography.hazmat.primitives.ciphers.aead.AESGCM` when installed, and otherwise
binds directly to Python's bundled OpenSSL 3.x `libcrypto` C library (`EVP_aes_256_gcm`).
Zero custom cipher mathematics.

Envelope Format (Version 1):
    [4 bytes magic: b"CVR1"] [12 bytes CSPRNG nonce] [16 bytes GCM tag] [ciphertext...]
"""

from __future__ import annotations

import ctypes
import ctypes.util
import hashlib
import os
import secrets
import sys
from pathlib import Path
from typing import Optional

MAGIC_HEADER = b"CVR1"
KEY_SIZE_BYTES = 32
NONCE_SIZE_BYTES = 12
TAG_SIZE_BYTES = 16

# OpenSSL EVP_CTRL_GCM_* constants (stable across OpenSSL 1.1.1 / 3.x)
_EVP_CTRL_GCM_SET_IVLEN = 0x9
_EVP_CTRL_GCM_GET_TAG = 0x10
_EVP_CTRL_GCM_SET_TAG = 0x11


class CryptoIntegrityError(ValueError):
    """Raised when AES-256-GCM authentication tag verification or envelope parsing fails."""


class _OpenSSLAES256GCM:
    """Thin ctypes wrapper around OpenSSL EVP_aes_256_gcm()."""

    def __init__(self) -> None:
        self._lib = self._load_libcrypto()
        self._configure_signatures()

    @staticmethod
    def _load_libcrypto() -> ctypes.CDLL:
        candidates = []
        for prefix in (sys.base_prefix, sys.prefix):
            dll_dir = Path(prefix) / "DLLs"
            for name in ("libcrypto-3.dll", "libcrypto-3-x64.dll", "libcrypto-1_1.dll"):
                p = dll_dir / name
                if p.exists():
                    candidates.append(str(p))
        found = ctypes.util.find_library("crypto")
        if found:
            candidates.append(found)
        for path in candidates:
            try:
                return ctypes.CDLL(path)
            except OSError:
                continue
        raise RuntimeError(
            "Unable to locate OpenSSL libcrypto shared library for AES-256-GCM."
        )

    def _configure_signatures(self) -> None:
        lib = self._lib
        lib.EVP_aes_256_gcm.restype = ctypes.c_void_p
        lib.EVP_aes_256_gcm.argtypes = []

        lib.EVP_CIPHER_CTX_new.restype = ctypes.c_void_p
        lib.EVP_CIPHER_CTX_new.argtypes = []

        lib.EVP_CIPHER_CTX_free.restype = None
        lib.EVP_CIPHER_CTX_free.argtypes = [ctypes.c_void_p]

        lib.EVP_CIPHER_CTX_ctrl.restype = ctypes.c_int
        lib.EVP_CIPHER_CTX_ctrl.argtypes = [
            ctypes.c_void_p,
            ctypes.c_int,
            ctypes.c_int,
            ctypes.c_void_p,
        ]

        lib.EVP_EncryptInit_ex.restype = ctypes.c_int
        lib.EVP_EncryptInit_ex.argtypes = [
            ctypes.c_void_p,
            ctypes.c_void_p,
            ctypes.c_void_p,
            ctypes.c_char_p,
            ctypes.c_char_p,
        ]
        lib.EVP_EncryptUpdate.restype = ctypes.c_int
        lib.EVP_EncryptUpdate.argtypes = [
            ctypes.c_void_p,
            ctypes.c_void_p,
            ctypes.POINTER(ctypes.c_int),
            ctypes.c_char_p,
            ctypes.c_int,
        ]
        lib.EVP_EncryptFinal_ex.restype = ctypes.c_int
        lib.EVP_EncryptFinal_ex.argtypes = [
            ctypes.c_void_p,
            ctypes.c_void_p,
            ctypes.POINTER(ctypes.c_int),
        ]

        lib.EVP_DecryptInit_ex.restype = ctypes.c_int
        lib.EVP_DecryptInit_ex.argtypes = [
            ctypes.c_void_p,
            ctypes.c_void_p,
            ctypes.c_void_p,
            ctypes.c_char_p,
            ctypes.c_char_p,
        ]
        lib.EVP_DecryptUpdate.restype = ctypes.c_int
        lib.EVP_DecryptUpdate.argtypes = [
            ctypes.c_void_p,
            ctypes.c_void_p,
            ctypes.POINTER(ctypes.c_int),
            ctypes.c_char_p,
            ctypes.c_int,
        ]
        lib.EVP_DecryptFinal_ex.restype = ctypes.c_int
        lib.EVP_DecryptFinal_ex.argtypes = [
            ctypes.c_void_p,
            ctypes.c_void_p,
            ctypes.POINTER(ctypes.c_int),
        ]

    def encrypt_raw(self, key: bytes, nonce: bytes, plaintext: bytes, aad: bytes = b"") -> tuple[bytes, bytes]:
        if len(key) != KEY_SIZE_BYTES:
            raise ValueError(f"AES-256 key must be {KEY_SIZE_BYTES} bytes, got {len(key)}")
        if len(nonce) != NONCE_SIZE_BYTES:
            raise ValueError(f"GCM nonce must be {NONCE_SIZE_BYTES} bytes, got {len(nonce)}")

        ctx = self._lib.EVP_CIPHER_CTX_new()
        if not ctx:
            raise RuntimeError("EVP_CIPHER_CTX_new failed")
        try:
            if self._lib.EVP_EncryptInit_ex(ctx, self._lib.EVP_aes_256_gcm(), None, None, None) != 1:
                raise RuntimeError("EVP_EncryptInit_ex (cipher) failed")
            if self._lib.EVP_CIPHER_CTX_ctrl(ctx, _EVP_CTRL_GCM_SET_IVLEN, len(nonce), None) != 1:
                raise RuntimeError("EVP_CTRL_GCM_SET_IVLEN failed")
            if self._lib.EVP_EncryptInit_ex(ctx, None, None, key, nonce) != 1:
                raise RuntimeError("EVP_EncryptInit_ex (key/nonce) failed")

            out_len = ctypes.c_int(0)
            if aad:
                if self._lib.EVP_EncryptUpdate(ctx, None, ctypes.byref(out_len), aad, len(aad)) != 1:
                    raise RuntimeError("EVP_EncryptUpdate (AAD) failed")

            ct_buf = ctypes.create_string_buffer(len(plaintext) + 16)
            if plaintext:
                if self._lib.EVP_EncryptUpdate(ctx, ct_buf, ctypes.byref(out_len), plaintext, len(plaintext)) != 1:
                    raise RuntimeError("EVP_EncryptUpdate (plaintext) failed")
                ciphertext = ct_buf.raw[: out_len.value]
            else:
                ciphertext = b""

            fin_buf = ctypes.create_string_buffer(16)
            fin_len = ctypes.c_int(0)
            if self._lib.EVP_EncryptFinal_ex(ctx, fin_buf, ctypes.byref(fin_len)) != 1:
                raise RuntimeError("EVP_EncryptFinal_ex failed")
            ciphertext += fin_buf.raw[: fin_len.value]

            tag_buf = ctypes.create_string_buffer(TAG_SIZE_BYTES)
            if self._lib.EVP_CIPHER_CTX_ctrl(ctx, _EVP_CTRL_GCM_GET_TAG, TAG_SIZE_BYTES, tag_buf) != 1:
                raise RuntimeError("EVP_CTRL_GCM_GET_TAG failed")
            return ciphertext, tag_buf.raw
        finally:
            self._lib.EVP_CIPHER_CTX_free(ctx)

    def decrypt_raw(
        self, key: bytes, nonce: bytes, ciphertext: bytes, tag: bytes, aad: bytes = b""
    ) -> bytes:
        if len(key) != KEY_SIZE_BYTES:
            raise ValueError(f"AES-256 key must be {KEY_SIZE_BYTES} bytes, got {len(key)}")
        if len(nonce) != NONCE_SIZE_BYTES:
            raise ValueError(f"GCM nonce must be {NONCE_SIZE_BYTES} bytes, got {len(nonce)}")
        if len(tag) != TAG_SIZE_BYTES:
            raise CryptoIntegrityError("Invalid GCM authentication tag length")

        ctx = self._lib.EVP_CIPHER_CTX_new()
        if not ctx:
            raise RuntimeError("EVP_CIPHER_CTX_new failed")
        try:
            if self._lib.EVP_DecryptInit_ex(ctx, self._lib.EVP_aes_256_gcm(), None, None, None) != 1:
                raise RuntimeError("EVP_DecryptInit_ex (cipher) failed")
            if self._lib.EVP_CIPHER_CTX_ctrl(ctx, _EVP_CTRL_GCM_SET_IVLEN, len(nonce), None) != 1:
                raise RuntimeError("EVP_CTRL_GCM_SET_IVLEN failed")
            if self._lib.EVP_DecryptInit_ex(ctx, None, None, key, nonce) != 1:
                raise RuntimeError("EVP_DecryptInit_ex (key/nonce) failed")

            out_len = ctypes.c_int(0)
            if aad:
                if self._lib.EVP_DecryptUpdate(ctx, None, ctypes.byref(out_len), aad, len(aad)) != 1:
                    raise RuntimeError("EVP_DecryptUpdate (AAD) failed")

            pt_buf = ctypes.create_string_buffer(len(ciphertext) + 16)
            if ciphertext:
                if self._lib.EVP_DecryptUpdate(ctx, pt_buf, ctypes.byref(out_len), ciphertext, len(ciphertext)) != 1:
                    raise RuntimeError("EVP_DecryptUpdate (ciphertext) failed")
                plaintext = pt_buf.raw[: out_len.value]
            else:
                plaintext = b""

            tag_buf = ctypes.create_string_buffer(tag, TAG_SIZE_BYTES)
            if self._lib.EVP_CIPHER_CTX_ctrl(ctx, _EVP_CTRL_GCM_SET_TAG, TAG_SIZE_BYTES, tag_buf) != 1:
                raise RuntimeError("EVP_CTRL_GCM_SET_TAG failed")

            fin_buf = ctypes.create_string_buffer(16)
            fin_len = ctypes.c_int(0)
            ok = self._lib.EVP_DecryptFinal_ex(ctx, fin_buf, ctypes.byref(fin_len))
            if ok != 1:
                raise CryptoIntegrityError(
                    "AES-256-GCM authentication tag verification failed (tampering, wrong key, or AAD mismatch)."
                )
            return plaintext + fin_buf.raw[: fin_len.value]
        finally:
            self._lib.EVP_CIPHER_CTX_free(ctx)


_BACKEND_NAME = "openssl_evp_aes_256_gcm"
_OPENSSL_ENGINE: Optional[_OpenSSLAES256GCM] = None
_CRYPTOGRAPHY_AESGCM = None

try:
    from cryptography.hazmat.primitives.ciphers.aead import AESGCM as _ImportedAESGCM  # type: ignore

    _CRYPTOGRAPHY_AESGCM = _ImportedAESGCM
    _BACKEND_NAME = "cryptography_aesgcm"
except Exception:
    _OPENSSL_ENGINE = _OpenSSLAES256GCM()


def get_crypto_backend_name() -> str:
    return _BACKEND_NAME


def generate_aes256_key() -> bytes:
    """Generates a cryptographically secure random 256-bit AES key."""
    return secrets.token_bytes(KEY_SIZE_BYTES)


def derive_key_scrypt(
    passphrase: str,
    salt: bytes,
    *,
    n: int = 16384,
    r: int = 8,
    p: int = 1,
    dklen: int = KEY_SIZE_BYTES,
) -> bytes:
    """Memory-hard scrypt KDF backed by OpenSSL for offline key-vault passphrase derivation."""
    if not passphrase:
        raise ValueError("Passphrase must be non-empty")
    if len(salt) < 16:
        raise ValueError("Salt must be at least 16 bytes")
    return hashlib.scrypt(
        passphrase.encode("utf-8"),
        salt=salt,
        n=n,
        r=r,
        p=p,
        dklen=dklen,
    )


def encrypt_aes256_gcm_raw(
    key: bytes, nonce: bytes, plaintext: bytes, aad: bytes = b""
) -> tuple[bytes, bytes]:
    """Low-level AES-256-GCM encryption returning (ciphertext, tag) for NIST vector verification."""
    if _CRYPTOGRAPHY_AESGCM is not None:
        ct_and_tag = _CRYPTOGRAPHY_AESGCM(key).encrypt(nonce, plaintext, aad or None)
        return ct_and_tag[:-TAG_SIZE_BYTES], ct_and_tag[-TAG_SIZE_BYTES:]
    assert _OPENSSL_ENGINE is not None
    return _OPENSSL_ENGINE.encrypt_raw(key, nonce, plaintext, aad)


def decrypt_aes256_gcm_raw(
    key: bytes, nonce: bytes, ciphertext: bytes, tag: bytes, aad: bytes = b""
) -> bytes:
    """Low-level AES-256-GCM decryption verifying 128-bit GCM authentication tag."""
    if _CRYPTOGRAPHY_AESGCM is not None:
        try:
            return _CRYPTOGRAPHY_AESGCM(key).decrypt(nonce, ciphertext + tag, aad or None)
        except Exception as exc:
            raise CryptoIntegrityError("AES-256-GCM authentication tag verification failed.") from exc
    assert _OPENSSL_ENGINE is not None
    return _OPENSSL_ENGINE.decrypt_raw(key, nonce, ciphertext, tag, aad)


def encrypt_envelope(key: bytes, plaintext: bytes, aad: bytes = b"") -> bytes:
    """Encrypts bytes with a fresh 96-bit CSPRNG nonce into versioned CVR1 envelope."""
    nonce = secrets.token_bytes(NONCE_SIZE_BYTES)
    ciphertext, tag = encrypt_aes256_gcm_raw(key, nonce, plaintext, aad=aad)
    return MAGIC_HEADER + nonce + tag + ciphertext


def decrypt_envelope(key: bytes, envelope: bytes, aad: bytes = b"") -> bytes:
    """Parses and authenticates a CVR1 AES-256-GCM envelope."""
    min_len = len(MAGIC_HEADER) + NONCE_SIZE_BYTES + TAG_SIZE_BYTES
    if len(envelope) < min_len or envelope[: len(MAGIC_HEADER)] != MAGIC_HEADER:
        raise CryptoIntegrityError("Malformed or unrecognized encrypted envelope header.")
    offset = len(MAGIC_HEADER)
    nonce = envelope[offset : offset + NONCE_SIZE_BYTES]
    offset += NONCE_SIZE_BYTES
    tag = envelope[offset : offset + TAG_SIZE_BYTES]
    offset += TAG_SIZE_BYTES
    ciphertext = envelope[offset:]
    return decrypt_aes256_gcm_raw(key, nonce, ciphertext, tag, aad=aad)


def secure_delete_file(path: Path) -> bool:
    """
    Overwrites an encrypted file with random bytes and zeros, flushes to disk, and unlinks it.
    Note: On SSD/flash media with wear-leveling, physical block erasure is reinforced by
    AES-256 encryption at rest + key destruction / cryptographic erasure.
    """
    target = Path(path)
    if not target.exists() or not target.is_file():
        return False
    size = target.stat().st_size
    if size > 0:
        with open(target, "r+b") as fh:
            fh.seek(0)
            fh.write(os.urandom(size))
            fh.flush()
            os.fsync(fh.fileno())
            fh.seek(0)
            fh.write(b"\x00" * size)
            fh.flush()
            os.fsync(fh.fileno())
    target.unlink()
    return True
