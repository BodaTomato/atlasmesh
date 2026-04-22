# AtlasMesh v1 frame format

This is the authoritative specification for the wire format of
AtlasMesh v1. Implementations must follow it byte-for-byte. If this
document disagrees with the code, the document is wrong — file a bug.

## Design goals

1. **Fit in a single LoRa SF9 payload** when the message is small
   enough (≤ 200 bytes including frame overhead).
2. **Self-describing** — a node that receives a frame it cannot deliver
   should still be able to inspect its TTL, expiry, and delivery class
   without consulting any out-of-band state.
3. **Deterministic encoding** — the same logical frame always produces
   the same bytes. This lets us hash frames to get a 128-bit id without
   coordinating between nodes.
4. **Extensible without breakage** — unknown header keys are ignored
   by older implementations. Incompatible changes bump the version
   byte.

## Layout

```
 0               1               2               3
 0 1 2 3 4 5 6 7 0 1 2 3 4 5 6 7 0 1 2 3 4 5 6 7 0 1 2 3 4 5 6 7
+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+
|      MAGIC    |       MAGIC   |    VERSION    |  HEADER_LEN   |
|      'A'      |       'M'     |      0x01     |    (u16 hi)   |
+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+
|  HEADER_LEN   |                   HEADER (CBOR)               |
|    (u16 lo)   |                                               |
+-+-+-+-+-+-+-+-+                                               +
|                                                               |
+                         PAYLOAD (opaque)                      +
|                                                               |
+---------------------------------------------------------------+
|                 SIGNATURE (64 bytes, if FLAG_SIGNED)          |
+---------------------------------------------------------------+
```

- `MAGIC` — the two ASCII bytes `A`, `M`.
- `VERSION` — a single byte. Version 1 is `0x01`.
- `HEADER_LEN` — unsigned 16-bit big-endian length of the CBOR header.
- `HEADER` — a CBOR map (RFC 8949) of well-known short keys (see below).
- `PAYLOAD` — opaque bytes. Encryption, compression, and fragmentation
  are signalled in the header but applied by the application.
- `SIGNATURE` — 64 bytes of Ed25519 signature over the preceding bytes
  (magic + version + header_len + header + payload). Present if and
  only if the `flags` field has bit `0x02` (`FLAG_SIGNED`) set.

The hard size cap is `MAX_FRAME_SIZE = 1024` bytes. The LoRa soft cap
is 200 bytes; `BEST_EFFORT` traffic larger than that is rejected by
default policy.

## Header keys

All map keys are short ASCII strings to minimise CBOR overhead.

| Key  | Name       | Type      | Meaning                                                 |
| ---- | ---------- | --------- | ------------------------------------------------------- |
| `i`  | frame_id   | bytes(16) | Truncated SHA-256 of (src, dst, seq, ts, payload).      |
| `s`  | src        | text      | Source node id, e.g. `am1-abcd...`                      |
| `d`  | dst        | text      | Destination node id, or `"*"` for broadcast.            |
| `k`  | kind       | u8        | `FrameKind` enum.                                       |
| `c`  | class      | u8        | `DeliveryClass` enum.                                   |
| `t`  | ttl        | u8        | Remaining hop count.                                    |
| `ts` | timestamp  | u32       | Unix seconds at origination.                            |
| `ex` | expiry     | u32       | Unix seconds after which frame MUST be dropped.         |
| `q`  | seq        | u32       | Monotonic, per-source; wraps modulo 2^32.               |
| `f`  | flags      | u8        | Bitfield; see below.                                    |

Flags (bit positions):

| Bit  | Name            | Meaning                                             |
| ---- | --------------- | --------------------------------------------------- |
| 0x01 | FLAG_ENCRYPTED  | Payload is encrypted to the destination.            |
| 0x02 | FLAG_SIGNED     | Signature field is present after the payload.       |
| 0x04 | FLAG_COMPRESSED | Payload is compressed (zstd level 3 recommended).   |
| 0x08 | FLAG_MULTIPART  | Payload is a fragment (reassembly out of scope v1). |

## `FrameKind`

| Value | Name         | Purpose                             |
| ----- | ------------ | ----------------------------------- |
| 1     | DATA         | Application payload.                |
| 2     | ACK          | Delivery acknowledgement.           |
| 3     | BEACON       | Neighbour announcement.             |
| 4     | ROUTE        | Future: routing advertisement.      |
| 5     | ARCHIVE_SYNC | DTN bundle/summary exchange.        |
| 6     | CONTROL      | Administrative / policy messages.   |

## `DeliveryClass`

| Value | Name        | Max payload (default) | Default TTL |
| ----- | ----------- | --------------------- | ----------- |
| 1     | REALTIME    | 64                    | 4           |
| 2     | BEST_EFFORT | 200                   | 8           |
| 3     | RELIABLE    | 800                   | 12          |
| 4     | BULK        | 4096                  | 16          |
| 5     | EMERGENCY   | 512                   | 12          |

## Deterministic CBOR encoding

AtlasMesh uses a strict subset of RFC 8949:

- Canonical integers (smallest form).
- Map keys sorted lexicographically by their CBOR encoding.
- No indefinite-length items.
- No tags; no floats; no negative zero.

Any decoder that encounters an unknown key MUST ignore it (not reject
the frame). This is how we will introduce new optional fields.

## Frame id

The frame id is `SHA-256(src || dst || seq || timestamp || payload)`
truncated to the first 16 bytes. It is carried in the header so that
intermediate relays can identify duplicates without re-hashing.

## Signature scheme

Ed25519 over the full frame bytes as they would appear on the wire,
*excluding* the signature itself. To verify:

1. Decode the frame.
2. Reconstruct the unsigned byte sequence: magic + version + header_len
   + header (with FLAG_SIGNED still set) + payload.
3. Verify the 64-byte signature against the public key that the
   node-id derives from.

This means a node that has a peer's public key can authenticate
signed frames without any prior state.
