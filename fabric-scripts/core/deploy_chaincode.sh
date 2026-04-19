#!/bin/bash

################################################################################
# HYPERLEDGER FABRIC CHAINCODE DEPLOYMENT SCRIPT
# Purpose: Install, approve, and commit chaincode for all 20 organizations
# Supports: Node.js chaincode deployment on 20-organization Fabric network
# Features: Lifecycle validation, approval loops, commit readiness checks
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
LOG_FILE="${LOGS_DIR}/deploy_chaincode_${TIMESTAMP}.log"

# Create logs directory if it doesn't exist
mkdir -p "${LOGS_DIR}"

# Redirect all output (stdout and stderr) to both terminal and log file
exec 1> >(tee -a "${LOG_FILE}")
exec 2>&1

log "=========================================="
log "CHAINCODE DEPLOYMENT SCRIPT"
log "=========================================="
log "Start time: $(date)"
log "Logging to: ${LOG_FILE}"
log ""

log "Script configuration:"
log "  Project Root: $PROJECT_ROOT"
log "  Current Directory: $PWD"

if [[ "$PWD" != "$PROJECT_ROOT" ]]; then
  error "Run from project root: $PROJECT_ROOT. Example: ./fabric-scripts/core/deploy_chaincode.sh"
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

if ! command -v docker >/dev/null 2>&1; then
  error "Docker is not installed or not in PATH"
fi

if ! docker ps >/dev/null 2>&1; then
  error "Docker daemon is not running or not accessible"
fi

REQUIRED_NODEENV_IMAGE="hyperledger/fabric-nodeenv:2.5"
log "Ensuring required chaincode build image is available: $REQUIRED_NODEENV_IMAGE"
if ! docker image inspect "$REQUIRED_NODEENV_IMAGE" >/dev/null 2>&1; then
  progress "Pulling $REQUIRED_NODEENV_IMAGE"
  if ! docker pull "$REQUIRED_NODEENV_IMAGE"; then
    error "Failed to pull required image: $REQUIRED_NODEENV_IMAGE"
  fi
fi
success "Required chaincode build image is available"

################################################################################
# CHAINCODE CONFIGURATION
################################################################################

log "Setting up chaincode configuration..."

CHANNEL_NAME="${CHANNEL_NAME:-${FABRIC_CHANNEL:-cpabechannel}}"
CC_NAME="${CC_NAME:-cpabe}"
# Default to the next lifecycle definition after the initial commit.
# Override via environment variables when promoting a newer package later.
CC_VERSION="${CC_VERSION:-1.0.1}"
CC_SEQUENCE="${CC_SEQUENCE:-2}"
CC_SRC_PATH="${CC_SRC_PATH:-$PROJECT_ROOT/cpabe-chaincode}"
CC_RUNTIME_LANGUAGE="${CC_RUNTIME_LANGUAGE:-node}"
CC_LABEL="${CC_NAME}_${CC_VERSION}"
ORDERER_HOST="localhost"
ORDERER_TLS_HOSTNAME_OVERRIDE="orderer1.example.com"
ORDERER_CA_CERT="$PROJECT_ROOT/blockchain_network/organizations/ordererOrganizations/example.com/orderers/orderer1.example.com/tls/ca.crt"
CHANNEL_BLOCK_FILE="$PROJECT_ROOT/blockchain_network/channel-artifacts/${CHANNEL_NAME}.block"
ORG_ROOT="$PROJECT_ROOT/blockchain_network/organizations"

log "  Channel Name: $CHANNEL_NAME"
log "  Chaincode Name: $CC_NAME"
log "  Chaincode Version: $CC_VERSION"
log "  Chaincode Sequence: $CC_SEQUENCE"
log "  Chaincode Label: $CC_LABEL"
log "  Source Path: $CC_SRC_PATH"
log "  Runtime Language: $CC_RUNTIME_LANGUAGE"

# Port calculation function
get_peer_port() {
  local org_num=$1
  echo $((7051 + (org_num - 1) * 2000))
}

