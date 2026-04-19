#!/bin/bash

################################################################################
# HYPERLEDGER FABRIC ARTIFACT GENERATION SCRIPT
# Purpose: Generate all required artifacts (genesis block, channel tx, anchors)
# Supports: 20 organizations + orderer organization
# Features: Strict validation, comprehensive logging, error handling
################################################################################

set -e
set -o pipefail
set -x

# Ensure script runs with sudo privileges (optional for this script but for consistency)
if [[ $EUID -ne 0 ]]; then
  if [[ "${FABRIC_SKIP_SUDO:-0}" == "1" ]]; then
    echo -e "\033[1;33m[WARN]\033[0m FABRIC_SKIP_SUDO=1 set; continuing without sudo"
  else
    exec sudo "$0" "$@"
  fi
fi

SUDO_CMD=""
if [[ "${FABRIC_SKIP_SUDO:-0}" != "1" && $EUID -ne 0 ]]; then
  SUDO_CMD="sudo"
fi

# Global error handler
trap 'echo "[ERROR] Script failed at line ${LINENO} with exit code ${?}"; exit 1' ERR

# Color codes for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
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
    exit 1
}

warn() {
    echo -e "${YELLOW}[WARN]${NC} $1"
}

progress() {
    echo -e "${CYAN}[PROGRESS]${NC} $1"
}

################################################################################
# SCRIPT INITIALIZATION & LOGGING SETUP
################################################################################

SCRIPT_PATH="$(readlink -f "${BASH_SOURCE[0]}")"
SCRIPT_DIR="$(dirname "$SCRIPT_PATH")"
PROJECT_ROOT="$(readlink -f "$SCRIPT_DIR/../..")"

# Setup logging with timestamp
TIMESTAMP=$(date +"%Y%m%d_%H%M%S")
LOGS_DIR="${PROJECT_ROOT}/logs"
LOG_FILE="${LOGS_DIR}/generate_artifacts_${TIMESTAMP}.log"

# Create logs directory if it doesn't exist
mkdir -p "${LOGS_DIR}"

# Redirect all output (stdout and stderr) to both terminal and log file
exec 1> >(tee -a "${LOG_FILE}")
exec 2>&1

log "=========================================="
log "ARTIFACT GENERATION SCRIPT"
log "=========================================="
log "Start time: $(date)"
log "Logging to: ${LOG_FILE}"
log ""

log "Script configuration:"
log "  Project Root: $PROJECT_ROOT"
log "  Current Directory: $PWD"

if [[ "$PWD" != "$PROJECT_ROOT" ]]; then
  error "Run from project root: $PROJECT_ROOT. Example: ./fabric-scripts/core/generate_artifacts.sh"
fi

success "Running from correct project root"
log ""

################################################################################
# SETUP PATHS
################################################################################

log "Setting up directories..."

BIN_DIR="$PROJECT_ROOT/blockchain_network/binaries/bin"
LINUX_BIN_DIR="$BIN_DIR/linux-backup"
if [[ -d "$LINUX_BIN_DIR" ]]; then
  BIN_DIR="$LINUX_BIN_DIR"
fi
CONFIG_DIR="$PROJECT_ROOT/blockchain_network/configtx"
CONFIGTX_FILE="$CONFIG_DIR/configtx.yaml"
ORG_ROOT="$PROJECT_ROOT/blockchain_network/organizations"
ARTIFACTS_DIR="$PROJECT_ROOT/blockchain_network/channel-artifacts"
SYSTEM_GENESIS_DIR="$PROJECT_ROOT/blockchain_network/system-genesis-block"

log "  BIN_DIR: $BIN_DIR"
log "  CONFIG_DIR: $CONFIG_DIR"
log "  CONFIGTX_FILE: $CONFIGTX_FILE"
log "  ORG_ROOT: $ORG_ROOT"
log "  ARTIFACTS_DIR: $ARTIFACTS_DIR"
log "  SYSTEM_GENESIS_DIR: $SYSTEM_GENESIS_DIR"

