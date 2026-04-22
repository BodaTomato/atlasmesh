# Security primitives (spec)

This document describes the cryptographic primitives AtlasMesh uses
and the planned end-to-end encryption layer. The current `0.1.0`
release ships the authentication primitives (signatures, node-id
derivation). The confidentiality layer is **not yet implemented**
and is described here so reviewers can scrutinise the design
before code lands.

## Authenticity

- **Ed25519** over the full serialised frame (excluding the signature
  itself). See [`frame-format.md`](frame-format.md#signature-scheme).
- Node id = first 16 bytes of SHA-256(public_key), base32-encoded.

## Confidentiality (planned, not shipped)

- **X25519** static-static ECDH between source and destination, keyed
  on the Ed25519 identity keys (converted via RFC 7748).
- **HKDF-SHA256** to derive a per-message symmetric key from the
  shared secret and a per-frame nonce.
- **ChaCha20-Poly1305** AEAD over the payload, with the CBOR header
  as additional authenticated data.

Design notes:

- Static-static is sufficient for asynchronous store-and-forward —
  the receiver need not be online when the sender encrypts.
- Forward secrecy will be added via ephemeral X25519 when both
  parties are online; out of scope for v1.
- Group chats use a shared symmetric key distributed via pairwise
  X25519 envelopes. This mirrors the Signal v2 "pairwise
  bootstrap" idea without using a server.

## Replay protection

Frame id = SHA-256(src || dst || seq || timestamp || payload)[:16].
The routing layer's seen-cache suppresses replays for up to an hour.
Applications that need stronger guarantees SHOULD maintain their own
per-peer sequence number check.

## Side channels

- Timing: the Python implementation uses the `cryptography` package,
  which calls into OpenSSL. Constant-time on supported platforms.
- Power/EMI: out of scope for a Python reference, directly relevant
  for any embedded firmware using a stack without side-channel
  hardening.

## Known limits

- No post-compromise recovery (no double ratchet yet).
- No support for quorum signatures (multi-admin NGO setups).
- No mandatory end-to-end encryption — operators must opt-in until
  the planned layer ships.
