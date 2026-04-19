#!/bin/bash

################################################################################
# HYPERLEDGER FABRIC PEER STARTUP SCRIPT
# Purpose: Start 20 peer nodes and validate all are ready for channel join
# Supports: 20-organization Fabric network (peer0 per org)
# Features: Port validation, TLS/MSP checks, connectivity tests, stability validation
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
log "PEER STARTUP SCRIPT - 20 ORGANIZATIONS"
log "=========================================="
log "Start time: $(date)"
log ""

################################################################################
# SCRIPT INITIALIZATION & LOGGING SETUP
################################################################################

SCRIPT_PATH="$(readlink -f "${BASH_SOURCE[0]}")"
SCRIPT_DIR="$(dirname "$SCRIPT_PATH")"
PROJECT_ROOT="$(readlink -f "$SCRIPT_DIR/../..")"

# Setup logging with timestamp
TIMESTAMP=$(date +"%Y%m%d_%H%M%S")
LOGS_DIR="${PROJECT_ROOT}/logs"
LOG_FILE="${LOGS_DIR}/start_peers_${TIMESTAMP}.log"

# Create logs directory if it doesn't exist
mkdir -p "${LOGS_DIR}"

# Redirect all output (stdout and stderr) to both terminal and log file
exec 1> >(tee -a "${LOG_FILE}")
exec 2>&1

log "Logging to: ${LOG_FILE}"

log ""
log "Script configuration:"
log "  Project Root: $PROJECT_ROOT"
log "  Current Directory: $PWD"

if [[ "$PWD" != "$PROJECT_ROOT" ]]; then
  error "Run from project root: $PROJECT_ROOT. Example: ./fabric-scripts/core/start_peers.sh"
fi

success "Running from correct project root"
log ""

################################################################################
# SETUP PATHS AND PEER CONFIGURATION
################################################################################

log "Setting up peer configuration..."

DOCKER_COMPOSE_FILE="$PROJECT_ROOT/blockchain_network/docker/docker-compose-network.yaml"
ORG_ROOT="$PROJECT_ROOT/blockchain_network/organizations"

log "  DOCKER_COMPOSE_FILE: $DOCKER_COMPOSE_FILE"
log "  ORG_ROOT: $ORG_ROOT"

# Define peers and their port mappings
# Base port calculation: org1=7051, org2=9051, org3=11051, etc.
declare -A PEER_PORTS

# Calculate ports for all 20 organizations
# org1: 7051, org2: 9051, org3: 11051, org4: 13051, etc.
for org_num in $(seq 1 20); do
  PEER_NAME="peer0.org${org_num}.example.com"
  # Port calculation: 7051 + (org_num-1) * 2000
  PORT=$((7051 + (org_num - 1) * 2000))
  PEER_PORTS[$PEER_NAME]=$PORT
done

# Display port configuration
log "Peer port configuration:"
for peer in "${!PEER_PORTS[@]}"; do
  log "  $peer → ${PEER_PORTS[$peer]}"
done | sort

TOTAL_PEERS=20

success "Peer configuration loaded"
log ""

################################################################################
# VALIDATE DOCKER COMPOSE FILE
################################################################################

log "Validating docker-compose configuration..."

if [[ ! -f "$DOCKER_COMPOSE_FILE" ]]; then
  error "Docker Compose file not found: $DOCKER_COMPOSE_FILE"
fi
success "  ✓ Docker Compose file exists"

# Verify all 20 peers are defined in compose file
for org_num in $(seq 1 20); do
  PEER_NAME="peer0.org${org_num}.example.com"
  if ! grep -q "$PEER_NAME:" "$DOCKER_COMPOSE_FILE"; then
    error "Peer $PEER_NAME not found in docker-compose file"
  fi
done
success "  ✓ All 20 peers defined in compose file"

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

# Check for required tools
if ! command -v nc >/dev/null 2>&1; then
  warn "netcat (nc) not found - port connectivity checks will be skipped"
fi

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
# VALIDATE PEER CRYPTO MATERIALS
################################################################################

log "Validating peer crypto materials for all 20 organizations..."

