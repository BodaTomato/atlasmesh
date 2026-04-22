# Cryptographic choices

AtlasMesh uses only well-known, broadly-audited primitives. We
treat novelty in cryptography as a bug.

| Primitive         | Use                                    | Library        |
| ----------------- | -------------------------------------- | -------------- |
| Ed25519           | Signing frames                         | `cryptography` |
| SHA-256           | Node-id derivation, frame-id           | `cryptography` |
| X25519 (planned)  | Pairwise key exchange                  | `cryptography` |
| ChaCha20-Poly1305 (planned) | AEAD for payload encryption  | `cryptography` |
| HKDF-SHA256 (planned) | Key schedule                       | `cryptography` |
| Argon2id (planned)| Keystore-at-rest password wrapping     | `cryptography` |

## Things we deliberately avoid

- **Elliptic curves other than Curve25519**: no NIST P-curves, no
  brainpool. Curve25519 is widely reviewed and resistant to known
  side-channel footguns.
- **AES-GCM over LoRa**: small nonces, reuse disasters; ChaCha20-
  Poly1305 is safer with a deterministic schedule.
- **Passwords as primary auth**: all authentication is keypair-based.
- **Custom protocols**: if the Signal, age, or Noise folks have
  already solved it, reuse their design.
