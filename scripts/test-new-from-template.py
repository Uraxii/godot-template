"""Generates every template in a copy of the repo, then lints and runs the output."""

import os
import shutil
import subprocess  # nosec B404
import sys
import tempfile
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
PROBE = "src/features/probe"
COMPONENT = f"{PROBE}/c_probe_health.gd"
SCENARIO = "src/headless_checks/multiplayer/probe_scenario.py"
GENERATED = [
    ("component", COMPONENT, {}),
    ("entity", f"{PROBE}/e_probe_crate.gd", {}),
    ("system", f"{PROBE}/s_probe_regen.gd", {"COMPONENT": "C_ProbeHealth"}),
    ("observer", f"{PROBE}/o_probe_hurt.gd", {"COMPONENT": "C_ProbeHealth"}),
    (
        "gameplay_check",
        "src/tests/gameplay/test_probe_story.gd",
        {"STATEMENT": "A hurt crate keeps its health.", "COMPONENT": "C_ProbeHealth"},
    ),
    (
        "lint_check",
        "src/tests/lint/test_probe_rule.gd",
        {
            "STATEMENT": "No probe script reseeds the global generator.",
            "DIR": "res://features/probe",
            "FORBIDDEN": "randomize(",
        },
    ),
    (
        "multiplayer_scenario",
        SCENARIO,
        {
            "STATEMENT": "A client receives the host's entity.",
            "SCENE": "res://headless_checks/multiplayer/enet_smoke.tscn",
            "HOST_READY": "ENet host ready",
            "CLIENT_PASSED": "ENet client received the GECS entity",
        },
    ),
]
ECS_TEST = """extends GutTest


func test_generated_ecs_scripts_run_in_a_world() -> void:
    var world := World.new()
    add_child_autofree(world)
    ECS.world = world
    world.add_system(S_ProbeRegen.new())
    world.add_observer(O_ProbeHurt.new())
    var crate := ProbeCrate.new()
    world.add_entity(crate, [C_ProbeHealth.new(3)])
    var health := crate.get_component(C_ProbeHealth) as C_ProbeHealth
    watch_signals(health)
    health.value = 2
    world.process(0.1)
    assert_signal_emitted(health, "property_changed")
    assert_true(crate.has_component(CN_NetworkIdentity))
    assert_true(crate.has_component(CN_NetSync))
    ECS.world = null
""".replace("    ", "\t")


def expect(condition: bool, message: str) -> None:
    if not condition:
        raise AssertionError(message)
    print(f"ok: {message}")


def run(root: Path, *command: str) -> subprocess.CompletedProcess:
    env = os.environ | {"MISE_TRUSTED_CONFIG_PATHS": str(root)}
    return subprocess.run(  # nosec B603
        command,
        cwd=root,
        env=env,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        check=False,
        timeout=300,
    )


def generate(
    root: Path, kind: str, dest: str, values: dict
) -> subprocess.CompletedProcess:
    flags = [
        arg for key, value in values.items() for arg in ("--set", f"{key}={value}")
    ]
    script = "scripts/new-from-template.py"
    return run(root, sys.executable, script, kind, dest, *flags)


def refuses(root: Path, kind: str, dest: str, values: dict, message: str) -> None:
    path = root / dest
    before = path.read_bytes() if path.exists() else None
    result = generate(root, kind, dest, values)
    after = path.read_bytes() if path.exists() else None
    expect(
        result.returncode != 0 and message in result.stdout and before == after,
        f"refuses and writes nothing: {message}",
    )


def check_generator(root: Path) -> None:
    kinds = {path.name.split(".")[0] for path in (root / "templates").iterdir()}
    expect(kinds == {kind for kind, _, _ in GENERATED}, "every template has a case")
    for kind, dest, values in GENERATED:
        result = generate(root, kind, dest, values)
        expect(result.returncode == 0, f"generates {dest} {result.stdout.strip()}")

    system = f"{PROBE}/s_other.gd"
    refuses(root, "component", COMPONENT, {}, "already exists")
    refuses(root, "system", system, {}, "also needs --set COMPONENT=")
    refuses(root, "system", system, {"COMPONENT": "C_Missing"}, "no script")
    refuses(root, "component", f"{PROBE}/health.gd", {}, "file name is c_")
    refuses(root, "component", "src/c_probe_health.gd", {}, "class_name C_ProbeHealth")
    refuses(root, "component", "c_outside.gd", {}, "goes under src/")
    refuses(
        root,
        "gameplay_check",
        "src/tests/test_other.gd",
        {"STATEMENT": "__LEFT__", "COMPONENT": "C_ProbeHealth"},
        "placeholder left",
    )


def check_output(root: Path) -> None:
    (root / "src/tests/test_probe_ecs.gd").write_text(ECS_TEST, encoding="utf-8")
    lint = run(root, "bash", "scripts/lint-gdscript.sh")
    expect(lint.returncode == 0, f"gdformat and gdlint pass\n{lint.stdout}")
    tests = run(root, "bash", "scripts/run-tests.sh")
    ran = all(
        name in tests.stdout
        for name in ("test_probe_story", "test_probe_rule", "test_probe_ecs")
    )
    expect(tests.returncode == 0 and ran, f"Godot import and GUT pass\n{tests.stdout}")
    scenario = run(root, sys.executable, "scripts/test-enet-loopback.py", SCENARIO)
    expect(scenario.returncode == 0, f"the scenario passes\n{scenario.stdout.strip()}")

    with (root / COMPONENT).open("a", encoding="utf-8") as file:
        file.write("\n\nfunc reseed() -> void:\n\trandomize()\n")
    broken = run(root, "bash", "scripts/run-tests.sh")
    expect(
        broken.returncode != 0 and "must not contain randomize(" in broken.stdout,
        "the generated lint check fails on a violation",
    )


def main() -> int:
    with tempfile.TemporaryDirectory(prefix="godot-templates-") as directory:
        root = Path(directory) / "repo"
        shutil.copytree(
            REPO,
            root,
            ignore=shutil.ignore_patterns(".git", ".godot", ".ai", "__pycache__"),
        )
        try:
            check_generator(root)
            check_output(root)
        except (AssertionError, subprocess.TimeoutExpired) as error:
            print(f"FAIL: {error}")
            return 1
    print("All template checks passed.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
