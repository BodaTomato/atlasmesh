# Personal node

A personal node is a pocket-sized LoRa radio carried by an individual.
Typical cost: **US$25–60**. Expected battery life under light use:
**24–72 hours**.

## Reference: LILYGO T-Beam v1.2

- SoC: ESP32-D0WD (240 MHz, Wi-Fi + BT)
- LoRa: Semtech SX1276
- GPS: u-blox NEO-6M / L76K (varies by revision)
- Battery: 18650 Li-ion cell in an onboard holder
- Charger + PMU: AXP192
- USB: USB-C (v1.2) with CP210x serial bridge

Pre-built, in a plastic enclosure. Good choice for first deployments.

## Alternate: Heltec LoRa 32 v3

- Slightly smaller, no GPS, OLED screen
- Use when a display is more important than GPS

## Alternate: RAK3172 + Pi Pico

- Fully open-source
- Requires soldering
- Runs MicroPython or Zephyr

## Regional notes

| Region         | Frequency | Duty cycle | Notes                                |
| -------------- | --------- | ---------- | ------------------------------------ |
| EU             | 868 MHz   | 1 %        | Strict; scheduler enforces it        |
| North America  | 915 MHz   | none       | FCC Part 15, 250 mW ERP              |
| Latin America  | 915 MHz   | varies     | Check your national spectrum agency  |
| India          | 865 MHz   | varies     | Delicensed 865.0–867.0 MHz; 4 dBm    |
| Sub-Saharan    | varies    | varies     | Typically 868 MHz                    |

AtlasMesh ships both `lora-sf9-eu868` and `lora-sf7-us915` presets;
other regions should copy one and tune.

## Antenna

A quarter-wave whip is the minimum. A half-wave dipole gives 3–4 dB
more range for the same power. **Do not** use a 2.4 GHz Wi-Fi antenna —
they look similar but are tuned for a completely different band and
will eat most of your transmit power.

## Battery life

With default 30-second beacon interval and a 2 500 mAh cell:

| Usage            | Expected life |
| ---------------- | ------------- |
| Idle + beacons   | 48–72 h       |
| 100 msg/day      | 24–36 h       |
| Continuous relay | 8–12 h        |

Turn off the OLED and GPS when not needed — GPS is the single biggest
power draw on a T-Beam.
