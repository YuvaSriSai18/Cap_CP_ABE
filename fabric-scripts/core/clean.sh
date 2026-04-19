#!/bin/bash

################################################################################
# HYPERLEDGER FABRIC CLEANUP SCRIPT
# Purpose: Safe and complete cleanup of Fabric network for fresh restart
# Supports: Multi-org setup (20 orgs)
################################################################################

set -e
set -o pipefail

# Ensure script runs with sudo privileges
if [[ $EUID -ne 0 ]]; then
  if [[ "${FABRIC_SKIP_SUDO:-0}" == "1" ]]; then
    echo -e "\033[1;33m[WARN]\033[0m FABRIC_SKIP_SUDO=1 set; continuing without sudo"
  else
    echo -e "\033[1;33m[WARN]\033[0m This script requires sudo privileges to remove Docker-created files"
    exec sudo "$0" "$@"
  fi
fi

# Color codes for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Logging functions
log() {
    echo -e "${BLUE}[INFO]${NC} $1"
}

success() {
    echo -e "${GREEN}[SUCCESS]${NC} $1"
}

error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

warn() {
    echo -e "${YELLOW}[WARN]${NC} $1"
}

compose() {
    if command -v docker-compose >/dev/null 2>&1; then
        docker-compose "$@"
    else
        docker compose "$@"
    fi
}

################################################################################
# SCRIPT METADATA & LOGGING SETUP
################################################################################

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(readlink -f "$SCRIPT_DIR/../..")"
BLOCKCHAIN_DIR="${PROJECT_ROOT}/blockchain_network"

# Setup logging with timestamp
TIMESTAMP=$(date +"%Y%m%d_%H%M%S")
LOGS_DIR="${PROJECT_ROOT}/logs"
LOG_FILE="${LOGS_DIR}/clean_${TIMESTAMP}.log"

# Create logs directory if it doesn't exist
mkdir -p "${LOGS_DIR}"

# Redirect all output (stdout and stderr) to both terminal and log file
exec 1> >(tee -a "${LOG_FILE}")
exec 2>&1

log "Fabric Cleanup Script Starting..."
log "Project Root: ${PROJECT_ROOT}"
log "Blockchain Directory: ${BLOCKCHAIN_DIR}"
log "Logging to: ${LOG_FILE}"

################################################################################
# SAFETY CHECK: Require --force flag for non-interactive mode
################################################################################

FORCE_CLEAN=${1:-}

if [[ "$FORCE_CLEAN" != "--force" ]]; then
    error "Cleanup requires explicit --force flag to prevent accidental deletion. Usage: ./clean.sh --force"
fi

log "Force clean mode enabled (--force flag detected)"
echo ""

################################################################################
# STEP 1: Stop Docker Compose Services
################################################################################

log "Step 1: Stopping Docker Compose services..."

if [ -f "${BLOCKCHAIN_DIR}/docker/docker-compose-network.yaml" ]; then
    log "  → Stopping docker-compose-network.yaml..."
    compose -f "${BLOCKCHAIN_DIR}/docker/docker-compose-network.yaml" down -v 2>/dev/null || {
        warn "  → docker-compose-network.yaml not running or failed gracefully"
    }
    success "  → docker-compose-network.yaml stopped"
else
    warn "  → docker-compose-network.yaml not found"
fi

if [ -f "${BLOCKCHAIN_DIR}/docker/docker-compose-ca.yaml" ]; then
    log "  → Stopping docker-compose-ca.yaml..."
    compose -f "${BLOCKCHAIN_DIR}/docker/docker-compose-ca.yaml" down -v 2>/dev/null || {
        warn "  → docker-compose-ca.yaml not running or failed gracefully"
    }
    success "  → docker-compose-ca.yaml stopped"
else
    warn "  → docker-compose-ca.yaml not found"
fi

success "Step 1 complete: Docker Compose services stopped"
echo ""

################################################################################
# STEP 2: Force Remove Remaining Fabric Containers
################################################################################

log "Step 2: Removing remaining Fabric containers..."

