# Deployment playbook: disaster-response base camp

**Scenario.** A large NGO establishes a base camp in the aftermath of
a major event (earthquake, flood, armed conflict). Several dozen
responders, multiple sub-teams, a satellite uplink, intermittent
Starlink, and a need to prioritise emergency traffic.

**Goal.** A tiered network: gateway-class backbone with an optional
Starlink uplink, relay coverage over the camp footprint, personal
nodes for every responder, strict policy to keep bulk traffic off
the constrained uplink.

## Hardware

| Role              | Qty | Notes                            |
| ----------------- | --- | -------------------------------- |
| Personal node     |  40 | T-Beam or Heltec                 |
| Solar relay       |   6 | Mounted on camp corners          |
| Gateway           |   2 | Pi 5 + RAK2287; one primary, one standby |
| Starlink kit      |   1 | Optional                         |
| Satellite SMS     |   1 | Iridium Edge or similar          |
| Uninterruptible PSU|  1 | For the primary gateway          |

Budget: **≈ US$5 000–7 000**.

## Policy tuning

The critical difference from other playbooks: **policy is tight**.

```yaml
role: gateway
policy:
  max_relay_ttl: 12
  allowed_classes: [BEST_EFFORT, RELIABLE, EMERGENCY]
  rate_limit_per_minute: 30
  # explicit: no BULK over the satellite uplink
satellite_uplink:
  allowed_classes: [EMERGENCY]
```

Any BULK traffic is held in the archive and synced only when a
"fat" link is available (Starlink window, volunteer driving back to
the capital with a USB, etc.).

## Runbook

**T+0 to T+6h (deployment):**
1. Unpack the primary gateway. Power on, run `atlasmesh serve`.
2. Deploy two relays on opposite corners of the camp.
3. Hand out personal nodes as responders arrive.

**T+6h to T+72h (steady state):**
1. Every hour: check `/stats` for drop rate, forwarding load.
2. Every 6 hours: prune the archive, rotate the log.
3. Every 24 hours: dump the archive to an encrypted USB.

**Handover / withdrawal:**
1. Export identities for any local staff who will keep nodes.
2. Wipe identity keystores for returning hardware.
3. Archive the gateway's SQLite database with the response records.
