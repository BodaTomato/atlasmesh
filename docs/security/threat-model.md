# Threat model

AtlasMesh is designed for environments where the communications
infrastructure has failed or is actively hostile. The threat model
below is the one we design against in `v0.1.0`. Items marked
**(planned)** are design targets, not current guarantees.

## Assets

1. **Message confidentiality** between sender and recipient.
   *(planned)*
2. **Message integrity and authenticity** — messages are not
   forged, replayed, or modified in transit.
3. **Network availability** — the mesh keeps functioning despite a
   moderate number of failed or malicious nodes.
4. **Operator privacy** — who is talking to whom, and when, is hard
   to infer from a passive radio observer. *(partial)*

## Adversaries

- **Script kiddie** / curious bystander with a LoRa radio.
- **Journalist / researcher** passively logging traffic.
- **Disgruntled insider** who had access but no longer does.
- **Resource-rich passive observer** (state actor with SDR farms).
- **Active attacker** who can inject, replay, or jam.

We do **not** protect against:

- Device-level compromise (a rooted gateway reveals all local keys).
- Traffic analysis by an adversary who can observe *every* radio in
  the area continuously.
- Physical coercion of the operator.

## Controls

| Threat                         | Control                                 | Status    |
| ------------------------------ | --------------------------------------- | --------- |
| Forged messages                | Ed25519 signatures on every frame       | Shipping  |
| Replays                        | Frame-id seen cache + policy rules      | Shipping  |
| Spam / flood                   | Per-source rate limits, duty cycle      | Partial   |
| Policy bypass by rogue relay   | Policy evaluated *locally* at each hop  | Shipping  |
| Eavesdropping on payload       | Opt-in E2E encryption                   | Planned   |
| Traffic analysis               | Padding, cover traffic                  | Planned   |
| Key compromise                 | Key rotation; revocation at gateway     | Partial   |
| Supply-chain compromise        | Reproducible builds, SBOMs              | Planned   |

## Disclosure

Responsible disclosure process is in [SECURITY.md](../../SECURITY.md).
