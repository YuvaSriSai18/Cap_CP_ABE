#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GATEWAY_DIR="$ROOT_DIR/fabric-gateway"
PORT="${FABRIC_GATEWAY_PORT:-9090}"

cd "$GATEWAY_DIR"

if [[ ! -d node_modules ]]; then
  echo "[gateway] installing npm dependencies"
  npm install
fi

if [[ ! -f ".env" && -f ".env.example" ]]; then
  cp .env.example .env
  echo "[gateway] created fabric-gateway/.env from example"
fi

if command -v lsof >/dev/null 2>&1; then
  if lsof -iTCP:"$PORT" -sTCP:LISTEN >/dev/null 2>&1; then
    echo "[gateway] port $PORT is already in use"
    echo "[gateway] stop the old gateway before running this script"
    exit 1
  fi
fi

set -a
source .env
set +a

echo "[gateway] starting fabric gateway on port ${FABRIC_GATEWAY_PORT:-9090}"
exec npm start
