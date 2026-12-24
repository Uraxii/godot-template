# GECS Abilities

This add-on depends only on Godot and GECS. Install both add-ons in a game.

`Spells.install(world, ports, settings, seed)` binds a GECS world, host ports and
explicit settings. It returns null for an invalid binding. The host supplies its
fixed tick rate, current authority tick and simulation seed. Runtime keyed
draws must use that seed and stable scope IDs, not the host's mutable RNG.
Use `SpellDef` and `SpellNode` for authored data and custom effects. A definition
without a target provider has no target. A provider can instead select self,
validate a point, direction or entity, or subclass the provider to resolve a
custom target. The runner treats a null resolution as a refusal.

A resolved target must pass every check when the cast is accepted, when its
windup ends and before each pulse. An entity target must be live. A spell adds
conditions with `SpellTargetCheck` resources in `SpellDef.target_checks`, and a
host adds game-wide ones with `SpellPorts.target_valid`. A check that fails after
acceptance reports an invalid target and cancels the cast. Paid costs and spent
stock are not refunded.

## Drive casts

1. Install on a ready GECS world. If bound before `World.ready`, call
   `binding.register_cast_group()` after it is ready.
2. Compile your definitions with `AbilityCatalog`. Grant a compiled program
   with `binding.casts.grant(holder_id, slot_id, program)`. Use stable positive
   holder and actor IDs, and do not edit a program after granting it. When a
   holder leaves the game, call `binding.casts.revoke(holder_id)` between ticks.
   It cancels the holder's casts and drops its slots.
3. On the authority, validate ownership before calling `binding.casts.submit(request)`.
   Use strictly increasing request IDs per slot and set each request's dispatch
   tick. The runner drops an ID that is not above the last one from the same
   actor on that slot, so actors that share a slot do not hide each other's
   requests. Update the clock returned by `SpellPorts.tick()` and run
   `world.process(1.0 / settings.tick_rate, "spells_pre_motion")` once per fixed
   tick before movement. Do not skip authority ticks.
4. Read `outcomes()` after the group for that tick's results. Read `phase()` and
   `readiness()` for snapshots. Pass the current phase's instance ID to
   `stop()` to release or cancel at the next tick. A repeated toggle request
   closes the toggle without another debit.

Targets resolve before costs. The host commits the complete cost plan or
changes nothing. Stock and recovery use separate deadlines. Each channel
pulse must pay before its effects run; a failed pulse cancels the cast.
Custom nodes can issue commands and draw keyed random values through their
execution context. The key includes the authority tick so pulses can draw
different values without consuming a shared random stream.

An aura with positive duration expires on its own tick. An aura with zero
duration belongs to the active cast and clears when that cast ends. The
runner exposes these as independent active-effect records.

This slice runs instant, cast-time, channel and toggle spells with custom
nodes and sequences. Other activation and graph kinds are not executable in
this runner yet. Network delivery, game HUD and audio, effect interception,
and host pool leases are not part of this slice.

## Host contracts

- **Queries and work.** Set `SpellPorts.physics` only when content needs it.
  Declare supported operation, shape, hit mode and motion together. Match both
  category and mask at each endpoint. IDs must be stable even for world
  geometry. Normalize swept fractions to the whole tick. Discrete overlaps
  and step contacts have no swept fraction. A snapshot cannot prove a
  crossing between samples. An unsupported query is not a miss.
  Sort swept hits by fraction then stable collider ID and overlaps by
  collider ID. Order step contacts by canonical collider pair and kind.
  An optional batch transport preserves input order. The host steps its own
  backend and exposes post-step results; do not resolve spells in callbacks.
  Configure live, birth, query and segment limits for your profile. Reserve
  worst-case work for existing rows and check new requests in stable order.
  Refuse excess new work; never drop existing collision or damage. No default
  live count is certified across hosts.
- **Readiness.** Publish a read-only, owner-scoped snapshot per holder and slot.
  The authority reports overall readiness, independent lock deadlines, stock
  and recharge. No cooldown does not imply Ready. Use durable effect records to
  restore active effects on attach and remove them on teardown. A local estimate
  cannot stand in for a typed authority result.
- **Required outcomes.** Retain required per-holder request outcomes in a
  bounded reliable path with declared capacity and retention. Keep live phase
  state independent of optional one-shots. Within a holder and slot, correlate
  each outcome by its actor ID and request ID. Use per-holder serials to
  deduplicate. Observe authority ticks for expiry. On first attach
  seed the cursor without replaying history; if required delivery exceeds the
  bound, resync explicitly, not by silently overwriting pending outcomes.
  `SpellOutcome` encodes plain values; the optional cue ring is not its transport.
- **Views and audio.** The host supplies a list of opaque view IDs and cue
  bindings. There is no seat count limit. Private playback and ducking require
  both confirmed isolated output and a mix owned by that view. Unknown, missing,
  and shared routes do not touch public audio or gain. Scope a private mix lease
  to its route and effect and release it on close, death, view loss or exit.
  Clean up private visuals independently of audio.
  `CueKit` is the authored presentation resource for a cue key. It declares its
  audience, scenes, socket and fallback, transform offset, timing, priority, and
  reconstruction audio policy. It does not start effects or lease a mix.
- **External actions.** Leave arbitration unset if unused. Otherwise expose
  stable actor/action IDs, phases, keyed deadlines and activation sequences.
  Deliver explicit cancel edges in stable order once, before motion. The action
  owner consumes the edge, rejects stale identities and reports the result.
  The spell runner still owns spell phases, costs and readiness.
- **Presentation corrections.** Default online dense content to reconstructible
  seed-only patterns. An opt-in correction describes absolute state at an
  authority tick for a stable emitter ID and epoch. A later correction for the
  same epoch supersedes an earlier sample. Do not send per-row entities.
  A host must measure accuracy and traffic before enabling corrections and
  set a byte cap; zero disables them.
