"""Makes a new file from templates/<kind>.<ext>.tmpl.

Usage: python3 scripts/new-from-template.py <kind> <destination> [--set KEY=VALUE ...]

The script writes nothing unless every placeholder gets a value, and it never
replaces a file.
"""

import argparse
import json
import re
from pathlib import Path

from text_sanitizer import safe_print, sanitize

REPO = Path(__file__).resolve().parent.parent
TEMPLATES = REPO / "templates"
SOURCE = REPO / "src"
PLACEHOLDER = re.compile(r"__([A-Z][A-Z0-9_]*?)__")
STEM = r"[a-z0-9]+(_[a-z0-9]+)*"
CHECK_RULE = ("tests", "test_", ".gd")

# kind: (folder under src/, file name prefix, file name suffix)
RULES = {
    "component": ("", "c_", ".gd"),
    "entity": ("", "e_", ".gd"),
    "system": ("", "s_", ".gd"),
    "observer": ("", "o_", ".gd"),
    "gameplay_check": CHECK_RULE,
    "lint_check": CHECK_RULE,
    "multiplayer_scenario": ("headless_checks/multiplayer", "", "_scenario.py"),
}


class TemplateError(Exception):
    pass


def templates() -> dict[str, Path]:
    return {path.name.split(".")[0]: path for path in TEMPLATES.glob("*.tmpl")}


def destination(kind: str, raw: str) -> Path:
    folder, prefix, suffix = RULES[kind]
    if raw.startswith("res://"):
        path = SOURCE / raw.removeprefix("res://")
    else:
        path = Path.cwd() / raw
    path = path.resolve()
    root = SOURCE / folder
    if not path.is_relative_to(root):
        raise TemplateError(f"a {kind} goes under {root.relative_to(REPO)}/")
    name = path.name
    if not (name.startswith(prefix) and name.endswith(suffix)):
        raise TemplateError(f"a {kind} file name is {prefix}<name>{suffix}, not {name}")
    if not re.fullmatch(STEM, name.removeprefix(prefix).removesuffix(suffix)):
        raise TemplateError(f"use snake_case for <name> in {name}")
    return path


def class_name(path: Path) -> str:
    stem = path.stem
    role = ""
    if stem.startswith("e_"):
        stem = stem[2:]
    elif len(stem) > 2 and stem[1] == "_":
        role, stem = stem[0].upper() + "_", stem[2:]
    return role + "".join(word[:1].upper() + word[1:] for word in stem.split("_"))


def declared_classes() -> set[str]:
    pattern = re.compile(r"^class_name\s+(\w+)", re.MULTILINE)
    return {
        name
        for script in SOURCE.rglob("*.gd")
        for name in pattern.findall(script.read_text(encoding="utf-8"))
    }


def check_value(key: str, value: str) -> str:
    if not value or any(char in value for char in '"\\\r\n'):
        raise TemplateError(f"{key} needs one line with no quotes or backslashes")
    if sanitize(value) != value:
        raise TemplateError(f"{key} has a control or invalid character")
    if key == "STATEMENT" and len(value) > 90:
        raise TemplateError("STATEMENT is longer than 90 characters")
    if key == "COMPONENT" and value not in declared_classes():
        raise TemplateError(f"no script in src/ declares class_name {value}")
    if key in ("DIR", "SCENE"):
        if not value.startswith("res://"):
            raise TemplateError(f"{key} is a res:// path")
        target = SOURCE / value.removeprefix("res://")
        if not (target.is_dir() if key == "DIR" else target.is_file()):
            raise TemplateError(f"{key} does not exist: {value}")
    return value


def render(kind: str, path: Path, values: dict[str, str]) -> str:
    text = templates()[kind].read_text(encoding="utf-8")
    wanted = set(PLACEHOLDER.findall(text))
    derived = {
        "CLASS_NAME": class_name(path),
        "NAME": path.stem.removeprefix("test_"),
    }
    extra = set(values) - (wanted - set(derived))
    if extra:
        raise TemplateError(f"the {kind} template takes no {', '.join(sorted(extra))}")
    missing = wanted - set(derived) - set(values)
    if missing:
        flags = " ".join(f"--set {key}=..." for key in sorted(missing))
        raise TemplateError(f"the {kind} template also needs {flags}")
    if "CLASS_NAME" in wanted and derived["CLASS_NAME"] in declared_classes():
        raise TemplateError(f"class_name {derived['CLASS_NAME']} already exists")
    for key, value in values.items():
        derived[key] = check_value(key, value)
        if path.suffix == ".py" and key != "STATEMENT":
            derived[key] = json.dumps(value, ensure_ascii=False)
    text = PLACEHOLDER.sub(lambda match: derived[match.group(1)], text)
    leftover = PLACEHOLDER.search(text)
    if leftover:
        raise TemplateError(f"placeholder left in the output: {leftover.group(0)}")
    return text


def create(kind: str, raw_destination: str, values: dict[str, str]) -> Path:
    path = destination(kind, raw_destination)
    text = render(kind, path, values)
    path.parent.mkdir(parents=True, exist_ok=True)
    try:
        with path.open("x", encoding="utf-8", newline="\n") as file:
            file.write(text)
    except FileExistsError as error:
        raise TemplateError(f"{path.relative_to(REPO)} already exists") from error
    return path


def main() -> int:
    parser = argparse.ArgumentParser(description="Make a new file from a template.")
    parser.add_argument("kind", choices=sorted(templates()))
    parser.add_argument("destination", help="res:// path, or a path in this repo")
    parser.add_argument("--set", action="append", default=[], metavar="KEY=VALUE")
    args = parser.parse_args()
    try:
        values = dict(item.split("=", 1) for item in args.set)
    except ValueError:
        parser.error("--set takes KEY=VALUE")
    try:
        path = create(args.kind, args.destination, values)
    except TemplateError as error:
        safe_print(f"error: {error}. Wrote nothing.")
        return 1
    safe_print(f"wrote {path.relative_to(REPO).as_posix()}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