# Add binaries to PATH
if [[ -d "$BIN_DIR" ]]; then
  export PATH="$BIN_DIR:$PATH"
  log "  Added $BIN_DIR to PATH"
fi

success "Directory paths configured"
log ""

################################################################################
# VALIDATE DEPENDENCIES
################################################################################

log "Validating dependencies..."

# Check configtxgen binary
if ! command -v configtxgen >/dev/null 2>&1; then
  error "configtxgen not found in PATH. Expected: $BIN_DIR/configtxgen"
fi
success "  ✓ configtxgen found"

# Check configtxlator (optional but useful)
if ! command -v configtxlator >/dev/null 2>&1; then
  warn "  configtxlator not found (optional)"
else
  success "  ✓ configtxlator found"
fi

log ""

################################################################################
# VALIDATE CONFIGTX.YAML
################################################################################

log "Validating configtx.yaml..."

if [[ ! -f "$CONFIGTX_FILE" ]]; then
  error "configtx.yaml not found: $CONFIGTX_FILE"
fi
success "  ✓ configtx.yaml found"

# Try to parse configtx.yaml (basic validation)
if ! grep -q "Organizations:" "$CONFIGTX_FILE"; then
  error "configtx.yaml appears invalid (missing Organizations section)"
fi
success "  ✓ configtx.yaml contains Organizations section"

if ! grep -q "Orderer:" "$CONFIGTX_FILE"; then
  error "configtx.yaml appears invalid (missing Orderer section)"
fi
success "  ✓ configtx.yaml contains Orderer section"

# Extract profile names dynamically from configtx.yaml
GENESIS_PROFILE="SystemChannel"
CHANNEL_PROFILE="ApplicationChannel"
CHANNEL_NAME="${CHANNEL_NAME:-${FABRIC_CHANNEL:-cpabechannel}}"

if ! grep -q "$GENESIS_PROFILE:" "$CONFIGTX_FILE"; then
  error "Extracted genesis profile not found: $GENESIS_PROFILE"
fi
success "  ✓ Genesis profile found: $GENESIS_PROFILE"

if ! grep -q "$CHANNEL_PROFILE:" "$CONFIGTX_FILE"; then
  error "Extracted channel profile not found: $CHANNEL_PROFILE"
fi
success "  ✓ Channel profile found: $CHANNEL_PROFILE"

log ""

################################################################################
# VALIDATE TLS CERTIFICATES (MUST BE CREATED BY BOOTSTRAP)
################################################################################

log "Validating TLS certificates exist (created by bootstrap phase)..."

ORDERER_TLS_PATH="$PROJECT_ROOT/blockchain_network/organizations/ordererOrganizations/example.com/orderers/orderer1.example.com/tls/server.crt"

if [[ ! -f "$ORDERER_TLS_PATH" ]]; then
  error "TLS certificates not found: $ORDERER_TLS_PATH"
  error ""
  error "ROOT CAUSE: bootstrap.sh has not been executed yet"
  error "bootstrap.sh creates all TLS certificates required by configtxgen"
  error ""
  error "CORRECT EXECUTION ORDER:"
  error "  1. clean.sh                   (remove old state)"
  error "  2. start_ca.sh                (start Certificate Authorities)"
  error "  3. bootstrap.sh               (register identities and create TLS certs) ← YOU ARE HERE"
  error "  4. generate_artifacts.sh      (uses TLS certs from step 3)"
  error "  5. start_orderers.sh, start_peers.sh, etc."
  error ""
  error "RESOLUTION:"
  error "  Run: ./fabric-scripts/master.sh setup"
  error "  OR manually run bootstrap.sh first: ./fabric-scripts/core/bootstrap.sh"
  exit 1
fi

success "  ✓ TLS certificate found: orderer1 server.crt"