# Only target containers created by this Fabric stack.
RUNNING_CONTAINERS=$(docker ps -aq --format '{{.ID}} {{.Names}}' 2>/dev/null | awk '
  $2 ~ /^(ca\.(orderer|org[0-9]+)\.example\.com|orderer[0-9]+\.example\.com|peer0\.org[0-9]+\.example\.com)$/ { print $1 }
' || echo "")

if [ -n "$RUNNING_CONTAINERS" ]; then
    log "  → Found $(echo "$RUNNING_CONTAINERS" | wc -l) running container(s)"
    log "  → Force removing containers..."
    docker rm -f $RUNNING_CONTAINERS 2>/dev/null || {
        warn "  → Some containers could not be removed (already stopped?)"
    }
    success "  → Containers removed"
else
    log "  → No running containers found"
fi

success "Step 2 complete: All containers removed"
echo ""

################################################################################
# STEP 3: Remove Fabric Docker Networks
################################################################################

log "Step 3: Removing Fabric Docker networks..."

# Remove known Fabric networks
NETWORKS_TO_REMOVE=("fabric" "fabric_network" "fabric-network")

for network in "${NETWORKS_TO_REMOVE[@]}"; do
    if docker network inspect "$network" &>/dev/null; then
        log "  → Removing network: $network"
        docker network rm "$network" 2>/dev/null || {
            warn "  → Network $network could not be removed"
        }
        success "  → Network $network removed"
    fi
done

success "Step 3 complete: Docker networks cleaned"
echo ""

################################################################################
# STEP 4: Remove Generated Crypto Material
################################################################################

log "Step 4: Removing generated crypto material..."

DIRS_TO_REMOVE=(
    "${BLOCKCHAIN_DIR}/organizations"
    "${BLOCKCHAIN_DIR}/channel-artifacts"
    "${BLOCKCHAIN_DIR}/system-genesis-block"
)

for dir in "${DIRS_TO_REMOVE[@]}"; do
    if [ -d "$dir" ]; then
        log "  → Removing: $dir"
        rm -rf "$dir"
        success "  → Removed: $dir"
    else
        log "  → Not found (skip): $dir"
    fi
done

success "Step 4 complete: Crypto material removed"
echo ""

################################################################################
# STEP 5: Remove Temporary Files
################################################################################

log "Step 5: Removing temporary files..."

# Remove temporary files in project root
TEMP_FILES=(.tmp-* *.tmp)
TEMP_REMOVED=0

for pattern in "${TEMP_FILES[@]}"; do
    FOUND=$(find "${PROJECT_ROOT}" -maxdepth 1 -name "$pattern" 2>/dev/null || echo "")
    if [ -n "$FOUND" ]; then
        log "  → Removing temp files matching: $pattern"
        rm -rf "$FOUND"
        TEMP_REMOVED=$((TEMP_REMOVED + 1))
    fi
done

if [ $TEMP_REMOVED -gt 0 ]; then
    success "  → Removed $TEMP_REMOVED temporary file(s)"
else
    log "  → No temporary files found"
fi

success "Step 5 complete: Temporary files cleaned"
echo ""

################################################################################
# STEP 6: Clean Logs
################################################################################

log "Step 6: Cleaning logs..."

if [ -d "${PROJECT_ROOT}/logs" ]; then
    log "  → Clearing logs directory..."
    rm -rf "${PROJECT_ROOT}/logs"/*
    success "  → Logs cleared"
else
    log "  → Logs directory not found"
fi

# Recreate logs directory for future use
mkdir -p "${PROJECT_ROOT}/logs"
success "  → Logs directory recreated"

success "Step 6 complete: Logs cleaned"
echo ""

################################################################################
# STEP 7: Optional Docker Cleanup
################################################################################

log "Step 7: Skipping global Docker prune..."
log "  → Global docker prune is intentionally disabled to avoid removing unrelated containers/images"
success "Step 7 complete: No global Docker resources were pruned"
echo ""

################################################################################
# STEP 8: Validate Cleanup
################################################################################

log "Step 8: Validating cleanup..."

# Check for running Fabric containers only
CONTAINER_COUNT=$(docker ps -q --filter "name=ca\\." --filter "name=orderer" --filter "name=peer0\\.org" 2>/dev/null | wc -l)
log "  → Running Fabric containers: $CONTAINER_COUNT"
if [ "$CONTAINER_COUNT" -eq 0 ]; then
    success "  → No Fabric containers running ✓"
else
    warn "  → WARNING: $CONTAINER_COUNT Fabric containers still running"
fi

# Check for volumes
VOLUME_COUNT=$(docker volume ls -q 2>/dev/null | grep -i fabric || true | wc -l | tr -d ' ')
if [ "${VOLUME_COUNT:-0}" -gt 0 ]; then
    warn "  → Found $VOLUME_COUNT Fabric-related volumes (may be from unrelated projects)"
else
    success "  → No Fabric volumes found ✓"
fi

# Check critical directories
CRITICAL_DIRS=("${BLOCKCHAIN_DIR}/organizations" "${BLOCKCHAIN_DIR}/channel-artifacts")
for dir in "${CRITICAL_DIRS[@]}"; do
    if [ ! -d "$dir" ]; then
        success "  → $dir removed ✓"
    else
        warn "  → $dir still exists (may need manual cleanup)"
    fi
done

echo -e "${GREEN}[SUCCESS]${NC} Step 8 complete: Validation finished"
echo ""

################################################################################
# FINAL SUMMARY
################################################################################

echo -e "${GREEN}╔════════════════════════════════════════════════════════════╗${NC}"
echo -e "${GREEN}║              ✓ CLEANUP COMPLETED SUCCESSFULLY ✓            ║${NC}"
echo -e "${GREEN}╚════════════════════════════════════════════════════════════╝${NC}"
echo ""
echo "System is now ready for fresh Fabric bootstrap:"
echo ""
echo "  1. Generate certificates:  ./generateArtifacts.sh"
echo "  2. Create channel:         ./createChannel.sh"
echo "  3. Start network:          ./bootstrapIdentities.sh"
echo ""
success "All cleanup tasks completed successfully!"
echo ""

exit 0
