# ADR-0002: Primary embedded platform

- **Status**: Proposed
- **Date**: 2026-04-22

## Context

We need to pick a primary embedded platform for the first
production firmware. The candidates:

- **ESP32 (LILYGO T-Beam, Heltec LoRa 32)**: cheapest, easiest to
  buy anywhere, large hobbyist ecosystem, Wi-Fi + BLE included.
- **nRF52 (Adafruit Feather nRF52840, Nordic Thingy)**: far better
  low-power behaviour, better BLE stack, more expensive.
- **STM32 + RFM95** custom board: maximum control, maximum effort.

## Decision (proposed)

Start with **ESP32** as the first target, with explicit plans to
add **nRF52** as a low-power "ultra" variant later. Rationale:

- ESP32 hardware is available everywhere AtlasMesh will be
  deployed, often without a customs hassle.
- The PlatformIO / ESP-IDF toolchain is mature and reproducible.
- Power is a solvable problem with solar + 18650; nRF52's edge is
  real but not worth delaying the v0.2 release.

## Consequences

- First firmware lives under `firmware/esp32/` (not yet in repo).
- Bearer drivers for SX1276/SX1262 are written against the
  Semtech C API and wrapped with a thin AtlasMesh shim.
- nRF52 port becomes a second ADR once ESP32 is solid.
