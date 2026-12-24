---
name: gecs
description: Rules for GECS v9.3.4 on Godot 4.8. Use before you write or change an entity, component, system, observer, entity scene, or any networked feature (spawning, sync tiers, authority, receive handlers, a client's intent to the host).
---

# GECS

Look things up in this order.

1. The templates in `templates/`. Copy them with the `new-from-template` skill.
2. This skill and its reference files.
3. The vendored docs and source in `src/addons/gecs/`, when neither gives a clear answer. For a networked entity, `docs/network/` wins over the core docs.

## Core rules

- A component holds data. A system holds logic. An entity script holds glue.
- Inside a system or observer, change structure through `cmd`.
- A second instance of a feature needs new data, not new code: put designer numbers in exported fields.
- Ask the user before you replace or bypass GECS or change `src/addons/gecs/`.

## Networking rules

- Use GECS networking as `src/addons/gecs/docs/network/` shows it. If it does not cover a need, ask before you build around it.
- A synced entity has all its synced components from spawn. Show a change of state as a field value, a relationship, or an entity, because peers that are already connected do not receive a component that you add or remove later.
- Only plain values cross the network. Refer to a thing by its entity id or a catalogue id.
- Each networked entity type has its own entity scene, so a peer can build it from the scene path.

## References

- `references/components.md`: you write or change a component.
- `references/entities.md`: you add an entity kind or an entity scene.
- `references/systems-and-observers.md`: you write a system or observer, or change a query or a system group.
- `references/networking.md`: the work spawns, syncs or checks authority, or sends anything between peers.