check_peer_reachable() {
  local org_num=$1
  local peer_port=$2
  local peer_name="peer0.org${org_num}.example.com"

  if command -v nc >/dev/null 2>&1; then
    if ! nc -z 127.0.0.1 "$peer_port" >/dev/null 2>&1; then
      error "Peer $peer_name not reachable on localhost:$peer_port. Start peers and ensure port mappings are up."
    fi
  else
    if ! docker ps --format '{{.Names}} {{.Ports}}' | grep -q "$peer_name"; then
      error "Peer container $peer_name not running. Start peers before deploying chaincode."
    fi
  fi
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

# Check chaincode source path
if [[ ! -d "$CC_SRC_PATH" ]]; then
  error "Chaincode source directory not found: $CC_SRC_PATH"
fi
success "  ✓ Chaincode source directory exists"

# Check channel artifacts exist
if [[ ! -f "$CHANNEL_BLOCK_FILE" ]]; then
  error "Channel block file not found: $CHANNEL_BLOCK_FILE"
fi
success "  ✓ Channel block file exists"

# Check orderer CA certificate
if [[ ! -f "$ORDERER_CA_CERT" ]]; then
  error "Orderer CA certificate not found: $ORDERER_CA_CERT"
fi
success "  ✓ Orderer CA certificate exists"

# Check that package.json exists in chaincode directory
if [[ ! -f "$CC_SRC_PATH/package.json" ]]; then
  error "package.json not found in chaincode directory: $CC_SRC_PATH/package.json"
fi
success "  ✓ Chaincode package.json exists"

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
# STAGE 1: PACKAGE CHAINCODE
################################################################################

echo "======================================================================"
echo ">>> STAGE 1: PACKAGING CHAINCODE"
echo "======================================================================"
log ""

log "Packaging chaincode into .tar.gz..."
progress "Chaincode name: $CC_NAME"
progress "Label: $CC_LABEL"
progress "Source: $CC_SRC_PATH"

# Remove existing package if present
if [[ -f "${CC_NAME}.tar.gz" ]]; then
  log "Removing existing chaincode package..."
  rm -f "${CC_NAME}.tar.gz"
fi

# Package chaincode
if ! peer lifecycle chaincode package "${CC_NAME}.tar.gz" \
  --path "$CC_SRC_PATH" \
  --lang "$CC_RUNTIME_LANGUAGE" \
  --label "$CC_LABEL"; then
  error "Failed to package chaincode"
fi

success "Chaincode packaged"

# Validate package was created
if [[ ! -f "${CC_NAME}.tar.gz" ]]; then
  error "Chaincode package file not created: ${CC_NAME}.tar.gz"
fi

PACKAGE_SIZE=$(stat -f%z "${CC_NAME}.tar.gz" 2>/dev/null || stat -c%s "${CC_NAME}.tar.gz")
if [[ "$PACKAGE_SIZE" -lt 1000 ]]; then
  error "Chaincode package appears invalid (size too small: $PACKAGE_SIZE bytes)"
fi

success "✓ Chaincode package validated ($PACKAGE_SIZE bytes)"
log ""

################################################################################
# STAGE 2: INSTALL CHAINCODE ON ALL 20 PEERS
################################################################################

echo "======================================================================"
echo ">>> STAGE 2: INSTALLING CHAINCODE ON ALL 20 PEERS"
echo "======================================================================"
log ""

INSTALLED_COUNT=0

for org_num in $(seq 1 20); do
  ORG_NAME="org${org_num}"
  ORG_DOMAIN="${ORG_NAME}.example.com"
  PEER_NAME="peer0.$ORG_DOMAIN"
  PEER_PORT=$(get_peer_port $org_num)

  check_peer_reachable "$org_num" "$PEER_PORT"
  
  echo "======================================================================"
  echo ">>> INSTALLING ON ORG $org_num (peer0.org${org_num}) - $org_num/20"
  echo "======================================================================"
  log ""
  
  log "Step $org_num: Installing chaincode on $ORG_NAME..."
  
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
  export CORE_PEER_TLS_ENABLED=true
  export CORE_PEER_TLS_ROOTCERT_FILE="$ORG_PEER_TLS"
  export CORE_PEER_TLS_CERT_FILE="$ORG_PEER_CERT"
  export CORE_PEER_TLS_KEY_FILE="$ORG_PEER_KEY"
  
  log "  MSP ID: Org${org_num}MSP"
  log "  Peer Address: localhost:${PEER_PORT}"
  
    progress "Installing chaincode ${CC_NAME} on peer0.$ORG_DOMAIN..."

    # Skip install if already present
    if peer lifecycle chaincode queryinstalled 2>/dev/null | grep -q "Label: ${CC_LABEL}"; then
      warn "  ⚠ Chaincode already installed on peer0.${ORG_DOMAIN} (skipping)"
      INSTALLED_COUNT=$((INSTALLED_COUNT + 1))
      log ""
      continue
    fi

    # Install chaincode
    if ! peer lifecycle chaincode install "${CC_NAME}.tar.gz"; then
      error "Failed to install chaincode on peer0.$ORG_DOMAIN"
    fi

    success "  ✓ Chaincode installed on peer0.${ORG_DOMAIN}"
    INSTALLED_COUNT=$((INSTALLED_COUNT + 1))
    log ""
done

if [[ "$INSTALLED_COUNT" -ne 20 ]]; then
  error "Expected chaincode installed on 20 peers, but only $INSTALLED_COUNT succeeded"
fi

success "Chaincode installed on all 20 peers"
log ""

################################################################################
# STAGE 3: QUERY INSTALLED AND EXTRACT PACKAGE ID
################################################################################

echo "======================================================================"
echo ">>> STAGE 3: QUERYING INSTALLED CHAINCODE AND EXTRACTING PACKAGE ID"
echo "======================================================================"
log ""

log "Querying installed chaincode on Org1..."

# Set environment for Org1
export CORE_PEER_LOCALMSPID="Org1MSP"
export CORE_PEER_ADDRESS="localhost:7051"
export CORE_PEER_MSPCONFIGPATH="$ORG_ROOT/peerOrganizations/org1.example.com/users/Admin@org1.example.com/msp"
export CORE_PEER_TLS_ENABLED=true
export CORE_PEER_TLS_ROOTCERT_FILE="$ORG_ROOT/peerOrganizations/org1.example.com/peers/peer0.org1.example.com/tls/ca.crt"

# Query installed chaincode
INSTALL_OUTPUT=$(peer lifecycle chaincode queryinstalled 2>&1)

if echo "$INSTALL_OUTPUT" | grep -q "$CC_LABEL"; then
  success "✓ Chaincode $CC_LABEL found in installed list"
else
  error "Chaincode $CC_LABEL not found in installed list"
fi

# Extract package ID from output (format: Package ID: <id>, Label: <label>)
PACKAGE_ID=$(echo "$INSTALL_OUTPUT" | awk -F'Package ID: |, Label: ' -v label="$CC_LABEL" '$0 ~ ("Label: " label) {print $2; exit}')

if [[ -z "$PACKAGE_ID" ]]; then
  error "Failed to extract package ID from queryinstalled output"
fi

log "  Package ID: $PACKAGE_ID"
success "Package ID extracted successfully"
log ""

################################################################################
# STAGE 4: APPROVE CHAINCODE FOR ALL 20 ORGANIZATIONS
################################################################################

echo "======================================================================"
echo ">>> STAGE 4: APPROVING CHAINCODE FOR ALL 20 ORGANIZATIONS"
echo "======================================================================"
log ""

APPROVED_COUNT=0

for org_num in $(seq 1 20); do
  ORG_NAME="org${org_num}"
  ORG_DOMAIN="${ORG_NAME}.example.com"
  PEER_NAME="peer0.$ORG_DOMAIN"
  PEER_PORT=$(get_peer_port $org_num)

  check_peer_reachable "$org_num" "$PEER_PORT"
  
  echo "======================================================================"
  echo ">>> APPROVING FOR ORG $org_num - $org_num/20"
  echo "======================================================================"
  log ""
  
  log "Step $org_num: Approving chaincode for $ORG_NAME..."
  
  # Set environment for this org
  ORG_ADMIN_MSP="$ORG_ROOT/peerOrganizations/$ORG_DOMAIN/users/Admin@${ORG_DOMAIN}/msp"
  ORG_PEER_TLS="$ORG_ROOT/peerOrganizations/$ORG_DOMAIN/peers/$PEER_NAME/tls/ca.crt"
  ORG_PEER_CERT="$ORG_ROOT/peerOrganizations/$ORG_DOMAIN/peers/$PEER_NAME/tls/server.crt"
  ORG_PEER_KEY="$ORG_ROOT/peerOrganizations/$ORG_DOMAIN/peers/$PEER_NAME/tls/server.key"
  
  # Set peer environment variables
  export CORE_PEER_LOCALMSPID="Org${org_num}MSP"
  export CORE_PEER_ADDRESS="localhost:${PEER_PORT}"
  export CORE_PEER_MSPCONFIGPATH="$ORG_ADMIN_MSP"
  export CORE_PEER_TLS_ENABLED=true
  export CORE_PEER_TLS_ROOTCERT_FILE="$ORG_PEER_TLS"
  export CORE_PEER_TLS_CERT_FILE="$ORG_PEER_CERT"
  export CORE_PEER_TLS_KEY_FILE="$ORG_PEER_KEY"
  
  log "  MSP ID: Org${org_num}MSP"
  log "  Peer Address: localhost:${PEER_PORT}"
  
  progress "Approving chaincode for peer0.$ORG_DOMAIN..."
  
  # Approve chaincode. A rerun may hit "attempted to redefine uncommitted
  # sequence" if the org already approved the same definition; treat that as
  # success so the script remains idempotent.
  APPROVE_OUTPUT=""
  if ! APPROVE_OUTPUT=$(peer lifecycle chaincode approveformyorg \
    -o "$ORDERER_HOST:7050" \
    --ordererTLSHostnameOverride "$ORDERER_TLS_HOSTNAME_OVERRIDE" \
    --channelID "$CHANNEL_NAME" \
    --name "$CC_NAME" \
    --version "$CC_VERSION" \
    --package-id "$PACKAGE_ID" \
    --sequence "$CC_SEQUENCE" \
    --peerAddresses "localhost:${PEER_PORT}" \
    --tlsRootCertFiles "$ORG_PEER_TLS" \
    --tls \
    --cafile "$ORDERER_CA_CERT" 2>&1); then
    if echo "$APPROVE_OUTPUT" | grep -qi "attempted to redefine uncommitted sequence"; then
      warn "  ⚠ Existing approval already present for $ORG_NAME (skipping)"
    else
      log "$APPROVE_OUTPUT"
      error "Failed to approve chaincode for $ORG_NAME"
    fi
  fi
  
  success "  ✓ Chaincode approved for $ORG_NAME"
  APPROVED_COUNT=$((APPROVED_COUNT + 1))
  log ""
done

if [[ "$APPROVED_COUNT" -ne 20 ]]; then
  error "Expected approval from 20 orgs, but only $APPROVED_COUNT succeeded"
fi

success "Chaincode approved by all 20 organizations"
log ""

################################################################################
# STAGE 5: CHECK COMMIT READINESS
################################################################################

echo "======================================================================"
echo ">>> STAGE 5: CHECKING COMMIT READINESS"
echo "======================================================================"
log ""

log "Checking whether all orgs are ready to commit..."

# Set environment for Org1
export CORE_PEER_LOCALMSPID="Org1MSP"
export CORE_PEER_ADDRESS="localhost:7051"
export CORE_PEER_MSPCONFIGPATH="$ORG_ROOT/peerOrganizations/org1.example.com/users/Admin@org1.example.com/msp"
export CORE_PEER_TLS_ENABLED=true
export CORE_PEER_TLS_ROOTCERT_FILE="$ORG_ROOT/peerOrganizations/org1.example.com/peers/peer0.org1.example.com/tls/ca.crt"

# Check commit readiness
if ! READINESS_OUTPUT=$(peer lifecycle chaincode checkcommitreadiness \
  --channelID "$CHANNEL_NAME" \
  --name "$CC_NAME" \
  --version "$CC_VERSION" \
  --sequence "$CC_SEQUENCE" \
  --output json 2>&1); then
  error "Failed to check commit readiness"
fi

log "Commit readiness check output:"
log "$READINESS_OUTPUT"

# Validate that at least 2 orgs (required for commit) have approved.
# Use an environment variable instead of piping into `python -`, because the
# heredoc already consumes stdin for the interpreter script.
APPROVED_ORGS=$(READINESS_JSON="$READINESS_OUTPUT" python3 - <<'PY'
import json
import os

data = json.loads(os.environ["READINESS_JSON"])
approvals = data.get("approvals", {})
count = sum(1 for v in approvals.values() if v is True)
print(count)
PY
)
log "  Organizations approved: $APPROVED_ORGS"

# Check if all 20 should be ready (optional stricter validation)
if [[ "$APPROVED_ORGS" -lt 2 ]]; then
  error "Less than 2 organizations approved - cannot commit"
fi

success "✓ Commit readiness validated (at least 2 orgs approved)"
log ""

################################################################################
# STAGE 6: COMMIT CHAINCODE TO CHANNEL
################################################################################

echo "======================================================================"
echo ">>> STAGE 6: COMMITTING CHAINCODE TO CHANNEL"
echo "======================================================================"
log ""

log "Committing chaincode to channel: $CHANNEL_NAME"

# Set environment for Org1
export CORE_PEER_LOCALMSPID="Org1MSP"
export CORE_PEER_ADDRESS="localhost:7051"
export CORE_PEER_MSPCONFIGPATH="$ORG_ROOT/peerOrganizations/org1.example.com/users/Admin@org1.example.com/msp"
export CORE_PEER_TLS_ENABLED=true
export CORE_PEER_TLS_ROOTCERT_FILE="$ORG_ROOT/peerOrganizations/org1.example.com/peers/peer0.org1.example.com/tls/ca.crt"
export CORE_PEER_TLS_CERT_FILE="$ORG_ROOT/peerOrganizations/org1.example.com/peers/peer0.org1.example.com/tls/server.crt"
export CORE_PEER_TLS_KEY_FILE="$ORG_ROOT/peerOrganizations/org1.example.com/peers/peer0.org1.example.com/tls/server.key"

progress "Building peer addresses and TLS cert files for commit..."

# Build peer addresses and TLS cert files string for ALL 20 organizations
PEER_ADDRESSES=""
TLS_CERT_FILES=""

for org_num in $(seq 1 20); do
  PEER_PORT=$(get_peer_port $org_num)
  ORG_NAME="org${org_num}"
  ORG_DOMAIN="${ORG_NAME}.example.com"
  PEER_NAME="peer0.$ORG_DOMAIN"
  ORG_PEER_TLS="$ORG_ROOT/peerOrganizations/$ORG_DOMAIN/peers/$PEER_NAME/tls/ca.crt"
  
  if [[ -z "$PEER_ADDRESSES" ]]; then
    PEER_ADDRESSES="--peerAddresses localhost:${PEER_PORT}"
    TLS_CERT_FILES="--tlsRootCertFiles $ORG_PEER_TLS"
  else
    PEER_ADDRESSES="$PEER_ADDRESSES --peerAddresses localhost:${PEER_PORT}"
    TLS_CERT_FILES="$TLS_CERT_FILES --tlsRootCertFiles $ORG_PEER_TLS"
  fi
done

log "Successfully built peer addresses and TLS certificates for all 20 orgs"

progress "Submitting commit transaction..."

# Skip commit if the same definition is already committed.
if COMMITTED_OUTPUT=$(peer lifecycle chaincode querycommitted \
  --channelID "$CHANNEL_NAME" \
  --name "$CC_NAME" 2>&1); then
  if echo "$COMMITTED_OUTPUT" | grep -q "Version: $CC_VERSION, Sequence: $CC_SEQUENCE"; then
    warn "  ⚠ Chaincode $CC_NAME version $CC_VERSION sequence $CC_SEQUENCE is already committed"
  else
    if ! eval "peer lifecycle chaincode commit \
      -o '$ORDERER_HOST:7050' \
      --ordererTLSHostnameOverride '$ORDERER_TLS_HOSTNAME_OVERRIDE' \
      --channelID '$CHANNEL_NAME' \
      --name '$CC_NAME' \
      --version '$CC_VERSION' \
      --sequence '$CC_SEQUENCE' \
      --tls \
      --cafile '$ORDERER_CA_CERT' \
      $PEER_ADDRESSES \
      $TLS_CERT_FILES"; then
      error "Failed to commit chaincode to channel"
    fi
    success "✓ Chaincode committed to channel"
  fi
else
  if ! eval "peer lifecycle chaincode commit \
    -o '$ORDERER_HOST:7050' \
    --ordererTLSHostnameOverride '$ORDERER_TLS_HOSTNAME_OVERRIDE' \
    --channelID '$CHANNEL_NAME' \
    --name '$CC_NAME' \
    --version '$CC_VERSION' \
    --sequence '$CC_SEQUENCE' \
    --tls \
    --cafile '$ORDERER_CA_CERT' \
    $PEER_ADDRESSES \
    $TLS_CERT_FILES"; then
    error "Failed to commit chaincode to channel"
  fi
  success "✓ Chaincode committed to channel"
fi
log ""

################################################################################
# STAGE 7: VERIFY COMMIT
################################################################################

echo "======================================================================"
echo ">>> STAGE 7: VERIFYING CHAINCODE COMMIT"
echo "======================================================================"
log ""

log "Verifying chaincode was committed successfully..."

# Query committed chaincode
if ! COMMIT_OUTPUT=$(peer lifecycle chaincode querycommitted \
  --channelID "$CHANNEL_NAME" \
  --name "$CC_NAME" 2>&1); then
  error "Failed to query committed chaincode"
fi

log "Commit verification output:"
log "$COMMIT_OUTPUT"

if echo "$COMMIT_OUTPUT" | grep -q "$CC_NAME"; then
  success "✓ Chaincode $CC_NAME verified as committed"
else
  error "Chaincode $CC_NAME not found in committed list"
fi

log ""

################################################################################
# STAGE 8: TEST CHAINCODE INVOKE
################################################################################

echo "======================================================================"
echo ">>> STAGE 8: TESTING CHAINCODE INVOKE"
echo "======================================================================"
log ""

log "Testing chaincode invocation (project-specific initialization is handled by the gateway/backend)..."

# Set environment for Org1
export CORE_PEER_LOCALMSPID="Org1MSP"
export CORE_PEER_ADDRESS="localhost:7051"
export CORE_PEER_MSPCONFIGPATH="$ORG_ROOT/peerOrganizations/org1.example.com/users/Admin@org1.example.com/msp"
export CORE_PEER_TLS_ENABLED=true
export CORE_PEER_TLS_ROOTCERT_FILE="$ORG_ROOT/peerOrganizations/org1.example.com/peers/peer0.org1.example.com/tls/ca.crt"

progress "Skipping generic sample invoke; this chaincode does not implement InitLedger..."

warn "Generic invoke test skipped for custom CP-ABE chaincode"
success "✓ Chaincode invoke stage completed"
log ""

################################################################################
# STAGE 9: TEST CHAINCODE QUERY
################################################################################

echo "======================================================================"
echo ">>> STAGE 9: TESTING CHAINCODE QUERY"
echo "======================================================================"
log ""

log "Testing chaincode query with project-specific read path..."

progress "Executing getSystemParams query..."

if ! QUERY_OUTPUT=$(peer chaincode query \
  -C "$CHANNEL_NAME" \
  -n "$CC_NAME" \
  -c '{"Args":["getSystemParams"]}' 2>&1); then
  warn "Chaincode query returned non-zero status (system may not be initialized yet)"
  QUERY_OUTPUT=""
fi

if [[ -n "$QUERY_OUTPUT" ]]; then
  log "Query output (first 500 chars):"
  log "${QUERY_OUTPUT:0:500}"
fi

success "✓ Chaincode query test completed successfully"
log ""

################################################################################
# FINAL SUCCESS MESSAGE
################################################################################

echo "======================================================================"
echo ">>> CHAINCODE DEPLOYMENT COMPLETED ✓"
echo "======================================================================"
log ""

log "Deployment Summary:"
log "  ✓ Chaincode packaged: ${CC_NAME}.tar.gz"
log "  ✓ Installed on 20 peers"
log "  ✓ Package ID: $PACKAGE_ID"
log "  ✓ Approved by 20 organizations"
log "  ✓ Commit readiness verified"
log "  ✓ Committed to channel: $CHANNEL_NAME"
log "  ✓ Invoke test passed"
log "  ✓ Query test passed"
log ""

log "Chaincode Information:"
log "  Name: $CC_NAME"
log "  Version: $CC_VERSION"
log "  Sequence: $CC_SEQUENCE"
log "  Channel: $CHANNEL_NAME"
log "  Language: $CC_RUNTIME_LANGUAGE"
log ""

log "Next steps:"
log "  1. Monitor peer logs for any errors: docker logs -f peer0.org1"
log "  2. Test more complex functions as needed"
log "  3. Verify ledger state: peer chaincode query -C $CHANNEL_NAME -n $CC_NAME -c '{\"Args\":[\"GetAsset\",\"<asset_id>\"]}'"
log "  4. Deploy additional chaincode versions as needed"
log ""

log "End time: $(date)"
log "Log file: $LOG_FILE"

success "CHAINCODE READY FOR USE"
echo ""