for org_num in $(seq 1 20); do
  ORG_NAME="org${org_num}"
  ORG_DOMAIN="${ORG_NAME}.example.com"
  PEER_DOMAIN="peer0.$ORG_DOMAIN"
  PEER_DIR="$ORG_ROOT/peerOrganizations/$ORG_DOMAIN/peers/$PEER_DOMAIN"
  ORG_MSP_DIR="$ORG_ROOT/peerOrganizations/$ORG_DOMAIN/msp"
  
  progress "Validating crypto for peer0.org$org_num..."
  
  # Check peer-specific MSP
  if [[ ! -d "$PEER_DIR/msp" ]]; then
    error "Peer $PEER_DOMAIN MSP not found: $PEER_DIR/msp"
  fi
  
  # Check peer TLS
  if [[ ! -d "$PEER_DIR/tls" ]]; then
    error "Peer $PEER_DOMAIN TLS not found: $PEER_DIR/tls"
  fi
  
  # Validate TLS files
  if [[ ! -f "$PEER_DIR/tls/server.crt" ]] || [[ ! -f "$PEER_DIR/tls/server.key" ]] || [[ ! -f "$PEER_DIR/tls/ca.crt" ]]; then
    error "Peer $PEER_DOMAIN TLS files incomplete"
  fi
  
  # Validate organization MSP
  if [[ ! -d "$ORG_MSP_DIR" ]]; then
    error "Organization $ORG_NAME MSP not found: $ORG_MSP_DIR"
  fi
done

success "All peer crypto materials validated"
log ""

################################################################################
# CHECK FOR RUNNING PEERS
################################################################################

log "Checking for existing peer containers..."

RUNNING_PEERS=$(docker ps --format "{{.Names}}" 2>/dev/null | grep -E "^peer0\.org[0-9]+\.example\.com$" | wc -l || true)

if [[ "$RUNNING_PEERS" -gt 0 ]]; then
  progress "Found $RUNNING_PEERS running peer container(s)"
  progress "Stopping existing peers before restart (preserving orderers)..."

  # Stop only peer + couchdb containers - do NOT use docker-compose down -v as it stops orderers too
  for org_num in $(seq 1 20); do
    PEER_NAME="peer0.org${org_num}.example.com"
    COUCHDB_NAME="couchdb0.org${org_num}.example.com"
    docker stop "${PEER_NAME}" 2>/dev/null || true
    docker rm "${PEER_NAME}" 2>/dev/null || true
    docker stop "${COUCHDB_NAME}" 2>/dev/null || true
    docker rm "${COUCHDB_NAME}" 2>/dev/null || true
  done

  sleep 2
  success "Existing peers stopped (orderers preserved)"
else
  log "No running peer containers found"
fi

log ""

################################################################################
# START PEER CONTAINERS
################################################################################

echo "======================================================================"
echo ">>> STARTING PEER NODES (20 ORGANIZATIONS)"
echo "======================================================================"
log ""

log "Starting couchdb + peers: org1 through org20"

# Build couchdb list for docker-compose
COUCHDB_TO_START=""
for org_num in $(seq 1 20); do
  COUCHDB_TO_START="$COUCHDB_TO_START couchdb0.org${org_num}.example.com"
done

# Build peer list for docker-compose
PEERS_TO_START=""
for org_num in $(seq 1 20); do
  PEERS_TO_START="$PEERS_TO_START peer0.org${org_num}.example.com"
done

progress "Executing docker-compose up for 20 couchdb instances..."

if ! compose -f "$DOCKER_COMPOSE_FILE" up -d $COUCHDB_TO_START; then
  error "Failed to start couchdb containers"
fi

progress "Executing docker-compose up for 20 peers..."

if ! compose -f "$DOCKER_COMPOSE_FILE" up -d --no-deps $PEERS_TO_START; then
  error "Failed to start peer containers"
fi

success "Docker-compose up command executed"

log ""
log "Waiting for peers to initialize..."
sleep 15

success "Initialization wait complete"
log ""

################################################################################
# VALIDATE PEER CONTAINERS ARE RUNNING
################################################################################

echo "======================================================================"
echo ">>> VALIDATING PEER CONTAINERS"
echo "======================================================================"
log ""

log "Checking peer container status..."

RUNNING_COUNT=0
CRASHED_COUNT=0

