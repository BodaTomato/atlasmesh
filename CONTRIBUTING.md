# Contributing to AtlasMesh

Thank you for considering a contribution. AtlasMesh exists because
humanitarian, civic, and community networks deserve better tools,
and we're excited that you want to help.

By contributing, you agree that your work will be dual-licensed
under the project's [MIT](LICENSE-MIT) and [Apache-2.0](LICENSE-APACHE)
licenses, and that you will follow the
[Code of Conduct](CODE_OF_CONDUCT.md).

## Ways to contribute

- **Test it.** The simulator has a small dependency footprint; run
  it on whatever you have and tell us what was surprising.
- **Document it.** If a page confused you, open a PR that fixes it.
  Docs PRs are among the most valuable we receive.
- **Translate it.** The CLI and README should be available in the
  working languages of the communities we serve. Open an issue
  before translating — we'll set up the right file structure.
- **Port it.** A Rust or Go port of the core library is welcome.
  Coordinate on an issue first so we don't duplicate work.
- **Build hardware.** New hardware reference designs, antenna
  notes, or field trip reports are extremely valuable.

## Development workflow

```bash
git clone https://github.com/BodaTomato/atlasmesh.git
cd atlasmesh
python3 -m venv .venv && source .venv/bin/activate
pip install -e ".[dev]"
pytest -q
```

Run the linter:

```bash
ruff check atlasmesh tests
```

Run the simulator demo to exercise the happy path:

```bash
atlasmesh sim demo --nodes 4 --bearer wifi
```

## Commit and PR hygiene

- Small, focused PRs beat large ones. If a feature touches multiple
  subsystems, split it.
- Write clear commit messages. We don't enforce Conventional Commits
  but appreciate a `<area>: short summary` header.
- Include tests. Every new module must ship with at least a smoke
  test; every bug fix must include a regression test.
- Update the docs in the same PR as the code.

## Design decisions

Substantive architectural decisions are documented under
[`docs/adr/`](docs/adr/). If a PR makes such a decision, include a
new ADR.

## Reporting bugs

Open an issue with:

- The version (`atlasmesh --version`).
- The OS / Python version.
- A minimal reproduction.
- What you expected vs what happened.

## Security

Please read [SECURITY.md](SECURITY.md) before filing a public issue
that mentions a vulnerability.