# Verify at least a few more orderers and one peer
FOUND_ORDERER_CERTS=0
for idx in $(seq 1 5); do
  CERT_PATH="$PROJECT_ROOT/blockchain_network/organizations/ordererOrganizations/example.com/orderers/orderer${idx}.example.com/tls/server.crt"
  if [[ -f "$CERT_PATH" ]]; then
    FOUND_ORDERER_CERTS=$((FOUND_ORDERER_CERTS + 1))
  fi
done

if [[ $FOUND_ORDERER_CERTS -lt 5 ]]; then
  warn "  WARNING: Only found $FOUND_ORDERER_CERTS/5 orderer TLS certificates"
  warn "  bootstrap.sh may still be running or failed"
fi

success "  ✓ TLS certificates validation passed ($FOUND_ORDERER_CERTS orderers)"

log ""
log "NOTE: In CA-based Fabric setups:"
log "  1. TLS certificates are generated by Fabric CA during bootstrap"
log "  2. configtxgen requires TLS certificates for EtcdRaft consenters"
log "  3. generate_artifacts.sh MUST run AFTER bootstrap.sh"
log "  4. Execution order: Clean → CA → Bootstrap → Artifacts → Network"
log ""

################################################################################
# CREATE OUTPUT DIRECTORIES
################################################################################

log "Creating/validating output directories..."

# Create channel artifacts directory
if [[ ! -d "$ARTIFACTS_DIR" ]]; then
  progress "Creating channel artifacts directory: $ARTIFACTS_DIR"
  $SUDO_CMD mkdir -p "$ARTIFACTS_DIR"
  success "  ✓ Channel artifacts directory created"
else
  log "  Channel artifacts directory already exists"
fi

# Create system genesis block directory
if [[ ! -d "$SYSTEM_GENESIS_DIR" ]]; then
  progress "Creating system genesis block directory: $SYSTEM_GENESIS_DIR"
  $SUDO_CMD mkdir -p "$SYSTEM_GENESIS_DIR"
  success "  ✓ System genesis block directory created"
else
  log "  System genesis block directory already exists"
fi

# Verify directories are writable
if ! $SUDO_CMD touch "$ARTIFACTS_DIR/.write-test.$$" 2>/dev/null; then
  error "Channel artifacts directory is not writable: $ARTIFACTS_DIR"
fi
$SUDO_CMD rm -f "$ARTIFACTS_DIR/.write-test.$$"
success "  ✓ Channel artifacts directory is writable"

if ! $SUDO_CMD touch "$SYSTEM_GENESIS_DIR/.write-test.$$" 2>/dev/null; then
  error "System genesis block directory is not writable: $SYSTEM_GENESIS_DIR"
fi
$SUDO_CMD rm -f "$SYSTEM_GENESIS_DIR/.write-test.$$"
success "  ✓ System genesis block directory is writable"

log ""

################################################################################
# CLEAN UP OLD ARTIFACTS (OPTIONAL)
################################################################################

log "Cleaning up old artifacts..."

if [[ -f "$SYSTEM_GENESIS_DIR/genesis.block" ]]; then
  progress "Removing old genesis.block"
  $SUDO_CMD rm -f "$SYSTEM_GENESIS_DIR/genesis.block"
  success "  ✓ Old genesis.block removed"
fi

if [[ -f "$ARTIFACTS_DIR/channel.tx" ]]; then
  progress "Removing old channel.tx"
  $SUDO_CMD rm -f "$ARTIFACTS_DIR/channel.tx"
  success "  ✓ Old channel.tx removed"
fi

# Clean up old anchor files
for org_num in $(seq 1 20); do
  ANCHOR_FILE="$ARTIFACTS_DIR/Org${org_num}MSPanchors.tx"
  if [[ -f "$ANCHOR_FILE" ]]; then
    $SUDO_CMD rm -f "$ANCHOR_FILE"
  fi
done
success "  ✓ Old anchor peer transaction files removed"

log ""

################################################################################
# GENERATE GENESIS BLOCK
################################################################################

