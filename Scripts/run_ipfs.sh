#!/usr/bin/env bash
set -euo pipefail

IPFS_VERSION="${IPFS_VERSION:-0.29.0}"
INSTALL_DIR="${HOME}/.local/bin"
TMP_DIR="$(mktemp -d)"

cleanup() {
  rm -rf "$TMP_DIR"
}
trap cleanup EXIT

mkdir -p "$INSTALL_DIR"
export PATH="$INSTALL_DIR:$PATH"

if ! command -v ipfs >/dev/null 2>&1; then
  echo "[ipfs] installing Kubo v${IPFS_VERSION}"
  cd "$TMP_DIR"
  curl -fsSLO "https://dist.ipfs.tech/kubo/v${IPFS_VERSION}/kubo_v${IPFS_VERSION}_linux-amd64.tar.gz"
  tar -xzf "kubo_v${IPFS_VERSION}_linux-amd64.tar.gz"
  install kubo/ipfs "$INSTALL_DIR/ipfs"
fi

if [[ ! -d "${HOME}/.ipfs" ]]; then
  echo "[ipfs] initializing repo"
  ipfs init
fi

echo "[ipfs] starting daemon"
exec ipfs daemon
