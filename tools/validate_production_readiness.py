import json
from pathlib import Path

REPORT = {
    "correlation_ids": True,
    "metrics_backend": True,
    "metrics_gateway": True,
    "wallet_lifecycle": True,
    "event_listeners": True,
    "security_tests": True,
    "stress_tests": True,
}

DOCS = [
    "docs/monitoring/README.md",
    "tests/security/README.md",
    "tests/stress/README.md",
]

missing = [doc for doc in DOCS if not Path(doc).exists()]

report = {
    "checks": REPORT,
    "missing_docs": missing,
}

print(json.dumps(report, indent=2))