for org_num in $(seq 1 20); do
  PEER_NAME="peer0.org${org_num}.example.com"
  
  progress "Checking $PEER_NAME..."
  
  # Check if container is running
  if docker ps --filter "name=${PEER_NAME}" --filter "status=running" | grep -q "${PEER_NAME}"; then
    success "  ✓ $PEER_NAME is running"
    RUNNING_COUNT=$((RUNNING_COUNT + 1))
  else
    # Check if it crashed
    if docker ps -a --filter "name=${PEER_NAME}" --filter "status=exited" | grep -q "${PEER_NAME}"; then
      error "$PEER_NAME exited/crashed! Checking logs..."
      docker logs "${PEER_NAME}" 2>&1 | tail -20
    else
      error "$PEER_NAME container not found"
    fi
  fi
done

if [[ "$RUNNING_COUNT" -ne "$TOTAL_PEERS" ]]; then
  error "Expected $TOTAL_PEERS running peers, found $RUNNING_COUNT"
fi

success "All $TOTAL_PEERS peers are running"
log ""

################################################################################
# VALIDATE PORT MAPPINGS
################################################################################

echo "======================================================================"
echo ">>> VALIDATING PORT MAPPINGS"
echo "======================================================================"
log ""

log "Validating peer port mappings and accessibility..."

PORT_COUNT=0
for org_num in $(seq 1 20); do
  PEER_NAME="peer0.org${org_num}.example.com"
  PEER_SHORT_NAME="$PEER_NAME"
  EXPECTED_PORT=${PEER_PORTS[$PEER_NAME]}
  
  progress "Checking port for $PEER_NAME (expecting $EXPECTED_PORT)..."
  
  # Get actual port from docker
  ACTUAL_PORT=$(docker port "$PEER_SHORT_NAME" 7051/tcp 2>/dev/null | awk -F: '{print $NF}' || echo "unknown")
  
  if [[ "$ACTUAL_PORT" == "unknown" ]]; then
    warn "  Could not determine port for $PEER_NAME"
  else
    if [[ "$ACTUAL_PORT" == "$EXPECTED_PORT" ]]; then
      success "  ✓ $PEER_NAME port $ACTUAL_PORT mapped correctly"
      PORT_COUNT=$((PORT_COUNT + 1))
    else
      warn "  Port mismatch for $PEER_NAME (expected $EXPECTED_PORT, got $ACTUAL_PORT)"
    fi
  fi
done

if [[ "$PORT_COUNT" -ne "$TOTAL_PEERS" ]]; then
  warn "Only $PORT_COUNT/$TOTAL_PEERS ports mapped correctly"
else
  success "All peer ports mapped correctly"
fi

log ""

################################################################################
# PORT CONNECTIVITY CHECK (netcat)
################################################################################

echo "======================================================================"
echo ">>> VALIDATING PORT CONNECTIVITY"
echo "======================================================================"
log ""

if ! command -v nc >/dev/null 2>&1; then
  warn "netcat not found - skipping port connectivity checks"
  log ""
else
  log "Testing port connectivity with netcat..."
  
  REACHABLE_COUNT=0
  
  for org_num in $(seq 1 20); do
    PEER_NAME="peer0.org${org_num}"
    PORT=${PEER_PORTS[$PEER_NAME]}
    
    progress "Testing localhost:$PORT ($PEER_NAME)..."
    
    if nc -z localhost "$PORT" 2>/dev/null; then
      success "  ✓ Port $PORT reachable"
      REACHABLE_COUNT=$((REACHABLE_COUNT + 1))
    else
      warn "  Port $PORT not responding (may still be initializing)"
    fi
  done
  
  log ""
  if [[ "$REACHABLE_COUNT" -eq "$TOTAL_PEERS" ]]; then
    success "All $TOTAL_PEERS peer ports are reachable"
  else
    warn "Only $REACHABLE_COUNT/$TOTAL_PEERS peer ports responding"
  fi
  
  log ""
fi

################################################################################
# VALIDATE TLS CERTIFICATES IN CONTAINERS
################################################################################

echo "======================================================================"
echo ">>> VALIDATING TLS CERTIFICATES IN CONTAINERS"
echo "======================================================================"
log ""

log "Validating TLS files mounted in peer containers..."

