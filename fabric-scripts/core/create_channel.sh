#!/bin/bash

################################################################################
# HYPERLEDGER FABRIC CHANNEL CREATION AND PEER JOIN SCRIPT
# Purpose: Create channel and join all 20 peer nodes
# Supports: 20-organization Fabric network
# Features: TLS validation, MSP checks, per-org validation, anchor peer updates
################################################################################

set -e
set -o pipefail
set -x

# Ensure script runs with sudo privileges
if [[ $EUID -ne 0 ]]; then
  if [[ "${FABRIC_SKIP_SUDO:-0}" == "1" ]]; then
    echo -e "\033[1;33m[WARN]\033[0m FABRIC_SKIP_SUDO=1 set; continuing without sudo"
  else
    echo -e "\033[1;33m[WARN]\033[0m This script requires sudo privileges for Docker operations"
    exec sudo "$0" "$@"
  fi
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
LOG_FILE="${LOGS_DIR}/create_channel_${TIMESTAMP}.log"

# Create logs directory if it doesn't exist
mkdir -p "${LOGS_DIR}"

# Redirect all output (stdout and stderr) to both terminal and log file
exec 1> >(tee -a "${LOG_FILE}")
exec 2>&1

log "=========================================="
log "CHANNEL CREATION AND PEER JOIN SCRIPT"
log "=========================================="
log "Start time: $(date)"
log "Logging to: ${LOG_FILE}"
log ""

log "Script configuration:"
log "  Project Root: $PROJECT_ROOT"
log "  Current Directory: $PWD"

if [[ "$PWD" != "$PROJECT_ROOT" ]]; then
  error "Run from project root: $PROJECT_ROOT. Example: ./fabric-scripts/core/create_channel.sh"
fi

success "Running from correct project root"
log ""

BIN_DIR="$PROJECT_ROOT/blockchain_network/binaries/bin"
LINUX_BIN_DIR="$BIN_DIR/linux-backup"
if [[ -d "$LINUX_BIN_DIR" ]]; then
  BIN_DIR="$LINUX_BIN_DIR"
fi
export PATH="$PATH:$BIN_DIR"
export FABRIC_CFG_PATH="$PROJECT_ROOT/blockchain_network/binaries/config"
if [[ ! -f "$FABRIC_CFG_PATH/core.yaml" ]]; then
  error "Fabric core.yaml not found: $FABRIC_CFG_PATH/core.yaml"
fi

################################################################################
# CONFIGURATION
################################################################################

log "Setting up configuration..."

CHANNEL_NAME="${CHANNEL_NAME:-${FABRIC_CHANNEL:-cpabechannel}}"
CHANNEL_PROFILE="ApplicationChannel"
ORDERER_HOST="localhost"
ORDERER_TLS_HOSTNAME="orderer1.example.com"
ORDERER_CA_CERT="$PROJECT_ROOT/blockchain_network/organizations/ordererOrganizations/example.com/orderers/orderer1.example.com/tls/ca.crt"
CHANNEL_TX_FILE="$PROJECT_ROOT/blockchain_network/channel-artifacts/channel.tx"
CHANNEL_BLOCK_FILE="$PROJECT_ROOT/blockchain_network/channel-artifacts/${CHANNEL_NAME}.block"
ARTIFACTS_DIR="$PROJECT_ROOT/blockchain_network/channel-artifacts"
ORG_ROOT="$PROJECT_ROOT/blockchain_network/organizations"

log "  Channel Name: $CHANNEL_NAME"
log "  Channel Profile: $CHANNEL_PROFILE"
log "  Orderer: $ORDERER_HOST"
log "  Orderer TLS Hostname: $ORDERER_TLS_HOSTNAME"
log "  Channel TX File: $CHANNEL_TX_FILE"
log "  Channel Block File: $CHANNEL_BLOCK_FILE"

# Port calculation function
get_peer_port() {
  local org_num=$1
  echo $((7051 + (org_num - 1) * 2000))
}

success "Configuration loaded"
log ""

################################################################################
# VALIDATE PREREQUISITES
################################################################################

log "Validating prerequisites..."

# Check fabric binaries
if ! command -v peer >/dev/null 2>&1; then
  error "peer CLI not found in PATH"
fi
success "  ✓ peer CLI found"

# Check channel artifacts
if [[ ! -f "$CHANNEL_TX_FILE" ]]; then
  error "Channel TX file not found: $CHANNEL_TX_FILE"
fi
success "  ✓ Channel TX file exists"

# Check orderer CA certificate
if [[ ! -f "$ORDERER_CA_CERT" ]]; then
  error "Orderer CA certificate not found: $ORDERER_CA_CERT"
fi
success "  ✓ Orderer CA certificate exists"

