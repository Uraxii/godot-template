"""Runs each multiplayer scenario as a host and a client process over ENet loopback.

Usage: python3 scripts/test-enet-loopback.py [scenario.py ...]
"""

import runpy
import socket
import subprocess  # nosec B404
import sys
import tempfile
import time
from pathlib import Path

from text_sanitizer import read_log, safe_print, sanitize

REPO = Path(__file__).resolve().parent.parent
SCENARIOS = REPO / "src" / "headless_checks" / "multiplayer"
TIMEOUT_SECONDS = 15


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


def run_scenario(path: Path) -> bool:
    with tempfile.TemporaryDirectory(prefix="godot-enet-") as directory:
        host_log = Path(directory) / "host.log"
        client_log = Path(directory) / "client.log"
        try:
            run_loopback(runpy.run_path(str(path)), host_log, client_log)
        except (OSError, RuntimeError, subprocess.SubprocessError) as error:
            safe_print(f"FAIL: {path.name}: {error}")
            for log in (host_log, client_log):
                if log.exists():
                    tail = read_log(log).splitlines()[-30:]
                    safe_print(f"{log.name}:\n" + "\n".join(tail))
            return False
    safe_print(f"PASS: {path.name}")
    return True


def main() -> int:
    paths = [Path(arg).resolve() for arg in sys.argv[1:]]
    paths = paths or sorted(SCENARIOS.glob("*_scenario.py"))
    if not paths:
        print("FAIL: no multiplayer scenarios found")
        return 1
    results = [run_scenario(path) for path in paths]
    return 0 if all(results) else 1


if __name__ == "__main__":
    raise SystemExit(main())
