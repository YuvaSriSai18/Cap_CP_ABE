#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BACKEND_DIR="$ROOT_DIR/backend"
BACKEND_VENV="$BACKEND_DIR/.venv"
BACKEND_HOST="${BACKEND_HOST:-127.0.0.1}"
BACKEND_PORT="${BACKEND_PORT:-8000}"
FRONTEND_HOST="${FRONTEND_HOST:-127.0.0.1}"
FRONTEND_PORT="${FRONTEND_PORT:-3000}"

BACKEND_PID=""
FRONTEND_PID=""

cleanup() {
  local exit_code=$?
  if [[ -n "${BACKEND_PID}" ]] && kill -0 "${BACKEND_PID}" 2>/dev/null; then
    kill "${BACKEND_PID}" 2>/dev/null || true
  fi
  if [[ -n "${FRONTEND_PID}" ]] && kill -0 "${FRONTEND_PID}" 2>/dev/null; then
    kill "${FRONTEND_PID}" 2>/dev/null || true
  fi
  wait "${BACKEND_PID}" "${FRONTEND_PID}" 2>/dev/null || true
  exit "${exit_code}"
}

trap cleanup INT TERM EXIT

if command -v lsof >/dev/null 2>&1; then
  for port in "$BACKEND_PORT" "$FRONTEND_PORT"; do
    if lsof -iTCP:"$port" -sTCP:LISTEN >/dev/null 2>&1; then
      echo "[parallel] port $port is already in use"
      echo "[parallel] stop the existing process and try again"
      exit 1
    fi
  done
fi

cd "$BACKEND_DIR"
if [[ ! -d "$BACKEND_VENV" ]]; then
  echo "[parallel] creating backend virtualenv"
  python3 -m venv "$BACKEND_VENV"
fi
source "$BACKEND_VENV/bin/activate"
python -m pip install --upgrade pip >/dev/null

if [[ ! -f ".env" && -f ".env.example" ]]; then
  cp .env.example .env
  echo "[parallel] created backend/.env from example"
fi

mkdir -p data/uploads data/objects data/keys
export PYTHONPATH="$BACKEND_DIR"

echo "[parallel] starting backend on $BACKEND_HOST:$BACKEND_PORT"
python -m uvicorn main:app --host "$BACKEND_HOST" --port "$BACKEND_PORT" &
BACKEND_PID=$!

cd "$ROOT_DIR/frontend"
echo "[parallel] starting frontend on $FRONTEND_HOST:$FRONTEND_PORT"
python3 -m http.server "$FRONTEND_PORT" --bind "$FRONTEND_HOST" &
FRONTEND_PID=$!

echo "[parallel] backend pid: $BACKEND_PID"
echo "[parallel] frontend pid: $FRONTEND_PID"
echo "[parallel] urls:"
echo "  http://$FRONTEND_HOST:$FRONTEND_PORT/index.html"
echo "  http://$FRONTEND_HOST:$FRONTEND_PORT/set_token.html"
echo "  http://$BACKEND_HOST:$BACKEND_PORT/health"

wait -n "$BACKEND_PID" "$FRONTEND_PID"
