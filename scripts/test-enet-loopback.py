import socket
import subprocess
import tempfile
import time
from contextlib import ExitStack
from pathlib import Path


SCENE = "res://headless_checks/multiplayer/enet_smoke.tscn"
TIMEOUT_SECONDS = 15
HOST_READY = "ENet host ready"
CLIENT_RECEIVED = "ENet client received the GECS entity"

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


def command(role: str, port: int) -> list[str]:
    return ["godot", "--headless", "--path", "src", SCENE, "--", role, str(port)]


def wait_for_host(host: subprocess.Popen, log: Path) -> None:
    deadline = time.monotonic() + TIMEOUT_SECONDS
    while host.poll() is None and time.monotonic() < deadline:
        if HOST_READY in log.read_text():
            return
        time.sleep(0.05)
    raise RuntimeError("Host did not become ready")


def run_loopback(host_log: Path, client_log: Path) -> None:
    port = reserve_port()
    with host_log.open("w") as host_output, client_log.open("w") as client_output:
        host = subprocess.Popen(
            command("host", port), stdout=host_output, stderr=subprocess.STDOUT
        )
        try:
            wait_for_host(host, host_log)
            subprocess.run(
                command("client", port),
                stdout=client_output,
                stderr=subprocess.STDOUT,
                timeout=TIMEOUT_SECONDS,
                check=True,
            )
        finally:
            if host.poll() is None:
                host.kill()
            host.wait()

    output = host_log.read_text() + client_log.read_text()
    if CLIENT_RECEIVED not in output or any(
        line.startswith(("ERROR:", "SCRIPT ERROR:")) for line in output.splitlines()
    ):
        raise RuntimeError("GECS entity did not replicate cleanly")


def start_gecs_net_peer(
    role: str, port: int, checkpoints: Path, log: Path, cleanup: ExitStack
) -> subprocess.Popen:
    args = [
        "godot", "--headless", "--path", "src", GECS_NET_SCENE, "--",
        role, str(port), str(checkpoints),
    ]
    with log.open("w") as output:
        process = subprocess.Popen(args, stdout=output, stderr=subprocess.STDOUT)
    cleanup.callback(stop_peer, process)
    return process


def stop_peer(process: subprocess.Popen) -> None:
    if process.poll() is None:
        process.kill()
    process.wait()


def wait_for_marker(
    marker: str, log: Path, processes: list[subprocess.Popen], deadline: float
) -> None:
    while time.monotonic() < deadline:
        if marker in log.read_text().splitlines():
            return
        if any(process.poll() is not None for process in processes):
            break
        time.sleep(0.05)
    raise RuntimeError(f"GECS Net did not reach: {marker}")


def check_gecs_net_log(role: str, log: Path) -> None:
    lines = log.read_text().splitlines()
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


def main() -> int:
    with tempfile.TemporaryDirectory(prefix="godot-enet-") as directory:
        root = Path(directory)
        host_log = root / "host.log"
        client_log = root / "client.log"
        gecs_net_logs = {role: root / f"gecs_net_{role}.log" for role in GECS_NET_ROLES}
        checkpoints = root / "checkpoints"
        try:
            run_loopback(host_log, client_log)
            print("PASS: ENet client received the GECS entity")
            checkpoints.mkdir()
            run_gecs_net(gecs_net_logs, checkpoints)
        except (OSError, RuntimeError, subprocess.SubprocessError) as error:
            print(f"FAIL: {error}")
            for log in (host_log, client_log, *gecs_net_logs.values()):
                if log.exists():
                    print(f"{log.name}:\n" + "\n".join(log.read_text().splitlines()[-30:]))
            return 1
    for results in GECS_NET_RESULTS.values():
        for result in results:
            print(f"GECS Net PASS: {result}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