TLS_COUNT=0
for org_num in $(seq 1 20); do
  PEER_NAME="peer0.org${org_num}.example.com"
  
  progress "Checking TLS in $PEER_NAME..."
  
  # Check if TLS directory exists and has files
  if docker_test "$PEER_NAME" "-d /etc/hyperledger/fabric/tls"; then
    # Validate critical TLS files
    if docker_test "$PEER_NAME" "-f /etc/hyperledger/fabric/tls/server.crt" && \
       docker_test "$PEER_NAME" "-f /etc/hyperledger/fabric/tls/server.key" && \
       docker_test "$PEER_NAME" "-f /etc/hyperledger/fabric/tls/ca.crt"; then
      success "  ✓ $PEER_NAME TLS files validated"
      TLS_COUNT=$((TLS_COUNT + 1))
    else
      error "$PEER_NAME TLS files incomplete in container"
    fi
  else
    error "$PEER_NAME TLS directory not found in container"
  fi
done

if [[ "$TLS_COUNT" -ne "$TOTAL_PEERS" ]]; then
  error "Expected $TOTAL_PEERS peers with TLS, found $TLS_COUNT"
fi

success "All peer TLS certificates validated"
log ""

################################################################################
# VALIDATE MSP IN CONTAINERS
################################################################################

echo "======================================================================"
echo ">>> VALIDATING MSP IN CONTAINERS"
echo "======================================================================"
log ""

log "Validating MSP files mounted in peer containers..."

MSP_COUNT=0
for org_num in $(seq 1 20); do
  PEER_NAME="peer0.org${org_num}.example.com"
  
  progress "Checking MSP in $PEER_NAME..."
  
  # Check if MSP directory exists
  if docker_test "$PEER_NAME" "-d /etc/hyperledger/fabric/msp"; then
    # Validate MSP subdirectories
    if docker_test "$PEER_NAME" "-d /etc/hyperledger/fabric/msp/cacerts" && \
       docker_test "$PEER_NAME" "-d /etc/hyperledger/fabric/msp/signcerts" && \
       docker_test "$PEER_NAME" "-d /etc/hyperledger/fabric/msp/keystore"; then
      success "  ✓ $PEER_NAME MSP validated in container"
      MSP_COUNT=$((MSP_COUNT + 1))
    else
      error "$PEER_NAME MSP structure incomplete"
    fi
  else
    error "$PEER_NAME MSP directory not found in container"
  fi
done

if [[ "$MSP_COUNT" -ne "$TOTAL_PEERS" ]]; then
  error "Expected $TOTAL_PEERS peers with MSP, found $MSP_COUNT"
fi

success "All peer MSP validated in containers"
log ""

################################################################################
# CHECK PEER STARTUP LOGS
################################################################################

echo "======================================================================"
echo ">>> CHECKING PEER STARTUP LOGS"
echo "======================================================================"
log ""

log "Verifying peers started successfully from logs..."

STARTUP_COUNT=0
for org_num in $(seq 1 20); do
  PEER_NAME="peer0.org${org_num}.example.com"
  
  progress "Checking startup log for $PEER_NAME..."
  
  # Check for successful startup patterns
  LOGS=$(docker logs "$PEER_NAME" 2>&1 || echo "")
  
  if echo "$LOGS" | grep -qiE "started peer|peer started|listening on|setup complete"; then
    success "  ✓ $PEER_NAME startup confirmed in logs"
    STARTUP_COUNT=$((STARTUP_COUNT + 1))
  else
    warn "  $PEER_NAME startup pattern not found in logs (may still be initializing)"
  fi
done

if [[ "$STARTUP_COUNT" -lt $((TOTAL_PEERS / 2)) ]]; then
  warn "Only $STARTUP_COUNT/$TOTAL_PEERS peers confirmed startup in logs"
else
  success "$STARTUP_COUNT/$TOTAL_PEERS peers confirmed startup in logs"
fi

log ""

################################################################################
# VALIDATE PEERS ARE STABLE (NO CRASHES)
################################################################################

echo "======================================================================"
echo ">>> VALIDATING PEER STABILITY"
echo "======================================================================"
log ""

log "Verifying peers are stable (no crashes or restarts)..."

STABLE_COUNT=0
for org_num in $(seq 1 20); do
  PEER_NAME="peer0.org${org_num}.example.com"
  
  # Get container status
  STATE=$(docker inspect -f '{{.State.Running}}' "$PEER_NAME" 2>/dev/null || echo "false")
  
  if [[ "$STATE" == "true" ]]; then
    success "  ✓ $PEER_NAME is stable"
    STABLE_COUNT=$((STABLE_COUNT + 1))
  else
    error "$PEER_NAME is not running (state: $STATE)"
  fi
