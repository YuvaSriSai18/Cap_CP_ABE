#!/usr/bin/env bash
set -euo pipefail

export DEBIAN_FRONTEND=noninteractive

echo "[setup] updating apt metadata"
sudo apt-get update

echo "[setup] installing base packages"
sudo apt-get install -y \
  git \
  curl \
  wget \
  unzip \
  zip \
  ca-certificates \
  gnupg \
  lsb-release \
  software-properties-common \
  build-essential \
  python3 \
  python3-venv \
  python3-pip \
  jq \
  tmux \
  net-tools \
  iputils-ping \
  dnsutils \
  sqlite3 \
  libsqlite3-dev \
  openssl \
  make

if ! command -v node >/dev/null 2>&1; then
  echo "[setup] installing Node.js 20.x"
  curl -fsSL https://deb.nodesource.com/setup_20.x | sudo -E bash -
  sudo apt-get install -y nodejs
else
  echo "[setup] node already installed: $(node --version)"
fi

echo "[setup] installed versions"
python3 --version
pip3 --version
node --version
npm --version
tmux -V

cat <<'EOF'

[setup] base WSL tooling is ready.
Next steps:
  1. Copy backend/.env.example to backend/.env and edit it.
  2. Copy fabric-gateway/.env.example to fabric-gateway/.env and edit it.
  3. Run scripts/run_local_parallel.sh for frontend + backend.
EOF
