# Policy

AtlasMesh policy is a deterministic function that decides the fate of
every frame at every node. It is the place NGOs tune AtlasMesh for
local conditions — bandwidth, regulation, threat environment, or
operational doctrine.

## Inputs

- The `Frame`: kind, class, size, TTL, expiry, signature state.
- The `Policy` object: allowed classes, blocklists, rate limits,
  maximum relay TTL, emergency-without-signature opt-in.

## Outputs

One of: `ACCEPT`, `ARCHIVE`, `DROP`.

## Default policy

```
allowed_classes:   {REALTIME, BEST_EFFORT, RELIABLE, BULK, EMERGENCY}
max_relay_ttl:     16
allow_unsigned_emergency: false
blocklist_src:     {}
rate_limit_per_minute: 0  (unlimited)
```

## Rules (evaluated in order)

1. `src in blocklist_src` → `DROP`.
2. `class not in allowed_classes` → `DROP`.
3. `frame.is_expired` → `DROP`.
4. For `DATA` frames, `len(payload) > max_size(class)` → `DROP`.
5. `EMERGENCY` with no signature and `allow_unsigned_emergency=False`
   → `DROP`.
6. `ttl <= 0` and class in {RELIABLE, BULK} → `ARCHIVE`.
7. `ttl <= 0` otherwise → `DROP`.
8. Else → `ACCEPT`.

A separately-invoked rule controls forwarding: a node that accepted
the frame still needs `should_forward(frame) == True` to relay it.

## YAML overrides

Policies can be loaded from YAML:

```yaml
max_relay_ttl: 8
allow_unsigned_emergency: false
allowed_classes: [BEST_EFFORT, RELIABLE, EMERGENCY]
blocklist_src: []
rate_limit_per_minute: 20
```

A loader for this format is on the roadmap for `v0.2.0`.
