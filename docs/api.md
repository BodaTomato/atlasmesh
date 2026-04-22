# Local control-plane API

The control-plane API is a tiny JSON-over-HTTP service that ships
with the AtlasMesh agent. It is designed for:

- Local dashboards running on the same gateway.
- Integration tests (used by `tests/test_api.py`).
- Quick manual poking with `curl`.

It is **not** designed to be exposed to the public internet. If you
need remote access, put it behind an authenticated reverse proxy.

## Running

```bash
atlasmesh serve --host 127.0.0.1 --port 8765
```

## Endpoints

### `GET /healthz`
Returns `{"ok": true}` when the service is up.

### `GET /version`
Returns `{"version": "0.1.0"}`.

### `GET /nodes`
Lists simulated nodes:
```json
[
  {"name": "alice", "node_id": "am1-...", "inbox": 0},
  {"name": "bob",   "node_id": "am1-...", "inbox": 3}
]
```

### `POST /nodes`
Create a simulated node.
```json
Request : {"name": "alice"}
Response: {"name": "alice", "node_id": "am1-..."}
```

### `POST /links`
Create a bidirectional link.
```json
Request : {"a": "alice", "b": "bob", "bearer": "wifi"}
Response: {"ok": true}
```

Valid `bearer` values: `lora-eu`, `lora-us`, `wifi`, `sneakernet`.

### `POST /messages`
Send a frame from one simulated node to another.
```json
Request : {"from": "alice", "to": "bob", "text": "hello", "delivery": "RELIABLE"}
Response: {"frame_id": "...", "sim_time_ms": 134.2}
```

`delivery` values: `REALTIME`, `BEST_EFFORT`, `RELIABLE`, `BULK`, `EMERGENCY`.

### `GET /stats`
Per-node counters (originated, delivered, forwarded, duplicates, dropped, archived).

### `GET /topology`
Topology dump.

### `GET /trace`
Last 500 simulator events in chronological order.

## Schemas

The JSON schemas live in-code today (`atlasmesh/api.py`). An
OpenAPI document will be published in `v0.2.0`.