# Check channel artifacts directory
if [[ ! -d "$ARTIFACTS_DIR" ]]; then
  error "Channel artifacts directory not found: $ARTIFACTS_DIR"
fi
success "  ✓ Channel artifacts directory exists"

log ""

################################################################################
# VALIDATE ORG1 ADMIN CREDENTIALS
################################################################################

log "Validating Org1 admin credentials..."

ORG1_ADMIN_MSP="$ORG_ROOT/peerOrganizations/org1.example.com/users/Admin@org1.example.com/msp"
ORG1_PEER_TLS="$ORG_ROOT/peerOrganizations/org1.example.com/peers/peer0.org1.example.com/tls/ca.crt"

if [[ ! -d "$ORG1_ADMIN_MSP" ]]; then
  error "Org1 admin MSP not found: $ORG1_ADMIN_MSP"
fi
success "  ✓ Org1 admin MSP found"

if [[ ! -f "$ORG1_PEER_TLS" ]]; then
  error "Org1 peer TLS CA not found: $ORG1_PEER_TLS"
fi
success "  ✓ Org1 peer TLS CA found"

log ""

################################################################################
# SET ENVIRONMENT FOR ORG1
################################################################################

log "Setting environment for Org1 admin..."

export CORE_PEER_LOCALMSPID="Org1MSP"
export CORE_PEER_ADDRESS="localhost:7051"
export CORE_PEER_MSPCONFIGPATH="$ORG1_ADMIN_MSP"
export CORE_PEER_TLS_ROOTCERT_FILE="$ORG1_PEER_TLS"
export CORE_PEER_TLS_ENABLED="true"
export CORE_PEER_TLS_CERT_FILE="$ORG_ROOT/peerOrganizations/org1.example.com/peers/peer0.org1.example.com/tls/server.crt"
export CORE_PEER_TLS_KEY_FILE="$ORG_ROOT/peerOrganizations/org1.example.com/peers/peer0.org1.example.com/tls/server.key"

log "  CORE_PEER_LOCALMSPID: $CORE_PEER_LOCALMSPID"
log "  CORE_PEER_ADDRESS: $CORE_PEER_ADDRESS"
log "  CORE_PEER_MSPCONFIGPATH: $CORE_PEER_MSPCONFIGPATH"

success "Environment variables set for Org1"
log ""

################################################################################
# CREATE CHANNEL
################################################################################

echo "======================================================================"
echo ">>> CREATING CHANNEL: $CHANNEL_NAME"
echo "======================================================================"
log ""

log "Creating channel using Org1 admin..."
progress "Channel name: $CHANNEL_NAME"
progress "Orderer: $ORDERER_HOST:7050"

if ! peer channel create \
  -o "$ORDERER_HOST:7050" \
  -c "$CHANNEL_NAME" \
  --ordererTLSHostnameOverride "$ORDERER_TLS_HOSTNAME" \
  -f "$CHANNEL_TX_FILE" \
  --outputBlock "$CHANNEL_BLOCK_FILE" \
  --tls \
  --cafile "$ORDERER_CA_CERT"; then
  error "Failed to create channel"
fi

success "Channel creation command executed"
log ""

# Validate channel block was created
if [[ ! -f "$CHANNEL_BLOCK_FILE" ]]; then
  error "Channel block file not created: $CHANNEL_BLOCK_FILE"
fi

BLOCK_SIZE=$(stat -f%z "$CHANNEL_BLOCK_FILE" 2>/dev/null || stat -c%s "$CHANNEL_BLOCK_FILE")
if [[ "$BLOCK_SIZE" -lt 1000 ]]; then
  error "Channel block file appears invalid (size too small: $BLOCK_SIZE bytes)"
fi

success "✓ Channel block created successfully ($BLOCK_SIZE bytes)"
log ""

################################################################################
# JOIN PEERS TO CHANNEL (ALL 20 ORGANIZATIONS)
################################################################################

echo "======================================================================"
echo ">>> JOINING PEERS TO CHANNEL (20 ORGANIZATIONS)"
echo "======================================================================"
log ""

JOINED_COUNT=0