echo "======================================================================"
echo ">>> GENERATING GENESIS BLOCK"
echo "======================================================================"
log ""

log "Executing configtxgen for genesis block..."
log "  Profile: $GENESIS_PROFILE"
log "  Channel: system-channel"
log "  Output: $SYSTEM_GENESIS_DIR/genesis.block"

progress "Running configtxgen..."

export FABRIC_CFG_PATH="$CONFIG_DIR"
if ! FABRIC_CFG_PATH="$CONFIG_DIR" configtxgen \
  -profile "$GENESIS_PROFILE" \
  -channelID system-channel \
  -outputBlock "$SYSTEM_GENESIS_DIR/genesis.block"; then
  error "Failed to generate genesis block"
fi

success "Genesis block generation completed"

# Validate genesis block was created
if [[ ! -f "$SYSTEM_GENESIS_DIR/genesis.block" ]]; then
  error "genesis.block was not created: $SYSTEM_GENESIS_DIR/genesis.block"
fi

GENESIS_SIZE=$(stat -f%z "$SYSTEM_GENESIS_DIR/genesis.block" 2>/dev/null || stat -c%s "$SYSTEM_GENESIS_DIR/genesis.block")
if [[ "$GENESIS_SIZE" -lt 1000 ]]; then
  error "genesis.block appears to be invalid (file size too small: $GENESIS_SIZE bytes)"
fi

success "✓ genesis.block validated (size: $GENESIS_SIZE bytes)"
log ""

################################################################################
# GENERATE CHANNEL TRANSACTION
################################################################################

echo "======================================================================"
echo ">>> GENERATING CHANNEL TRANSACTION"
echo "======================================================================"
log ""

log "Executing configtxgen for channel transaction..."
log "  Profile: $CHANNEL_PROFILE"
log "  Channel: $CHANNEL_NAME"
log "  Output: $ARTIFACTS_DIR/channel.tx"

progress "Running configtxgen..."

if ! FABRIC_CFG_PATH="$CONFIG_DIR" configtxgen \
  -profile "$CHANNEL_PROFILE" \
  -outputCreateChannelTx "$ARTIFACTS_DIR/channel.tx" \
  -channelID "$CHANNEL_NAME"; then
  error "Failed to generate channel transaction"
fi

success "Channel transaction generation completed"

# Validate channel.tx was created
if [[ ! -f "$ARTIFACTS_DIR/channel.tx" ]]; then
  error "channel.tx was not created: $ARTIFACTS_DIR/channel.tx"
fi

CHANNEL_TX_SIZE=$(stat -f%z "$ARTIFACTS_DIR/channel.tx" 2>/dev/null || stat -c%s "$ARTIFACTS_DIR/channel.tx")
if [[ "$CHANNEL_TX_SIZE" -lt 500 ]]; then
  error "channel.tx appears to be invalid (file size too small: $CHANNEL_TX_SIZE bytes)"
fi

success "✓ channel.tx validated (size: $CHANNEL_TX_SIZE bytes)"
log ""

################################################################################
# GENERATE ANCHOR PEER TRANSACTIONS
################################################################################

echo "======================================================================"
echo ">>> GENERATING ANCHOR PEER TRANSACTIONS (20 orgs)"
echo "======================================================================"
log ""

log "Executing configtxgen for anchor peer transactions..."

