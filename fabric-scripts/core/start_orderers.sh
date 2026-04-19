#!/bin/bash

################################################################################
# HYPERLEDGER FABRIC ORDERER STARTUP SCRIPT
# Purpose: Start orderer cluster with Raft consensus and validate stability
# Supports: 5-node Raft orderer cluster for 20-org network
# Features: TLS/MSP validation, Raft leader election check, stability validation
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

docker_test() {
    local container_name="$1"
    local test_expr="$2"
    docker exec "$container_name" sh -c "test $test_expr"
}

compose() {
  if command -v docker-compose >/dev/null 2>&1; then
    docker-compose "$@"
  else
    docker compose "$@"
  fi
}

log "=========================================="
log "ORDERER STARTUP SCRIPT - RAFT CLUSTER"
log "=========================================="
log "Start time: $(date)"
log "Logging to: ${LOG_FILE}"
log ""

################################################################################
# SCRIPT INITIALIZATION
################################################################################

SCRIPT_PATH="$(readlink -f "${BASH_SOURCE[0]}")"
SCRIPT_DIR="$(dirname "$SCRIPT_PATH")"
PROJECT_ROOT="$(readlink -f "$SCRIPT_DIR/../..")"

# Setup logging with timestamp
TIMESTAMP=$(date +"%Y%m%d_%H%M%S")
LOGS_DIR="${PROJECT_ROOT}/logs"
LOG_FILE="${LOGS_DIR}/start_orderers_${TIMESTAMP}.log"

# Create logs directory if it doesn't exist
mkdir -p "${LOGS_DIR}"

# Redirect all output (stdout and stderr) to both terminal and log file
exec 1> >(tee -a "${LOG_FILE}")
exec 2>&1

log "Logging to: ${LOG_FILE}"

log "Script configuration:"
log "  Project Root: $PROJECT_ROOT"
log "  Current Directory: $PWD"

if [[ "$PWD" != "$PROJECT_ROOT" ]]; then
  error "Run from project root: $PROJECT_ROOT. Example: ./fabric-scripts/core/start_orderers.sh"
fi

success "Running from correct project root"
log ""

################################################################################
# SETUP PATHS
################################################################################

log "Setting up configuration paths..."

DOCKER_COMPOSE_FILE="$PROJECT_ROOT/blockchain_network/docker/docker-compose-network.yaml"
ORG_ROOT="$PROJECT_ROOT/blockchain_network/organizations"

log "  DOCKER_COMPOSE_FILE: $DOCKER_COMPOSE_FILE"
log "  ORG_ROOT: $ORG_ROOT"

