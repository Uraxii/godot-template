---
name: new-from-template
description: Make a new component, entity, system, observer, gameplay check, lint check or multiplayer scenario from a project template. Use before you write a new file of one of these shapes.
---

# New from template

```sh
python3 scripts/new-from-template.py <kind> <destination> [--set KEY=VALUE ...]
```

Run it from the repo root. The destination is a path in this repo or a `res://` path. The file name sets the class name: `c_health.gd` gives `C_Health`, and `e_crate.gd` gives `Crate`.

| Kind | Destination | Values to set |
| --- | --- | --- |
| `component` | `src/**/c_<name>.gd` | |
| `entity` | `src/**/e_<name>.gd` | |
| `system` | `src/**/s_<name>.gd` | `COMPONENT` |
| `observer` | `src/**/o_<name>.gd` | `COMPONENT` |
| `gameplay_check` | `src/tests/**/test_<name>.gd` | `STATEMENT`, `COMPONENT` |
| `lint_check` | `src/tests/**/test_<name>.gd` | `STATEMENT`, `DIR`, `FORBIDDEN` |
| `multiplayer_scenario` | `src/headless_checks/multiplayer/<name>_scenario.py` | `STATEMENT`, `SCENE`, `HOST_READY`, `CLIENT_PASSED` |

`COMPONENT` is an existing class name, so make the component first. For the checks and scenarios, read the `write-test` skill. For the ECS shapes, read the `gecs` skill.

The script writes nothing when a value is missing or a file exists. Read the error and fix the command.

After the copy:

1. Fill in the code. The `component` template starts with one synced `value` field.
2. Run `mise run check`. It imports the new script, which makes its `.gd.uid` file. Commit both files.

## Add a template

Add `templates/<kind>.<ext>.tmpl` with `__KEY__` placeholders, add its file name rule to `RULES` in `scripts/new-from-template.py`, and add a case to `scripts/test-new-from-template.py`. `__CLASS_NAME__` and `__NAME__` come from the file name. When you add a field to a shape that has a template, update the template too.