ANCHOR_SUCCESS=0
for org_num in $(seq 1 20); do
  ORG_NAME="Org${org_num}"
  ORG_MSP="${ORG_NAME}MSP"
  ANCHOR_FILE="$ARTIFACTS_DIR/${ORG_MSP}anchors.tx"

  progress "[$org_num/20] Generating anchor peer update for $ORG_NAME..."

  if ! FABRIC_CFG_PATH="$CONFIG_DIR" configtxgen \
    -profile "$CHANNEL_PROFILE" \
    -outputAnchorPeersUpdate "$ANCHOR_FILE" \
    -channelID "$CHANNEL_NAME" \
    -asOrg "$ORG_MSP"; then
    error "Failed to generate anchor peer update for $ORG_NAME"
  fi

  # Validate anchor file was created
  if [[ ! -f "$ANCHOR_FILE" ]]; then
    error "Anchor peer file not created for $ORG_NAME: $ANCHOR_FILE"
  fi

  # Validate file size
  ANCHOR_SIZE=$(stat -f%z "$ANCHOR_FILE" 2>/dev/null || stat -c%s "$ANCHOR_FILE")
  if [[ "$ANCHOR_SIZE" -lt 200 ]]; then
    error "Anchor file for $ORG_NAME appears invalid (file size too small: $ANCHOR_SIZE bytes)"
  fi

  success "  ✓ $ORG_NAME anchor peer tx created ($ANCHOR_SIZE bytes)"
  ANCHOR_SUCCESS=$((ANCHOR_SUCCESS + 1))
done

success "All $ANCHOR_SUCCESS anchor peer transactions generated successfully"
log ""

################################################################################
# COMPREHENSIVE OUTPUT VALIDATION
################################################################################

echo "======================================================================"
echo ">>> VALIDATING ALL GENERATED ARTIFACTS"
echo "======================================================================"
log ""

log "Validating genesis block..."
if [[ ! -f "$SYSTEM_GENESIS_DIR/genesis.block" ]]; then
  error "genesis.block missing"
fi
success "  ✓ genesis.block exists"

log "Validating channel transaction..."
if [[ ! -f "$ARTIFACTS_DIR/channel.tx" ]]; then
  error "channel.tx missing"
fi
success "  ✓ channel.tx exists"

log "Validating anchor peer transactions..."
ANCHOR_COUNT=0
for org_num in $(seq 1 20); do
  ORG_MSP="Org${org_num}MSP"
  ANCHOR_FILE="$ARTIFACTS_DIR/${ORG_MSP}anchors.tx"

  if [[ ! -f "$ANCHOR_FILE" ]]; then
    error "Anchor file missing for Org$org_num: $ANCHOR_FILE"
  fi

  ANCHOR_COUNT=$((ANCHOR_COUNT + 1))
done

success "  ✓ All 20 anchor peer transaction files exist"

log "Validating artifact directory contents..."
TOTAL_ARTIFACTS=$((1 + 1 + ANCHOR_COUNT))
log "  Total artifacts generated: $TOTAL_ARTIFACTS"

# List all generated artifacts
log ""
log "Generated artifacts:"
log "  Genesis Block:"
ls -lh "$SYSTEM_GENESIS_DIR/genesis.block" | awk '{print "    " $9 " (" $5 ")"}'

log "  Channel Artifacts:"
ls -lh "$ARTIFACTS_DIR/" | grep -E "\.tx$" | awk '{print "    " $9 " (" $5 ")"}'

log ""

################################################################################
# FINAL SUCCESS SUMMARY
################################################################################

echo "======================================================================"
echo ">>> ARTIFACT GENERATION COMPLETED SUCCESSFULLY ✓"
echo "======================================================================"
log ""

log "Summary of generated artifacts:"
log "  ✓ Genesis block: system-genesis-block/genesis.block"
log "  ✓ Channel transaction: channel-artifacts/channel.tx"
log "  ✓ Anchor peer transactions: 20 org MSPanchors.tx files"
log "  ✓ Total artifacts: $(ls -1 $ARTIFACTS_DIR/*.tx 2>/dev/null | wc -l) transaction files + 1 genesis block"
log ""

log "Artifact locations:"
log "  → Genesis: $SYSTEM_GENESIS_DIR/genesis.block"
log "  → Channel Artifacts: $ARTIFACTS_DIR/"
log ""

log "End time: $(date)"
log "Log file: $LOG_FILE"

success "ARTIFACT GENERATION COMPLETE - READY FOR CHANNEL CREATION"
echo ""
