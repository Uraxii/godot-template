# Components

Source paths are relative to `src/addons/gecs/`.

## Naming

A component is `C_Name` in `c_name.gd` and extends `Component`. Only the GECS network module uses `CN_`. Source: `docs/CORE_CONCEPTS.md`.

## Data only

A component holds data and may operate on its own fields, such as a pure getter `is_alive()`. It keeps no `static var` and does not reach outside itself: no `ECS`, world, main loop, `parent` entity or other node. Logic goes in a system. Source: `docs/BEST_PRACTICES.md`.

## Init defaults

Every `_init` argument has a default value. GECS builds components with no arguments. Source: `docs/GETTING_STARTED.md`.

## Field types

- A component holds no Node. A child handle is `@onready` glue on the entity script.
- On a networked entity, export only plain values: numbers, vectors, strings, enums and packed or typed arrays of them. GECS serializes every exported field (`ecs/component.gd`, `serialize`).
- On a local entity, a component may hold a Resource, such as an `AudioStream`.

## Sync tiers

On a networked entity, put each exported field under `@export_group(CN_NetSync.<TIER>)`. A field with no group syncs at HIGH. Source: `network/components/cn_net_sync.gd`, `docs/network/components.md`.

| Tier | Rate | Use for |
| --- | --- | --- |
| `REALTIME` | every frame | critical motion, rarely |
| `HIGH` | 20 Hz | velocity, input, animation |
| `MEDIUM` | 10 Hz | state such as health |
| `LOW` | 2 Hz | slow stats, inventory |
| `SPAWN_ONLY` | at spawn | a value set once, such as a designer number |
| `LOCAL` | never updated | state that only its own peer reads |

`LOCAL` fields still go out at spawn and in each reconciliation, so they also hold plain values.

## Watched writes

`on_changed()` and `.changed([...])` see only writes through a setter that emits `property_changed`, or writes followed by `entity.mark_changed(component)`. The component template has the setter. Source: `docs/OBSERVERS.md`.

## Toggled state

State that changes often is a bool or enum field, not a tag component that you add and remove. Source: `docs/PERFORMANCE_OPTIMIZATION.md`.
