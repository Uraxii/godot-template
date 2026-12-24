# `<repo>`

A Godot 4.8 game in GDScript, built on GECS v9.3.4.

## First command

```sh
mise run check
```

It lints, imports the project, runs the GUT and multiplayer checks, and tests the templates. Run it before you change code and before you push.

## Where code lives

- `src/` is the Godot project. Game code goes under `src/`, outside `src/addons/`.
- Tests go in `src/tests/`. Multiplayer scenarios go in `src/headless_checks/multiplayer/`.
- `src/addons/gecs/` and `src/addons/gut/` are vendored. Ask the user before you change or bypass them.

## Skills

The skills are in `.claude/skills/<name>/SKILL.md`. Open the skill before the task.

| Task | Skill |
| --- | --- |
| Write or change an entity, component, system, observer, entity scene, or networked feature | `gecs` |
| Make a new file of a shape in `templates/` | `new-from-template` |
| Add or change a test | `write-test` |
| Make screenshots or video for a PR | `verify` |
| Any GitHub write: issue, branch, PR, board | `ship-task` |

## How work ships
- Work is tracked as GitHub issues, on the GitHub project board set in `.github/ship-task.toml` when there is one.
- Related items share a `feature/<category>` branch cut from `develop`; each item is its own `<category>/<item>` branch and PR into that category branch, and the category reaches `develop` as one PR.
- Every change has a user story with testable acceptance criteria, and a gameplay change has an in-engine playtest scene for it.
- The PR body explains the feature and proves it works with screenshots, videos, tables, graphs. A playtest reviewer must be able to complete the story before approving.
- Answer each review comment on its thread: fixed, and where, or dismissed, and why.
- Use conventional commits.

## Planning and finishing features
- A feature is an epic issue made from the Feature epic form, and every piece of work on it is a sub-issue of that epic.
- Before any real work, answer the epic's riskiest question with a Prototype issue: one question, a time box, and a written build, change, or drop decision.
- Prototype code is thrown away, never merged into the feature.
- Record the prototype decision in the epic's Prototype result field before opening task issues.
- Split the epic into one sub-issue per discipline (mechanics, UI, art, audio), each made from its form and marked blocked by the prototype.
- UI tasks link to mockups from a UI mockup prototype that ended in build it.
- Every sub-issue's Done when items are things a playtester can see or run in the game.
- The epic is one `feature/<category>`; each sub-issue is one `<category>/<item>` PR that closes it and links the playtest scene proving its Done when items.
- When every task is merged, a QA test pass sub-issue checks the epic's Done when items on each platform, and every failure is filed as a linked bug.
- The epic closes when its QA pass is done, and its category branch then reaches `develop`.
- Move the epic on that GitHub project board as it goes: Todo, Prototype, In Progress, Done.

@./INDEX.md
