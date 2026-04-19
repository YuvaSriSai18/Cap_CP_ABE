#!/usr/bin/env bash

################################################################################
# HYPERLEDGER FABRIC IDENTITY BOOTSTRAP SCRIPT (REFACTORED)
# ARCHITECTURE: Separate CA client context from MSP/TLS generation
# Purpose: Bootstrap all organizational identities deterministically
# Supports: 20 organizations + orderer organization
# Features: Clean architecture, no temp dir mutations, stable MSP context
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

# Global error handler - MUST come early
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

log "=========================================="
log "BOOTSTRAP IDENTITIES - REFACTORED ARCHITECTURE"
log "=========================================="
log "Start time: $(date)"
log ""

################################################################################
# SCRIPT INITIALIZATION
################################################################################

SCRIPT_PATH="$(readlink -f "${BASH_SOURCE[0]}")"
SCRIPT_DIR="$(dirname "$SCRIPT_PATH")"
PROJECT_ROOT="$(readlink -f "$SCRIPT_DIR/../..")"

log "Script configuration:"
log "  Project Root: $PROJECT_ROOT"
log "  Current Directory: $PWD"

if [[ "$PWD" != "$PROJECT_ROOT" ]]; then
  error "Run from project root: $PROJECT_ROOT. Example: ./fabric-scripts/core/bootstrap.sh"
fi

success "Running from correct project root"
log ""

################################################################################
# SETUP LOGGING
################################################################################

LOGS_DIR="$PROJECT_ROOT/logs"
if [[ ! -d "$LOGS_DIR" ]]; then
  mkdir -p "$LOGS_DIR" || error "Failed to create logs directory: $LOGS_DIR"
fi

LOG_TIMESTAMP=$(date +"%Y%m%d_%H%M%S")
LOG_FILE="$LOGS_DIR/bootstrap_${LOG_TIMESTAMP}.log"

exec 1> >(tee -a "$LOG_FILE")
exec 2>&1

log "================================================================================"
log "Log file initialized: $LOG_FILE"
log "================================================================================"
log ""

################################################################################
# VALIDATE DEPENDENCIES
################################################################################

log "Validating dependencies..."

BIN_DIR="$PROJECT_ROOT/blockchain_network/binaries/bin"
LINUX_BIN_DIR="$BIN_DIR/linux-backup"
if [[ -d "$LINUX_BIN_DIR" ]]; then
  BIN_DIR="$LINUX_BIN_DIR"
fi
if [[ -d "$BIN_DIR" ]]; then
  export PATH="$BIN_DIR:$PATH"
  log "  Added $BIN_DIR to PATH"
fi

if ! command -v fabric-ca-client >/dev/null 2>&1; then
  error "fabric-ca-client not found in PATH. Expected: $BIN_DIR"
fi
success "  fabric-ca-client found"

if ! command -v docker >/dev/null 2>&1; then
  error "docker is required but not found in PATH"
fi
success "  docker found"
log ""

################################################################################
# SETUP DIRECTORIES
################################################################################

log "Setting up directory structure..."

ORG_ROOT="$PROJECT_ROOT/blockchain_network/organizations"
FABRIC_CA_ROOT="$ORG_ROOT/fabric-ca"
ORDERER_ORGS_ROOT="$ORG_ROOT/ordererOrganizations"
PEER_ORGS_ROOT="$ORG_ROOT/peerOrganizations"

# ARCHITECTURE: Separate CA client context from MSP storage
CA_CLIENT_ROOT="$PROJECT_ROOT/.fabric-ca-client"

ORDERER_DOMAIN="example.com"
ORDERER_CA_CONTAINER="ca.orderer.example.com"
ORDERER_CA_NAME="ca-orderer"
ORDERER_CA_PORT=7054

log "  ORG_ROOT: $ORG_ROOT"
log "  FABRIC_CA_ROOT: $FABRIC_CA_ROOT"
log "  ORDERER_ORGS_ROOT: $ORDERER_ORGS_ROOT"
log "  PEER_ORGS_ROOT: $PEER_ORGS_ROOT"
log "  CA_CLIENT_ROOT: $CA_CLIENT_ROOT"

if [[ ! -d "$ORG_ROOT" ]]; then
  warn "Organizations directory missing; creating: $ORG_ROOT"
  mkdir -p "$ORG_ROOT"
fi
success "  Organizations directory ready"
log ""

################################################################################
# VALIDATE CLEAN STATE
################################################################################

log "Validating clean state (no partial crypto)..."

if [[ -d "$ORDERER_ORGS_ROOT/example.com/msp" ]] && [[ -f "$ORDERER_ORGS_ROOT/example.com/msp/config.yaml" ]]; then
  error "DIRTY STATE DETECTED: Orderer MSP already exists"
  error "Run: ./fabric-scripts/master.sh clean --force"
  exit 1
fi

