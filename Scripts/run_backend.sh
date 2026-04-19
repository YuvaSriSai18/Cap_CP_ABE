#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BACKEND_DIR="$ROOT_DIR/backend"
VENV_DIR="$BACKEND_DIR/.venv"
HOST="${BACKEND_HOST:-127.0.0.1}"
PORT="${BACKEND_PORT:-8000}"

cd "$BACKEND_DIR"

if [[ ! -d "$VENV_DIR" ]]; then
  echo "[backend] creating virtualenv at $VENV_DIR"
  python3 -m venv "$VENV_DIR"
fi

source "$VENV_DIR/bin/activate"
python -m pip install --upgrade pip >/dev/null

if [[ ! -f ".env" && -f ".env.example" ]]; then
  cp .env.example .env
  echo "[backend] created backend/.env from example"
fi

# Export backend .env values so provider flags (e.g., Fabric/local) are applied.
# Parse KEY=VALUE lines directly to support values with spaces.
if [[ -f ".env" ]]; then
  while IFS= read -r line || [[ -n "$line" ]]; do
    [[ -z "$line" || "$line" =~ ^[[:space:]]*# ]] && continue
    key="${line%%=*}"
    value="${line#*=}"
    key="${key//[[:space:]]/}"
    [[ -z "$key" ]] && continue
    export "$key=$value"
  done < .env
fi

mkdir -p data/uploads data/objects data/keys

if command -v lsof >/dev/null 2>&1; then
  if lsof -iTCP:"$PORT" -sTCP:LISTEN >/dev/null 2>&1; then
    echo "[backend] port $PORT is already in use"
    echo "[backend] stop the old backend before running this script"
    exit 1
  fi
fi

export PYTHONPATH="$BACKEND_DIR"
echo "[backend] starting uvicorn on $HOST:$PORT"
exec python -m uvicorn main:app --host "$HOST" --port "$PORT"
