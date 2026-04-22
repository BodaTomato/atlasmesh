# Identity

AtlasMesh identities are **Ed25519 keypairs**. The public key (32
bytes) is hashed with SHA-256 and truncated to 16 bytes to produce
the **node id**, which is rendered in base32 (no padding, lowercase)
and prefixed with `am1-`.

Examples:

```
am1-abcd1234efgh5678ijklmn
```

## Why Ed25519?

- Small (32 B public, 64 B signatures) — fits inside a LoRa frame.
- Batch-verifiable — useful for relays.
- Implementable without side-channel leaks on constrained hardware.
- Broadly trusted (e.g. SSH, age, Signal, Bitcoin).

## Address book (TOFU)

A node is trusted on first use. When a node observes a new public
key, it stores `(node_id, public_key, first_seen)` in its address
book. Operators can optionally verify out-of-band (QR code, voice
"safety number") and pin the entry.

## Rotation

Rotating the Ed25519 key changes the node id. This is a feature: a
compromised node's id is revoked by replacing it. A migration
protocol that cross-signs the new id from the old one is planned for
v1.1.

## Storage

The reference implementation serialises identities as JSON:

```json
{
  "version": 1,
  "node_id": "am1-...",
  "public_key": "<base64>",
  "private_key": "<base64 or null>"
}
```

The file is written with mode `0600`. Real deployments SHOULD wrap
the private key with a passphrase-derived key (Argon2id +
ChaCha20-Poly1305). The keystore version is bumped to `2` when that
ships.
