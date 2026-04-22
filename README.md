# AtlasMesh

> **Off-grid-first, multi-bearer communications fabric for NGOs, communities, and emergency/field operations.**

AtlasMesh is an open-source protocol, software stack, and hardware reference
design for building resilient communications networks that keep working when
the internet, cellular service, or power grid do not. It is designed for the
people most likely to need it first: humanitarian responders, refugee camp
coordinators, remote communities, search-and-rescue teams, civic resilience
networks, and field researchers.

> **Project status — 2026-04-22.** AtlasMesh is an early-stage open-source
> project. The protocol, simulator, CLI, archive/DTN layer, and local
> control-plane API in this repository are **implemented and tested**.
> Embedded firmware for real LoRa radios is on the roadmap — see
> [Implementation status](#implementation-status) before deploying.

---

## Table of contents

1. [Mission](#mission)
2. [What AtlasMesh is (and is not)](#what-atlasmesh-is-and-is-not)
3. [High-level architecture](#high-level-architecture)
4. [Repository layout](#repository-layout)
5. [Prerequisites](#prerequisites)
6. [Install and build](#install-and-build)
7. [Simulator quickstart](#simulator-quickstart)
8. [CLI reference](#cli-reference)
9. [Local control-plane API](#local-control-plane-api)
10. [Hardware: bill of materials](#hardware-bill-of-materials)
11. [Wiring overview](#wiring-overview)
12. [Firmware roadmap and current state](#firmware-roadmap-and-current-state)
13. [Safety, legal and RF disclaimers](#safety-legal-and-rf-disclaimers)
14. [NGO deployment examples](#ngo-deployment-examples)
15. [Troubleshooting](#troubleshooting)
16. [Security model](#security-model)
17. [Implementation status](#implementation-status)
18. [Contributing](#contributing)
19. [License](#license)

---

## Mission

Every year, millions of people are cut off from the communications networks
the rest of the world relies on: floods, earthquakes, war, infrastructure
collapse, authoritarian shutdowns, or simply being on the wrong side of a
mountain. AtlasMesh exists to make it practical — using tools an NGO can
actually afford, ship, and teach to field staff — to stand up a trustworthy,
private, multi-hop communications fabric in a few hours.

Three design principles:

1. **Off-grid first.** Every feature must degrade gracefully to a single
   solar-powered node and a pair of radios. Cloud services, when used, are
   optional accelerants, never load-bearing.
2. **Humanitarian by default.** The protocol, defaults, and documentation
   are optimised for the people least likely to have a trained IT team.
   Wrong paths are made harder; safe paths are made obvious.
3. **Open, auditable, replaceable.** Every part of the stack is
   dual-licensed MIT/Apache-2.0. Nothing is proprietary, no part of the
   network requires an account on a vendor's service.

---

## What AtlasMesh is (and is not)

**AtlasMesh is:**

- A wire-compatible **frame format** (see
  [`docs/specs/frame-format.md`](docs/specs/frame-format.md)) that fits inside
  a single LoRa SF9 packet when it needs to.
- A **store-and-forward / delay-tolerant** networking layer with
  policy-aware delivery classes (realtime, best-effort, reliable, bulk,
  emergency).
- An **identity model** based on Ed25519 keypairs with trust-on-first-use
  address books and optional out-of-band verification.
- A Python **simulator** that runs hundreds of virtual nodes on a laptop.
- A small Python **CLI** (`atlasmesh`) for operators and developers.
- A **local control-plane HTTP API** you can point a dashboard at.
- A **hardware reference design** for personal, relay, and gateway nodes.
- A set of **NGO deployment playbooks** for common field scenarios.

**AtlasMesh is not:**

- A replacement for an internet connection. If you have reliable internet,
  use it.
- A way to evade lawful radio regulation. See
  [Safety, legal and RF disclaimers](#safety-legal-and-rf-disclaimers).
- Production-ready embedded firmware today. The embedded firmware work is
  scoped out in the roadmap; the simulator and desktop agent are the
  current usable artefacts.
- A secret. AtlasMesh is public by design and adversarial scrutiny is
  welcome — see [SECURITY.md](SECURITY.md).

---

## High-level architecture

```
+-------------------------------------------------------------+
|                    Applications                             |
|  messaging • telemetry • forms • SOS • map updates          |
+-------------------------------------------------------------+
|                   Python SDK / CLI / API                    |
+-------------------------------------------------------------+
|     Policy       |   Delivery classes   |   Archive / DTN   |
+------------------+----------------------+-------------------+
|        Routing (epidemic + loop suppression)                |
+-------------------------------------------------------------+
|           Frame format (AtlasMesh v1, CBOR-lite)            |
+-------------------------------------------------------------+
|           Identity (Ed25519, TOFU address book)             |
+-------------------------------------------------------------+
|        Bearer abstraction (LoRa / Wi-Fi / BLE / SN)         |
+-------------------------------------------------------------+
|   Radios                    Hardware                         |
|   SX1276 / SX1262  •  Raspberry Pi  •  ESP32  •  Meshtastic-class|
+-------------------------------------------------------------+
```

Full details in [`docs/architecture/overview.md`](docs/architecture/overview.md).

---

## Repository layout

```
atlasmesh/
├── atlasmesh/          # Python package (core library + CLI + API)
│   ├── identity.py     # Ed25519 keypairs and node ids
│   ├── frame.py        # AtlasMesh v1 frame format
│   ├── policy.py       # Per-node admission and forwarding policy
│   ├── routing.py      # Epidemic routing + seen-cache + neighbours
│   ├── archive.py      # SQLite-backed DTN archive + sync
│   ├── bearer.py       # Bearer profiles (LoRa, Wi-Fi, sneakernet...)
│   ├── node.py         # Node = identity + router + policy + archive
│   ├── simulator.py    # Discrete-event network simulator
│   ├── api.py          # stdlib-only control-plane HTTP API
│   └── cli.py          # `atlasmesh` command-line interface
├── tests/              # pytest suite
├── docs/               # Specs, architecture, hardware, deployments...
├── examples/           # Example scenarios and configs
├── .github/workflows/  # CI
├── LICENSE-MIT
├── LICENSE-APACHE
├── NOTICE
└── README.md
```

---

## Prerequisites

You need:

- **Python 3.10+** (3.12 recommended).
- **pip** for installing Python packages.
- **Git** to clone the repository.
- (Optional) **make** for convenience shortcuts.
- (Only for hardware work) a soldering iron, a LoRa module, a Raspberry Pi
  or ESP32, and a willingness to read antenna datasheets.

AtlasMesh currently runs on Linux, macOS, and Windows (WSL recommended on
Windows). All tests run in CI on Ubuntu and macOS.

---

## Install and build

```bash
git clone https://github.com/BodaTomato/atlasmesh.git
cd atlasmesh

# Create a virtual environment (recommended)
python3 -m venv .venv
source .venv/bin/activate

# Install the package in editable mode along with the dev extras
pip install -e ".[dev]"

# Run the test suite
pytest -q
```

That's it. No external services, no API keys, no sign-up.

If you prefer to avoid the editable install:

```bash
pip install click cryptography pyyaml pytest
PYTHONPATH=. pytest -q
```

---

## Simulator quickstart

The simulator lets you run an entire virtual AtlasMesh network without any
hardware. This is the primary way to develop, test, and demo the project.

```bash
# Four nodes in a line, three messages end-to-end, reliable delivery
atlasmesh sim demo --nodes 4 --messages 3 --bearer lora-eu
```

Example output:

```
nodes:     4
bearer:    lora-sf9-eu868
messages:  3 sent from node0 -> node3
sim time:  4.12s
  node0: {'originated': 3, 'delivered': 0, 'forwarded': 0, 'duplicates': 0, ...}
  node1: {'originated': 0, 'delivered': 0, 'forwarded': 3, ...}
  node2: {'originated': 0, 'delivered': 0, 'forwarded': 3, ...}
  node3: {'originated': 0, 'delivered': 3, 'forwarded': 0, ...}
delivered to node3: 3
  am1-... -> am1-...: hello #0
  am1-... -> am1-...: hello #1
  am1-... -> am1-...: hello #2
```

Want the raw event stream? Add `--json-events`:

```bash
atlasmesh sim demo --nodes 4 --messages 1 --json-events | head -20
```

Want to script a more complex topology? See the
[examples](examples/) directory and the
[`atlasmesh sim run`](#cli-reference) command.

---

## CLI reference

```
atlasmesh --help

  identity
    new    Generate a new identity (Ed25519 keypair) and save to a file.
    show   Print a summary of the identity at the given path.

  sim
    demo       Run a built-in demo network: N nodes in a line, M messages.
    run        Run a YAML scenario (see examples/line.yaml, examples/diamond.yaml).
    topology   Print an ASCII rendering of a scenario's topology.

  frame
    roundtrip  Build, encode, decode, and sign-verify a frame (debugging).

  serve        Run the local control-plane HTTP API on 127.0.0.1:8765.
```

All commands accept `--help`.

---

## Local control-plane API

AtlasMesh ships with a tiny stdlib-only HTTP API intended for local
dashboards, field tablets, and integration tests. It is **not** an
internet-facing service — put it behind a reverse proxy with auth if you
need to expose it.

```bash
atlasmesh serve --port 8765
```

Endpoints:

| Method | Path         | Purpose                                    |
| ------ | ------------ | ------------------------------------------ |
| GET    | `/healthz`   | Liveness probe                             |
| GET    | `/version`   | Package version                            |
| GET    | `/nodes`     | List simulated nodes                       |
| POST   | `/nodes`     | Create a simulated node                    |
| POST   | `/links`     | Create a link between two nodes            |
| POST   | `/messages`  | Send a text frame                          |
| GET    | `/stats`     | Per-node counters                          |
| GET    | `/topology`  | Topology dump                              |
| GET    | `/trace`     | Last 500 simulator events                  |

See [`docs/api.md`](docs/api.md) for request/response schemas.

---

## Hardware bill of materials

AtlasMesh defines three node roles. You can build all three from commodity
parts available from most electronics distributors.

### Personal node

Carried by an individual responder. Typical cost: **US$25–60**.

| Item                                     | Qty | Notes                              |
| ---------------------------------------- | --- | ---------------------------------- |
| LILYGO T-Beam v1.2 (SX1276 + ESP32 + GPS) |  1 | EU868 or US915 variant, match your region |
| 18650 Li-ion cell (protected)            |   1 | 2 500 mAh minimum                  |
| 868/915 MHz antenna, ½-wave, SMA         |   1 | Avoid 2.4 GHz antennas; they won't work |
| USB-C cable                              |   1 | For charging and firmware flashing |
| 3D-printed or off-the-shelf enclosure    |   1 | See `docs/hardware/enclosure.md`   |

### Relay node (solar-powered)

Placed on rooftops, hilltops, or vehicles to extend range. Cost: **US$100–200**.

| Item                                  | Qty | Notes                                 |
| ------------------------------------- | --- | ------------------------------------- |
| Heltec LoRa 32 v3 or LILYGO T-Beam    | 1   | Same region as personal nodes         |
| 6 W / 6 V solar panel                 | 1   | Small but enough at 1% duty cycle     |
| Solar charge controller (CN3791 etc.) | 1   | MPPT preferred                        |
| 18650 Li-ion cells                    | 2–4 | Matched, with protection              |
| IP65 outdoor enclosure                | 1   | UV-resistant                          |
| High-gain omni antenna (5–6 dBi)      | 1   | Mount vertically, above the enclosure |

### Archive / gateway node

The "village server". Cost: **US$120–250**.

| Item                                 | Qty | Notes                               |
| ------------------------------------ | --- | ----------------------------------- |
| Raspberry Pi 4/5 (4 GB RAM min.)     | 1   | Pi 5 runs cooler; Pi 4 is cheaper   |
| RAK2287 LoRa concentrator (SX1302)   | 1   | Optional but lets the gateway hear 8 channels |
| 64 GB microSD                        | 1   | SLC/industrial grade if you can find it |
| PoE HAT + 24 V/48 V PoE injector     | 1   | Simplifies cabling to a rooftop relay |
| Case with passive heatsink           | 1   | Avoid active fans in dust/rain      |
| 5 V 3 A regulated supply (USB-C PD)  | 1   | Fallback when solar is unavailable  |

Full details, sourcing notes, photos, and alternatives are in
[`docs/hardware/`](docs/hardware/).

---

## Wiring overview

A simple Pi-gateway wiring diagram (ASCII for now; SVG versions in
`docs/hardware/diagrams/`):

```
          +-----------------+        +----------------------+
  Solar   |  PoE injector   |  PoE   |     Raspberry Pi 5   |
  panel   |  24V/48V        +------->+  + RAK2287 concentrator
    │     +-----------------+  cat6  |                      |
    │                                |  microSD (Raspbian)  |
    v                                +----------┬-----------+
  +------+                                      │ UART / SPI
  |charge|                                      │
  |ctrl  |                                      v
  +------+                           +----------+-----------+
    │                                |   LoRa concentrator  |
    v                                |   (SX1302, 8 channels)|
  +------+                           +----------┬-----------+
  |battery|                                     │ u.FL -> N-type
  +------+                                      v
                                          +-----+-----+
                                          |  Antenna  |
                                          | 868 MHz   |
                                          +-----------+
```

A personal-node wiring diagram (T-Beam + external antenna):

```
  +--------+     U.FL/i-PEX         +--------------+
  | SX1276 +-----------------------> SMA pigtail   +---> ½-wave antenna
  +---+----+                        +--------------+
      | SPI
      v
  +---+----+      I2C      +---------+
  | ESP32  +------------->  GPS L76K |
  +---+----+               +---------+
      |
      v
  +---+----+       +-----------+
  | PMU    +------>  18650 cell|
  +--------+       +-----------+
```

See [`docs/hardware/wiring.md`](docs/hardware/wiring.md) for every pin.

---

## Firmware roadmap and current state

AtlasMesh's firmware roadmap is intentionally conservative. We'd rather
ship one rock-solid ESP32 firmware than three that drop messages in a
field exercise.

| Component                                 | Status        |
| ----------------------------------------- | ------------- |
| Protocol and frame format                 | ✅ Implemented |
| Simulator, CLI, archive/DTN layer         | ✅ Implemented |
| Local control-plane API                   | ✅ Implemented |
| Python desktop agent (laptop / Pi)        | 🚧 In progress |
| ESP32 firmware (T-Beam, Heltec)           | 🗺 Planned     |
| RAK2287 gateway concentrator driver       | 🗺 Planned     |
| nRF52 / BLE companion for phones          | 🗺 Planned     |
| Meshtastic bridge                         | 🗺 Planned     |

"Planned" means the protocol is designed with the constraint in mind but
we have not yet written and tested the embedded code. See
[`docs/roadmap.md`](docs/roadmap.md).

---

## Safety, legal and RF disclaimers

AtlasMesh uses license-free ISM bands where possible (868 MHz in Europe,
915 MHz in the Americas, 923 MHz in most of Asia-Pacific). **Radio
regulation is a local matter.** You are responsible for:

- Confirming that the frequency plan you use is legal in your country.
- Respecting duty-cycle limits (e.g. 1 % at 868 MHz in the EU).
- Using antennas and transmit powers that meet local ERP/EIRP limits.
- Not using AtlasMesh for prohibited purposes (e.g. encrypted traffic on
  amateur bands in jurisdictions that forbid it).
- Complying with export-control rules on cryptographic hardware, if any.

AtlasMesh is not certified for use in any regulated life-safety system
(aviation, maritime distress, hospital telemetry). **Do not rely on
AtlasMesh as your only means of calling for help.** For a complete list
see [`docs/safety-and-legal.md`](docs/safety-and-legal.md).

---

## NGO deployment examples

We ship three detailed playbooks in [`docs/deployments/`](docs/deployments/):

1. **Small field team (5–15 people, single camp)** — three personal
   nodes, one Pi gateway, optional solar relay on a rooftop.
2. **Community resilience (dozens of households)** — one gateway per
   neighbourhood, solar relays on tall buildings, sneakernet sync
   between neighbourhoods.
3. **Disaster-response base camp** — gateway + Starlink uplink when
   available, archive sync to a cloud bucket, tight delivery-class
   policy to keep scarce bandwidth for critical traffic.

Each playbook includes a shopping list, an install checklist, a
configuration file, and a troubleshooting guide.

---

## Troubleshooting

See [`docs/troubleshooting.md`](docs/troubleshooting.md). The most common
early-stage issues:

- **`atlasmesh: command not found`** — the editable install didn't put
  the entry point on your `PATH`. Run `python -m atlasmesh.cli ...`
  instead, or re-activate your venv.
- **`ModuleNotFoundError: cryptography`** — `pip install cryptography`.
  The CLI and frame layer both require it.
- **Simulator shows 0 delivered messages** — check the trace output for
  `loss` events. With `lora-eu` and default seed, some traces do lose
  frames; run with `--bearer wifi` if you want lossless links for
  debugging.
- **Port 8765 already in use** — pass `--port 0` (or any free port) to
  `atlasmesh serve`.

---

## Security model

AtlasMesh's threat model, cryptographic primitives, and known limits are
documented in [`docs/security/threat-model.md`](docs/security/threat-model.md).
In summary:

- **Authenticity** — every frame is signed with Ed25519 by its origin.
- **Confidentiality** — end-to-end encryption is a *separate, optional*
  layer on top of frames; the current simulator does not encrypt by
  default because it makes debugging traces much harder. The roadmap
  covers a ChaCha20-Poly1305 + X25519 channel.
- **Spam / DoS resistance** — duty-cycle limits, per-source rate
  limiting, and signed admission policy.
- **Supply chain** — dual-licensed source, reproducible builds on the
  roadmap, SBOM-in-release targeted for `v0.2.0`.

Report vulnerabilities privately per [SECURITY.md](SECURITY.md).

---

## Implementation status

The `0.1.0` foundation in this repository includes, *and tests*:

- Ed25519 identity generation, signing, verification, keystore.
- AtlasMesh v1 frame format with CBOR-lite encode/decode and signatures.
- Epidemic routing with loop suppression and neighbour tracking.
- Delivery-class policy engine with per-class size/TTL limits.
- SQLite-backed archive with two-peer sync ("Bundle Protocol–lite").
- Discrete-event simulator with configurable bearer profiles.
- A click-based CLI (`atlasmesh`) covering identity, frame debug,
  simulator demo, scenario runner, and API server.
- Stdlib-only control-plane HTTP API.
- 42 pytest tests across identity, frame, routing, policy, archive,
  simulator, CLI, and API.

**Not** yet included:

- ESP32 / nRF52 firmware — scaffolding only, see `docs/roadmap.md`.
- Real LoRa radio drivers.
- End-to-end encryption layer (design is in `docs/specs/security.md`).
- A GUI dashboard (only the control-plane API is shipped).

---

## Contributing

We welcome contributions from NGOs, researchers, radio amateurs, and
anyone else who believes the world needs more resilient communications.

Start with [CONTRIBUTING.md](CONTRIBUTING.md) and the
[CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md). If you are reporting a
security issue, please read [SECURITY.md](SECURITY.md) first.

Architecture decisions are recorded in [`docs/adr/`](docs/adr/).

---

## License

AtlasMesh is dual-licensed under either:

- [MIT license](LICENSE-MIT) — simple and permissive; preferred for
  embedded firmware.
- [Apache License 2.0](LICENSE-APACHE) — permissive with an explicit
  patent grant; preferred for NGOs who need the patent clause.

at your option. See [NOTICE](NOTICE). Contributions are accepted under
both licenses.
