# Entities

Source paths are relative to `src/addons/gecs/`.

## Naming

An entity class is the plain name of the thing, such as `Crate`, in `e_crate.gd`. It has no `E_` prefix. A name that is already an engine class, such as `Node`, does not compile.

## Entity scenes

- Each entity kind has `e_name.tscn` beside `e_name.gd`. The scene root has that script.
- The template makes only the script. Make the scene in the editor: a root node named for the class, with the script on it.
- Static level geometry and markers, such as spawn points, are plain nodes, not entities.

## Default components

- A networked entity returns all its components from `define_components()` and keeps its inspector component list empty (`docs/network/components.md`). The entity template has this shape.
- A local entity drops `CN_NetworkIdentity` and `CN_NetSync`. It may use the inspector list (`docs/CORE_CONCEPTS.md`).
- When a component holds an Array, Dictionary or sub-Resource, use `define_components()`. GECS copies inspector components by assignment, so those values stay shared between instances (`ecs/entity.gd`, `_initialize`).
- `define_components()` returns fresh `.new()` instances on each call.

## Composition

An entity class extends `Entity` directly. A kind is a set of components. Share behavior through components and child nodes. Source: `docs/BEST_PRACTICES.md`.

## Glue

An entity script holds `@onready` child handles and `on_ready()` setup. Gameplay logic goes in systems.

## Adding entities

- A local entity is placed by `world.add_entity()` alone, with no `add_child` first (`docs/GETTING_STARTED.md`).
- A networked spawn does `add_child` first (`docs/network/best-practices.md`).
- Set per-spawn values after `add_entity()`, or pass override components: `add_entity(entity, [...])`. `define_components()` overwrites values set before.
