# Routing

AtlasMesh's baseline routing strategy is **controlled epidemic
flooding** with loop suppression. This is the simplest algorithm that
reliably moves frames across an intermittent multi-hop mesh and is a
good default for 5–20 node field deployments.

## Algorithm

On origination:

1. Compute the frame id and add it to the local seen-cache.
2. Select all **active** neighbours (observed a beacon within the
   last 120 seconds) as initial forwarding targets.

On reception from neighbour `N`:

1. If the frame id is in the seen-cache → drop (duplicate).
2. Consult policy:
   - `DROP` → discard, remember id to suppress replays.
   - `ARCHIVE` → store locally (archive / DTN), don't forward.
   - `ACCEPT` → continue.
3. If the destination equals our node id, deliver it to the local inbox.
4. If we're not configured to forward this class, stop.
5. If the TTL is 1 or less, stop (next hop would have TTL 0).
6. Otherwise, decrement the TTL and re-broadcast to every active
   neighbour **except** `N` and the original source.

## Seen cache

A bounded LRU of up to 4096 frame ids with a 1-hour TTL. The cache is
bloom-friendly but we use an ordered dict for simplicity; a Bloom
filter would be a drop-in replacement if memory becomes tight on
embedded nodes.

## Neighbours

A neighbour is a peer from which we have received *any* frame
(including beacons) within 120 seconds. Beacons are typically sent
every 30 seconds on LoRa and every 5 seconds on Wi-Fi. The interval
is policy-configurable but MUST respect duty-cycle limits.

## Loop suppression

Frames are identified by their 128-bit id. Once a node has forwarded
(or dropped) a frame id, it will never re-forward it. Combined with
the hop-count TTL, this bounds the total work a single frame can
induce at **O(N·D)** where N is the number of nodes and D is the
TTL — small enough for the target networks.

## Future strategies

The `Router` class is the integration point for smarter strategies:

- **Link-state hints** — periodic broadcasts of a bitmap of reachable
  ids per hop count, to prune obvious non-candidates.
- **Source routing** — when the sender knows a path, pin it in the
  header and let intermediates forward only along that path.
- **Spray-and-Wait (DTN)** — limit the total number of replicas per
  frame to cap the number of times BULK traffic hits any given
  bearer.

None of these are required for v1.