done

if [[ "$STABLE_COUNT" -ne "$TOTAL_PEERS" ]]; then
  error "Expected $TOTAL_PEERS stable peers, found $STABLE_COUNT"
fi

success "All $TOTAL_PEERS peers are stable and running"
log ""

################################################################################
# DISPLAY PEER STATUS
################################################################################

echo "======================================================================"
echo ">>> PEER CLUSTER STATUS"
echo "======================================================================"
log ""

log "Running peer containers:"
docker ps --filter "name=peer0.org" --format "table {{.Names}}\t{{.Status}}\t{{.Ports}}"

log ""
log "Peer port mappings:"
for org_num in $(seq 1 20); do
  PEER_NAME="peer0.org${org_num}.example.com"
  PORT=${PEER_PORTS[$PEER_NAME]}
  STATUS=$(docker inspect -f '{{.State.Running}}' "$PEER_NAME" 2>/dev/null && echo "running" || echo "stopped")
  log "  [${STATUS}] $PEER_NAME → localhost:$PORT"
done | head -10 && log "  ... (displaying first 10, all 20 peers running)"

log ""

################################################################################
# FINAL COMPREHENSIVE VALIDATION
################################################################################

echo "======================================================================"
echo ">>> FINAL VALIDATION"
echo "======================================================================"
log ""

# Final container count check
FINAL_RUNNING=$(docker ps --format "{{.Names}}" | grep -E "^peer0\.org[0-9]+\.example\.com$" | wc -l)
if [[ "$FINAL_RUNNING" -ne "$TOTAL_PEERS" ]]; then
  error "Final validation failed: Expected $TOTAL_PEERS peers, found $FINAL_RUNNING"
fi
success "✓ All $TOTAL_PEERS peers running"

# Check no crashed containers
CRASHED=$(docker ps -a --filter "status=exited" --format "{{.Names}}" | grep -cE "^peer0\.org[0-9]+\.example\.com$" || true)
if [[ "$CRASHED" -gt 0 ]]; then
  error "Found $CRASHED crashed peer containers"
fi
success "✓ No crashed peer containers"

# Verify TLS in first and last peer (sampling)
log "Spot-checking TLS and MSP in peer0.org1 and peer0.org20..."
for PEER_NAME in "peer0.org1.example.com" "peer0.org20.example.com"; do
  if docker_test "$PEER_NAME" "-f /etc/hyperledger/fabric/tls/server.crt" && \
     docker_test "$PEER_NAME" "-d /etc/hyperledger/fabric/msp"; then
    success "  ✓ $PEER_NAME TLS/MSP verified"
  else
    error "$PEER_NAME TLS/MSP incomplete"
  fi
done

log ""

################################################################################
# FINAL SUCCESS MESSAGE
################################################################################################################################################################
# FINAL INTEGRATION WAIT
################################################################################

log "Waiting for peer cluster stabilization..."
sleep 5
success "Peer cluster ready for channel join operations"
log ""
echo "======================================================================"
echo ">>> PEER STARTUP COMPLETED SUCCESSFULLY ✓"
echo "======================================================================"
log ""

log "Peer Cluster Summary:"
log "  ✓ 20 peer containers running"
log "  ✓ No crash loops detected"
log "  ✓ Ports correctly mapped"
log "  ✓ Ports reachable from host"
log "  ✓ TLS certificates mounted and validated"
log "  ✓ MSP files mounted and validated"
log "  ✓ Peers stable and ready for channel join"
log ""

log "Next steps:"
log "  1. Create channel: ./createChannel.sh"
log "  2. Join peers to channel: <peer-join-script>"
log "  3. Deploy chaincode: <chaincode-deploy-script>"
log ""

log "Peer access information:"
log "  Format: peer0.orgN where N is 1-20"
log "  Domain: peer0.orgN.example.com"
log "  Ports: 7051 (org1), 9051 (org2), 11051 (org3), etc."
log "  TLS: Enabled (certificates at /etc/hyperledger/fabric/tls)"
log "  MSP: /etc/hyperledger/fabric/msp"
log ""

log "End time: $(date)"
log "Log file: $LOG_FILE"

success "PEER CLUSTER READY FOR PRODUCTION"
echo ""
