# Ability compiler

Pass `SpellDef` resources to `AbilityCatalog.compile_all`, or pass
`AbilitySettings.catalogue_paths` and a host resolver to `AbilityCatalog.load_paths`.
Both return diagnostics and either a complete catalogue or no programs. Supply the
physics port for the host profile and any supports equipped for each spell.

- Roots compile in cast, pulse, release, cancel order. Child order is the authored
  array order. Each site gets a 1-based ID in that traversal, even if two sites
  reuse the same resource. No phase root means no effect for that phase.
  Flight contact and expiry hooks compile after inline children, in that order.
- Plain custom `SpellNode` resources compile as trusted effect leaves. Use
  `AbilityGraphNode` for graph edges and declare flight work there so the
  compiler can check it. A compiler cannot infer bounds from arbitrary scripts.
- Supports apply by ascending priority, then ID. Select a flight node kind
  and optional tag. `SET_COUNT` sets launch count, and `ADD_FORK` adds
  declared fork children and increases the generation bound when needed.
  A required support with zero matches fails compilation.
- Every expanded node counts against `AbilitySettings.max_graph_sites`, so a
  node shared by several branches counts once for each use. Expansion stops with
  an error at the limit.
- Inline graph cycles are invalid. A `CAST_SPELL` edge can point back to an
  existing spell when all trigger caps are positive. Those edges are marked for
  next-tick dispatch. The compiled program exposes the host's depth, per-event
  and per-root caps for the runner; it does not enqueue or dispatch casts.
- Flight records select packed storage unless an explicit requirement needs a
  full entity. A packed-only declaration rejects that fallback. Report each
  declared reason in stable order. Declare each required query combination and
  its worst-case native calls per segment; missing port capabilities are errors.
- The compiler conservatively reserves all waves, repeats, and bounded fork
  descendants from one definition as overlapping. The reservation is an upper
  bound, not a throughput estimate. It does not assume future deaths or misses.
  Flight hooks count against the bound. A contact hook needs a positive maximum
  contact count per flight; expiry runs at most once per flight.
  Runtime still has to reserve ongoing work across casts and refuse excess births.

A game that wants a content check can load an `AbilitySettings` resource and
pass its configured paths to `AbilityCatalog.load_paths` from its own test. A
host with physics-enabled content should also compile with its declared physics
profile.
