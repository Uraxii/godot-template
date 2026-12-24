# Index

- `.github/`: issue forms, the PR template, `ship-task.toml`, and CI workflows (MegaLinter, gdtoolkit, GUT tests, PR title check).
- `.claude/skills/`: agent skills for GECS, templates, tests, in-game proof and shipping.
- `templates/`: file templates for `scripts/new-from-template.py`.
- `mise.toml`: tool pins and the aggregate `mise run check` task.
- `scripts/`: project naming and tool setup, GDScript lint, headless checks, the template generator, and their tests.
- `src/`: the starter Godot project.
- `src/addons/gecs/`, `src/addons/gut/`: vendored [GECS v9.3.4](https://github.com/csprance/gecs/tree/v9.3.4) and [GUT v9.7.1](https://github.com/bitwes/Gut/tree/v9.7.1), excluded from lint. First-party add-ons under `src/addons/` remain in lint scope, including `gecs_net` and `gecs_abilities` when added.
- `src/examples/top_down/`: a networked 2D Blink arena that joins `gecs_net` and `gecs_abilities`. Its playtest scene is `src/levels/playtest/top_down_blink.tscn`.
- `src/tests/`: GUT checks. Add-on tests go in `gecs_net/` or `gecs_abilities/` under this directory.
- `src/headless_checks/multiplayer/`: fixtures and scenarios for checks that run multiple Godot processes.
- `AGENTS.md`: the agent entry point, with how work is planned, tracked, and shipped here. `CLAUDE.md` points to it.
