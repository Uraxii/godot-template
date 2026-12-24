"""Generates every template in a copy of the repo, then lints and runs the output."""

import os
import re
import runpy
import shutil
import subprocess  # nosec B404
import sys
import tempfile
from pathlib import Path

from text_sanitizer import read_log, safe_print, sanitize

REPO = Path(__file__).resolve().parent.parent
PROBE = "src/features/probe"
COMPONENT = f"{PROBE}/c_probe_health.gd"
SCENARIO = "src/headless_checks/multiplayer/probe_scenario.py"
SLICE = "src/features/probe_charge"
ABILITY = "src/features/probe_zap"
STATION = "src/levels/playtest/probe_walk"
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
    ("networked_slice", SLICE, {"ID": "7"}),
    ("ability", ABILITY, {}),
    ("playtest_station", STATION, {"STATEMENT": "A player walks toward a wall."}),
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
SLICE_TEST = """extends GutTest


class Ports:
    extends SpellPorts
    var commands: Array[SpellPorts.Command] = []

    func live(_id: int) -> bool:
        return true

    func apply_command(command: SpellPorts.Command) -> SpellPorts.CommandResult:
        commands.append(command)
        var result := SpellPorts.CommandResult.new()
        result.applied = true
        return result


var _world: World


func before_each() -> void:
    _world = World.new()
    add_child_autofree(_world)
    ECS.world = _world


func after_each() -> void:
    ECS.world = null


func test_generated_slice_applies_only_a_valid_owner_request() -> void:
    var registry := GecsNetRegistry.new()
    assert_true(ProbeChargeNet.register(registry))
    var config := registry.get_sync_config(ProbeChargeNet.ID)
    assert_eq(config.audience, GecsNetTypes.Audience.ALL)
    var server := GecsNetServer.new()
    add_child_autofree(server)
    ProbeChargeNet.host(server, _world, registry)
    _world.add_system(S_ProbeCharge.new())
    var entity := Entity.new()
    _world.add_entity(entity, [C_ProbeCharge.new(), C_ProbeChargeIntent.new()])
    var state := entity.get_component(C_ProbeCharge) as C_ProbeCharge
    var intent_id := registry.get_intent_id(ProbeChargeNet.INTENT)
    for payload: Variant in ["1", 99, -1, 1]:
        server.intent_received.emit(entity.id, 2, 0, intent_id, payload)
        _world.process(0.1)
    assert_eq(state.value, 1)


func test_generated_ability_casts_its_command() -> void:
    var settings := AbilitySettings.new()
    settings.tick_rate = 60
    var spell: SpellDef = load("res://features/probe_zap/probe_zap.tres")
    var definitions: Array[SpellDef] = [spell]
    var compiled := AbilityCatalog.compile_all(definitions, settings)
    assert_eq(compiled.errors.size(), 0)
    var ports := Ports.new()
    var spells := Spells.install(_world, ports, settings, 0)
    spells.casts.grant(1, &"primary", compiled.programs[&"probe_zap"])
    var request := SpellTypes.CastRequest.new()
    request.actor_id = 1
    request.holder_id = 1
    request.controller_id = 1
    request.payer_id = 1
    request.slot_id = &"primary"
    request.request_id = 1
    request.tick = 1
    request.target.kind = SpellTypes.TargetKind.SELF
    spells.casts.submit(request)
    spells.casts.step(1)
    assert_eq(ports.commands.size(), 1)
    assert_eq(ports.commands[0].key, ProbeZapEffect.COMMAND)


func test_generated_station_walks_its_player() -> void:
    var path := "res://levels/playtest/probe_walk/probe_walk.tscn"
    var station: Node2D = (load(path) as PackedScene).instantiate()
    add_child_autofree(station)
    var player := station.get_node("Player") as CharacterBody2D
    await wait_physics_frames(100)
    assert_between(player.position.x, 380.0, 450.0)
    assert_false(Input.is_action_pressed(&"ui_right"))
""".replace("    ", "\t")


def expect(condition: bool, message: str) -> None:
    if not condition:
        raise AssertionError(message)
    safe_print(f"ok: {message}")


