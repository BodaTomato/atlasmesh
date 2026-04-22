# Examples

Sample scenario files you can feed to `atlasmesh sim run <file>`:

- [`line.yaml`](line.yaml) — four nodes in a line, classic relay test.
- [`diamond.yaml`](diamond.yaml) — diamond topology with two paths.
- [`field-team.yaml`](field-team.yaml) — a simulated 8-person field team
  with a gateway and solar relay.
- [`disaster-base-camp.yaml`](disaster-base-camp.yaml) — a larger
  topology mirroring the disaster-response playbook.
- [`sneakernet.yaml`](sneakernet.yaml) — two islands connected only by a
  sneakernet bearer; tests DTN behaviour.

Try them:

```bash
atlasmesh sim run examples/line.yaml --seconds 5
atlasmesh sim topology examples/field-team.yaml
```
