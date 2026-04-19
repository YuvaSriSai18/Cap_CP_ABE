"""Runtime readiness checks for backend, Fabric, wallet, and IPFS dependencies."""

from __future__ import annotations

import json
import shutil
import subprocess
from pathlib import Path
from urllib.request import Request, urlopen


ROOT = Path(__file__).resolve().parents[1]
GATEWAY_WALLET = ROOT / "fabric-gateway"


def run_command(command: list[str]) -> dict:
    try:
      completed = subprocess.run(command, capture_output=True, text=True, timeout=15, check=False)
      return {"ok": completed.returncode == 0, "stdout": completed.stdout.strip(), "stderr": completed.stderr.strip()}
    except Exception as exc:
      return {"ok": False, "error": str(exc)}


def http_check(url: str) -> dict:
    try:
      request = Request(url, method="GET")
      with urlopen(request, timeout=5) as response:
        return {"ok": True, "status": response.status}
    except Exception as exc:
      return {"ok": False, "error": str(exc)}


def main() -> None:
    report = {
      "docker_installed": shutil.which("docker") is not None,
      "docker_ps": run_command(["docker", "ps"]),
      "fabric_scripts_present": (ROOT / "fabric-scripts").exists(),
      "gateway_wallet_exists": (GATEWAY_WALLET / "wallet").exists(),
      "ipfs_api": http_check("http://127.0.0.1:5001/api/v0/version"),
      "ipfs_gateway": http_check("http://127.0.0.1:8080/ipfs/"),
    }
    print(json.dumps(report, indent=2))


if __name__ == "__main__":
    main()
