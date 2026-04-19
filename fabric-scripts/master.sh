#!/bin/bash

################################################################################
# FABRIC MASTER CONTROLLER
# Purpose: Orchestrate the full Fabric lifecycle in a modular, reproducible way
################################################################################

set -e
set -o pipefail

# Color codes for output
BLUE='\033[0;34m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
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

error() {
  echo -e "${RED}[ERROR]${NC} $1"
  exit 1
}

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(readlink -f "$SCRIPT_DIR/..")"
CORE_DIR="$SCRIPT_DIR/core"
UTILS_DIR="$SCRIPT_DIR/utils"
LOGS_DIR="$PROJECT_ROOT/logs"

if [[ "$PWD" != "$PROJECT_ROOT" ]]; then
  error "Run from project root: $PROJECT_ROOT. Example: ./fabric-scripts/master.sh setup"
fi

usage() {
  echo "Usage: ./fabric-scripts/master.sh {setup|start|clean|clean-artifacts|deploy|prune|status}"
  echo ""
  echo "Commands:"
  echo "  setup           Setup network through channel creation"
  echo "  start           Start orderers and peers"
  echo "  clean           Run full cleanup"
  echo "  clean-artifacts Remove generated artifacts and logs"
  echo "  deploy          Deploy chaincode"
  echo "  prune           Prune Docker containers/images/volumes"
  echo "  status          Show container counts and status"
  echo "  --help|-h       Show this help"
}

################################################################################
# MASTER LOGGING SETUP
################################################################################

init_logging() {
  # Create logs directory if it doesn't exist
  if [[ ! -d "$LOGS_DIR" ]]; then
    mkdir -p "$LOGS_DIR" || error "Failed to create logs directory: $LOGS_DIR"
  fi

  # Setup main master.sh logging with timestamp
  MASTER_TIMESTAMP=$(date +"%Y%m%d_%H%M%S")
  MASTER_LOG_FILE="${LOGS_DIR}/master_${MASTER_TIMESTAMP}.log"

  # Redirect all master.sh output (stdout and stderr) to both terminal and log file
  exec 1> >(tee -a "${MASTER_LOG_FILE}")
  exec 2>&1

  log "Master script logging initialized"
  log "Master log file: ${MASTER_LOG_FILE}"
}

require_sudo() {
  if [[ $EUID -ne 0 ]]; then
    if [[ "${FABRIC_SKIP_SUDO:-0}" == "1" ]]; then
      echo -e "${YELLOW}[WARN]${NC} FABRIC_SKIP_SUDO=1 set; continuing without sudo"
    else
      echo -e "${YELLOW}[WARN]${NC} This script requires sudo privileges to manage Docker containers and files"
      echo -e "${BLUE}[INFO]${NC} Requesting sudo password..."
      exec sudo "$0" "$@"
    fi
  fi
}

# Function to setup logging for a command
setup_command_logging() {
  local command_name="$1"
  local timestamp=$(date +"%Y%m%d_%H%M%S")
  local log_file="$LOGS_DIR/${command_name}_${timestamp}.log"
  
  # Initialize log file with header
  {
    echo "================================================================================"
    echo "FABRIC MASTER COMMAND LOG"
    echo "Command: $command_name"
    echo "Timestamp: $(date '+%Y-%m-%d %H:%M:%S')"
    echo "Project Root: $PROJECT_ROOT"
    echo "================================================================================"
    echo ""
  } > "$log_file"
  
  echo "$log_file"
}

# Function to run subshell with full output logging
run_command_with_full_logging() {
  local log_file="$1"
  shift
  local exit_code
  
  # Redirect all output (stdout/stderr) to log file while displaying on terminal
  {
    "$@"
    exit_code=$?
  } 2>&1 | while IFS= read -r line; do
    echo "$line" | tee -a "$log_file"
  done
  
  return $exit_code
}

################################################################################
# STRICT STEP EXECUTION WRAPPER
# Ensures every step fails immediately on error with clear messaging
################################################################################

run_step() {
  local step_name="$1"
  local step_script="$2"
  local step_number="${3:-}"
  shift 3  # Remove the first 3 arguments
  
  echo ""
  echo -e "${BLUE}════════════════════════════════════════════════════════════${NC}"
  if [[ -n "$step_number" ]]; then
    log "STEP $step_number: $step_name"
  else
    log "RUNNING: $step_name"
  fi
  echo -e "${BLUE}════════════════════════════════════════════════════════════${NC}"
  
  if [[ ! -x "$step_script" ]]; then
    error "Script not found or not executable: $step_script"
  fi
  
  # Execute step with exit on failure
  # $@ now contains only the remaining arguments to pass to the script
  if "$step_script" "$@"; then
    echo ""
    echo -e "${GREEN}════════════════════════════════════════════════════════════${NC}"
    success "✓ STEP COMPLETED: $step_name"
    echo -e "${GREEN}════════════════════════════════════════════════════════════${NC}"
    return 0
  else
    local exit_code=$?
    echo ""
    echo -e "${RED}════════════════════════════════════════════════════════════${NC}"
    error "✗ STEP FAILED: $step_name (exit code: $exit_code)"
    echo -e "${RED}════════════════════════════════════════════════════════════${NC}"
    exit $exit_code
  fi
}

