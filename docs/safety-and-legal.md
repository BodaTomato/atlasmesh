# Safety, legal and RF disclaimers

AtlasMesh is **provided as-is**, under the terms of the MIT and
Apache-2.0 licenses. Nothing in this repository constitutes legal,
regulatory, or life-safety advice.

## Not a certified life-safety system

**Do not** use AtlasMesh as your sole means of calling for help. It
is not certified for use in aviation distress, maritime distress, or
medical telemetry. In a real emergency, use whatever certified
system is available to you first (112/911, VHF marine channel 16,
PLB, satellite SOS).

## Radio regulation

AtlasMesh operates on unlicensed ISM bands where possible. **Radio
regulation is local.** You are responsible for:

- Using a frequency plan legal in your country.
- Respecting duty-cycle limits (e.g. 1 % in EU868, higher in US915).
- Respecting transmit-power (ERP/EIRP) limits.
- Complying with local rules on cryptography over the airwaves.
- Obtaining any licenses required for higher-power operation.

A non-exhaustive table of common plans:

| Region             | Band       | Typical limit                |
| ------------------ | ---------- | ---------------------------- |
| EU                 | 868 MHz    | 14 dBm ERP, 1 % duty cycle   |
| North America      | 902–928 MHz| 30 dBm (limited conditions)  |
| India              | 865–867 MHz| 4 dBm EIRP                   |
| Japan              | 920 MHz    | varies                       |
| Brazil             | 915 MHz    | Anatel Resolution 680        |

When in doubt, *ask*. Most national regulators have published FAQs.

## Export control

Some jurisdictions regulate the export of cryptographic hardware or
software. AtlasMesh uses widely-available open-source cryptography
(Ed25519, Curve25519, SHA-256, ChaCha20-Poly1305) that is generally
exempt from export control in most countries, but the onus is on the
operator to confirm.

## Humanitarian use

AtlasMesh is intended to serve humanitarian and civil-society use
cases. Contributors and deployers are asked to adhere to the
project's [Code of Conduct](../CODE_OF_CONDUCT.md) and to avoid uses
that target, surveil, or harm vulnerable populations.
