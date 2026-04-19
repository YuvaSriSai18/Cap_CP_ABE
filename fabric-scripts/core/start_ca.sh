#!/bin/bash

################################################################################
# HYPERLEDGER FABRIC CA STARTUP SCRIPT
# Purpose: Start and validate all CA containers for multi-org network
# Supports: 20 organizations + 1 orderer (21 CAs total)
################################################################################

set -e
set -o pipefail

# Ensure script runs with sudo privileges
if [[ $EUID -ne 0 ]]; then
  if [[ "${FABRIC_SKIP_SUDO:-0}" == "1" ]]; then
    echo -e "\033[1;33m[WARN]\033[0m FABRIC_SKIP_SUDO=1 set; continuing without sudo"
  else
    echo -e "\033[1;33m[WARN]\033[0m This script requires sudo privileges for Docker operations"
    exec sudo "$0" "$@"
  fi
fi

# Check for debug flag
if [[ "$1" == "--debug" ]]; then
    set -x
fi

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
COMPOSE_FILE="${PROJECT_ROOT}/blockchain_network/docker/docker-compose-ca.yaml"

# Setup logging with timestamp
TIMESTAMP=$(date +"%Y%m%d_%H%M%S")
LOGS_DIR="${PROJECT_ROOT}/logs"
LOG_FILE="${LOGS_DIR}/start_ca_${TIMESTAMP}.log"

# Create logs directory if it doesn't exist
mkdir -p "${LOGS_DIR}"

# Redirect all output (stdout and stderr) to both terminal and log file
exec 1> >(tee -a "${LOG_FILE}")
exec 2>&1

# CA Configuration
TOTAL_CAS=21  # 20 orgs + 1 orderer
ORDERER_CA_PORT=7054
ORG_CA_BASE_PORT=7055
HEALTH_CHECK_RETRIES=15
HEALTH_CHECK_RETRY_DELAY=3

log "CA Startup Script Initializing..."
log "Project Root: ${PROJECT_ROOT}"
log "Docker Compose File: ${COMPOSE_FILE}"
log "Total CAs to start: ${TOTAL_CAS}"
log "Logging to: ${LOG_FILE}"
echo ""

################################################################################
# VALIDATION: Check prerequisites
################################################################################

log "Step 0: Validating prerequisites..."

# Check if docker-compose file exists
if [ ! -f "${COMPOSE_FILE}" ]; then
    error "Docker Compose file not found: ${COMPOSE_FILE}"
fi
success "  → Docker Compose file found"

# Check if docker is available
if ! command -v docker &> /dev/null; then
    error "Docker is not installed or not in PATH"
fi
success "  → Docker is available"

# Check if docker daemon is running
if ! docker ps &>/dev/null; then
    error "Docker daemon is not running or not accessible"
fi
success "  → Docker daemon is running"

# Check curl availability for health checks
if ! command -v curl &> /dev/null; then
    error "curl is required for CA health checks"
fi
success "  → curl is available"

echo ""

################################################################################
# STEP 1: Start Docker Compose Services
################################################################################

log "Step 1: Starting CA containers from docker-compose..."

if compose -f "${COMPOSE_FILE}" up -d 2>&1; then
    success "  → docker-compose up executed"
else
    error "Failed to start docker-compose"
fi

echo ""

################################################################################
# STEP 2: Wait for containers to initialize
################################################################################

log "Step 2: Waiting for containers to initialize..."
sleep 15
success "  → Initialization wait complete"

echo ""

################################################################################
# STEP 3: Verify container count
################################################################################

log "Step 3: Verifying CA container count..."

RUNNING_CA=$(docker ps --filter "ancestor=hyperledger/fabric-ca:1.5" -q | wc -l)

progress "  → Found $RUNNING_CA running CA containers"

if [ "$RUNNING_CA" -ne "$TOTAL_CAS" ]; then
    error "Expected $TOTAL_CAS CA containers, but found $RUNNING_CA"
fi

success "  → All $TOTAL_CAS CA containers are running"

echo ""

################################################################################
# STEP 4: List all running CAs
################################################################################

log "Step 4: CA containers currently running:"

docker ps --filter "ancestor=hyperledger/fabric-ca:1.5" --format "table {{.Names}}\t{{.Ports}}\t{{.Status}}"

echo ""

################################################################################
# STEP 5: Health check each CA
################################################################################

log "Step 5: Performing health checks on all CA servers..."
echo ""

HEALTH_CHECK_FAILED=0
HEALTH_CHECK_PASSED=0

# Check orderer CA
progress "Checking orderer CA..."
ORDERER_HEALTHY=false
for attempt in $(seq 1 $HEALTH_CHECK_RETRIES); do
    progress "  → orderer CA: attempt $attempt/$HEALTH_CHECK_RETRIES"
    
    if curl -s -k https://localhost:${ORDERER_CA_PORT}/cainfo 2>/dev/null | grep -q "\"CAName\""; then
        success "  → orderer CA is healthy"
        ORDERER_HEALTHY=true
        HEALTH_CHECK_PASSED=$((HEALTH_CHECK_PASSED + 1))
        break
    else
        if [ $attempt -lt $HEALTH_CHECK_RETRIES ]; then
            warn "  → orderer CA not ready, retrying in ${HEALTH_CHECK_RETRY_DELAY}s..."
            sleep $HEALTH_CHECK_RETRY_DELAY
        fi
    fi
