"""Runs the ENet loopback scenarios, including a multi-peer GECS Net check.

Usage: python3 scripts/test-enet-loopback.py [scenario.py ...]
"""

import runpy
import socket
import subprocess  # nosec B404
import sys
import tempfile
import time
from collections.abc import Iterable
from contextlib import ExitStack
from pathlib import Path

from text_sanitizer import read_log, safe_print, sanitize

REPO = Path(__file__).resolve().parent.parent
SCENARIOS = REPO / "src" / "headless_checks" / "multiplayer"
TIMEOUT_SECONDS = 15

GECS_NET_SCENE = "res://headless_checks/multiplayer/gecs_net/gecs_net_enet_check.tscn"
GECS_NET_ROLES = ("host", "client_a", "client_b", "late_client")
GECS_NET_RESULTS = {
    "host": (
        "normal sync",
        "isolation (0 bytes to client_b)",
        "re-appear full refresh",
        "periodic reconciliation",
    ),
    "late_client": ("late join (no hidden state or replayed cues)",),
}


def reserve_port() -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
        sock.bind(("127.0.0.1", 0))
        return sock.getsockname()[1]


def command(scene: str, role: str, port: int) -> list[str]:
    return ["godot", "--headless", "--path", "src", scene, "--", role, str(port)]


def wait_for_host(host: subprocess.Popen, log: Path, ready: str) -> None:
    deadline = time.monotonic() + TIMEOUT_SECONDS
    ready = sanitize(ready)
    while host.poll() is None and time.monotonic() < deadline:
        if ready in read_log(log):
            return
        time.sleep(0.05)
    raise RuntimeError("Host did not become ready")


def run_loopback(scenario: dict, host_log: Path, client_log: Path) -> None:
    scene = scenario["SCENE"]
    port = reserve_port()
    with host_log.open("w") as host_output, client_log.open("w") as client_output:
        host = subprocess.Popen(  # nosec B603
            command(scene, "host", port),
            cwd=REPO,
            stdout=host_output,
            stderr=subprocess.STDOUT,
        )
        try:
            wait_for_host(host, host_log, scenario["HOST_READY"])
            subprocess.run(  # nosec B603
                command(scene, "client", port),
                cwd=REPO,
                stdout=client_output,
                stderr=subprocess.STDOUT,
                timeout=TIMEOUT_SECONDS,
                check=True,
            )
        finally:
            if host.poll() is None:
                host.kill()
            host.wait()

    client_text = read_log(client_log)
    output = read_log(host_log) + client_text
    if sanitize(scenario["CLIENT_PASSED"]) not in client_text or any(
        line.startswith(("ERROR:", "SCRIPT ERROR:")) for line in output.splitlines()
    ):
        raise RuntimeError("The client did not pass cleanly")


def start_gecs_net_peer(
    role: str, port: int, checkpoints: Path, log: Path, cleanup: ExitStack
) -> subprocess.Popen:
    args = [*command(GECS_NET_SCENE, role, port), str(checkpoints)]
    with log.open("w") as output:
        process = subprocess.Popen(  # nosec B603
            args, cwd=REPO, stdout=output, stderr=subprocess.STDOUT
        )
    cleanup.callback(stop_peer, process)
    return process


def stop_peer(process: subprocess.Popen) -> None:
    if process.poll() is None:
        process.kill()
    process.wait()


def wait_for_marker(
    marker: str, log: Path, processes: list[subprocess.Popen], deadline: float
) -> None:
    marker = sanitize(marker)
    while time.monotonic() < deadline:
        if marker in read_log(log).splitlines():
            return
        if any(process.poll() is not None for process in processes):
            break
        time.sleep(0.05)
    raise RuntimeError(f"GECS Net did not reach: {marker}")


def check_gecs_net_log(role: str, log: Path) -> None:
    lines = read_log(log).splitlines()
    if any(line.startswith(("ERROR:", "SCRIPT ERROR:")) for line in lines):
        raise RuntimeError(f"GECS Net {role} reported a Godot error")
    for result in (role, *GECS_NET_RESULTS.get(role, ())):
        if f"GECS Net PASS: {result}" not in lines:
            raise RuntimeError(f"GECS Net {role} missing pass marker: {result}")


def run_gecs_net(logs: dict[str, Path], checkpoints: Path) -> None:
    port = reserve_port()
    deadline = time.monotonic() + TIMEOUT_SECONDS
    startup_markers = (
        "GECS Net host ready",
        "GECS Net registered client_a",
        "GECS Net ready for late_client",
    )
    with ExitStack() as cleanup:
        processes: list[subprocess.Popen] = []
        for index, role in enumerate(GECS_NET_ROLES):
            if index:
                wait_for_marker(startup_markers[index - 1], logs["host"], processes, deadline)
            processes.append(start_gecs_net_peer(role, port, checkpoints, logs[role], cleanup))
        for role, process in zip(GECS_NET_ROLES, processes):
            status = process.wait(timeout=max(0, deadline - time.monotonic()))
            if status:
                raise RuntimeError(f"GECS Net {role} exited with status {status}")
            check_gecs_net_log(role, logs[role])


def print_log_tails(logs: Iterable[Path]) -> None:
    for log in logs:
        if log.exists():
            tail = read_log(log).splitlines()[-30:]
            safe_print(f"{log.name}:\n" + "\n".join(tail))


def run_scenario(path: Path) -> bool:
    with tempfile.TemporaryDirectory(prefix="godot-enet-") as directory:
        root = Path(directory)
        host_log = root / "host.log"
        client_log = root / "client.log"
        try:
            run_loopback(runpy.run_path(str(path)), host_log, client_log)
        except (OSError, RuntimeError, subprocess.SubprocessError) as error:
            safe_print(f"FAIL: {path.name}: {error}")
            print_log_tails((host_log, client_log))
            return False
    safe_print(f"PASS: {path.name}")
    return True


def run_gecs_net_scenario() -> bool:
    with tempfile.TemporaryDirectory(prefix="godot-enet-") as directory:
        root = Path(directory)
        logs = {role: root / f"gecs_net_{role}.log" for role in GECS_NET_ROLES}
        checkpoints = root / "checkpoints"
        try:
            checkpoints.mkdir()
            run_gecs_net(logs, checkpoints)
        except (OSError, RuntimeError, subprocess.SubprocessError) as error:
            safe_print(f"FAIL: GECS Net: {error}")
            print_log_tails(logs.values())
            return False
    for results in GECS_NET_RESULTS.values():
        for result in results:
            safe_print(f"GECS Net PASS: {result}")
    return True


def main() -> int:
    explicit_paths = [Path(arg).resolve() for arg in sys.argv[1:]]
    paths = explicit_paths or sorted(SCENARIOS.glob("*_scenario.py"))
    if not paths:
        print("FAIL: no multiplayer scenarios found")
        return 1
    results = [run_scenario(path) for path in paths]
    if not explicit_paths:
        results.append(run_gecs_net_scenario())
    return 0 if all(results) else 1


if __name__ == "__main__":
    raise SystemExit(main())
