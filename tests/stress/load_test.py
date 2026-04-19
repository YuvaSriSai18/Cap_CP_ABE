import os
import time
import json
import threading
import requests

GATEWAY_URL = os.getenv("GATEWAY_URL", "https://localhost:9090")
JWT_USER = os.getenv("JWT_USER", "")
USER_ID = os.getenv("USER_ID", "user1")
FILE_ID = os.getenv("FILE_ID", "file1")
CONCURRENCY = int(os.getenv("CONCURRENCY", "10"))
ITERATIONS = int(os.getenv("ITERATIONS", "20"))

if not JWT_USER:
    raise SystemExit("JWT_USER must be set")

headers = {
    "Authorization": f"Bearer {JWT_USER}",
    "X-User-Id": USER_ID,
}

latencies = []
errors = 0
lock = threading.Lock()


def worker():
    global errors
    for _ in range(ITERATIONS):
        start = time.time()
        try:
            resp = requests.get(
                f"{GATEWAY_URL}/files/{FILE_ID}",
                headers=headers,
                verify=False,
                timeout=10,
            )
            latency = time.time() - start
            with lock:
                latencies.append(latency)
                if resp.status_code >= 400:
                    errors += 1
        except Exception:
            latency = time.time() - start
            with lock:
                latencies.append(latency)
                errors += 1


threads = [threading.Thread(target=worker) for _ in range(CONCURRENCY)]
for t in threads:
    t.start()
for t in threads:
    t.join()

if latencies:
    latencies.sort()
    p50 = latencies[int(len(latencies) * 0.5)]
    p95 = latencies[int(len(latencies) * 0.95) - 1]
    p99 = latencies[int(len(latencies) * 0.99) - 1]
else:
    p50 = p95 = p99 = 0

report = {
    "requests": len(latencies),
    "errors": errors,
    "p50": p50,
    "p95": p95,
    "p99": p99,
}

print(json.dumps(report, indent=2))