def run(root: Path, *command: str) -> subprocess.CompletedProcess:
    env = os.environ | {"MISE_TRUSTED_CONFIG_PATHS": str(root)}
    return subprocess.run(  # nosec B603
        command,
        cwd=root,
        env=env,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        encoding="utf-8",
        errors="replace",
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


def contents(path: Path) -> dict[Path, bytes]:
    files = path.rglob("*") if path.is_dir() else [path]
    return {file: file.read_bytes() for file in files if file.is_file()}


def refuses(root: Path, kind: str, dest: str, values: dict, message: str) -> None:
    path = root / dest
    before = contents(path)
    result = generate(root, kind, dest, values)
    expect(
        result.returncode != 0
        and message in result.stdout
        and before == contents(path),
        f"refuses and writes nothing: {message}",
    )


def check_generator(root: Path) -> None:
    kinds = {path.name.split(".")[0] for path in (root / "templates").iterdir()}
    expect(kinds == {kind for kind, _, _ in GENERATED}, "every template has a case")
    for kind, dest, values in GENERATED:
        result = generate(root, kind, dest, values)
        expect(result.returncode == 0, f"generates {dest} {result.stdout.strip()}")

    system = f"{PROBE}/s_other.gd"
    bike = f"{PROBE}/e_e_bike.gd"
    result = generate(root, "entity", bike, {})
    expect(
        result.returncode == 0
        and "class_name EBike\n" in (root / bike).read_text(encoding="utf-8"),
        "e_e_bike.gd declares EBike",
    )

    for bad in ("a\x1b[31mb", "a\u2028b", "a\udcffb"):
        refuses(
            root,
            "gameplay_check",
            "src/tests/test_other.gd",
            {"STATEMENT": bad, "COMPONENT": "C_ProbeHealth"},
            "control or invalid character",
        )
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
    refuses(root, "networked_slice", f"{PROBE}/other", {}, "also needs --set ID=")
    refuses(root, "networked_slice", f"{PROBE}/other", {"ID": "0"}, "ID is a number")
    refuses(root, "networked_slice", SLICE, {"ID": "8"}, "already exists")
    refuses(root, "ability", f"{PROBE}/probe_zap", {}, "class_name ProbeZapEffect")
    refuses(root, "ability", "src/BadName", {}, "use snake_case")

    partial = root / PROBE / "half" / "c_half.gd"
    partial.parent.mkdir()
    partial.write_text("extends Component\n", encoding="utf-8")
    refuses(root, "networked_slice", f"{PROBE}/half", {"ID": "9"}, "already exists")
    expect(
        list(partial.parent.iterdir()) == [partial],
        "a folder kind with one taken file writes none of the others",
    )
    partial.unlink()

    rpc = [p for p in (root / SLICE).iterdir() if "@rpc" in p.read_text("utf-8")]
    expect(not rpc, "the networked slice declares no @rpc")


def check_sanitizer(root: Path) -> None:
    emoji = "ready \U0001f680 \U0001f469\u200d\U0001f680 \u00e9\t\n"
    expect(sanitize(emoji) == emoji, "sanitize keeps Unicode, tabs and newlines")
    colored = "\x1b[1;31mERROR:\x1b[0m a\r\n\x1b]8;;url\x07b\x1b]8;;\x07\rc"
    expect(sanitize(colored) == "ERROR: a\nb\nc", "sanitize drops ANSI and CR")
    unsafe = "a\x00b\x1bc\x7f\x9b\u2028\u202e\ud83d"
    escaped = r"a\x00b\x1bc\x7f\x9b\u2028\u202e\ud83d"
    expect(sanitize(unsafe) == escaped, "sanitize shows unsafe characters")
    expect(sanitize(escaped) == escaped, "sanitize is stable on its own output")

    log = root / "partial.log"
    log.write_bytes("\U0001f680 ok\n".encode() + "\U0001f680".encode()[:2])
    expect(
        read_log(log) == "\U0001f680 ok\n\ufffd", "read_log takes a partial character"
    )
    log.unlink()

    code = "from text_sanitizer import safe_print; safe_print('go \\U0001f680')"
    env = os.environ | {"PYTHONIOENCODING": "ascii"}
    printed = subprocess.run(  # nosec B603
        [sys.executable, "-c", code],
        cwd=root / "scripts",
        env=env,
        capture_output=True,
        check=False,
    )
    expect(
        printed.stdout.strip() == rb"go \U0001f680",
        "safe_print survives an ASCII stdout",
    )


def check_unicode_markers(root: Path) -> None:
    folder = "src/headless_checks/multiplayer"
    markers = {
        "HOST_READY": "ENet host ready \U0001f680",
        "CLIENT_PASSED": "ENet client received \U0001f469\u200d\U0001f680 \u00e9",
    }
    for suffix in (".gd", ".tscn"):
        source = (root / folder / f"enet_smoke{suffix}").read_text(encoding="utf-8")
        source = source.replace("enet_smoke.gd", "enet_unicode.gd")
        source = source.replace("ENet host ready", markers["HOST_READY"])
        source = source.replace(
            "ENet client received the GECS entity", markers["CLIENT_PASSED"]
        )
        source = re.sub(r' uid="uid://\w+"', "", source)
        (root / folder / f"enet_unicode{suffix}").write_text(source, encoding="utf-8")

    dest = f"{folder}/unicode_scenario.py"
    values = markers | {
        "STATEMENT": "Emoji markers match \U0001f680.",
        "SCENE": "res://headless_checks/multiplayer/enet_unicode.tscn",
    }
    result = generate(root, "multiplayer_scenario", dest, values)
    expect(result.returncode == 0, f"generates {dest} {result.stdout.strip()}")
    written = runpy.run_path(str(root / dest))
    expect(
        all(written[key] == value for key, value in markers.items()),
        "Unicode markers round-trip with no surrogates",
    )
    imported = run(root, "godot", "--headless", "--path", "src", "--import")
    expect(imported.returncode == 0, f"imports the Unicode fixture\n{imported.stdout}")
    scenario = run(root, sys.executable, "scripts/test-enet-loopback.py", dest)
    expect(scenario.returncode == 0, f"Unicode markers match\n{scenario.stdout}")


def check_output(root: Path) -> None:
    (root / "src/tests/test_probe_ecs.gd").write_text(ECS_TEST, encoding="utf-8")
    (root / "src/tests/test_probe_slices.gd").write_text(SLICE_TEST, encoding="utf-8")
    lint = run(root, "bash", "scripts/lint-gdscript.sh")
    expect(lint.returncode == 0, f"gdformat and gdlint pass\n{lint.stdout}")
    tests = run(root, "bash", "scripts/run-tests.sh")
    ran = all(
        name in tests.stdout
        for name in (
            "test_probe_story",
            "test_probe_rule",
            "test_probe_ecs",
            "test_probe_slices",
        )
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
            check_sanitizer(root)
            check_generator(root)
            check_output(root)
            check_unicode_markers(root)
        except (AssertionError, subprocess.TimeoutExpired) as error:
            safe_print(f"FAIL: {error}")
            return 1
    print("All template checks passed.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
