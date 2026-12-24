# `<repo>`

A GitHub template for Godot 4 games written in GDScript. It gives a new repo:

- A starter project in `src/` with [GECS](https://github.com/csprance/gecs) and [GUT](https://github.com/bitwes/Gut), and tool versions pinned in `mise.toml`.
- Issue forms for epics, prototypes, mechanics, UI, art, audio, QA, and bugs.
- A pull request template.
- CI on every PR and on pushes to `main` and `develop`: MegaLinter, gdlint and gdformat, GUT tests, and a conventional-commit PR title check.
- An `AGENTS.md` that describes the planning and shipping workflow the forms serve, with `CLAUDE.md` pointing to it.
- Agent skills in `.claude/skills/`, and file templates in `templates/` with a generator.

## Use it

1. Click **Use this template** on GitHub, then clone your new repo.
2. Install [mise](https://mise.jdx.dev/), then trust the checked-in tool config and name the starter project:

   ```sh
   mise trust
   scripts/setup-project.sh "My Game"
   ```

   Setup installs the pinned tools and names the project on its first run. Commit the naming changes. Teammates can run `mise install` without changing the game. Use `scripts/setup-project.sh --rename "New Name"` to change only the Godot project name later.

3. Create the labels the forms apply:

   ```sh
   gh label create epic --force
   gh label create prototype --force
   gh label create mechanics --force
   gh label create ui --force
   gh label create art --force
   gh label create audio --force
   gh label create qa --force
   gh label create bug --force
   ```

4. Create `develop` and make it GitHub's default branch:

   ```sh
   git push origin main:develop
   gh repo edit --default-branch develop
   ```

5. Set `owner` and `repo` in `.github/ship-task.toml`, and `project_number` if you use a GitHub project board.

## Checks

```sh
mise run check
```

This runs gdformat and gdlint on first-party GDScript, imports the project, runs GUT tests, runs each multiplayer scenario across two local ENet processes, and tests the file templates. Run `mise run lint` or `mise run test` for a smaller check. GUT discovers `test_*.gd` under `src/tests/`; use `src/tests/test_gecs_smoke.gd` as an example.