for org_num in $(seq 1 20); do
  ORG_NAME="org${org_num}"
  ORG_DOMAIN="${ORG_NAME}.example.com"
  PEER_NAME="peer0.$ORG_DOMAIN"
  PEER_PORT=$(get_peer_port $org_num)
  
  echo "======================================================================"
  echo ">>> JOINING ORG $org_num (peer0.org${org_num}) - $org_num/20"
  echo "======================================================================"
  log ""
  
  log "Step $org_num: Configuring environment for $ORG_NAME..."
  
  # Set environment for this org
  ORG_ADMIN_MSP="$ORG_ROOT/peerOrganizations/$ORG_DOMAIN/users/Admin@${ORG_DOMAIN}/msp"
  ORG_PEER_TLS="$ORG_ROOT/peerOrganizations/$ORG_DOMAIN/peers/$PEER_NAME/tls/ca.crt"
  ORG_PEER_CERT="$ORG_ROOT/peerOrganizations/$ORG_DOMAIN/peers/$PEER_NAME/tls/server.crt"
  ORG_PEER_KEY="$ORG_ROOT/peerOrganizations/$ORG_DOMAIN/peers/$PEER_NAME/tls/server.key"
  
  # Validate admin credentials exist
  if [[ ! -d "$ORG_ADMIN_MSP" ]]; then
    error "$ORG_NAME admin MSP not found: $ORG_ADMIN_MSP"
  fi
  
  if [[ ! -f "$ORG_PEER_TLS" ]]; then
    error "$ORG_NAME peer TLS CA not found: $ORG_PEER_TLS"
  fi
  
  # Set peer environment variables
  export CORE_PEER_LOCALMSPID="Org${org_num}MSP"
  export CORE_PEER_ADDRESS="localhost:${PEER_PORT}"
  export CORE_PEER_MSPCONFIGPATH="$ORG_ADMIN_MSP"
  export CORE_PEER_TLS_ROOTCERT_FILE="$ORG_PEER_TLS"
  export CORE_PEER_TLS_CERT_FILE="$ORG_PEER_CERT"
  export CORE_PEER_TLS_KEY_FILE="$ORG_PEER_KEY"
  
  log "  MSP ID: Org${org_num}MSP"
  log "  Peer Address: localhost:${PEER_PORT}"
  log "  MSP Path: $ORG_ADMIN_MSP"
  
  progress "Joining peer0.$ORG_DOMAIN to channel..."
  
  # Join channel
  if ! peer channel join -b "$CHANNEL_BLOCK_FILE"; then
    error "Failed to join peer0.$ORG_DOMAIN to channel"
  fi
  
  success "  ✓ peer0.${ORG_DOMAIN} joined channel"
  log ""
  
  # Verify join by listing channels
  progress "Verifying channel membership..."
  
  if ! CHANNEL_LIST=$(peer channel list 2>&1); then
    error "Failed to list channels for $ORG_NAME"
  fi
  
  if echo "$CHANNEL_LIST" | grep -q "$CHANNEL_NAME"; then
    success "  ✓ Channel $CHANNEL_NAME confirmed in peer0.${ORG_DOMAIN} list"
    JOINED_COUNT=$((JOINED_COUNT + 1))
  else
    error "Channel $CHANNEL_NAME not found in peer channel list for $ORG_NAME"
  fi
  
  log ""
done

if [[ "$JOINED_COUNT" -ne 20 ]]; then
  error "Expected 20 peers joined, but only $JOINED_COUNT succeeded"
fi

success "All 20 peers successfully joined channel $CHANNEL_NAME"
log ""

################################################################################
# UPDATE ANCHOR PEERS (ALL 20 ORGANIZATIONS)
################################################################################

echo "======================================================================"
echo ">>> UPDATING ANCHOR PEERS (20 ORGANIZATIONS)"
echo "======================================================================"
log ""

ANCHOR_COUNT=0

for org_num in $(seq 1 20); do
  ORG_NAME="org${org_num}"
  ORG_DOMAIN="${ORG_NAME}.example.com"
  PEER_NAME="peer0.$ORG_DOMAIN"
  PEER_PORT=$(get_peer_port $org_num)
  ANCHOR_TX_FILE="$ARTIFACTS_DIR/Org${org_num}MSPanchors.tx"
  
  progress "Updating anchor peers for Org$org_num ($org_num/20)..."
  
  # Validate anchor TX file exists
  if [[ ! -f "$ANCHOR_TX_FILE" ]]; then
    error "Anchor TX file not found: $ANCHOR_TX_FILE"
  fi
  
  # Set environment for this org
  ORG_ADMIN_MSP="$ORG_ROOT/peerOrganizations/$ORG_DOMAIN/users/Admin@${ORG_DOMAIN}/msp"
  ORG_PEER_TLS="$ORG_ROOT/peerOrganizations/$ORG_DOMAIN/peers/$PEER_NAME/tls/ca.crt"
  ORG_PEER_CERT="$ORG_ROOT/peerOrganizations/$ORG_DOMAIN/peers/$PEER_NAME/tls/server.crt"
  ORG_PEER_KEY="$ORG_ROOT/peerOrganizations/$ORG_DOMAIN/peers/$PEER_NAME/tls/server.key"
  
  # Set peer environment variables
  export CORE_PEER_LOCALMSPID="Org${org_num}MSP"
  export CORE_PEER_ADDRESS="localhost:${PEER_PORT}"
  export CORE_PEER_MSPCONFIGPATH="$ORG_ADMIN_MSP"
  export CORE_PEER_TLS_ROOTCERT_FILE="$ORG_PEER_TLS"
  export CORE_PEER_TLS_CERT_FILE="$ORG_PEER_CERT"
  export CORE_PEER_TLS_KEY_FILE="$ORG_PEER_KEY"
  
  # Update anchor peers
  if ! peer channel update \
    -o "$ORDERER_HOST:7050" \
    --ordererTLSHostnameOverride "$ORDERER_HOST" \
    -c "$CHANNEL_NAME" \
    -f "$ANCHOR_TX_FILE" \
    --tls \
    --cafile "$ORDERER_CA_CERT"; then
    error "Failed to update anchor peers for $ORG_NAME"
  fi
  
  success "  ✓ Anchor peers updated for $ORG_NAME"
  ANCHOR_COUNT=$((ANCHOR_COUNT + 1))
  log ""
