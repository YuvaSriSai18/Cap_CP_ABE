"""Register a test user via the running backend API using requests."""
import os
import sys
import json
import requests

TOKEN = os.environ.get("TEST_JWT")
API = os.environ.get("API_URL", "http://127.0.0.1:8000")

def main():
    if not TOKEN:
        print("Set TEST_JWT env var to the token")
        return 2
    headers = {
        "Authorization": f"Bearer {TOKEN}",
        "Content-Type": "application/json",
    }
    payload = {
        "email": "testuser@example",
        "organization": "TestOrg",
        "attributes": ["Doctor", "HospitalA"],
        "certificate": "-----BEGIN CERTIFICATE-----\nMIID...dummy...\n-----END CERTIFICATE-----",
    }
    resp = requests.post(f"{API}/users/register", headers=headers, json=payload, timeout=60)
    try:
        print(resp.status_code)
        print(resp.json())
    except Exception:
        print(resp.text)
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
