#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
FABRIC_CORE_DIR="$ROOT_DIR/fabric-scripts/core"
CHAINCODE_DIR="$ROOT_DIR/cpabe-chaincode"

CHANNEL_NAME="${FABRIC_CHANNEL:-cpabechannel}"
CHAINCODE_NAME="${FABRIC_CHAINCODE:-cpabe}"
CHAINCODE_VERSION="${FABRIC_CHAINCODE_VERSION:-1.0}"
CHAINCODE_SEQUENCE="${FABRIC_CHAINCODE_SEQUENCE:-1}"
CHAINCODE_LANG="${FABRIC_CHAINCODE_LANG:-typescript}"

export FABRIC_CHANNEL_NAME="$CHANNEL_NAME"
export CHANNEL_NAME="$CHANNEL_NAME"
export CC_NAME="$CHAINCODE_NAME"
export CC_VERSION="$CHAINCODE_VERSION"
export CC_SEQUENCE="$CHAINCODE_SEQUENCE"
export CC_RUNTIME_LANGUAGE="$CHAINCODE_LANG"
export CHAINCODE_PATH="$CHAINCODE_DIR"

echo "[fabric] channel: $CHANNEL_NAME"
echo "[fabric] chaincode: $CHAINCODE_NAME"

cd "$ROOT_DIR"

echo "[fabric] bootstrapping network"
bash "$FABRIC_CORE_DIR/bootstrap.sh"

echo "[fabric] creating channel"
bash "$FABRIC_CORE_DIR/create_channel.sh"

echo "[fabric] deploying chaincode from $CHAINCODE_DIR"
bash "$FABRIC_CORE_DIR/deploy_chaincode.sh"

echo "[fabric] network and chaincode should now be running"