################################################################################
# PRE-FLIGHT CHECKS BEFORE SETUP
################################################################################

run_precheck() {
  log "Running pre-flight system checks..."
  echo ""
  
  if [[ ! -x "$UTILS_DIR/precheck.sh" ]]; then
    error "Pre-flight check script not found: $UTILS_DIR/precheck.sh"
  fi
  
  if "$UTILS_DIR/precheck.sh"; then
    log "All pre-flight checks passed - proceeding with setup"
    echo ""
    return 0
  else
    local exit_code=$?
    error "Pre-flight checks failed (exit code: $exit_code). Fix errors before continuing."
    exit $exit_code
  fi
}

################################################################################
# SETUP PIPELINE WITH STRICT STEP CONTROL
################################################################################

run_setup() {
  log "Starting Fabric setup pipeline (through channel creation)..."
  echo ""
  log "PIPELINE SEQUENCE:"
  log "  1. Clean (mandatory, full system reset)"
  log "  2. Pre-flight checks"
  log "  3. Start CA (21 certificate authorities)"
  log "  4. Bootstrap (generate identities AND TLS certificates)"
  log "  5. Generate Artifacts (uses TLS certs from step 4)"
  log "  6. Start Orderers (5-node Raft cluster)"
  log "  7. Start Peers (20 peer nodes)"
  log "  8. Create Channel (mychannel on orderers)"
  log "  9. Deploy Chaincode (cpabe smart contract)"
  echo ""
  log "CRITICAL DEPENDENCY:"
  log "  ⚠️  Bootstrap MUST complete before Generate Artifacts"
  log "  ⚠️  TLS certs are created ONLY during Bootstrap"
  log "  ⚠️  configtxgen requires TLS certs for EtcdRaft consenters"
  log "  ⚠️  Wrong order WILL cause: 'no such file or directory' errors"
  echo ""
  
  # STEP 1: Clean entire system (forced, no user confirmation)
  run_step "Full System Cleanup" "$CORE_DIR/clean.sh" "1" --force

  # STEP 2: Pre-flight checks against the freshly cleaned workspace
  run_precheck

  # STEP 3: Start CA
  run_step "Start Certificate Authorities" "$CORE_DIR/start_ca.sh" "3"
  
  # STEP 4: Bootstrap Identities
  run_step "Bootstrap Identities and MSP Directories" "$CORE_DIR/bootstrap.sh" "4"
  
  # STEP 5: Generate Artifacts
  run_step "Generate Artifacts (Genesis + Channel TX)" "$CORE_DIR/generate_artifacts.sh" "5"
  
  # STEP 6: Start Orderers
  run_step "Start Orderer Cluster" "$CORE_DIR/start_orderers.sh" "6"
  
  # STEP 7: Start Peers
  run_step "Start Peer Nodes" "$CORE_DIR/start_peers.sh" "7"
  
  # STEP 8: Create Channel
  run_step "Create Channel" "$CORE_DIR/create_channel.sh" "8"
  
  echo ""
  echo -e "${GREEN}╔════════════════════════════════════════════════════════════╗${NC}"
  echo -e "${GREEN}║        ✓ SETUP PIPELINE COMPLETED (NO CC) ✓           ║${NC}"
  echo -e "${GREEN}╚════════════════════════════════════════════════════════════╝${NC}"
  echo ""
  success "Hyperledger Fabric network is now ready"
  success "Channel: mychannel"
  success "Peers: 20 organizations (peer0.org{1-20}.example.com)"
  success "Orderers: 5-node Raft cluster"
  success "Chaincode: ready to deploy via deploy command"
}

# Wrapper to handle logging for setup command - this is called from case statement
_run_setup_with_logging() {
  local log_file=$(setup_command_logging "setup")
  
  log "Starting setup command..."
  log "Logging to: $log_file"
  
  # Temporarily disable set -e to capture exit code
  set +e
  (
    run_setup
  ) 2>&1 | while IFS= read -r line; do
    echo "$line" | tee -a "$log_file"
  done
  local exit_code=${PIPESTATUS[0]}
  set -e
  
  if [[ $exit_code -eq 0 ]]; then
    {
      echo ""
      echo "================================================================================"
      echo "SETUP COMMAND COMPLETED SUCCESSFULLY"
      echo "End Time: $(date '+%Y-%m-%d %H:%M:%S')"
      echo "================================================================================"
    } | tee -a "$log_file"
  else
    {
      echo ""
      echo "================================================================================"
      echo "SETUP COMMAND FAILED"
      echo "Exit Code: $exit_code"
      echo "End Time: $(date '+%Y-%m-%d %H:%M:%S')"
      echo "================================================================================"
    } | tee -a "$log_file"
  fi
  
  return $exit_code
}

