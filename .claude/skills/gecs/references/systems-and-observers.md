# Systems and observers

Source paths are relative to `src/addons/gecs/`.

## Naming

A system is `S_Name` in `s_name.gd`. An observer is `O_Name` in `o_name.gd`.

## Shape

- A system overrides `query()` and `process(entities, components, delta)`, or `sub_systems()`.
- An observer overrides `query()` with `on_*` modifiers and `each(event, entity, payload)`, or `sub_observers()`. Add it with `world.add_observer()` or place it under the World's systems node.
- Each system has one job. One system owns each timer, cooldown or counter (`docs/network/best-practices.md`).

## Queries

- Declare queries in `query()` or `sub_systems()`, not in `process()` (`docs/PERFORMANCE_OPTIMIZATION.md`).
- Pass component classes, never instances (`docs/TROUBLESHOOTING.md`).
- Filter by component, not by Godot group (`docs/BEST_PRACTICES.md`).

## Structural changes

Inside a system or observer, add and remove components, entities and relationships through `cmd` (`docs/CORE_CONCEPTS.md`).

## Groups

- A system sits under a `SystemGroup` node, and its `group` matches that node's name (`docs/BEST_PRACTICES.md`).
- The script that owns the World calls `world.process(delta, "<group>")` for every group in a fixed order. A group that it does not process never runs.
- Host-only work sits in a group that only the host processes. Its Godot callbacks still need an `is_server()` guard (`docs/network/authority.md`).
