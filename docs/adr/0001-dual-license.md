# ADR-0001: Dual MIT / Apache-2.0 licensing

- **Status**: Accepted
- **Date**: 2026-04-22

## Context

AtlasMesh will be used by multiple categories of contributors:

- Independent developers who prefer permissive, minimal licenses.
- NGOs and research institutions that require explicit patent
  grants in their procurement process.
- Embedded firmware projects that historically favour MIT.

Choosing one license alone makes at least one constituency
uncomfortable, and the LLVM / Rust / Zig communities have
demonstrated that dual MIT / Apache-2.0 is straightforward to
administer.

## Decision

AtlasMesh is dual-licensed under MIT **and** Apache-2.0 at the
user's option. All contributions are accepted under both licenses.

## Consequences

- Both `LICENSE-MIT` and `LICENSE-APACHE` live at the root.
- A short `NOTICE` file summarises the dual-license terms and
  explicit contributor agreement.
- We will not accept GPL / AGPL contributions, however valuable,
  because they are incompatible with downstream embedded use.