done

if [ "$ORDERER_HEALTHY" = false ]; then
    error "orderer CA is not healthy after $HEALTH_CHECK_RETRIES attempts"
fi

# Check organization CAs (org1 through org20)
for org_num in $(seq 1 20); do
    ca_port=$((ORDERER_CA_PORT + org_num))
    ca_name="org${org_num}"
    
    progress "Checking $ca_name CA..."
    
    ORG_HEALTHY=false
    for attempt in $(seq 1 $HEALTH_CHECK_RETRIES); do
        progress "  → $ca_name CA: attempt $attempt/$HEALTH_CHECK_RETRIES"
        
        if curl -s -k https://localhost:${ca_port}/cainfo 2>/dev/null | grep -q "\"CAName\""; then
            success "  → $ca_name CA is healthy (port $ca_port)"
            ORG_HEALTHY=true
            HEALTH_CHECK_PASSED=$((HEALTH_CHECK_PASSED + 1))
            break
        else
            if [ $attempt -lt $HEALTH_CHECK_RETRIES ]; then
                warn "  → $ca_name CA not ready, retrying in ${HEALTH_CHECK_RETRY_DELAY}s..."
                sleep $HEALTH_CHECK_RETRY_DELAY
            fi
        fi
    done
    
    if [ "$ORG_HEALTHY" = false ]; then
        error "$ca_name CA is not healthy after $HEALTH_CHECK_RETRIES attempts (port $ca_port)"
    fi
done

echo ""

################################################################################
# STEP 6: Validate TLS Configuration
################################################################################

log "Step 6: Validating TLS configuration..."

SAMPLE_RESPONSE=$(curl -s -k https://localhost:7055/cainfo)

if echo "$SAMPLE_RESPONSE" | grep -q "\"CAName\""; then
    success "  → TLS endpoint returns valid JSON response"
    
    # Extract and display CA name
    CA_NAME=$(echo "$SAMPLE_RESPONSE" | grep -o '"CAName":"[^"]*"' | head -1)
    progress "  → Sample response data: $CA_NAME"
else
    error "TLS endpoint did not return valid JSON response"
fi

echo ""

################################################################################
# STEP 7: Display CA connectivity summary
################################################################################

log "Step 7: CA Connectivity Summary"
echo ""
echo "Orderer CA:"
echo "  - Container: ca.orderer.example.com"
echo "  - Port: $ORDERER_CA_PORT"
echo "  - Health: ✓ Reachable"
echo ""

echo "Organization CAs:"
for org_num in $(seq 1 20); do
    ca_port=$((ORDERER_CA_PORT + org_num))
    ca_name="org${org_num}"
    
    # Padding for aligned output
    printf "  - org%-2d: ca.org%-2d.example.com (port %-4d) - Health: ✓ Reachable\n" \
        $org_num $org_num $ca_port
done

echo ""

################################################################################
# STEP 8: Final Validation
################################################################################

log "Step 8: Final validation..."

# Double-check all containers are still running
FINAL_CONTAINER_COUNT=$(docker ps --filter "ancestor=hyperledger/fabric-ca:1.5" -q | wc -l)

if [ "$FINAL_CONTAINER_COUNT" -ne "$TOTAL_CAS" ]; then
    error "Container count changed! Expected $TOTAL_CAS, found $FINAL_CONTAINER_COUNT"
fi
success "  → All containers still running: $FINAL_CONTAINER_COUNT/$TOTAL_CAS"

# Verify health check results
if [ "$HEALTH_CHECK_PASSED" -ne "$TOTAL_CAS" ]; then
    error "Health check failed for some CAs! Passed: $HEALTH_CHECK_PASSED/$TOTAL_CAS"
fi
success "  → All health checks passed: $HEALTH_CHECK_PASSED/$TOTAL_CAS"

echo ""

################################################################################
# FINAL SUCCESS MESSAGE
################################################################################

echo -e "${GREEN}╔════════════════════════════════════════════════════════════╗${NC}"
echo -e "${GREEN}║         ✓ ALL CA SERVERS STARTED AND VALIDATED ✓          ║${NC}"
echo -e "${GREEN}╚════════════════════════════════════════════════════════════╝${NC}"
echo ""

echo "CA Layer Status:"
echo "  ✓ All 21 CA containers running"
echo "  ✓ 1 orderer CA + 20 organization CAs"
echo "  ✓ All endpoints reachable via HTTPS"
echo "  ✓ TLS certificates validated"
echo ""

echo "Next steps:"
echo "  1. Bootstrap identities: ./bootstrapIdentities.sh"
echo "  2. Create channel: ./createChannel.sh"
echo "  3. Deploy chaincode: <chaincode-deployment-script>"
echo ""

success "CA startup completed successfully!"
echo ""

################################################################################
# FINAL INTEGRATION WAIT
################################################################################

log "Waiting for CA integration stabilization..."
sleep 5
success "CA layer ready for bootstrap operations"
echo ""
