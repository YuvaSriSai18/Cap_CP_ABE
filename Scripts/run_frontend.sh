#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
FRONTEND_DIR="$ROOT_DIR/frontend"
HOST="${FRONTEND_HOST:-127.0.0.1}"
PORT="${FRONTEND_PORT:-3000}"

cd "$FRONTEND_DIR"

if command -v lsof >/dev/null 2>&1; then
  if lsof -iTCP:"$PORT" -sTCP:LISTEN >/dev/null 2>&1; then
    echo "[frontend] port $PORT is already in use"
    echo "[frontend] stop the old frontend before running this script"
    exit 1
  fi
fi

echo "[frontend] serving static files on $HOST:$PORT"
exec python3 -m http.server "$PORT" --bind "$HOST"
