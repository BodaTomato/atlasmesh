# Security policy

## Supported versions

AtlasMesh is pre-1.0 and fast-moving. Only the latest minor release
receives security fixes.

| Version | Supported |
| ------- | --------- |
| 0.1.x   | ✅        |
| < 0.1   | ❌        |

## Reporting a vulnerability

Please report security vulnerabilities **privately**. Do not open
a public GitHub issue.

- **Email**: `security@atlasmesh.org` (forwarded to the maintainer
  team).
- **PGP**: key fingerprint published in the repository root once
  v0.2.0 ships; use plain email for now with "ATLASMESH SECURITY"
  in the subject line.
- Expect an acknowledgement within **72 hours** and a triage
  summary within **7 days**.

Please include:

- A description of the issue and its impact.
- Steps to reproduce (logs, scenarios, scripts).
- The version (`atlasmesh --version`) and environment.
- Any mitigations you're already using.

## Disclosure timeline

We aim to fix a verified vulnerability within **30 days** of triage
and to credit the reporter at their option. We will coordinate
timing of any public disclosure with you.

## Scope

In scope:

- Flaws in the protocol or frame format.
- Cryptographic weaknesses in the reference implementation.
- Archive / DTN sync integrity issues.
- CLI / API bugs that let a local attacker escalate.
- Documentation that would lead an operator into an insecure
  default.

Out of scope (please report elsewhere if applicable):

- Vulnerabilities in third-party dependencies (report upstream).
- Denial-of-service via overwhelming an under-provisioned bearer
  (operate within the documented limits).
- Attacks that require root on the device running the agent.
