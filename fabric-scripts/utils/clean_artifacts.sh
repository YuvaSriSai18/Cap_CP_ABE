#!/bin/bash

################################################################################
# CLEAN ARTIFACTS UTILITY
# Purpose: Remove only channel-artifacts and system-genesis-block directories
################################################################################

set -e
set -o pipefail

# Ensure script runs with sudo privileges to remove Docker-created files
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
YELLOW='\033[1;33m'
NC='\033[0m'

log() {
  echo -e "${BLUE}[INFO]${NC} $1"
}

success() {
  echo -e "${GREEN}[SUCCESS]${NC} $1"
}

warn() {
  echo -e "${YELLOW}[WARN]${NC} $1"
}

################################################################################
# SCRIPT INITIALIZATION & LOGGING SETUP
################################################################################

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(readlink -f "$SCRIPT_DIR/../..")"
BLOCKCHAIN_DIR="$PROJECT_ROOT/blockchain_network"

# Setup logging with timestamp
TIMESTAMP=$(date +"%Y%m%d_%H%M%S")
LOGS_DIR="${PROJECT_ROOT}/logs"
LOG_FILE="${LOGS_DIR}/clean_artifacts_${TIMESTAMP}.log"

# Create logs directory if it doesn't exist
mkdir -p "${LOGS_DIR}"

# Redirect all output (stdout and stderr) to both terminal and log file
exec 1> >(tee -a "${LOG_FILE}")
exec 2>&1

ARTIFACTS_DIR="$BLOCKCHAIN_DIR/channel-artifacts"
SYSTEM_GENESIS_DIR="$BLOCKCHAIN_DIR/system-genesis-block"

log "Artifact cleanup starting..."
log "Project Root: $PROJECT_ROOT"
log "Logging to: ${LOG_FILE}"

if [[ -d "$ARTIFACTS_DIR" ]]; then
  log "Removing: $ARTIFACTS_DIR"
  rm -rf "$ARTIFACTS_DIR"
  success "Removed channel-artifacts"
else
  warn "channel-artifacts not found (skip)"
fi

if [[ -d "$SYSTEM_GENESIS_DIR" ]]; then
  log "Removing: $SYSTEM_GENESIS_DIR"
  rm -rf "$SYSTEM_GENESIS_DIR"
  success "Removed system-genesis-block"
else
  warn "system-genesis-block not found (skip)"
fi

success "Artifact cleanup completed"
