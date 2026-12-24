---
name: write-test
description: Add or change a test. A GUT gameplay check or lint check, or a two-process multiplayer scenario. Use before you add or change a test.
---

# Write a test

Copy a template with the `new-from-template` skill.

| The test | Template | It lives in | It runs with |
| --- | --- | --- | --- |
| plays one behavior in one process | `gameplay_check` | `src/tests/` | `mise run test` (GUT) |
| reads scripts and enforces a rule | `lint_check` | `src/tests/` | `mise run test` (GUT) |
| needs a host and a client | `multiplayer_scenario` | `src/headless_checks/multiplayer/` | `mise run test-multiplayer` |

GUT finds `test_*.gd` under `src/tests/`. The runner finds `*_scenario.py`. A new test is a new file, with no registration.

## GUT checks

- Line 1 is a `##` statement of what the test proves, in words a playtester or reviewer uses.
- Each assert states one observable result.
- The gameplay template asserts only that a component stays on an entity. Replace that with the story's result.
- The lint template fails when `DIR` holds no script, so a rule that checks nothing does not pass.
- Free what you add: `add_child_autofree()`, and set `ECS.world = null` after each test.

## Multiplayer scenarios

A scenario is data that names a fixture scene and two output lines. The runner starts the scene twice with `-- host <port>` and `-- client <port>`.

- The host prints `HOST_READY` and stays running.
- The client prints `CLIENT_PASSED` and quits with code 0, only after it sees the expected state.
- Put the fixture scene and script beside the scenario. Start from `enet_smoke.gd` and `enet_smoke.tscn`.
- Assert that the peers reach the same state. Wait on the state, not on a tick or millisecond count; the runner's time limit only stops a hung test.

A check that needs more peers, such as a late joiner, sets `ROLES`, `START_MARKERS`, `REPORT_PREFIX` and `RESULTS` instead. See `top_down_blink_scenario.py`.

Run one scenario: `mise exec -- python3 scripts/test-enet-loopback.py <path>`.

## Done

The new test fails without the change and passes with it, and `mise run check` passes.