if [[ -d "$PEER_ORGS_ROOT/org1.example.com/msp" ]] && [[ -f "$PEER_ORGS_ROOT/org1.example.com/msp/config.yaml" ]]; then
  error "DIRTY STATE DETECTED: Peer MSP already exists"
  error "Run: ./fabric-scripts/master.sh clean --force"
  exit 1
fi

success "System is in clean state (no existing crypto)"
log ""

################################################################################
# DIRECTORY PERMISSIONS
################################################################################

log "Validating directory permissions..."

ensure_dir_writable() {
  local dir_path="$1"
  local create_if_missing="${2:-true}"

  if [[ ! -d "$dir_path" && "$create_if_missing" == "true" ]]; then
    if ! mkdir -p "$dir_path" 2>/dev/null; then
      error "Cannot create: $dir_path"
    fi
  fi

  if [[ ! -d "$dir_path" ]]; then
    error "Missing: $dir_path"
  fi

  local test_file="$dir_path/.write-test.$$"
  if ! : > "$test_file" 2>/dev/null; then
    error "Not writable: $dir_path"
  fi
  rm -f "$test_file"
}

ensure_dir_writable "$FABRIC_CA_ROOT" false
ensure_dir_writable "$ORDERER_ORGS_ROOT" true
ensure_dir_writable "$PEER_ORGS_ROOT" true
ensure_dir_writable "$CA_CLIENT_ROOT" true

success "  All directories writable"
log ""

################################################################################
# VALIDATE FABRIC CA CERTIFICATES
################################################################################

log "Validating CA certificates..."

for org in orderer $(seq -f "org%g" 1 20); do
  if [[ ! -d "$FABRIC_CA_ROOT/$org" ]]; then
    error "Missing CA directory: $FABRIC_CA_ROOT/$org"
  fi
  if [[ ! -f "$FABRIC_CA_ROOT/$org/ca-cert.pem" ]]; then
    error "Missing CA cert: $FABRIC_CA_ROOT/$org/ca-cert.pem"
  fi
done

success "  All CA certificates present"
log ""

################################################################################
# VALIDATE CA CONTAINERS
################################################################################

log "Validating CA containers..."

validate_container_running() {
  local container_name="$1"
  local expected_port="$2"

  progress "Checking: $container_name"

  if ! docker inspect "$container_name" >/dev/null 2>&1; then
    error "Container not found: $container_name"
  fi

  local state
  state="$(docker inspect -f '{{.State.Running}}' "$container_name")"
  if [[ "$state" != "true" ]]; then
    error "Container not running: $container_name"
  fi

  success "    ✓ $container_name on localhost:$expected_port"
}

validate_container_running "$ORDERER_CA_CONTAINER" "$ORDERER_CA_PORT"
for org_idx in $(seq 1 20); do
  validate_container_running "ca.org${org_idx}.example.com" "$((7054 + org_idx))"
done

success "All 21 CA containers validated"
log ""

################################################################################
# HELPER FUNCTIONS
################################################################################

log "Loading helper functions..."

# Write NodeOU configuration to MSP
write_node_ou_config() {
  local msp_dir="$1"
  local cert_file_name="$2"

  mkdir -p "$msp_dir"
  cat > "$msp_dir/config.yaml" <<EOF
NodeOUs:
  Enable: true
  ClientOUIdentifier:
    Certificate: cacerts/${cert_file_name}
    OrganizationalUnitIdentifier: client
  PeerOUIdentifier:
    Certificate: cacerts/${cert_file_name}
    OrganizationalUnitIdentifier: peer
  AdminOUIdentifier:
    Certificate: cacerts/${cert_file_name}
    OrganizationalUnitIdentifier: admin
  OrdererOUIdentifier:
    Certificate: cacerts/${cert_file_name}
    OrganizationalUnitIdentifier: orderer
EOF
}

# Register an identity with explicit CA client context (no global state dependency)
register_identity() {
  local ca_client_home="$1"    # Explicit CA client context
  local ca_name="$2"
  local id_name="$3"
  local id_secret="$4"
  local id_type="$5"
  local ca_tls_cert="$6"
  local affiliation="${7:-}"
  local attributes="${8:-}"

  [[ -d "$ca_client_home" ]] || error "CA client home missing: $ca_client_home"
  [[ -d "$ca_client_home/msp/signcerts" ]] || error "CA admin context not initialized at $ca_client_home - missing signcerts"
  
  log "DEBUG: register_identity using CA client home: $ca_client_home"
  log "DEBUG: registering identity: $id_name (type: $id_type)"

  local args=(
    "--caname" "$ca_name"
    "--id.name" "$id_name"
    "--id.secret" "$id_secret"
    "--id.type" "$id_type"
    "--tls.certfiles" "$ca_tls_cert"
  )

  [[ -n "$affiliation" ]] && args+=("--id.affiliation" "$affiliation")
  [[ -n "$attributes" ]] && args+=("--id.attrs" "$attributes")

  if FABRIC_CA_CLIENT_HOME="$ca_client_home" fabric-ca-client register "${args[@]}" > /dev/null 2>&1; then
    success "    ✓ Registered: $id_name"
    return 0
  else
    local output
    output=$(FABRIC_CA_CLIENT_HOME="$ca_client_home" fabric-ca-client register "${args[@]}" 2>&1)
    if echo "$output" | grep -qi "already registered"; then
      success "    ✓ Registered (already exists): $id_name"
      return 0
    else
      error "Failed to register $id_name: $output"
    fi
  fi
}

