import socket
import subprocess
import tempfile
import time
from pathlib import Path


SCENE = "res://headless_checks/multiplayer/enet_smoke.tscn"
TIMEOUT_SECONDS = 15
HOST_READY = "ENet host ready"
CLIENT_RECEIVED = "ENet client received the GECS entity"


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


def main() -> int:
    with tempfile.TemporaryDirectory(prefix="godot-enet-") as directory:
        host_log = Path(directory) / "host.log"
        client_log = Path(directory) / "client.log"
        try:
            run_loopback(host_log, client_log)
        except (OSError, RuntimeError, subprocess.SubprocessError) as error:
            print(f"FAIL: {error}")
            for log in (host_log, client_log):
                if log.exists():
                    print(f"{log.name}:\n" + "\n".join(log.read_text().splitlines()[-30:]))
            return 1
    print("PASS: ENet client received the GECS entity")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
