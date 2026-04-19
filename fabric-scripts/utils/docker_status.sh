#!/bin/bash

################################################################################
# DOCKER STATUS UTILITY
# Purpose: Show running containers and their status/ports
################################################################################

set -e
set -o pipefail

# Ensure script runs with sudo privileges for Docker operations
if [[ $EUID -ne 0 ]]; then
  if [[ "${FABRIC_SKIP_SUDO:-0}" == "1" ]]; then
    echo -e "\033[1;33m[WARN]\033[0m FABRIC_SKIP_SUDO=1 set; continuing without sudo"
  else
    exec sudo "$0" "$@"
  fi
fi

# Color codes for output
BLUE='\033[0;34m'
GREEN='\033[0;32m'
NC='\033[0m'

log() {
  echo -e "${BLUE}[INFO]${NC} $1"
}

success() {
  echo -e "${GREEN}[SUCCESS]${NC} $1"
}

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(readlink -f "$SCRIPT_DIR/../..")"

log "Docker status check starting..."
log "Project Root: $PROJECT_ROOT"

if ! command -v docker >/dev/null 2>&1; then
  echo "[ERROR] Docker is not installed or not in PATH"
  exit 1
fi

docker ps --format "table {{.Names}}\t{{.Status}}\t{{.Ports}}"

success "Docker status check completed"