# Ensure affiliation exists (idempotent)
ensure_affiliation() {
  local ca_client_home="$1"
  local ca_name="$2"
  local ca_tls_cert="$3"
  local affiliation="$4"

  [[ -d "$ca_client_home" ]] || error "CA client home missing: $ca_client_home"

  log "DEBUG: ensure_affiliation using CA client home: $ca_client_home"
  log "DEBUG: ensuring affiliation exists: $affiliation"

  local output
  if output=$(FABRIC_CA_CLIENT_HOME="$ca_client_home" fabric-ca-client affiliation add "$affiliation" \
    --caname "$ca_name" \
    --tls.certfiles "$ca_tls_cert" 2>&1); then
    success "    ✓ Affiliation ensured: $affiliation"
    return 0
  fi
  if echo "$output" | grep -qi "already exists"; then
    success "    ✓ Affiliation already exists: $affiliation"
    return 0
  fi

  error "Failed to add affiliation $affiliation: $output"
}

# Enroll an identity directly into target MSP with explicit CA client context
enroll_identity_to_msp() {
  local enroll_url="$1"
  local ca_name="$2"
  local ca_tls_cert="$3"
  local target_msp_dir="$4"
  local identity_name="$5"
  local ca_client_home="$6"

  mkdir -p "$ca_client_home" "$target_msp_dir"
  
  log "DEBUG: enroll_identity_to_msp using CA client home: $ca_client_home"
  log "DEBUG: enrolling identity: $identity_name into MSP: $target_msp_dir"

  progress "Enrolling $identity_name into $target_msp_dir"
  
  # Use inline environment assignment - no global state dependency
  if ! FABRIC_CA_CLIENT_HOME="$ca_client_home" fabric-ca-client enroll \
    -u "$enroll_url" \
    --caname "$ca_name" \
    -M "$target_msp_dir" \
    --tls.certfiles "$ca_tls_cert"; then
    error "Enrollment failed for $identity_name"
  fi

  if [[ ! -d "$target_msp_dir/signcerts" ]] || [[ -z "$(find "$target_msp_dir/signcerts" -type f)" ]]; then
    error "Enrollment did not create signcerts for $identity_name"
  fi

  success "    ✓ Enrolled: $identity_name"
}

# Enroll TLS certificate with explicit CA client context
enroll_tls_to_dir() {
  local enroll_url="$1"
  local ca_name="$2"
  local ca_tls_cert="$3"
  local host1="$4"
  local host2="$5"
  local target_tls_dir="$6"
  local identity_name="$7"
  local ca_client_home="$8"

  local temp_tls_dir
  temp_tls_dir="$(mktemp -d "$PROJECT_ROOT/.tmp-tls-XXXXXX")" || error "Failed to create temp TLS"
  
  mkdir -p "$ca_client_home"
  
  log "DEBUG: enroll_tls_to_dir using CA client home: $ca_client_home"
  log "DEBUG: enrolling TLS for identity: $identity_name (hosts: $host1, $host2)"
  
  progress "Enrolling TLS for $identity_name: $host1"
  
  # Use inline environment assignment - no global state dependency
  if ! FABRIC_CA_CLIENT_HOME="$ca_client_home" fabric-ca-client enroll \
    -u "$enroll_url" \
    --caname "$ca_name" \
    -M "$temp_tls_dir" \
    --enrollment.profile tls \
    --csr.hosts "$host1" \
    --csr.hosts "$host2" \
    --tls.certfiles "$ca_tls_cert"; then
    rm -rf "$temp_tls_dir"
    error "TLS enrollment failed for $identity_name"
  fi

  local cert_file key_file ca_file
  # Find TLS certificate files (|| true allows find to fail gracefully if dirs don't exist yet)
  cert_file="$(find "$temp_tls_dir/signcerts" -type f -name "*.pem" | head -n1 || true)"
  key_file="$(find "$temp_tls_dir/keystore" -type f -name "*_sk" -o -type f -name "*key*" | head -n1 || true)"
  ca_file="$(find "$temp_tls_dir/tlscacerts" -type f -name "*.pem" | head -n1 || true)"

  if [[ -z "$cert_file" ]]; then
    rm -rf "$temp_tls_dir"
    error "TLS cert not found in $temp_tls_dir/signcerts for $identity_name"
  fi
  if [[ -z "$key_file" ]]; then
    rm -rf "$temp_tls_dir"
    error "TLS key not found in $temp_tls_dir/keystore for $identity_name"
  fi
  if [[ -z "$ca_file" ]]; then
    rm -rf "$temp_tls_dir"
    error "TLS CA cert not found in $temp_tls_dir/tlscacerts for $identity_name"
  fi

  mkdir -p "$target_tls_dir"
  cp "$cert_file" "$target_tls_dir/server.crt"
  cp "$key_file" "$target_tls_dir/server.key"
  cp "$ca_file" "$target_tls_dir/ca.crt"

  if [[ ! -f "$target_tls_dir/server.crt" || ! -f "$target_tls_dir/server.key" || ! -f "$target_tls_dir/ca.crt" ]]; then
    rm -rf "$temp_tls_dir"
    error "TLS files not copied for $identity_name"
  fi

  rm -rf "$temp_tls_dir"
  success "    ✓ TLS enrolled: $identity_name"
}

