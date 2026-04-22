# Archive / gateway node

The gateway is the "village server" — usually a Raspberry Pi with a
multi-channel LoRa concentrator. It runs the archive, hosts the
local control-plane API, and bridges to the internet if one is
available.

## Reference build

- **Host**: Raspberry Pi 4 (4 GB) or Pi 5.
- **Concentrator**: RAK2287 (SX1302, 8-channel) via USB or SPI.
- **Antenna**: 5–6 dBi omni; use a lightning arrestor.
- **Storage**: 64 GB microSD (SLC/industrial if possible; consumer
  cards die quickly under sustained writes).
- **Power**: 5 V 3 A USB-C PD + optional PoE HAT for single-cable
  runs to a rooftop.

## Software

- Raspberry Pi OS Lite (bookworm or newer).
- Python 3.10+.
- AtlasMesh agent (this repository), typically under
  `/opt/atlasmesh`.
- A systemd unit for the agent (see `docs/deployments/`).
- Optional: Tailscale / WireGuard for remote admin access.

## Archive sizing

Each stored frame is ~ (header + payload) bytes — typically under
500 B. A 64 GB card can hold on the order of **100 million frames**,
which is far more than any single community will ever generate.
Prune weekly to keep the SQLite index warm.

## Uplink strategies

When an uplink is available:

- **Starlink / 4G**: run the agent with cloud sync enabled. Mirror
  the archive to an S3-compatible bucket.
- **Satellite SMS (e.g. Iridium)**: only ship EMERGENCY traffic.
  Configure the agent's policy to archive BEST_EFFORT.
- **Periodic internet (a vehicle that drives into town once a
  week)**: use sneakernet; the archive syncs on contact.

## Security hardening

- Change the default `pi` user password on first boot.
- Enable unattended-upgrades for security patches.
- Bind the control-plane API to `127.0.0.1` and reverse-proxy with
  nginx + basic auth for remote access.
- Rotate identity keypairs yearly.
