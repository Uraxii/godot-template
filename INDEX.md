# Index

- `.github/`: issue forms, the PR template, and CI workflows (MegaLinter, gdtoolkit, GUT tests, PR title check).
- `mise.toml`: tool pins and the aggregate `mise run check` task.
- `scripts/`: project naming and tool setup, GDScript lint, headless checks, and setup tests.
- `src/`: the starter Godot project.
- `src/addons/gecs/`, `src/addons/gut/`: vendored [GECS v9.3.4](https://github.com/csprance/gecs/tree/v9.3.4) and [GUT v9.7.1](https://github.com/bitwes/Gut/tree/v9.7.1), excluded from lint. First-party add-ons under `src/addons/` remain in lint scope, including `gecs_net` and `gecs_abilities` when added.
- `src/tests/`: GUT checks. Add-on tests go in `gecs_net/` or `gecs_abilities/` under this directory.
- `src/headless_checks/multiplayer/`: fixtures and scenarios for checks that run multiple Godot processes.
- `CLAUDE.md`: how work is planned, tracked, and shipped here.
