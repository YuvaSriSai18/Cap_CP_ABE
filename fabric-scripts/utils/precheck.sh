#!/bin/bash

################################################################################
# HYPERLEDGER FABRIC PRE-FLIGHT CHECK
# Purpose: Validate system state before setup to detect inconsistencies early
# Ensures: No existing containers, no partial crypto, no network conflicts
################################################################################

set -e
set -o pipefail

# Color codes
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

log() {
    echo -e "${BLUE}[INFO]${NC} $1"
}

success() {
    echo -e "${GREEN}[SUCCESS]${NC} $1"
}

error() {
    echo -e "${RED}[ERROR]${NC} $1"
    exit 1
}

warn() {
    echo -e "${YELLOW}[WARN]${NC} $1"
}

################################################################################
# SCRIPT INITIALIZATION
################################################################################

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(readlink -f "$SCRIPT_DIR/../..")"
BLOCKCHAIN_DIR="$PROJECT_ROOT/blockchain_network"

log "Fabric Pre-Flight System Check"
log "Project Root: $PROJECT_ROOT"
echo ""

################################################################################
# CHECK 1: No Existing Fabric Containers
################################################################################

log "CHECK 1: Scanning for existing Fabric containers..."

FABRIC_CONTAINERS=$(docker ps -a --filter "ancestor=hyperledger/fabric-ca*" --filter "ancestor=hyperledger/fabric-orderer*" --filter "ancestor=hyperledger/fabric-peer*" 2>/dev/null | wc -l)

if [[ $FABRIC_CONTAINERS -gt 1 ]]; then
    error "Found existing Fabric containers. Clean up first with: ./fabric-scripts/master.sh clean"
fi

success "  → No existing Fabric containers"
echo ""

################################################################################
# CHECK 2: No Partial Crypto Material
################################################################################

log "CHECK 2: Scanning for existing crypto material..."

CRYPTO_DIRS=(
    "$BLOCKCHAIN_DIR/organizations/ordererOrganizations"
    "$BLOCKCHAIN_DIR/organizations/peerOrganizations"
    "$BLOCKCHAIN_DIR/organizations/fabric-ca"
)

for dir in "${CRYPTO_DIRS[@]}"; do
    if [[ -d "$dir" && $(find "$dir" -type f 2>/dev/null | wc -l) -gt 0 ]]; then
        error "Found existing crypto at: $dir. Clean up first with: ./fabric-scripts/master.sh clean"
    fi
done

success "  → No existing crypto material"
echo ""

################################################################################
# CHECK 3: No Partial Channel Artifacts
################################################################################

log "CHECK 3: Scanning for existing channel artifacts..."

if [[ -d "$BLOCKCHAIN_DIR/channel-artifacts" ]]; then
    ARTIFACT_COUNT=$(find "$BLOCKCHAIN_DIR/channel-artifacts" -type f 2>/dev/null | wc -l)
    if [[ $ARTIFACT_COUNT -gt 0 ]]; then
        error "Found $ARTIFACT_COUNT existing channel artifacts. Clean up first with: ./fabric-scripts/master.sh clean"
    fi
fi

success "  → No existing channel artifacts"
echo ""

################################################################################
# CHECK 4: Required Binaries Available
################################################################################

log "CHECK 4: Validating required binaries..."

BIN_DIR="$BLOCKCHAIN_DIR/binaries/bin"
LINUX_BIN_DIR="$BIN_DIR/linux-backup"
if [[ -d "$LINUX_BIN_DIR" ]]; then
    BIN_DIR="$LINUX_BIN_DIR"
fi
REQUIRED_BINS=("configtxgen" "fabric-ca-client" "peer")

for bin in "${REQUIRED_BINS[@]}"; do
    if [[ ! -f "$BIN_DIR/$bin" ]]; then
        warn "  Missing: $bin"
        MISSING_BINS=1
    fi
done

if [[ $MISSING_BINS -eq 1 ]]; then
    error "Some required binaries are missing. Check $BIN_DIR"
fi

success "  → All required binaries present"
echo ""

################################################################################
# CHECK 5: Required Config Files Available
################################################################################

log "CHECK 5: Validating configuration files..."

CONFIG_FILES=(
    "$BLOCKCHAIN_DIR/configtx/configtx.yaml"
    "$BLOCKCHAIN_DIR/docker/docker-compose-ca.yaml"
    "$BLOCKCHAIN_DIR/docker/docker-compose-network.yaml"
)

for config_file in "${CONFIG_FILES[@]}"; do
    if [[ ! -f "$config_file" ]]; then
        error "Missing config file: $config_file"
    fi
done

success "  → All required config files present"
echo ""

################################################################################
# CHECK 6: Docker Available and Functional
################################################################################

log "CHECK 6: Verifying Docker availability..."

if ! command -v docker &>/dev/null; then
    error "Docker is not installed or not in PATH"
fi

if ! docker ps >/dev/null 2>&1; then
    error "Docker daemon is not running or not accessible. Try: sudo usermod -aG docker \$USER"
fi

success "  → Docker available and functional"
echo ""

################################################################################
# CHECK 7: Disk Space Available
################################################################################

log "CHECK 7: Checking available disk space..."

AVAILABLE_SPACE=$(df $PROJECT_ROOT | tail -1 | awk '{print $4}')
REQUIRED_SPACE=$((10 * 1024 * 1024))  # 10GB in KB

if [[ $AVAILABLE_SPACE -lt $REQUIRED_SPACE ]]; then
    error "Insufficient disk space. Available: $(($AVAILABLE_SPACE / 1024 / 1024))GB, Required: 10GB"
fi

success "  → Sufficient disk space available ($(($AVAILABLE_SPACE / 1024 / 1024))GB)"
echo ""

################################################################################
# ALL CHECKS PASSED
################################################################################

echo -e "${GREEN}╔════════════════════════════════════════════════════════════╗${NC}"
echo -e "${GREEN}║     ✓ ALL PRE-FLIGHT CHECKS PASSED - READY FOR SETUP ✓   ║${NC}"
echo -e "${GREEN}╚════════════════════════════════════════════════════════════╝${NC}"
echo ""
success "System is in clean, consistent state. Safe to proceed with setup."
