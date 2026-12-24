# Networking

Source paths are relative to `src/addons/gecs/`. The rules in `SKILL.md` apply. This file adds the detail.

## Session

`NetworkSession` hosts or joins and attaches one `NetworkSync` to `ECS.world` (`network/network_session.gd`). Your code still calls `world.process()`. `src/headless_checks/multiplayer/enet_smoke.gd` is a working example.

A client calls `world.set_entity_range(base)` in the function that calls `session.join()`, so ids made on the client do not collide with host ids (`docs/MIGRATION_V9.md`).

## Identity and sync

- Every networked entity has `CN_NetworkIdentity`.
- An entity with synced component fields, including `SPAWN_ONLY`, also has `CN_NetSync` (`docs/network/components.md`).
- Use `CN_NativeSync` for transforms and `CN_NetSync` tiers for component data.

## Spawning

Instantiate a networked entity from its scene file. Peers rebuild it from `scene_file_path`; an entity with no scene arrives as a bare `Entity.new()` (`network/spawn_manager.gd`). The host removes a peer's entities when that peer disconnects.

## Components from spawn

GECS syncs field values and relationships live. An added component reaches only late joiners and reconciliation, and a removal is never sent. Build every component in `define_components()` and change a field.

## Authority

- The markers belong to GECS. Query `CN_LocalAuthority` and `CN_ServerAuthority`; do not add or remove them (`docs/network/authority.md`).
- A system that must run only for the owner filters on `CN_LocalAuthority`, or runs in a host-only group. Markers exist only in a network session, so that filter matches nothing offline.
- Find remote entities with `with_none([CN_LocalAuthority])`. GECS never assigns `CN_RemoteEntity`.
- Do not use `CN_NetworkIdentity.is_server_owned()` for authority checks.

## Client intent

Spawn entities and let `NetworkSync` replicate them, instead of custom `@rpc` calls (`docs/network/best-practices.md`). A client sends intent as fields of a synced component on an entity that the client owns; the host reads it and decides. Ask the user before you add an RPC.

## Receive handlers

Change received values only in a handler from `register_receive_handler`, registered in a system's `_ready()` with a null guard. The framework calls `update_cache_silent()` itself (`docs/network/custom-sync-handlers.md`).