run_start() {
  log "Starting orderers and peers..."
  "$CORE_DIR/start_orderers.sh"
  "$CORE_DIR/start_peers.sh"
  success "Orderers and peers started"
}

# Wrapper to handle logging for start command
_run_start_with_logging() {
  local log_file=$(setup_command_logging "start")
  
  log "Starting start command..."
  log "Logging to: $log_file"
  
  set +e
  (
    run_start
  ) 2>&1 | while IFS= read -r line; do
    echo "$line" | tee -a "$log_file"
  done
  local exit_code=${PIPESTATUS[0]}
  set -e
  
  if [[ $exit_code -eq 0 ]]; then
    {
      echo ""
      echo "================================================================================"
      echo "START COMMAND COMPLETED SUCCESSFULLY"
      echo "End Time: $(date '+%Y-%m-%d %H:%M:%S')"
      echo "================================================================================"
    } | tee -a "$log_file"
  else
    {
      echo ""
      echo "================================================================================"
      echo "START COMMAND FAILED"
      echo "Exit Code: $exit_code"
      echo "End Time: $(date '+%Y-%m-%d %H:%M:%S')"
      echo "================================================================================"
    } | tee -a "$log_file"
  fi
  
  return $exit_code
}

run_clean() {
  log "Running full cleanup..."
  "$CORE_DIR/clean.sh"
  success "Cleanup completed"
}

# Wrapper to handle logging for clean command
_run_clean_with_logging() {
  local log_file=$(setup_command_logging "clean")
  
  log "Starting clean command..."
  log "Logging to: $log_file"
  
  set +e
  (
    run_clean
  ) 2>&1 | while IFS= read -r line; do
    echo "$line" | tee -a "$log_file"
  done
  local exit_code=${PIPESTATUS[0]}
  set -e
  
  if [[ $exit_code -eq 0 ]]; then
    {
      echo ""
      echo "================================================================================"
      echo "CLEAN COMMAND COMPLETED SUCCESSFULLY"
      echo "End Time: $(date '+%Y-%m-%d %H:%M:%S')"
      echo "================================================================================"
    } | tee -a "$log_file"
  else
    {
      echo ""
      echo "================================================================================"
      echo "CLEAN COMMAND FAILED"
      echo "Exit Code: $exit_code"
      echo "End Time: $(date '+%Y-%m-%d %H:%M:%S')"
      echo "================================================================================"
    } | tee -a "$log_file"
  fi
  
  return $exit_code
}

