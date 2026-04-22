# AtlasMesh Documentation

This directory is the canonical source of truth for anything larger than
the project's top-level README. It is organised by topic:

- [`architecture/`](architecture/) — system overview, component diagrams, data flow.
- [`specs/`](specs/) — wire formats, protocol primitives, reference algorithms.
- [`hardware/`](hardware/) — bills of materials, wiring, antenna and power notes.
- [`deployments/`](deployments/) — NGO-facing playbooks for common scenarios.
- [`security/`](security/) — threat model, cryptographic choices, known limits.
- [`adr/`](adr/) — architecture decision records.
- [`api.md`](api.md) — local control-plane API reference.
- [`safety-and-legal.md`](safety-and-legal.md) — regulatory / legal disclaimers.
- [`troubleshooting.md`](troubleshooting.md) — operator-facing problem/solution list.
- [`roadmap.md`](roadmap.md) — short-, medium-, and long-term goals.

If you are new, read in this order: `architecture/overview.md`,
`specs/frame-format.md`, `specs/routing.md`, then the deployment playbook
that looks most like the network you need.
