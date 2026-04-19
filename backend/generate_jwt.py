"""Generate a test JWT signed with the backend JWT_SECRET (dev use).

Usage (in WSL venv):
    python3 backend/generate_jwt.py testuser@example
"""
import sys
import jwt
from datetime import datetime, timedelta

from app.config import config


def main():
    if len(sys.argv) < 2:
        print("Usage: generate_jwt.py <subject>")
        return 2
    sub = sys.argv[1]
    exp = datetime.utcnow() + timedelta(hours=1)
    payload = {"sub": sub, "iat": datetime.utcnow(), "exp": exp}
    token = jwt.encode(payload, config.JWT_SECRET, algorithm=config.JWT_ALGORITHM)
    print(token)
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
