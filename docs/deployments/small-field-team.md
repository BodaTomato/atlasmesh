# Deployment playbook: small field team

**Scenario.** A humanitarian team of 5–15 people operating from a
single camp, with intermittent internet and no reliable cellular
coverage. Examples: WASH response in a refugee camp, field
epidemiology team, post-cyclone damage assessment.

**Goal.** Reliable text messaging and delivery-class prioritised
forms between team members and the team lead, plus an offline map
and form archive on a laptop.

## Hardware

| Role              | Qty | Part                        |
| ----------------- | --- | --------------------------- |
| Personal node     | 10  | LILYGO T-Beam (region-matched) |
| Relay (rooftop)   |  1  | Heltec + solar kit          |
| Gateway (laptop)  |  1  | Pi 5 + RAK2287 (optional)   |
| Spare antennas    |  2  | Half-wave whips             |
| Spare batteries   |  5  | 18650 protected             |

Budget: **≈ US$700** for the hardware above.

## Install steps

1. **Flash and provision identities.** For each personal node, run
   `atlasmesh identity new --out <path>` on the laptop, transfer
   the identity file to the node during flashing.
2. **Label nodes** with the last six characters of the node id and
   the wearer's name.
3. **Mount the relay** on the highest practical point of the camp.
   Power it from a vehicle or solar.
4. **Configure the gateway** with the deployment YAML below.
5. **Verify** with `atlasmesh sim run examples/field-team.yaml` on
   the laptop before leaving base; this is a dress rehearsal.

## Sample configuration

```yaml
# /opt/atlasmesh/config/field-team.yaml
role: gateway
policy:
  max_relay_ttl: 8
  allowed_classes: [BEST_EFFORT, RELIABLE, EMERGENCY]
  rate_limit_per_minute: 60
archive:
  path: /var/lib/atlasmesh/archive.db
  prune_interval_s: 3600
api:
  host: 127.0.0.1
  port: 8765
```

## Day-one checklist

- [ ] Every team member has a node and knows how to power it on/off.
- [ ] Every team member has tested sending a message to the lead.
- [ ] The lead can see every team member's node id in the gateway's
      `/nodes` endpoint.
- [ ] A spare radio and battery are in the team lead's kit.
- [ ] Identity keystore files are backed up to two encrypted USBs.

## Incident response (radio lost)

1. Remove the lost node's id from the allowed list on the gateway.
2. Issue a new identity to the person who lost the old one.
3. Announce the revocation on the team channel.

## Decommissioning

At the end of the deployment, archive the gateway's SQLite database
with the project's evaluation files. Wipe identity keystores from
personal nodes before returning them to the shelf.