done

if [[ "$ANCHOR_COUNT" -ne 20 ]]; then
  error "Expected 20 anchor peer updates, but only $ANCHOR_COUNT succeeded"
fi

success "All 20 organizations' anchor peers updated successfully"
log ""

################################################################################
# FINAL VERIFICATION (SAMPLE CHECK)
################################################################################

echo "======================================================================"
echo ">>> FINAL VERIFICATION"
echo "======================================================================"
log ""

log "Performing final verification on sample organizations..."

# Check org1
progress "Verifying Org1 channel membership..."
export CORE_PEER_LOCALMSPID="Org1MSP"
export CORE_PEER_ADDRESS="localhost:7051"
ORG1_ADMIN_MSP="$ORG_ROOT/peerOrganizations/org1.example.com/users/Admin@org1.example.com/msp"
ORG1_PEER_TLS="$ORG_ROOT/peerOrganizations/org1.example.com/peers/peer0.org1.example.com/tls/ca.crt"
export CORE_PEER_MSPCONFIGPATH="$ORG1_ADMIN_MSP"
export CORE_PEER_TLS_ROOTCERT_FILE="$ORG1_PEER_TLS"

if peer channel list 2>&1 | grep -q "$CHANNEL_NAME"; then
  success "  ✓ Org1 confirmed in channel $CHANNEL_NAME"
else
  error "Org1 not confirmed in channel $CHANNEL_NAME"
fi

# Check org20 (last org)
progress "Verifying Org20 channel membership..."
export CORE_PEER_LOCALMSPID="Org20MSP"
export CORE_PEER_ADDRESS="localhost:45051"
ORG20_ADMIN_MSP="$ORG_ROOT/peerOrganizations/org20.example.com/users/Admin@org20.example.com/msp"
ORG20_PEER_TLS="$ORG_ROOT/peerOrganizations/org20.example.com/peers/peer0.org20.example.com/tls/ca.crt"
export CORE_PEER_MSPCONFIGPATH="$ORG20_ADMIN_MSP"
export CORE_PEER_TLS_ROOTCERT_FILE="$ORG20_PEER_TLS"

if peer channel list 2>&1 | grep -q "$CHANNEL_NAME"; then
  success "  ✓ Org20 confirmed in channel $CHANNEL_NAME"
else
  error "Org20 not confirmed in channel $CHANNEL_NAME"
fi

log ""

################################################################################
# FINAL SUCCESS MESSAGE
################################################################################

echo "======================================================================"
echo ">>> CHANNEL CREATION AND PEER JOIN COMPLETED ✓"
echo "======================================================================"
log ""

log "Channel and Peer Join Summary:"
log "  ✓ Channel created: $CHANNEL_NAME"
log "  ✓ Channel block: $CHANNEL_BLOCK_FILE"
log "  ✓ 20 peers joined successfully"
log "  ✓ 20 anchor peers updated"
log "  ✓ All peers verified"
log "  ✓ Network ready for chaincode deployment"
log ""

log "Channel Information:"
log "  Name: $CHANNEL_NAME"
log "  Orderer: $ORDERER_HOST:7050"
log "  Number of peers: 20 (org1 through org20)"
log ""

log "Next steps:"
log "  1. Install chaincode on peers: peer lifecycle chaincode install <cc.tar.gz>"
log "  2. Approve chaincode: peer lifecycle chaincode approveformyorg ..."
log "  3. Commit chaincode: peer lifecycle chaincode commit ..."
log "  4. Invoke chaincode: peer chaincode invoke ..."
log ""

log "End time: $(date)"
log "Log file: $LOG_FILE"

success "CHANNEL READY FOR CHAINCODE DEPLOYMENT"
echo ""