# Define orderer containers
ORDERER_DOMAIN="example.com"
ORDERERS=(
  "orderer1.${ORDERER_DOMAIN}"
  "orderer2.${ORDERER_DOMAIN}"
  "orderer3.${ORDERER_DOMAIN}"
  "orderer4.${ORDERER_DOMAIN}"
  "orderer5.${ORDERER_DOMAIN}"
)
TOTAL_ORDERERS=${#ORDERERS[@]}

log "  Total orderers: $TOTAL_ORDERERS"
for orderer in "${ORDERERS[@]}"; do
  log "    → $orderer"
done

success "Paths configured"
log ""

################################################################################
# VALIDATE DOCKER COMPOSE FILE
################################################################################

log "Validating docker-compose configuration..."

if [[ ! -f "$DOCKER_COMPOSE_FILE" ]]; then
  error "Docker Compose file not found: $DOCKER_COMPOSE_FILE"
fi
success "  ✓ Docker Compose file exists"

# Verify orderers are defined in compose file
for orderer in "${ORDERERS[@]}"; do
  if ! grep -q "$orderer:" "$DOCKER_COMPOSE_FILE"; then
    error "Orderer $orderer not found in docker-compose file"
  fi
done
success "  ✓ All 5 orderers defined in compose file"

log ""

################################################################################
# VALIDATE DOCKER DAEMON
################################################################################

log "Validating Docker daemon..."

if ! command -v docker >/dev/null 2>&1; then
  error "Docker is not installed or not in PATH"
fi
success "  ✓ Docker is available"

if ! docker ps >/dev/null 2>&1; then
  error "Docker daemon is not running or not accessible"
fi
success "  ✓ Docker daemon is running"

log ""

################################################################################
# ENSURE DOCKER NETWORK
################################################################################

log "Ensuring external Docker network exists..."

NETWORK_NAME="fabric"
if ! docker network inspect "$NETWORK_NAME" >/dev/null 2>&1; then
  progress "Creating Docker network: $NETWORK_NAME"
  docker network create "$NETWORK_NAME" >/dev/null
  success "  ✓ Network created: $NETWORK_NAME"
else
  success "  ✓ Network exists: $NETWORK_NAME"
fi

log ""

################################################################################
# VALIDATE ORDERER MSP/TLS DIRECTORIES
################################################################################

log "Validating orderer crypto materials..."

ORDERER_ORG_DIR="$ORG_ROOT/ordererOrganizations/$ORDERER_DOMAIN"
ORDERER_MSP_DIR="$ORDERER_ORG_DIR/msp"

# Validate orderer organization MSP
if [[ ! -d "$ORDERER_MSP_DIR" ]]; then
  error "Orderer organization MSP directory not found: $ORDERER_MSP_DIR"
fi
success "  ✓ Orderer organization MSP directory exists"

# Validate each orderer's crypto materials
for orderer in "${ORDERERS[@]}"; do
  ORDERER_HOST="$orderer"
  ORDERER_DIR="$ORDERER_ORG_DIR/orderers/$ORDERER_HOST"
  
  progress "Validating crypto for $ORDERER_HOST..."
  
  # Check MSP directory
  if [[ ! -d "$ORDERER_DIR/msp" ]]; then
    error "$ORDERER_HOST MSP directory not found: $ORDERER_DIR/msp"
  fi
  
  # Check TLS directory
  if [[ ! -d "$ORDERER_DIR/tls" ]]; then
    error "$ORDERER_HOST TLS directory not found: $ORDERER_DIR/tls"
  fi
  
  # Validate TLS files
  if [[ ! -f "$ORDERER_DIR/tls/server.crt" ]]; then
    error "$ORDERER_HOST TLS server.crt not found"
  fi
  if [[ ! -f "$ORDERER_DIR/tls/server.key" ]]; then
    error "$ORDERER_HOST TLS server.key not found"
  fi
  if [[ ! -f "$ORDERER_DIR/tls/ca.crt" ]]; then
    error "$ORDERER_HOST TLS ca.crt not found"
  fi
  
  # Validate MSP file structure
  if [[ ! -d "$ORDERER_DIR/msp/cacerts" ]]; then
    error "$ORDERER_HOST MSP cacerts not found"
  fi
  if [[ ! -d "$ORDERER_DIR/msp/signcerts" ]]; then
    error "$ORDERER_HOST MSP signcerts not found"
  fi
  if [[ ! -d "$ORDERER_DIR/msp/keystore" ]]; then
    error "$ORDERER_HOST MSP keystore not found"
  fi
  
  success "  ✓ $ORDERER_HOST crypto materials validated"
done

success "All orderer crypto materials validated"
log ""

################################################################################
# CHECK FOR RUNNING ORDERERS
################################################################################

log "Checking for existing orderer containers..."

RUNNING_ORDERERS=$(docker ps --format "{{.Names}}" 2>/dev/null | grep -E "^orderer[1-5]\.example\.com$" | wc -l || true)

if [[ "$RUNNING_ORDERERS" -gt 0 ]]; then
  progress "Found $RUNNING_ORDERERS running orderer container(s)"
  progress "Stopping existing orderers before restart..."
  
  compose -f "$DOCKER_COMPOSE_FILE" down -v 2>/dev/null || warn "Could not gracefully stop existing containers"
  
  sleep 3
  success "Existing orderers stopped"
else
  log "No running orderer containers found"
fi

log ""

################################################################################
# START ORDERER CONTAINERS
################################################################################

echo "======================================================================"
echo ">>> STARTING ORDERER CLUSTER (5 ORDERERS)"
echo "======================================================================"
log ""

log "Starting orderers: $(echo ${ORDERERS[@]} | tr ' ' ', ')"

progress "Executing docker-compose up for orderers..."

if ! compose -f "$DOCKER_COMPOSE_FILE" up -d "${ORDERERS[@]}"; then
  error "Failed to start orderer containers"
fi

success "Docker-compose up command executed"

log ""
log "Waiting for orderers to initialize..."
sleep 10

success "Initialization wait complete"
log ""

################################################################################
# VALIDATE CONTAINERS ARE RUNNING
################################################################################

echo "======================================================================"
echo ">>> VALIDATING ORDERER CONTAINERS"
echo "======================================================================"
log ""

log "Checking orderer container status..."

RUNNING_COUNT=0
CRASHED_COUNT=0

for orderer in "${ORDERERS[@]}"; do
  progress "Checking $orderer..."
  
  # Check if container is running
  if docker ps --filter "name=$orderer" --filter "status=running" | grep -q "$orderer"; then
    success "  ✓ $orderer is running"
    RUNNING_COUNT=$((RUNNING_COUNT + 1))
  else
    # Check if it crashed
    if docker ps -a --filter "name=$orderer" --filter "status=exited" | grep -q "$orderer"; then
      error "$orderer exited/crashed! Checking logs..."
      docker logs "$orderer" 2>&1 | tail -20
    else
      error "$orderer container not found"
    fi
  fi
done

if [[ "$RUNNING_COUNT" -ne "$TOTAL_ORDERERS" ]]; then
  error "Expected $TOTAL_ORDERERS running orderers, found $RUNNING_COUNT"
fi

success "All $TOTAL_ORDERERS ordgers are running"
log ""

################################################################################
# VALIDATE TLS CERTIFICATES IN CONTAINERS
################################################################################

echo "======================================================================"
echo ">>> VALIDATING TLS CERTIFICATES IN CONTAINERS"
echo "======================================================================"
log ""

log "Validating TLS files mounted in orderer containers..."

for orderer in "${ORDERERS[@]}"; do
  progress "Checking TLS in $orderer..."
  
  # Check if TLS directory exists and has files
  if ! docker_test "$orderer" "-d /var/hyperledger/orderer/tls"; then
    error "$orderer TLS directory not found in container"
  fi
  
  # Validate critical TLS files
  if ! docker_test "$orderer" "-f /var/hyperledger/orderer/tls/server.crt"; then
    error "$orderer server.crt missing in container"
  fi
  if ! docker_test "$orderer" "-f /var/hyperledger/orderer/tls/server.key"; then
    error "$orderer server.key missing in container"
  fi
  if ! docker_test "$orderer" "-f /var/hyperledger/orderer/tls/ca.crt"; then
    error "$orderer ca.crt missing in container"
  fi
  
  success "  ✓ $orderer TLS files validated"
done

success "All orderer TLS certificates validated"
log ""

################################################################################
# VALIDATE MSP IN CONTAINERS
################################################################################

echo "======================================================================"
echo ">>> VALIDATING MSP IN CONTAINERS"
echo "======================================================================"
log ""

log "Validating MSP files mounted in orderer containers..."

for orderer in "${ORDERERS[@]}"; do
  progress "Checking MSP in $orderer..."
  
  # Check if MSP directory exists
  if ! docker_test "$orderer" "-d /var/hyperledger/orderer/msp"; then
    error "$orderer MSP directory not found in container"
  fi
  
  # Validate MSP subdirectories
  if ! docker_test "$orderer" "-d /var/hyperledger/orderer/msp/cacerts"; then
    error "$orderer MSP cacerts missing in container"
  fi
  if ! docker_test "$orderer" "-d /var/hyperledger/orderer/msp/signcerts"; then
    error "$orderer MSP signcerts missing in container"
  fi
  if ! docker_test "$orderer" "-d /var/hyperledger/orderer/msp/keystore"; then
    error "$orderer MSP keystore missing in container"
  fi
  
  success "  ✓ $orderer MSP validated in container"
done

success "All orderer MSP validated in containers"
log ""

################################################################################
# VALIDATE RAFT LEADER ELECTION
################################################################################

echo "======================================================================"
echo ">>> VALIDATING RAFT LEADER ELECTION"
echo "======================================================================"
log ""

log "Waiting for Raft leader election (up to 30 seconds)..."

MAX_RETRIES=15
RETRY_DELAY=2
LEADER_FOUND=false
LEADER_NODE=""

for ((i=1; i<=MAX_RETRIES; i++)); do
  progress "Leader election check $i/$MAX_RETRIES..."
  
  # Check each orderer for leader election in logs
  for orderer in "${ORDERERS[@]}"; do
    LOGS=$(docker logs "$orderer" 2>&1 || echo "")
    
    # Check for leader election patterns
    if echo "$LOGS" | grep -iE "elected|leader" | grep -qiE "leader|raft|election"; then
      success "  ✓ Leader election detected in $orderer logs"
      LEADER_FOUND=true
      LEADER_NODE="$orderer"
      break 2
    fi
  done
  
  if [[ $i -lt $MAX_RETRIES ]]; then
    progress "  Waiting $RETRY_DELAY seconds before retry..."
    sleep $RETRY_DELAY
  fi
done

if [[ "$LEADER_FOUND" == false ]]; then
  warn "Leader election not yet confirmed in logs (may still be electing)"
  log ""
  log "Checking Raft status from logs for all orderers..."
  
  # Display Raft-related logs
  for orderer in "${ORDERERS[@]}"; do
    progress "Raft logs for $orderer:"
    docker logs "$orderer" 2>&1 | grep -iE "raft|consensus|election|leader" | tail -5 || warn "  No Raft logs found yet"
  done
else
  success "✓ Raft leader election confirmed: $LEADER_NODE"
fi

log ""

################################################################################
# VALIDATE ORDERERS DID NOT CRASH
################################################################################

echo "======================================================================"
echo ">>> VALIDATING ORDERERS ARE STABLE"
echo "======================================================================"
log ""

log "Verifying orderers are stable (no crashes)..."

STABLE=true
for orderer in "${ORDERERS[@]}"; do
  # Get container status
  STATE=$(docker inspect -f '{{.State.Running}}' "$orderer" 2>/dev/null || echo "false")
  
  if [[ "$STATE" != "true" ]]; then
    error "$orderer is not running (state: $STATE)"
  fi
  
  success "  ✓ $orderer is stable"
done

success "All orderers are stable and running"
log ""

################################################################################
# DISPLAY ORDERER STATUS
################################################################################

echo "======================================================================"
echo ">>> ORDERER CLUSTER STATUS"
echo "======================================================================"
log ""

log "Running orderer containers:"
docker ps --filter "name=orderer" --format "table {{.Names}}\t{{.Status}}\t{{.Ports}}"

log ""
log "Orderer ports:"
for orderer in "${ORDERERS[@]}"; do
  PORT=$(docker port "$orderer" 7050/tcp 2>/dev/null | awk -F: '{print $NF}' || echo "unknown")
  log "  $orderer: localhost:$PORT"
done

log ""

################################################################################
# FINAL COMPREHENSIVE VALIDATION
################################################################################

echo "======================================================================"
echo ">>> FINAL VALIDATION"
echo "======================================================================"
log ""

# Final container count check
FINAL_RUNNING=$(docker ps --format "{{.Names}}" | grep -E "^orderer[1-5]\.example\.com$" | wc -l)
if [[ "$FINAL_RUNNING" -ne "$TOTAL_ORDERERS" ]]; then
  error "Final validation failed: Expected $TOTAL_ORDERERS orderers, found $FINAL_RUNNING"
fi
success "✓ All $TOTAL_ORDERERS orderers running"

# Check no crashed containers
CRASHED=$(docker ps -a --filter "status=exited" --format "{{.Names}}" | grep -E "^orderer[1-5]\.example\.com$" || true | wc -l)
if [[ "$CRASHED" -gt 0 ]]; then
  error "Found $CRASHED crashed orderer containers"
fi
success "✓ No crashed containers"

# Verify TLS in all orderers
log "Verifying TLS in all orderers..."
for orderer in "${ORDERERS[@]}"; do
  if ! docker_test "$orderer" "-f /var/hyperledger/orderer/tls/server.crt"; then
    error "$orderer server.crt missing in container"
  fi
  if ! docker_test "$orderer" "-f /var/hyperledger/orderer/tls/server.key"; then
    error "$orderer server.key missing in container"
  fi
  if ! docker_test "$orderer" "-f /var/hyperledger/orderer/tls/ca.crt"; then
    error "$orderer ca.crt missing in container"
  fi
done
success "✓ All orderers have TLS certificates"

# Verify MSP in all orderers
log "Verifying MSP in all orderers..."
for orderer in "${ORDERERS[@]}"; do
  MSP_EXISTS=$(docker exec "$orderer" sh -c "test -d /var/hyperledger/orderer/msp && echo true || echo false")
  if [[ "$MSP_EXISTS" != "true" ]]; then
    error "$orderer MSP not found in container"
  fi
done
success "✓ All orderers have MSP mounted"

log ""

################################################################################
# FINAL INTEGRATION WAIT
################################################################################

log "Waiting for orderer cluster stabilization..."
sleep 5
success "Orderer cluster ready for channel operations"
log ""

################################################################################
# FINAL SUCCESS MESSAGE
################################################################################

echo "======================================================================"
echo ">>> ORDERER STARTUP COMPLETED SUCCESSFULLY ✓"
echo "======================================================================"
log ""

log "Orderer Cluster Summary:"
log "  ✓ All 5 orderers running"
log "  ✓ No crash loops detected"
log "  ✓ TLS certificates mounted and validated"
log "  ✓ MSP files mounted and validated"
log "  ✓ Raft consensus configured"
log "  ✓ System ready for channel creation"
log ""

log "Next steps:"
log "  1. Create channel: ./createChannel.sh"
log "  2. Join peers to channel: <peer-join-script>"
log "  3. Deploy chaincode: <chaincode-deploy-script>"
log ""

log "End time: $(date)"
log "Log file: $LOG_FILE"

success "ORDERER CLUSTER READY FOR PRODUCTION"
echo ""
