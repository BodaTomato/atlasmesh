# ADR-0003: Python for the reference implementation

- **Status**: Accepted
- **Date**: 2026-04-22

## Context

The reference implementation of AtlasMesh needs to be:

1. Easy for newcomers (NGO IT staff, undergrad volunteers) to read
   and modify.
2. Rich enough to serve as a real production agent on a Pi gateway.
3. Portable across Linux / macOS / Windows (WSL).
4. Accompanied by a fast, batteries-included test story.

Candidates considered: Python, Rust, Go, TypeScript.

## Decision

The reference agent, CLI, simulator, and control-plane live in
**Python 3.10+**. Embedded firmware will be in **C / C++ / Rust**
as appropriate per platform.

## Consequences

- Simulator and tests run in CI in seconds, not minutes.
- Contributors with a laptop can read, modify, and rebuild the
  entire desktop stack without a build system.
- Performance is acceptable for 10³ nodes in simulation, which
  covers every plausible NGO scale.
- A Rust port of the core library is a plausible future project
  but is NOT a precondition for v1.0.
