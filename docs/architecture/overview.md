# Architecture Overview

AtlasMesh is a **layered, transport-agnostic** protocol and software stack.
Each layer has a single responsibility and a narrow interface to the
layers above and below it.

```
+------------------------- Applications --------------------------+
|   messenger, telemetry, SOS panic, form capture, map sync      |
+----------------------------------------------------------------+
|                     Python SDK / CLI / API                     |
+----------------------------------------------------------------+
|  Policy  |  Delivery classes  |  Archive / DTN  |  Reliability |
+----------+--------------------+-----------------+--------------+
|                     Routing (epidemic + loop suppression)      |
+----------------------------------------------------------------+
|                   Frame format  (AtlasMesh v1)                  |
+----------------------------------------------------------------+
|                   Identity (Ed25519, TOFU)                     |
+----------------------------------------------------------------+
|    Bearer abstraction: LoRa / Wi-Fi / BLE / Sneakernet / IP    |
+----------------------------------------------------------------+
|    Hardware: ESP32 radios • Pi gateway • nRF52 BLE companion   |
+----------------------------------------------------------------+
```

## Layer-by-layer

### Identity

Every node is an Ed25519 keypair. Node ids are SHA-256(public_key)
truncated to 128 bits, base32-encoded, and prefixed with `am1-`. This
gives us short-ish ids that fit in a QR code and survive the case
sensitivity problems of non-Latin terminals.

### Frame format

A compact, CBOR-lite, self-describing binary format that fits inside a
single LoRa SF9 payload (≤200 bytes) in the common case. Frames carry
their own delivery class, TTL, expiry, and signature. See
[`../specs/frame-format.md`](../specs/frame-format.md).

### Routing

Epidemic flooding with bounded-TTL hop count and a Bloom-ish seen cache.
Simple and loop-free by construction. Smarter strategies (DSR-like
source routing, DTN Spray-and-Wait, link-state) are layered as optional
modules. See [`../specs/routing.md`](../specs/routing.md).

### Delivery classes

Five classes, each with a default TTL and maximum size:

| Class       | Typical use                         |
| ----------- | ----------------------------------- |
| REALTIME    | voice, telemetry                    |
| BEST_EFFORT | chat, low-priority status           |
| RELIABLE    | important messages, archived hop-by-hop |
| BULK        | maps, photos, large forms (DTN)     |
| EMERGENCY   | SOS, medevac, preempts best-effort  |

### Archive / DTN

A SQLite-backed durable buffer plus a two-peer sync protocol. Nodes that
lose their uplink can still accept, store, and eventually forward frames
when connectivity returns. See [`../specs/archive.md`](../specs/archive.md).

### Policy

A deterministic function `(frame, state) -> {accept, drop, archive}`,
configurable per node. NGOs regularly need to tighten or loosen
behaviour per bearer or per region, so policy is a first-class
primitive, not a hard-coded constant. See
[`../specs/policy.md`](../specs/policy.md).

### Bearer abstraction

The routing layer never talks to hardware. It emits "send this frame to
this neighbour" and a bearer driver decides how. A bearer carries three
pieces of static metadata (max payload, throughput, base latency) and
two pieces of runtime state (loss rate, duty-cycle budget). See
[`../specs/bearer-abstraction.md`](../specs/bearer-abstraction.md).

## Runtime composition

A running AtlasMesh node is:

```
 +--------------------------+
 |        Node              |
 |                          |
 |   Identity  ------> ed25519 keypair + node_id
 |   Policy    ------> YAML-overridable
 |   Router    ------> neighbours, seen-cache
 |   Archive   ------> SQLite (path or :memory:)
 |   Inbox     ------> delivered frames for the application
 +--------------------------+
```

Bearers and application code live *outside* the `Node` and call into it.
This keeps the core easy to test with fakes.

## Data flow

1. Application calls `node.build_frame(dst, payload, delivery=...)`.
2. Node calls `router.originate(frame)` to get a fan-out list of
   neighbour ids.
3. Bearer drivers transmit to each neighbour.
4. On reception, the recipient's `node.receive(frame)` consults policy,
   deduplicates, and either delivers locally, archives, drops, or
   re-transmits to further neighbours.

The simulator models steps 3 and 4 exactly; on real hardware, the same
entry points are wired to radio drivers instead.