run_clean_artifacts() {
  log "Cleaning generated artifacts and logs..."
  rm -rf "$PROJECT_ROOT/blockchain_network/organizations"
  rm -rf "$PROJECT_ROOT/.fabric-ca-client"
  rm -rf "$PROJECT_ROOT/logs"/*
  rm -rf "$PROJECT_ROOT/blockchain_network/channel-artifacts"
  rm -rf "$PROJECT_ROOT/blockchain_network/system-genesis-block"
  success "Artifact cleanup completed"
}

# Wrapper to handle logging for clean-artifacts command
_run_clean_artifacts_with_logging() {
  local log_file=$(setup_command_logging "clean-artifacts")
  
  log "Starting clean-artifacts command..."
  log "Logging to: $log_file"
  
  set +e
  (
    run_clean_artifacts
  ) 2>&1 | while IFS= read -r line; do
    echo "$line" | tee -a "$log_file"
  done
  local exit_code=${PIPESTATUS[0]}
  set -e
  
  if [[ $exit_code -eq 0 ]]; then
    {
      echo ""
      echo "================================================================================"
      echo "CLEAN-ARTIFACTS COMMAND COMPLETED SUCCESSFULLY"
      echo "End Time: $(date '+%Y-%m-%d %H:%M:%S')"
      echo "================================================================================"
    } | tee -a "$log_file"
  else
    {
      echo ""
      echo "================================================================================"
      echo "CLEAN-ARTIFACTS COMMAND FAILED"
      echo "Exit Code: $exit_code"
      echo "End Time: $(date '+%Y-%m-%d %H:%M:%S')"
      echo "================================================================================"
    } | tee -a "$log_file"
  fi
  
  return $exit_code
}

run_deploy() {
  log "Deploying chaincode..."
  "$CORE_DIR/deploy_chaincode.sh"
  success "Chaincode deployment completed"
}

# Wrapper to handle logging for deploy command
_run_deploy_with_logging() {
  local log_file=$(setup_command_logging "deploy")
  
  log "Starting deploy command..."
  log "Logging to: $log_file"
  
  set +e
  (
    run_deploy
  ) 2>&1 | while IFS= read -r line; do
    echo "$line" | tee -a "$log_file"
  done
  local exit_code=${PIPESTATUS[0]}
  set -e
  
  if [[ $exit_code -eq 0 ]]; then
    {
      echo ""
      echo "================================================================================"
      echo "DEPLOY COMMAND COMPLETED SUCCESSFULLY"
      echo "End Time: $(date '+%Y-%m-%d %H:%M:%S')"
      echo "================================================================================"
    } | tee -a "$log_file"
  else
    {
      echo ""
      echo "================================================================================"
      echo "DEPLOY COMMAND FAILED"
      echo "Exit Code: $exit_code"
      echo "End Time: $(date '+%Y-%m-%d %H:%M:%S')"
      echo "================================================================================"
    } | tee -a "$log_file"
  fi
  
  return $exit_code
}

run_status() {
  log "Fetching Docker status..."

  if ! command -v docker >/dev/null 2>&1; then
    error "Docker is not installed or not in PATH"
  fi

  local ca_count orderer_count peer_count
  ca_count=$(docker ps --format '{{.Names}}' | grep -c '^ca\.' || true)
  orderer_count=$(docker ps --format '{{.Names}}' | grep -c '^orderer[0-9]\.example\.com$' || true)
  peer_count=$(docker ps --format '{{.Names}}' | grep -c '^peer0\.org[0-9]\+\.example\.com$' || true)

  log "Running containers:"
  log "  CAs: $ca_count"
  log "  Orderers: $orderer_count"
  log "  Peers: $peer_count"

  "$UTILS_DIR/docker_status.sh"
}

run_prune() {
  log "Pruning Docker containers, images, networks, and volumes..."
  docker system prune -af --volumes
  success "Docker prune completed"
}

# Wrapper to handle logging for prune command
_run_prune_with_logging() {
  local log_file
  log_file=$(setup_command_logging "prune")

  log "Starting prune command..."
  log "Logging to: $log_file"

  set +e
  (
    run_prune
  ) 2>&1 | while IFS= read -r line; do
    echo "$line" | tee -a "$log_file"
  done
  local exit_code=${PIPESTATUS[0]}
  set -e

  if [[ $exit_code -eq 0 ]]; then
    {
      echo ""
      echo "================================================================================"
      echo "PRUNE COMMAND COMPLETED SUCCESSFULLY"
      echo "End Time: $(date '+%Y-%m-%d %H:%M:%S')"
      echo "================================================================================"
    } | tee -a "$log_file"
  else
    {
      echo ""
      echo "================================================================================"
      echo "PRUNE COMMAND FAILED"
      echo "Exit Code: $exit_code"
      echo "End Time: $(date '+%Y-%m-%d %H:%M:%S')"
      echo "================================================================================"
    } | tee -a "$log_file"
  fi

  return $exit_code
}

# Wrapper to handle logging for status command
_run_status_with_logging() {
  local log_file=$(setup_command_logging "status")
  
  log "Starting status command..."
  log "Logging to: $log_file"
  
  set +e
  (
    run_status
  ) 2>&1 | while IFS= read -r line; do
    echo "$line" | tee -a "$log_file"
  done
  local exit_code=${PIPESTATUS[0]}
  set -e
  
  if [[ $exit_code -eq 0 ]]; then
    {
      echo ""
      echo "================================================================================"
      echo "STATUS COMMAND COMPLETED SUCCESSFULLY"
      echo "End Time: $(date '+%Y-%m-%d %H:%M:%S')"
      echo "================================================================================"
    } | tee -a "$log_file"
  else
    {
      echo ""
      echo "================================================================================"
      echo "STATUS COMMAND FAILED"
      echo "Exit Code: $exit_code"
      echo "End Time: $(date '+%Y-%m-%d %H:%M:%S')"
      echo "================================================================================"
    } | tee -a "$log_file"
  fi
  
  return $exit_code
}

case "${1:-}" in
  --help|-h)
    usage
    exit 0
    ;;
  setup|start|clean|clean-artifacts|deploy|prune|status)
    require_sudo "$@"
    init_logging
    ;;
  *)
    usage
    exit 1
    ;;
esac

case "${1:-}" in
  setup)
    _run_setup_with_logging
    ;;
  start)
    _run_start_with_logging
    ;;
  clean)
    _run_clean_with_logging
    ;;
  clean-artifacts)
    _run_clean_artifacts_with_logging
    ;;
  deploy)
    _run_deploy_with_logging
    ;;
  prune)
    _run_prune_with_logging
    ;;
  status)
    _run_status_with_logging
    ;;
esac