success "Helper functions loaded"
log ""

################################################################################
# BOOTSTRAP ORDERER ORGANIZATION
################################################################################

echo "======================================================================"
echo ">>> STARTING ORDERER ORGANIZATION BOOTSTRAP"
echo "======================================================================"
log ""

log "Step 1: Prepare CA client context for orderer"
ORDERER_CA_CLIENT_HOME="$CA_CLIENT_ROOT/orderer"
mkdir -p "$ORDERER_CA_CLIENT_HOME"

ORDERER_CA_TLS_CERT="$FABRIC_CA_ROOT/orderer/ca-cert.pem"
if [[ ! -f "$ORDERER_CA_TLS_CERT" ]]; then
  error "Orderer CA TLS cert not found: $ORDERER_CA_TLS_CERT"
fi
success "✓ CA client home set: $ORDERER_CA_CLIENT_HOME"
log ""

log "Step 2: Enroll orderer CA admin"
log "DEBUG: Orderer CA client home: $ORDERER_CA_CLIENT_HOME"
log "DEBUG: Orderer CA server: https://admin:adminpw@localhost:${ORDERER_CA_PORT}"
progress "Enrolling admin into CA client context..."
mkdir -p "$ORDERER_CA_CLIENT_HOME"
log "DEBUG: Created orderer CA client home directory"
if ! FABRIC_CA_CLIENT_HOME="$ORDERER_CA_CLIENT_HOME" fabric-ca-client enroll \
  -u "https://admin:adminpw@localhost:${ORDERER_CA_PORT}" \
  --caname "$ORDERER_CA_NAME" \
  --tls.certfiles "$ORDERER_CA_TLS_CERT"; then
  error "Failed to enroll orderer admin"
fi

if [[ ! -d "$ORDERER_CA_CLIENT_HOME/msp/signcerts" ]] || [[ -z "$(find "$ORDERER_CA_CLIENT_HOME/msp/signcerts" -type f)" ]]; then
  error "Admin enrollment did not create signcerts in $ORDERER_CA_CLIENT_HOME/msp/signcerts"
fi

