---
name: ship-task
description: File an issue, cut a branch, open a PR, close an issue or move a project board item. Use before any GitHub write.
---

# Ship a task

## Target

Read `owner`, `repo` and `project_number` from `.github/ship-task.toml`. When `owner` or `repo` is empty, get the values from `gh repo view --json owner,name`, show them to the user, and fill in the file after they agree. An empty `project_number` means no board: skip the board steps.

Pass `--repo <owner>/<repo>` to each `gh issue` and `gh pr` command. `--parent`, `--add-blocked-by` and `--attach` need a recent `gh`; check `gh issue create --help`.

## Issues

The forms in `.github/ISSUE_TEMPLATE/` are YAML issue forms, and blank issues are off. `gh issue create --template` does not read them, so write the body that the form makes.

1. Open the form. Its `title:` is the title prefix, such as `[Mechanics] `. Its `labels:` are the labels.
2. Write one `### <label>` heading for each field, in the form's order, with the value under it. An empty optional field gets `_No response_`. Fill every required field.
3. Create the issue. A task is a sub-issue of its epic; the form's "Parent epic" field is only text.

   ```sh
   gh issue create --repo <owner>/<repo> --title "[Mechanics] <story>" --label mechanics --body-file <body.md> --parent <epic>
   ```

4. Mark each discipline task as blocked by the prototype: `gh issue edit <task> --repo <owner>/<repo> --add-blocked-by <prototype>`.

## Branches

```sh
git fetch origin
git switch -c feature/<category> origin/develop      # the first item of a category
git push -u origin feature/<category>
git switch -c <category>/<item> origin/feature/<category> --no-track
```

Each item is a PR from `<category>/<item>` into `feature/<category>`. The category reaches `develop` as one PR.

## Pull requests

1. Run `mise run check`. Push only when it passes.
2. Write the body from `.github/pull_request_template.md`. Delete each section that does not apply.
3. In Proof, write `![<what the shot shows>](<path>)` for each file from the `verify` skill.
4. Use a conventional-commit title, and put `Closes #<issue>` in the body.

   ```sh
   gh pr create --repo <owner>/<repo> --base feature/<category> --title "feat(<scope>): <subject>" --body-file <body.md>
   gh pr edit <pr> --repo <owner>/<repo> --attach <path>
   ```

5. Answer each review comment on its thread: fixed, and where, or dismissed, and why.

## Close after the merge

GitHub closes `Closes #<issue>` only when a PR merges into the default branch. A merge into `feature/<category>` closes nothing, so run:

```sh
gh issue close <issue> --repo <owner>/<repo> --comment "Done in #<pr>, merged into <base>."
```

## Board

Board statuses are Todo, Prototype, In Progress and Done.

```sh
gh project item-add <project_number> --owner <owner> --url <issue-url> --format json   # item id
gh project view <project_number> --owner <owner> --format json                         # project id
gh project field-list <project_number> --owner <owner> --format json                   # Status field and option ids
gh project item-edit --id <item-id> --project-id <project-id> --field-id <status-field-id> --single-select-option-id <option-id>
```

`item-add` returns the existing item when the issue is already on the board. The `gh` token needs the `project` scope.
