# Roadmap

AtlasMesh's roadmap is organised by *capability*, not date. Each
release ships when its scope is good enough to use in the field
without footguns.

## v0.1 — Foundation (this release)

- Protocol and frame format (v1, CBOR-lite, Ed25519 signatures).
- Simulator, CLI, archive/DTN layer, local control-plane API.
- Comprehensive docs and contribution guide.
- Deployment playbooks for the three most common NGO scenarios.

## v0.2 — Desktop agent and first firmware target

- Systemd packaging for Raspberry Pi.
- PolarFire / PlatformIO firmware for ESP32 (T-Beam first).
- YAML policy loader.
- Meshtastic bridge.

## v0.3 — End-to-end encryption

- Opt-in X25519 + ChaCha20-Poly1305 channel.
- Safety-number verification in the CLI.
- Encrypted keystore at rest (Argon2id).

## v0.4 — Multi-gateway scale

- Link-state routing hints and bloom-filter neighbour summaries.
- Signed archive summaries.
- nRF52 low-power companion firmware.

## v1.0 — Production-ready

- Reproducible builds, SBOM per release.
- Security audit (external).
- Full regulatory compliance matrix.
- 18-month field case studies from at least three different NGOs.

## Stretch goals / research

- Post-quantum signatures (Dilithium) when the ecosystem stabilises.
- LoRaMesher-style multi-rate adaptive PHY.
- FEC layer for marginal links.
- Tailscale / WireGuard bridging for opportunistic internet uplinks.