# Correct wildcard check: use nullglob to safely check for certificate files
shopt -s nullglob
orderer_cert_files=("$ORDERER_CA_CLIENT_HOME/msp/signcerts"/*.pem)
shopt -u nullglob
[[ ${#orderer_cert_files[@]} -eq 0 ]] && error "No certificate files found in $ORDERER_CA_CLIENT_HOME/msp/signcerts"

success "✓ Orderer admin enrolled in CA client context"
log ""

log "Step 3: Register orderer identities"
progress "Registering orderer1-5 identities..."
[[ -d "$ORDERER_CA_CLIENT_HOME/msp/signcerts" ]] || error "Orderer CA admin context not properly enrolled"
for idx in $(seq 1 5); do
  register_identity \
    "$ORDERER_CA_CLIENT_HOME" \
    "$ORDERER_CA_NAME" \
    "orderer${idx}" \
    "orderer${idx}pw" \
    "orderer" \
    "$ORDERER_CA_TLS_CERT"
done
success "All orderers registered"
log ""

log "Step 4: Create orderer organization structure"
ORDERER_ORG_DIR="$ORDERER_ORGS_ROOT/$ORDERER_DOMAIN"
mkdir -p "$ORDERER_ORG_DIR/msp"
mkdir -p "$ORDERER_ORG_DIR/orderers"

# Copy admin cert to org MSP
log "DEBUG: Copying admin MSP from $ORDERER_CA_CLIENT_HOME/msp to $ORDERER_ORG_DIR/msp"
if ! cp -r "$ORDERER_CA_CLIENT_HOME/msp"/* "$ORDERER_ORG_DIR/msp/" 2>/dev/null; then
  error "Failed to copy orderer admin MSP from $ORDERER_CA_CLIENT_HOME/msp to $ORDERER_ORG_DIR/msp"
fi

if ! find "$ORDERER_ORG_DIR/msp/keystore" -type f 2>/dev/null | grep -q .; then
  error "Orderer organization MSP keystore directory empty or missing private key files"
fi

mkdir -p "$ORDERER_ORG_DIR/msp/tlscacerts"
if ! cp "$ORDERER_CA_TLS_CERT" "$ORDERER_ORG_DIR/msp/tlscacerts/tlsca.${ORDERER_DOMAIN}-cert.pem"; then
  error "Failed to copy orderer CA TLS cert to $ORDERER_ORG_DIR/msp/tlscacerts"
fi

ORDERER_CERT_FILENAME="localhost-${ORDERER_CA_PORT}-${ORDERER_CA_NAME}.pem"
write_node_ou_config "$ORDERER_ORG_DIR/msp" "$ORDERER_CERT_FILENAME"
success "✓ Orderer organization structure created"
log ""

log "Step 5: Enroll orderer node identities (MSP + TLS)"
for idx in $(seq 1 5); do
  ORDERER_HOST="orderer${idx}.${ORDERER_DOMAIN}"
  ORDERER_DIR="$ORDERER_ORG_DIR/orderers/$ORDERER_HOST"

  # ISOLATED CONTEXTS per orderer identity
  ORDERER_MSP_CA_CLIENT="$CA_CLIENT_ROOT/orderer-orderer${idx}-msp"
  ORDERER_TLS_CA_CLIENT="$CA_CLIENT_ROOT/orderer-orderer${idx}-tls"

  progress "Processing orderer${idx}/5"

  # Enroll MSP with isolated context
  enroll_identity_to_msp \
    "https://orderer${idx}:orderer${idx}pw@localhost:${ORDERER_CA_PORT}" \
    "$ORDERER_CA_NAME" \
    "$ORDERER_CA_TLS_CERT" \
    "$ORDERER_DIR/msp" \
    "orderer${idx}" \
    "$ORDERER_MSP_CA_CLIENT"

  # Copy config and certs
  log "DEBUG: Copying orderer${idx} MSP config and certs"
  if ! cp "$ORDERER_ORG_DIR/msp/config.yaml" "$ORDERER_DIR/msp/config.yaml"; then
    error "Failed to copy NodeOU config to orderer${idx} MSP"
  fi
  
  mkdir -p "$ORDERER_DIR/msp/tlscacerts"
  if ! cp "$ORDERER_CA_TLS_CERT" "$ORDERER_DIR/msp/tlscacerts/tlsca.${ORDERER_DOMAIN}-cert.pem"; then
    error "Failed to copy CA TLS cert to orderer${idx} MSP"
  fi
  
  mkdir -p "$ORDERER_DIR/msp/admincerts"
  if ! cp "$ORDERER_ORG_DIR/msp/signcerts"/*.pem "$ORDERER_DIR/msp/admincerts/" 2>/dev/null; then
    warn "No admin certs found to copy to orderer${idx} admincerts (may be normal if org admin not yet enrolled)"
  fi

  # Enroll TLS with isolated context
  enroll_tls_to_dir \
    "https://orderer${idx}:orderer${idx}pw@localhost:${ORDERER_CA_PORT}" \
    "$ORDERER_CA_NAME" \
    "$ORDERER_CA_TLS_CERT" \
    "$ORDERER_HOST" \
    "localhost" \
    "$ORDERER_DIR/tls" \
    "orderer${idx}" \
    "$ORDERER_TLS_CA_CLIENT"

  success "  orderer${idx} complete"
done

success "All orderer identities enrolled"
log ""

################################################################################
# BOOTSTRAP PEER ORGANIZATIONS
################################################################################

echo "======================================================================"
echo ">>> PEER ORGANIZATIONS BOOTSTRAP (org1..org20)"
echo "======================================================================"
log ""

for org_idx in $(seq 1 20); do
  ORG_NAME="org${org_idx}"
  ORG_DOMAIN="${ORG_NAME}.example.com"
  CA_NAME="ca-${ORG_NAME}"
  CA_PORT="$((7054 + org_idx))"
  CA_TLS_CERT="$FABRIC_CA_ROOT/${ORG_NAME}/ca-cert.pem"
  ORG_DIR="$PEER_ORGS_ROOT/$ORG_DOMAIN"
  PEER_HOST="peer0.${ORG_DOMAIN}"

  echo "======================================================================"
  echo ">>> ORGANIZATION $org_idx/20: $ORG_NAME"
  echo "======================================================================"
  log ""

  if [[ ! -f "$CA_TLS_CERT" ]]; then
    error "$ORG_NAME CA TLS cert missing: $CA_TLS_CERT"
  fi

  log "Step 1: Prepare CA client context"
  ORG_CA_CLIENT_HOME="$CA_CLIENT_ROOT/${ORG_NAME}"
  mkdir -p "$ORG_CA_CLIENT_HOME"
  success "✓ CA client home set: $ORG_CA_CLIENT_HOME"
  log ""

  log "Step 2: Enroll CA admin"
  log "DEBUG: $ORG_NAME CA client home: $ORG_CA_CLIENT_HOME"
  log "DEBUG: $ORG_NAME CA server: https://admin:adminpw@localhost:${CA_PORT}"
  progress "Enrolling admin into CA client context..."
  mkdir -p "$ORG_CA_CLIENT_HOME"
  log "DEBUG: Created $ORG_NAME CA client home directory"
  if ! FABRIC_CA_CLIENT_HOME="$ORG_CA_CLIENT_HOME" fabric-ca-client enroll \
    -u "https://admin:adminpw@localhost:${CA_PORT}" \
    --caname "$CA_NAME" \
    --tls.certfiles "$CA_TLS_CERT"; then
    error "Failed to enroll $ORG_NAME admin"
  fi

  if [[ ! -d "$ORG_CA_CLIENT_HOME/msp/signcerts" ]] || [[ -z "$(find "$ORG_CA_CLIENT_HOME/msp/signcerts" -type f)" ]]; then
    error "Admin enrollment did not create signcerts in $ORG_CA_CLIENT_HOME/msp/signcerts"
  fi

  shopt -s nullglob
  org_cert_files=("$ORG_CA_CLIENT_HOME/msp/signcerts"/*.pem)
  shopt -u nullglob
  [[ ${#org_cert_files[@]} -eq 0 ]] && error "No certificate file found in $ORG_CA_CLIENT_HOME/msp/signcerts for $ORG_NAME"
  success "✓ $ORG_NAME admin enrolled in CA client context"
  log ""

  log "Step 3: Register identities"
  
  progress "Registering peer0..."
  [[ -d "$ORG_CA_CLIENT_HOME/msp/signcerts" ]] || error "CA admin context not properly enrolled for peer0 registration"
  register_identity "$ORG_CA_CLIENT_HOME" "$CA_NAME" "peer0" "peer0pw" "peer" "$CA_TLS_CERT"

  progress "Registering user1..."
  [[ -d "$ORG_CA_CLIENT_HOME/msp/signcerts" ]] || error "CA admin context not properly enrolled for user1 registration"
  register_identity "$ORG_CA_CLIENT_HOME" "$CA_NAME" "user1" "user1pw" "client" "$CA_TLS_CERT"

  progress "Registering ${ORG_NAME}admin..."
  [[ -d "$ORG_CA_CLIENT_HOME/msp/signcerts" ]] || error "CA admin context not properly enrolled for admin registration"
  ensure_affiliation "$ORG_CA_CLIENT_HOME" "$CA_NAME" "$CA_TLS_CERT" "$ORG_NAME"
  register_identity "$ORG_CA_CLIENT_HOME" "$CA_NAME" "${ORG_NAME}admin" "${ORG_NAME}adminpw" "admin" "$CA_TLS_CERT" \
    "$ORG_NAME" "hf.Revoker=true"

  success "All identities registered"
  log ""

  log "Step 4: Create peer organization structure"
  log "DEBUG: ORG_NAME=$ORG_NAME, ORG_DIR=$ORG_DIR"
  mkdir -p "$ORG_DIR/msp"
  mkdir -p "$ORG_DIR/peers/$PEER_HOST/msp"
  mkdir -p "$ORG_DIR/peers/$PEER_HOST/tls"
  mkdir -p "$ORG_DIR/users/Admin@${ORG_DOMAIN}/msp"
  mkdir -p "$ORG_DIR/users/User1@${ORG_DOMAIN}/msp"

  # Copy admin cert to org MSP
  log "DEBUG: Copying admin MSP from $ORG_CA_CLIENT_HOME/msp to $ORG_DIR/msp"
  if ! cp -r "$ORG_CA_CLIENT_HOME/msp"/* "$ORG_DIR/msp/" 2>/dev/null; then
    error "Failed to copy $ORG_NAME admin MSP from $ORG_CA_CLIENT_HOME/msp to $ORG_DIR/msp"
  fi

  if ! find "$ORG_DIR/msp/keystore" -type f 2>/dev/null | grep -q .; then
    error "$ORG_NAME organization MSP keystore directory empty or missing private key files"
  fi

  mkdir -p "$ORG_DIR/msp/tlscacerts"
  if ! cp "$CA_TLS_CERT" "$ORG_DIR/msp/tlscacerts/ca.crt"; then
    error "Failed to copy $ORG_NAME CA TLS cert to $ORG_DIR/msp/tlscacerts"
  fi

  ORG_CERT_FILENAME="localhost-${CA_PORT}-${CA_NAME}.pem"
  write_node_ou_config "$ORG_DIR/msp" "$ORG_CERT_FILENAME"
  success "✓ Peer organization structure created"
  log ""

  log "Step 5: Enroll identities into organization MSP"

  # ISOLATED CONTEXTS per peer identity
  PEER0_MSP_CA_CLIENT="$CA_CLIENT_ROOT/${ORG_NAME}-peer0-msp"
  PEER0_TLS_CA_CLIENT="$CA_CLIENT_ROOT/${ORG_NAME}-peer0-tls"
  ADMIN_MSP_CA_CLIENT="$CA_CLIENT_ROOT/${ORG_NAME}-admin-msp"
  USER1_MSP_CA_CLIENT="$CA_CLIENT_ROOT/${ORG_NAME}-user1-msp"

  progress "Enrolling peer0 MSP..."
  enroll_identity_to_msp \
    "https://peer0:peer0pw@localhost:${CA_PORT}" \
    "$CA_NAME" \
    "$CA_TLS_CERT" \
    "$ORG_DIR/peers/${PEER_HOST}/msp" \
    "peer0" \
    "$PEER0_MSP_CA_CLIENT"
  
  log "DEBUG: Copying peer0 MSP config and TLS certs"
  if ! cp "$ORG_DIR/msp/config.yaml" "$ORG_DIR/peers/${PEER_HOST}/msp/config.yaml"; then
    error "Failed to copy NodeOU config to peer0 MSP"
  fi
  
  mkdir -p "$ORG_DIR/peers/${PEER_HOST}/msp/tlscacerts"
  if ! cp "$CA_TLS_CERT" "$ORG_DIR/peers/${PEER_HOST}/msp/tlscacerts/ca.crt"; then
    error "Failed to copy CA TLS cert to peer0 MSP"
  fi
  
  mkdir -p "$ORG_DIR/peers/${PEER_HOST}/msp/admincerts"
  if ! cp "$ORG_DIR/msp/signcerts"/*.pem "$ORG_DIR/peers/${PEER_HOST}/msp/admincerts/" 2>/dev/null; then
    warn "No admin certs found to copy to peer0 admincerts (may be normal if org admin not yet enrolled)"
  fi

  progress "Enrolling ${ORG_NAME}admin MSP..."
  enroll_identity_to_msp \
    "https://${ORG_NAME}admin:${ORG_NAME}adminpw@localhost:${CA_PORT}" \
    "$CA_NAME" \
    "$CA_TLS_CERT" \
    "$ORG_DIR/users/Admin@${ORG_DOMAIN}/msp" \
    "${ORG_NAME}admin" \
    "$ADMIN_MSP_CA_CLIENT"
  if ! cp "$ORG_DIR/msp/config.yaml" "$ORG_DIR/users/Admin@${ORG_DOMAIN}/msp/config.yaml"; then
    error "Failed to copy NodeOU config to ${ORG_NAME}admin MSP"
  fi

  progress "Enrolling user1 MSP..."
  enroll_identity_to_msp \
    "https://user1:user1pw@localhost:${CA_PORT}" \
    "$CA_NAME" \
    "$CA_TLS_CERT" \
    "$ORG_DIR/users/User1@${ORG_DOMAIN}/msp" \
    "user1" \
    "$USER1_MSP_CA_CLIENT"
  if ! cp "$ORG_DIR/msp/config.yaml" "$ORG_DIR/users/User1@${ORG_DOMAIN}/msp/config.yaml"; then
    error "Failed to copy NodeOU config to user1 MSP"
  fi

  success "All identities enrolled into organization MSP"
  log ""

  log "Step 6: Enroll TLS certificates"
  log "DEBUG: Enrolling peer0 TLS cert to $ORG_DIR/peers/${PEER_HOST}/tls"
  enroll_tls_to_dir \
    "https://peer0:peer0pw@localhost:${CA_PORT}" \
    "$CA_NAME" \
    "$CA_TLS_CERT" \
    "$PEER_HOST" \
    "localhost" \
    "$ORG_DIR/peers/${PEER_HOST}/tls" \
    "peer0" \
    "$PEER0_TLS_CA_CLIENT"

  success "TLS enrollment complete"
  log ""

  log "Step 7: Validate crypto"
  log "DEBUG: Validating $ORG_NAME crypto in $ORG_DIR"
  
  if [[ ! -f "$ORG_DIR/peers/${PEER_HOST}/tls/server.crt" ]]; then
    error "$ORG_NAME TLS server.crt missing at $ORG_DIR/peers/${PEER_HOST}/tls/server.crt"
  fi
  if [[ ! -f "$ORG_DIR/peers/${PEER_HOST}/tls/server.key" ]]; then
    error "$ORG_NAME TLS server.key missing at $ORG_DIR/peers/${PEER_HOST}/tls/server.key"
  fi
  if [[ ! -f "$ORG_DIR/peers/${PEER_HOST}/tls/ca.crt" ]]; then
    error "$ORG_NAME TLS ca.crt missing at $ORG_DIR/peers/${PEER_HOST}/tls/ca.crt"
  fi
  if ! find "$ORG_DIR/msp/keystore" -type f 2>/dev/null | grep -q .; then
    error "$ORG_NAME MSP keystore empty or missing private key files at $ORG_DIR/msp/keystore"
  fi
  if [[ ! -d "$ORG_DIR/peers/${PEER_HOST}/msp/signcerts" ]] || [[ -z "$(find "$ORG_DIR/peers/${PEER_HOST}/msp/signcerts" -type f)" ]]; then
    error "$ORG_NAME peer0 signcerts missing at $ORG_DIR/peers/${PEER_HOST}/msp/signcerts"
  fi
  if [[ ! -d "$ORG_DIR/users/Admin@${ORG_DOMAIN}/msp/signcerts" ]] || [[ -z "$(find "$ORG_DIR/users/Admin@${ORG_DOMAIN}/msp/signcerts" -type f)" ]]; then
    error "$ORG_NAME admin signcerts missing at $ORG_DIR/users/Admin@${ORG_DOMAIN}/msp/signcerts"
  fi

  success "All critical crypto files validated for $ORG_NAME"
  echo ">>> COMPLETED $ORG_NAME (org $org_idx/20) - SUCCESS"
  log ""
done

################################################################################
# FINAL VALIDATION
################################################################################

echo "======================================================================"
echo ">>> FINAL VALIDATION"
echo "======================================================================"
log ""

log "Validating all 20 peer organizations..."
log "DEBUG: Peer org root: $PEER_ORGS_ROOT"

for org_idx in $(seq 1 20); do
  ORG_NAME="org${org_idx}"
  ORG_DOMAIN="${ORG_NAME}.example.com"
  ORG_DIR="$PEER_ORGS_ROOT/$ORG_DOMAIN"

  if [[ ! -d "$ORG_DIR" ]]; then
    error "Peer org directory missing: $ORG_DIR"
  fi
  if [[ ! -d "$ORG_DIR/msp" ]]; then
    error "Peer org MSP missing: $ORG_DIR/msp"
  fi
  if [[ ! -d "$ORG_DIR/peers/peer0.$ORG_DOMAIN/msp" ]]; then
    error "Peer0 MSP missing: $ORG_DIR/peers/peer0.$ORG_DOMAIN/msp"
  fi
  if [[ ! -d "$ORG_DIR/peers/peer0.$ORG_DOMAIN/tls" ]]; then
    error "Peer0 TLS missing: $ORG_DIR/peers/peer0.$ORG_DOMAIN/tls"
  fi

  success "  ✓ $ORG_NAME validated"
done

success "All peer organizations validated"
log ""

log "Validating orderer organization..."
log "DEBUG: Orderer org root: $ORDERER_ORG_DIR"

if [[ ! -d "$ORDERER_ORG_DIR" ]]; then
  error "Orderer organization directory missing: $ORDERER_ORG_DIR"
fi
if [[ ! -d "$ORDERER_ORG_DIR/msp" ]]; then
  error "Orderer organization MSP missing: $ORDERER_ORG_DIR/msp"
fi
success "✓ Orderer organization structure validated"

for idx in $(seq 1 5); do
  ORDERER_HOST="orderer${idx}.$ORDERER_DOMAIN"
  ORDERER_MSP_PATH="$ORDERER_ORG_DIR/orderers/$ORDERER_HOST/msp"
  ORDERER_TLS_PATH="$ORDERER_ORG_DIR/orderers/$ORDERER_HOST/tls"
  
  if [[ ! -d "$ORDERER_MSP_PATH" ]]; then
    error "Orderer${idx} MSP missing: $ORDERER_MSP_PATH"
  fi
  if [[ ! -d "$ORDERER_TLS_PATH" ]]; then
    error "Orderer${idx} TLS missing: $ORDERER_TLS_PATH"
  fi
  success "  ✓ orderer$idx validated"
done

success "Orderer organization validated"
log ""

################################################################################
# CLEANUP CA CLIENT CONTEXT (OPTIONAL)
################################################################################

log "Cleanup: Removing temporary CA client context..."
if [[ -d "$CA_CLIENT_ROOT" ]]; then
  rm -rf "$CA_CLIENT_ROOT"
  success "Temporary CA client context removed"
fi
log ""

################################################################################
# FINAL SUCCESS
################################################################################

echo "======================================================================"
echo ">>> BOOTSTRAP COMPLETED SUCCESSFULLY ✓"
echo "======================================================================"
log ""

log "Bootstrap Summary:"
log "  ✓ Orderer organization: 1"
log "  ✓ Orderer nodes: 5 (orderer1..orderer5)"
log "  ✓ Peer organizations: 20 (org1..org20)"
log "  ✓ Total CAs: 21"
log "  ✓ All crypto generated and validated"
log ""

log "Identity locations:"
log "  Orderer: $ORDERER_ORG_DIR/orderers"
log "  Peers: $PEER_ORGS_ROOT"
log ""

log "End time: $(date)"
log "Log file: $LOG_FILE"
log ""

success "BOOTSTRAP COMPLETE - READY FOR CHANNEL CREATION"
echo ""
