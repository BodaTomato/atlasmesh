# Deployment playbook: community resilience

**Scenario.** A town or neighbourhood wants to stand up a resilient
communications network that continues to work during storms, grid
failures, or connectivity outages. Examples: Caribbean hurricane
communities, Cascadia earthquake preparedness, post-shutdown civic
networks.

**Goal.** A volunteer-operated mesh with one gateway per
neighbourhood, solar relays on tall buildings, and periodic
sneakernet sync between gateways via bicycle couriers or regular
meetings.

## Hardware (per neighbourhood, ~50 households)

| Role              | Qty | Notes                       |
| ----------------- | --- | --------------------------- |
| Personal node     |  15 | One per volunteer           |
| Solar relay       |   3 | Placed on tall buildings    |
| Gateway           |   1 | Pi 5 + RAK2287              |
| Sneakernet USB    |   2 | 64 GB encrypted sticks      |

Budget: **≈ US$1 500** per neighbourhood at 2026 prices.

## Governance

A community-resilience deployment is **ultimately a social project**.
Document up front:

- Who holds the gateway keys and can reboot it?
- Who can add/remove identities?
- What messages are *not* for this channel (commercial, harassment)?
- What happens when the coordinator goes on holiday?

AtlasMesh will not solve these for you. Write them down.

## Sneakernet sync

At weekly meetings, plug a USB stick into each gateway in turn.
The agent will detect the stick, sync the archive, and unmount.
Details in `docs/specs/archive.md`.

## Failure modes

- **Lost identity**: a new identity replaces the old; publish the
  rotation at the next meeting.
- **Gateway down**: relays continue to forward to other neighbour
  gateways. Store-and-forward handles the gap.
- **Relay stolen**: revoke its id; deploy a replacement with a fresh
  keypair.

## Scale

AtlasMesh is not intended to scale to thousands of nodes on a single
flooded-routing mesh. For town-scale coverage, deploy several
gateway-anchored subnets and rely on sneakernet between them.
