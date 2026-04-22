"""Identity and keypairs.

AtlasMesh identities are Ed25519 keypairs. The public key, hashed with
SHA-256 and truncated to 16 bytes, yields a 128-bit node id. The id is
represented in user interfaces as base32 (no padding, lowercase) prefixed
with ``am1-`` so humans can read and share it.

The production deployment will layer a trust-on-first-use (TOFU) address
book and optional out-of-band verification (QR, safety number, PAKE)
on top of this primitive. For now, the CLI/simulator use local keystores.
"""

from __future__ import annotations

import base64
import hashlib
import json
import os
from dataclasses import dataclass
from pathlib import Path

from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.asymmetric import ed25519

NODE_ID_PREFIX = "am1-"
NODE_ID_BYTES = 16


def _b32(data: bytes) -> str:
    return base64.b32encode(data).decode("ascii").rstrip("=").lower()


def _b32_decode(s: str) -> bytes:
    s = s.upper()
    pad = (-len(s)) % 8
    return base64.b32decode(s + ("=" * pad))


def node_id_from_public_key(pub: bytes) -> str:
    """Derive the human-readable node id from an Ed25519 public key."""
    if len(pub) != 32:
        raise ValueError("ed25519 public key must be 32 bytes")
    digest = hashlib.sha256(pub).digest()[:NODE_ID_BYTES]
    return NODE_ID_PREFIX + _b32(digest)


def node_id_is_valid(nid: str) -> bool:
    if not nid.startswith(NODE_ID_PREFIX):
        return False
    try:
        raw = _b32_decode(nid[len(NODE_ID_PREFIX) :])
    except Exception:
        return False
    return len(raw) == NODE_ID_BYTES


@dataclass(frozen=True)
class Identity:
    """A node identity composed of an Ed25519 keypair and derived node id."""

    node_id: str
    public_key: bytes
    private_key: bytes  # 32 raw bytes; may be empty for public-only identities

    @classmethod
    def generate(cls) -> Identity:
        sk = ed25519.Ed25519PrivateKey.generate()
        priv = sk.private_bytes(
            encoding=serialization.Encoding.Raw,
            format=serialization.PrivateFormat.Raw,
            encryption_algorithm=serialization.NoEncryption(),
        )
        pub = sk.public_key().public_bytes(
            encoding=serialization.Encoding.Raw,
            format=serialization.PublicFormat.Raw,
        )
        return cls(node_id=node_id_from_public_key(pub), public_key=pub, private_key=priv)

    @classmethod
    def from_seed(cls, seed: bytes) -> Identity:
        if len(seed) != 32:
            raise ValueError("seed must be 32 bytes")
        sk = ed25519.Ed25519PrivateKey.from_private_bytes(seed)
        pub = sk.public_key().public_bytes(
            encoding=serialization.Encoding.Raw,
            format=serialization.PublicFormat.Raw,
        )
        return cls(node_id=node_id_from_public_key(pub), public_key=pub, private_key=seed)

    @classmethod
    def public_only(cls, node_id: str, public_key: bytes) -> Identity:
        if not node_id_is_valid(node_id):
            raise ValueError(f"invalid node id: {node_id}")
        return cls(node_id=node_id, public_key=public_key, private_key=b"")

    def has_private(self) -> bool:
        return bool(self.private_key)

    def sign(self, data: bytes) -> bytes:
        if not self.has_private():
            raise ValueError("cannot sign without private key")
        sk = ed25519.Ed25519PrivateKey.from_private_bytes(self.private_key)
        return sk.sign(data)

    def verify(self, data: bytes, sig: bytes) -> bool:
        pk = ed25519.Ed25519PublicKey.from_public_bytes(self.public_key)
        try:
            pk.verify(sig, data)
            return True
        except Exception:
            return False


# --- Keystore ---------------------------------------------------------------

_KEYSTORE_VERSION = 1


def save_identity(path: Path, ident: Identity) -> None:
    """Write an identity to disk as JSON. Private key is stored unencrypted.

    For real deployments, wrap the private key with a passphrase-derived key
    (e.g. Argon2id + ChaCha20-Poly1305). The keystore format is versioned so
    that an encrypted layer can be added without breaking old files.
    """
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    payload = {
        "version": _KEYSTORE_VERSION,
        "node_id": ident.node_id,
        "public_key": base64.b64encode(ident.public_key).decode("ascii"),
        "private_key": (
            base64.b64encode(ident.private_key).decode("ascii") if ident.has_private() else None
        ),
    }
    tmp = path.with_suffix(path.suffix + ".tmp")
    tmp.write_text(json.dumps(payload, indent=2, sort_keys=True))
    os.chmod(tmp, 0o600)
    tmp.replace(path)


def load_identity(path: Path) -> Identity:
    path = Path(path)
    payload = json.loads(path.read_text())
    if payload.get("version") != _KEYSTORE_VERSION:
        raise ValueError(f"unsupported keystore version: {payload.get('version')}")
    pub = base64.b64decode(payload["public_key"])
    priv_b64 = payload.get("private_key")
    priv = base64.b64decode(priv_b64) if priv_b64 else b""
    node_id = payload["node_id"]
    if node_id != node_id_from_public_key(pub):
        raise ValueError("keystore node_id does not match public key")
    return Identity(node_id=node_id, public_key=pub, private_key=priv)
