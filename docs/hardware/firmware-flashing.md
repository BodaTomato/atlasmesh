# Firmware flashing

> **Status.** AtlasMesh does not yet ship production firmware for
> LoRa radios. This document describes the intended workflow and
> toolchain so that contributors can start the work in a consistent
> way.

## Planned toolchains

### ESP32 (LILYGO T-Beam, Heltec LoRa 32)

- Toolchain: PlatformIO (recommended) or ESP-IDF.
- Flashing: `esptool.py` over USB.
- OS: NuttX or ESP-IDF FreeRTOS; TBD per discussion in
  [ADR-0002](../adr/0002-embedded-platform.md).

### nRF52 (BLE companion)

- Toolchain: Zephyr.
- Flashing: Segger J-Link or DFU over USB.

### RAK2287 (gateway concentrator)

- Driver: Semtech's `sx1302_hal` lora_pkt_fwd, wrapped by a small
  Python shim that speaks the AtlasMesh bearer interface.

## Today: test with the simulator

Until firmware ships, the simulator is the canonical integration
test. Drivers in `atlasmesh.bearer` are written to the same
interface a real radio will implement, so a driver arriving in the
future only needs to fill in I/O.
