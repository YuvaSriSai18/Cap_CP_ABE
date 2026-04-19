"""
Main entry point for FastAPI application.

Supports both:
- running from inside `backend/` with `uvicorn main:app`
- importing from the repo root with `uvicorn backend.main:app`
"""

import sys
from pathlib import Path

backend_dir = Path(__file__).resolve().parent
if str(backend_dir) not in sys.path:
    sys.path.insert(0, str(backend_dir))

try:
    from app.main import app
except ModuleNotFoundError:
    from backend.app.main import app

__all__ = ["app"]
