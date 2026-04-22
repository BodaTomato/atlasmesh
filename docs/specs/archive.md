# Archive & DTN sync

The archive is a node-local, durable store of frames that could not
be delivered immediately. It implements a simplified version of the
Bundle Protocol (RFC 9171) suitable for teams that physically move
storage between sites.

## Storage

SQLite. One table:

```sql
CREATE TABLE frames (
    frame_id BLOB PRIMARY KEY,
    stored_at INTEGER NOT NULL,
    expiry INTEGER NOT NULL,
    src TEXT NOT NULL,
    dst TEXT NOT NULL,
    size INTEGER NOT NULL,
    blob BLOB NOT NULL
);
CREATE INDEX idx_frames_expiry ON frames(expiry);
CREATE INDEX idx_frames_dst ON frames(dst);
```

The blob column is an encoded `Frame` (see
[`frame-format.md`](frame-format.md)), so the archive can round-trip
frames byte-for-byte.

## Sync algorithm

Two archives `A` and `B` that have briefly connected (Wi-Fi, USB
tether, in-person):

1. Each side builds a `summary` = sorted list of its frame ids + a
   version number.
2. Each side computes `missing = remote.ids - local.ids`.
3. Each side fetches the frames it's missing from the other.

The protocol is idempotent: running it twice against the same peer
transfers no new frames. It does *not* currently advertise per-dst
hints; every archive gets every frame it lacks. This is fine for
the sizes we care about in the near term (kilobytes to low
megabytes). A bloom-filter summary for large archives is planned.

## Pruning

Expired frames (`expiry <= now`) are removed by `prune_expired()`.
Nodes SHOULD call this at least hourly in production.

## Future extensions

- **Destination-prefixed sync** — only pull frames whose `dst` is
  reachable from this archive.
- **Signed summaries** — sign the summary so peers can detect a
  maliciously-modified inventory.
- **Size-budgeted sync** — cap bytes transferred per session so
  that short contacts don't block on large bulk transfers.
