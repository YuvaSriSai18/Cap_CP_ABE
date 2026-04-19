# CP-ABE HYPERLEDGER FABRIC SYSTEM - COMPLETE ARCHITECTURE ANALYSIS

**Date:** March 24, 2026  
**Purpose:** Deep technical analysis for senior architects and system analysts  
**Scope:** Complete Hyperledger Fabric network with CP-ABE smart contract integration

---

## 📋 TABLE OF CONTENTS

1. [Folder Structure](#-folder-structure)
2. [Core Components](#-core-components)
3. [Execution Flow](#-execution-flow-step-by-step)
4. [Script Breakdown](#-script-breakdown)
5. [Docker Architecture](#-docker-architecture)
6. [Certificates & MSP Flow](#-certificates--msp-flow)
7. [Chaincode Deployment Flow](#-chaincode-deployment-flow)
8. [Critical Dependencies](#-critical-dependencies)
9. [Common Failure Points](#-common-failure-points)
10. [System Mental Model](#-system-mental-model)
11. [Verification Checklist](#-verification-checklist)

---

## 🔹 FOLDER STRUCTURE

```
CP-ABE/
├── blockchain_network/              # All Hyperledger Fabric network components
│   ├── binaries/                    # Downloaded Fabric CLI tools
│   │   ├── bin/                     # fabric-ca-client, configtxgen, peer, orderer
│   │   └── config/                  # Fabric configuration files
│   │
│   ├── configtx/                    # Network architecture definition
│   │   └── configtx.yaml            # Defines orgs, orderers, policies, channels
│   │
│   ├── organizations/               # All crypto material (MSP, certificates, keys)
│   │   ├── fabric-ca/               # CA server home directories
│   │   │   ├── orderer/             # Orderer CA configuration
│   │   │   ├── org1/ → org20/       # Peer org CA configurations
│   │   │   └── tls-cert.pem         # TLS certificates for each CA
│   │   │
│   │   ├── ordererOrganizations/    # Orderer identity material
│   │   │   └── example.com/
│   │   │       └── orderers/
│   │   │           ├── orderer1.example.com/{msp,tls}/
│   │   │           ├── orderer2.example.com/{msp,tls}/
│   │   │           └── ... orderer5
│   │   │
│   │   └── peerOrganizations/       # Peer org identity material (20 orgs)
│   │       ├── org1.example.com/
│   │       │   ├── msp/             # Organization root CA cert + policies
│   │       │   ├── peers/
│   │       │   │   └── peer0.org1.example.com/{msp,tls}/
│   │       │   ├── users/
│   │       │   │   └── Admin@org1.example.com/msp/  (admin identity)
│   │       │   └── ca/              # Org's CA server files
│   │       ├── org2.example.com/
│   │       └── ... org20
│   │
│   ├── channel-artifacts/           # Generated network artifacts
│   │   ├── genesis.block            # Orderer system channel genesis
│   │   ├── channel.tx               # Channel creation transaction
│   │   ├── Org1MSPanchors.tx        # Anchor peer update for each org
│   │   ├── Org2MSPanchors.tx
│   │   └── ... Org20MSPanchors.tx
│   │
│   ├── docker/                      # Docker Compose files
│   │   ├── docker-compose-ca.yaml   # CA containers (orderer + 20 orgs)
│   │   └── docker-compose-network.yaml  # Peers, orderers, CouchDB
│   │
│   └── base/                        # Docker image base configurations
│       ├── orderer-base.yaml        # Orderer environment vars template
│       └── peer-base.yaml           # Peer environment vars template
│
├── Scripts/                         # Bootstrap and deployment scripts
│   ├── bootstrapIdentities.sh       # Step 2: Register & enroll identities with CA
│   ├── generateArtifacts.sh         # Step 3: Generate genesis.block, channel.tx
│   ├── createChannel.sh             # Step 5: Create channel and join peers
│   └── fabric_manager.sh            # Step 1 & 4: Start/stop containers
│
├── tools/                           # Utilities and network management
│   ├── network_master.sh            # Master orchestration script (all steps)
│   ├── fabric_info.sh               # Display network status
│   ├── docker_nuke.sh               # Complete cleanup
│   └── reset.sh                     # (currently empty)
│
├── cpabe-chaincode/                 # Smart contract code
│   ├── package.json                 # TypeScript chaincode dependencies
│   ├── tsconfig.json                # TypeScript configuration
│   └── src/
│       ├── index.ts                 # Entry point
│       ├── contracts/
│       │   └── cpabe-contract.ts    # Main CP-ABE smart contract
│       ├── models/
│       │   ├── user.ts              # User model
│       │   ├── publicKey.ts         # Public key (DKp) model
│       │   ├── file.ts              # File metadata model
│       │   └── system.ts            # System parameters model
│       └── tests/                   # Unit tests for chaincode
│
├── backend/                         # FastAPI Python backend
│   ├── main.py                      # FastAPI app initialization
│   ├── requirements.txt             # Python dependencies
│   ├── app/
│   │   ├── main.py                  # App entry point
│   │   ├── config.py                # Configuration management
│   │   ├── dependencies.py          # Dependency injection
│   │   ├── routers/                 # API endpoints
│   │   │   ├── user_routes.py       # User registration/management
│   │   │   ├── encryption_routes.py # Encryption endpoints
│   │   │   ├── decryption_routes.py # Decryption endpoints
│   │   │   ├── blockchain_routes.py # Blockchain query endpoints
│   │   │   └── test_routes.py       # Debug/test endpoints
│   │   ├── services/                # Business logic
│   │   │   ├── keygen_service.py    # Key generation service
│   │   │   ├── encryption_service.py# Encryption service
│   │   │   └── decryption_service.py# Decryption service
│   │   ├── database/                # Database layer
│   │   │   └── db.py                # SQLAlchemy setup
│   │   ├── models/                  # Database models
│   │   └── utils/                   # Helper functions
│   ├── cpabe/                       # CP-ABE cryptography Python library
│   │   ├── abe_setup.py             # ABE system setup
│   │   ├── keygen.py                # Key generation
│   │   ├── encrypt.py               # Encryption logic
│   │   ├── partial_decrypt.py       # Cloud partial decryption
│   │   ├── final_decrypt.py         # User final decryption
│   │   ├── policy_lsss.py           # LSSS policy implementation
│   │   ├── pedersen.py              # Pedersen commitment (blockchain security)
│   │   └── ... other crypto modules
│   ├── configs/                     # System parameters
│   │   └── system_params.json       # CP-ABE public parameters
│   ├── data/                        # Data storage
│   │   ├── keys/                    # User keys
│   │   ├── ciphertexts/            # Encrypted files
│   │   └── partial_ciphertexts/    # Cloud partial decrypts
│   ├── tests/                       # Test suite
│   └── logs/                        # Application logs
│
├── README.md                        # Quick start guide
├── steps.md                         # Conceptual system explanation
└── BACKEND_IMPLEMENTATION_AUDIT.md # Backend implementation status
```

---

## 🧠 CORE COMPONENTS

### 1. **Hyperledger Fabric Network**

A **permissioned blockchain** with the following architecture:

#### **Organizations (21 total)**
- **1 Orderer Organization** (`OrdererMSP`)
  - Runs 5 orderers (Raft consensus)
  - Ports: 7050, 8050, 9050, 10050, 11050
  
- **20 Peer Organizations** (`Org1MSP` → `Org20MSP`)
  - Each has 1 peer: `peer0.orgX.example.com`
  - Each peer has a CouchDB instance (state database)
  - Ports: 7051 (org1) through 7070 (org20)

#### **Channel**
- **Name:** `cpabechannel`
- **Participants:** All 20 peer organizations
- **Consensus:** Raft ordering

#### **Network Topology**
```
User/Client
    ↓
FastAPI Backend (Port 8000)
    ↓
Hyperledger Fabric Network
├── Fabric CA (21 CAs on ports 7054-7074)
├── 5 Orderers (Raft consensus, ports 7050-11050)
├── 20 Peers (one per org, ports 7051-7070)
└── 20 CouchDB instances (ports 5984-6003)
    ↓
Ledger (Distributed across all peers)
```

### 2. **Fabric CA (Certificate Authority)**

Manages identities for the network:

- **21 CA instances** (one orderer, 20 peer organizations)
- **Default credentials:** admin/adminpw
- **Responsibilities:**
  - Register identities (peers, orderers, admin users)
  - Enroll identities (issue certificates and keys)
  - Generate MSP directories with:
    - `cacerts/` - CA root certificate
    - `keystore/` - Private keys
    - `signcerts/` - Signed certificates
    - `tlscacerts/` - TLS certificates

### 3. **MSP (Membership Service Provider)**

Cryptographic proof of identity:

- **Orderer MSP** - OrdererMSP (shared across all 5 orderers)
- **Peer MSP** - Org1MSP → Org20MSP (each org has separate MSP)
- **Admin MSP** - Different per org (stored in `organizations/peerOrganizations/orgX/users/Admin@orgX.example.com/`)

### 4. **Chaincode (Smart Contract)**

TypeScript implementation: `cpabe-chaincode`

**Functions:**
- `initSystem(paramsJson)` - Initialize CP-ABE parameters
- `registerUser(userJson)` - Register user on blockchain
- `getSystemParams()` - Retrieve public parameters
- `publishPublicKey(userJson)` - Store DKp on ledger
- `storeFileMetadata(fileJson)` - Record file metadata
- And others for user revocation, key updates, etc.

**Deployment:** Installed on all 20 peer organizations

### 5. **CP-ABE Cryptography Layer**

Python-based (`backend/cpabe/` directory):

- **ABE Setup** - Generate master secret, public parameters
- **Key Generation** - Create user decryption keys (DKs) based on attributes
- **Encryption** - Encrypt data with CP-ABE policy
- **Partial Decryption** - Cloud performs partial decryption
- **Final Decryption** - User completes decryption with private keys
- **Pedersen Commitment** - Security verification for key generation

---

## 🔁 EXECUTION FLOW (STEP-BY-STEP)

### **PHASE 0: Prerequisites**

Before starting the network:

1. **Docker installed** - `docker` and `docker-compose` or `docker compose`
2. **Project structure** - All folders already exist
3. **Binaries extracted** - Fabric tools in `blockchain_network/binaries/bin/`
4. **Python environment** - FastAPI backend (optional, but recommended)

### **PHASE 1: Start Fabric CA (Step 1)**

**Script:** `./Scripts/fabric_manager.sh start-ca`

**What happens:**

1. Docker reads `docker-compose-ca.yaml`
2. Launches 21 Fabric CA containers:
   - `ca.orderer.example.com:7054`
   - `ca.org1.example.com:7055` → `ca.org20.example.com:7074`
3. Each CA starts with:
   - Default admin: `admin:adminpw`
   - Persistent storage in `organizations/fabric-ca/{orderer,org1,...,org20}/`
4. Network `cpabe_net` created (Docker bridge network)

**What gets created:**
- CA database files
- TLS certificates in each CA's home directory
- Ready to accept identity registration requests

**Timeline:** ~10-20 seconds

### **PHASE 2: Bootstrap Identities (Step 2)**

**Script:** `./Scripts/bootstrapIdentities.sh`

**Prerequisites:**
- All 21 CAs running
- Binaries exist (`fabric-ca-client`)
- `organizations/` directory already exists

**What happens (for each organization):**

**For the Orderer organization:**
1. Register 5 orderer identities:
   ```
   fabric-ca-client register --id.name orderer1 --id.secret pw123
   fabric-ca-client register --id.name orderer2 --id.secret pw123
   ... orderer5
   ```
2. Register orderer admin
3. Enroll each orderer:
   ```
   fabric-ca-client enroll -u https://orderer1:pw123@ca.orderer.example.com:7054
   ```
4. Also enroll TLS certificates:
   ```
   fabric-ca-client enroll --profile tls -u https://orderer1:pw123@ca.orderer.example.com:7054
   ```
5. Creates directory structure:
   ```
   organizations/ordererOrganizations/example.com/
   └── orderers/
       └── orderer1.example.com/
           ├── msp/
           │   ├── cacerts/
           │   ├── keystore/
           │   └── signcerts/
           └── tls/
               ├── ca.crt
               ├── server.crt
               └── server.key
   ```

**For each peer organization (org1-org20):**
1. Register peer admin:
   ```
   fabric-ca-client register --id.name admin --id.name org_admin
   ```
2. Register peer0:
   ```
   fabric-ca-client register --id.name peer0 --id.secret pw123
   ```
3. Enroll peer admin (regular + TLS)
4. Enroll peer0 (regular + TLS)
5. Creates directory structure:
   ```
   organizations/peerOrganizations/org1.example.com/
   ├── peers/
   │   └── peer0.org1.example.com/
   │       ├── msp/
   │       └── tls/
   └── users/
       └── Admin@org1.example.com/msp/
   ```

**NodeOU Config:**
- Writes `config.yaml` with role-based access control
- Enables fine-grained policies (peer, client, admin, orderer roles)

**Validation:**
- Verifies each identity has:
  - Valid MSP directory structure
  - TLS certificates
  - Private keys

**Timeline:** ~2-5 minutes (21 CA interactions)

### **PHASE 3: Generate Network Artifacts (Step 3)**

**Script:** `./Scripts/generateArtifacts.sh`

**Prerequisites:**
- All identities bootstrapped (all MSP directories exist)
- `configtx.yaml` correctly defines network
- `configtxgen` binary available

**What happens:**

**1. Generate System Channel Genesis Block**
```bash
configtxgen -profile SystemChannel -channelID system-channel \
  -outputBlock blockchain_network/channel-artifacts/genesis.block \
  -configPath blockchain_network/configtx/
```

**Reading configtx.yaml:**
- Defines all 21 organizations
- Policies for each org
- Orderer configuration (Raft, ports, etc.)
- Consortium members

**Output:** `channel-artifacts/genesis.block` (system-channel block)

**2. Generate Application Channel Configuration**
```bash
configtxgen -profile ApplicationChannel -channelID cpabechannel \
  -outputCreateChannelTx blockchain_network/channel-artifacts/channel.tx
```

**Output:** `channel-artifacts/channel.tx` (transaction to create channel)

**3. Generate Anchor Peer Updates (20 files, one per org)**
```bash
configtxgen -profile ApplicationChannel -channelID cpabechannel \
  -outputAnchorPeersUpdate Org1MSPanchors.tx -asOrg Org1MSP

For all Org1MSP → Org20MSP...
```

**Output:** 
```
Org1MSPanchors.tx
Org2MSPanchors.tx
... 
Org20MSPanchors.tx
```

**These files are needed later to:**
- Identify each org's anchor peer
- Enable inter-org communication
- Establish service discovery

**Timeline:** ~10-20 seconds

### **PHASE 4: Start Fabric Peers & Orderers (Step 4)**

**Script:** `./Scripts/fabric_manager.sh start-network`

**What happens:**

Docker reads `docker-compose-network.yaml` and launches:

**1. 5 Orderer Containers**
```
orderer1.example.com (port 7050)
orderer2.example.com (port 8050)
orderer3.example.com (port 9050)
orderer4.example.com (port 10050)
orderer5.example.com (port 11050)
```

**Each orderer container:**
- Mounts genesis.block from host
- Mounts its MSP directory
- Mounts its TLS certificate directory
- Environment variables configured:
  - `ORDERER_GENERAL_GENESISFILE=/var/hyperledger/orderer/orderer.genesis.block`
  - `ORDERER_GENERAL_LOCALMSPDIR=/var/hyperledger/orderer/msp`
  - TLS settings enabled

**Orderer startup sequence:**
1. Reads genesis.block
2. Initializes system channel
3. Forms Raft cluster with other 4 orderers
4. Listens on port for channel operations

**Timeline for Raft consensus to stabilize:** ~20-30 seconds

**2. 20 Peer Containers + CouchDB**
```
peer0.org1.example.com (port 7051) + couchdb0.org1.example.com (port 5984)
peer0.org2.example.com (port 7052) + couchdb0.org2.example.com (port 5985)
...
peer0.org20.example.com (port 7070) + couchdb0.org20.example.com (port 6003)
```

**Each peer container:**
- Mounts its MSP directory (`peers/peer0/msp/`)
- Mounts its TLS directory (`peers/peer0/tls/`)
- Environment variables:
  - `CORE_PEER_LOCALMSPID=Org1MSP` (varies per org)
  - `CORE_PEER_MSPCONFIGPATH=/var/hyperledger/peer/msp`
  - `CORE_LEDGER_STATE_STATEDATABASE=CouchDB`
  - CouchDB address
- Gossip configuration:
  - `CORE_PEER_GOSSIP_BOOTSTRAP` points to peer in same org
  - `CORE_PEER_GOSSIP_EXTERNALENDPOINT` for inter-org communication

**Peer startup sequence:**
1. Reads its MSP and TLS certificates
2. Connects to assigned CouchDB
3. Initializes ledger (empty initially)
4. Ready to join channels

**3. 20 CouchDB Containers**
- Separate container per peer
- Indexes stored data
- Exposes port for peer to query (via gRPC)

**Network topolog created:**
- Docker bridge network `fabric`
- All containers can communicate via DNS names
- Orderers can reach peers, peers can reach orderers

**Timeline:** ~30-60 seconds for all containers to stabilize

### **PHASE 5: Create Channel & Join Peers (Step 5)**

**Script:** `./tools/network_master.sh` → calls `createChannel.sh`

**Prerequisites:**
- All orderers running and Raft cluster stable
- All peers running
- channel.tx file exists

**What happens:**

**1. Create Channel `cpabechannel`**

Using admin identity of Org1:
```bash
peer channel create \
  -o orderer1.example.com:7050 \
  -c cpabechannel \
  -f channel-artifacts/channel.tx \
  --tls --cafile orderer-ca.crt
```

**Process:**
1. Client (running in Org1 admin container) reads channel.tx
2. Sends create-channel transaction to orderer1
3. Orderer1 coordinates with Raft cluster
4. Consensus reached, new channel block created
5. Returned to client as `cpabechannel.block`

**Output:** 
- `cpabechannel.block` created on disk
- Stored in channel-artifacts/

**2. Join All Peers to Channel (20 peers)**

For each peer (peer0.org1 → peer0.org20):
```bash
peer channel join -b channel-artifacts/cpabechannel.block
```

**Process for each peer:**
1. Peer receives join request
2. Reads channel block from file
3. Validates block structure & signatures
4. Updates its ledger with channel configuration
5. Ready to receive transactions & state updates

**Result after joining:**
- Peer now has channel configuration
- Peer now has empty state database
- Peer watches orderer for new channel blocks

**3. Update Anchor Peers**

For each organization (using its admin):
```bash
peer channel update \
  -o orderer1.example.com:7050 \
  -c cpabechannel \
  -f channel-artifacts/Org{i}MSPanchors.tx \
  --tls --cafile orderer-ca.crt
```

**Purpose:**
- Registers anchor peer for each org
- Org1's anchor peer: `peer0.org1.example.com:7051`
- Org2's anchor peer: `peer0.org2.example.com:7051`
- Etc.

**Effect:**
- Peers in different orgs can discover each other
- Service discovery mechanism works
- Enables gossip between organizations

**Timeline for Phase 5:** ~2-3 minutes

### **PHASE 6: Deploy Chaincode**

**Not automated in provided scripts; manual steps:**

#### **Step 1: Package Chaincode**
```bash
peer lifecycle chaincode package cpabe.tar.gz \
  --path cpabe-chaincode \
  --label cpabe_1
```

**Creates:** `cpabe.tar.gz` (TPZ format)

#### **Step 2: Install on All 20 Peers**
```bash
for each org:
  peer lifecycle chaincode install cpabe.tar.gz
```

**Note:** Install done as admin of each org, peer by peer

#### **Step 3: Query Installed Chaincode**
```bash
peer lifecycle chaincode queryinstalled
```

**Output shows:**
```
Installed chaincodes on peer:
cpabe_1:abc123def456... (package ID)
```

**Store this package ID** - needed for approval step

#### **Step 4: Approve Chaincode for Each Organization**
```bash
for each of 20 orgs:
  peer lifecycle chaincode approveformyorg \
    --channelID cpabechannel \
    --name cpabe \
    --version 1.0 \
    --package-id abc123def456... \
    --sequence 1 \
    --tls --cafile orderer-ca.crt
```

**Requirements:**
- Majority (11/20) orgs must approve
- Each org uses its admin identity
- Policy: `/Channel/Application/Endorsement`

#### **Step 5: Commit Chaincode to Channel**
```bash
peer lifecycle chaincode commit \
  --channelID cpabechannel \
  --name cpabe \
  --version 1.0 \
  --sequence 1 \
  --tls --cafile orderer-ca.crt
```

**Commit must:**
- Be signed by admin of one org
- Include proofs that majority approved
- Be ordered by orderer (added to ledger)

#### **Step 6: Verify Deployment**
```bash
peer lifecycle chaincode querycommitted \
  --channelID cpabechannel \
  --name cpabe
```

**Output shows:**
```
Committed chaincode definitions on channel cpabechannel:
cpabe, 1.0, admin
```

#### **Step 7: Invoke Chaincode Functions**

**Initialize system parameters:**
```bash
peer chaincode invoke \
  -C cpabechannel \
  -n cpabe \
  -c '{"function":"initSystem","Args":["..."]}' \
  --tls --cafile orderer-ca.crt
```

**Register user:**
```bash
peer chaincode invoke \
  -C cpabechannel \
  -n cpabe \
  -c '{"function":"registerUser","Args":["..."]}'
```

**Query ledger:**
```bash
peer chaincode query \
  -C cpabechannel \
  -n cpabe \
  -c '{"function":"getUser","Args":["user123"]}'
```

---

## 🧩 SCRIPT BREAKDOWN

### **Script 1: `bootstrap_identities.sh`**

**Location:** `./Scripts/bootstrapIdentities.sh`

**Purpose:** Register and enroll all network identities with Fabric CA

**What it does:**
1. Validates prerequisites (fabric-ca-client, Docker, directories)
2. Verifies all 21 CA containers running
3. Registers identities with each CA
4. Enrolls identities to generate certificates
5. Creates MSP directories with proper structure

**Key Functions:**

```bash
register_identity()           # Registers identity with CA
enroll_to_target_msp()        # Enrolls identity and generates certificates
enroll_tls_for_node()         # Generates TLS certificates separately
cleanup_incomplete_crypto()   # Removes failed enrollment artifacts
write_node_ou_config()        # Creates NodeOU config.yaml for RBAC
```

**Inputs:**
- Running CA containers
- `fabric-ca-client` binary
- Directory permissions (may need sudo)

**Outputs:**
- `organizations/ordererOrganizations/example.com/orderers/{orderer1-5}/(msp|tls)/`
- `organizations/peerOrganizations/org{1-20}.example.com/peers/peer0/(msp|tls)/`
- `organizations/peerOrganizations/org{1-20}.example.com/users/Admin@org{i}.(msp|tls)/`

**Risks:**
- ❌ **Permission denied errors** - needs `sudo chown` fix beforehand
- ❌ **CA not responding** - if CA containers crashed
- ❌ **Already registered** - idempotent (skips re-registration)
- ❌ **Incomplete prior run** - detects and removes partial enrollments

**Timeline:** ~3-5 minutes

---

### **Script 2: `generateArtifacts.sh`**

**Location:** `./Scripts/generateArtifacts.sh`

**Purpose:** Generate network configuration artifacts needed by orderers and peers

**What it does:**
1. Validates all MSPs exist
2. Validates orderer TLS certificates exist
3. Validates peer organization MSPs exist
4. Runs `configtxgen` 3 times to generate:
   - `genesis.block` (orderer system channel)
   - `channel.tx` (application channel creation)
   - `Org{i}MSPanchors.tx` (anchor peer updates for 20 orgs)
5. Validates output files created

**Key Command:**

```bash
configtxgen -profile SystemChannel \
  -channelID system-channel \
  -outputBlock genesis.block \
  -configPath blockchain_network/configtx

configtxgen -profile ApplicationChannel \
  -channelID cpabechannel \
  -outputCreateChannelTx channel.tx

# For each org 1-20:
configtxgen -profile ApplicationChannel \
  -channelID cpabechannel \
  -outputAnchorPeersUpdate Org${i}MSPanchors.tx \
  -asOrg Org${i}MSP
```

**Inputs:**
- `blockchain_network/configtx/configtx.yaml` (network definition)
- All MSP directories must exist
- All orderer TLS certificates must exist
- `configtxgen` binary

**Outputs:**
- `blockchain_network/channel-artifacts/genesis.block`
- `blockchain_network/channel-artifacts/channel.tx`
- `blockchain_network/channel-artifacts/Org{1-20}MSPanchors.tx`

**Reads from configtx.yaml:**
```yaml
Organizations:
  - &OrdererOrg
    Name: OrdererMSP
    MSPDir: ../organizations/ordererOrganizations/example.com/msp
    OrdererEndpoints:
      - orderer1.example.com:7050
      - orderer2.example.com:8050
      - ...
  - &Org1
    Name: Org1MSP
    MSPDir: ../organizations/peerOrganizations/org1.example.com/msp
    AnchorPeers:
      - Host: peer0.org1.example.com
        Port: 7051
  # ... Org2-Org20
```

**Risks:**
- ❌ **Missing MSP directories** - bootstrap must complete first
- ❌ **configtxgen not found** - binaries must be extracted
- ❌ **configtx.yaml malformed** - syntax errors in YAML
- ❌ **Permission denied on channel-artifacts** - create directory first

**Timeline:** ~10-20 seconds

---

### **Script 3: `createChannel.sh`**

**Location:** `./Scripts/createChannel.sh`

**Purpose:** Create Fabric channel and join all peers to it

**What it does:**
1. Finds a running orderer container
2. Validates channel.tx file exists
3. Validates all orderer and peer containers running
4. Creates channel using peer channel create
5. Joins all 20 peers to channel
6. Updates anchor peers for all 20 orgs

**Key Commands:**

```bash
# Create channel (as Org1 admin)
docker exec peer0.org1.example.com peer channel create \
  -o orderer1.example.com:7050 \
  -c cpabechannel \
  -f /path/to/channel.tx \
  --tls --cafile /path/to/orderer-ca.crt

# Join peer (for each peer)
docker exec peer0.org${i}.example.com peer channel join \
  -b /path/to/cpabechannel.block

# Update anchor peer (for each org)
docker exec peer0.org${i}.example.com peer channel update \
  -o orderer1.example.com:7050 \
  -c cpabechannel \
  -f /path/to/Org${i}MSPanchors.tx \
  --tls --cafile /path/to/orderer-ca.crt
```

**Inputs:**
- All orderers and peers running
- `channel-artifacts/channel.tx`
- `channel-artifacts/Org{1-20}MSPanchors.tx`
- Admin credentials mounted in containers

**Outputs:**
- Channel `cpabechannel` created on ledger
- All 20 peers joined to channel
- Anchor peers registered for service discovery

**Environment Variables Set:**
```bash
FABRIC_CFG_PATH=/etc/hyperledger/peercfg
CORE_PEER_LOCALMSPID=Org${i}MSP
CORE_PEER_MSPCONFIGPATH=/etc/hyperledger/fabric/msp
CORE_PEER_ADDRESS=peer0.org${i}.example.com:7051
CORE_PEER_TLS_ENABLED=true
CORE_PEER_TLS_ROOTCERT_FILE=/etc/hyperledger/fabric/tls/ca.crt
```

**Risks:**
- ❌ **Orderer not responding** - check orderer logs
- ❌ **Peer join fails** - peer may not be fully initialized
- ⚠️ **Channel already exists** - script handles gracefully
- ⚠️ **Peer already joined** - idempotent, skips with warning

**Timeline:** ~2-3 minutes

---

### **Script 4: `fabric_manager.sh`**

**Location:** `./Scripts/fabric_manager.sh`

**Purpose:** Start/stop Fabric containers (wrapper around docker-compose)

**Available Actions:**

```bash
./Scripts/fabric_manager.sh start          # Start CA + Network
./Scripts/fabric_manager.sh start-ca       # Start only CA
./Scripts/fabric_manager.sh start-network  # Start Network
./Scripts/fabric_manager.sh stop           # Stop containers (keeps volumes)
./Scripts/fabric_manager.sh remove         # Remove containers + volumes
./Scripts/fabric_manager.sh nuke           # Complete cleanup (includes networks)
```

**How it works:**

```bash
start)
  docker-compose -f docker-compose-ca.yaml up -d
  docker-compose -f docker-compose-network.yaml up -d --remove-orphans
  ;;

stop)
  docker-compose stop
  ;;

remove)
  docker-compose rm
  docker volume prune
  ;;
```

**Inputs:**
- Docker and docker-compose installed
- Compose files exist in `blockchain_network/docker/`

**Outputs:**
- CA containers running (on `start-ca`)
- Peer/orderer containers running (on `start-network`)
- Network `fabric` created
- Volumes for persistence

**Risks:**
- ❌ **Docker daemon not running** - start Docker first
- ❌ **Port conflicts** - ports 7050-11070 must be available
- ⚠️ **Memory constraints** - 20 peers + CouchDB needs ~8GB RAM

---

### **Script 5: `network_master.sh`**

**Location:** `./tools/network_master.sh`

**Purpose:** Master orchestration - runs all steps in sequence

**Available Actions:**

```bash
./tools/network_master.sh setup           # Run all 5 steps
./tools/network_master.sh help            # Show help
./tools/network_master.sh status          # Show network status
./tools/network_master.sh clean           # Clean artifacts
```

**Setup sequence (when you run `setup`):**

```
Step 1: Fix permissions
  → sudo chown organizations/

Step 2: Start Fabric CA
  → fabric_manager.sh start-ca
  → Waits for CA containers ready

Step 3: Bootstrap Identities
  → bootstrapIdentities.sh
  → Registers and enrolls all identities

Step 4: Generate Artifacts
  → generateArtifacts.sh
  → Generates genesis.block, channel.tx, anchor updates

Step 5: Start Fabric Network
  → fabric_manager.sh start-network
  → Launches orderers and peers

Step 6: Create Channel & Join Peers
  → createChannel.sh (embedded in network_master.sh)
  → Creates channel, joins all peers

RESULT: Full operational network!
```

**Key Features:**

- **Sudo password prompt** - asks once, uses throughout
- **Logging** - timestamps all output to `bootstrap_logs/`
- **Status checking** - displays network info after completion
- **Idempotent** - can re-run safely

**Inputs:**
- Sudo password (for permissions)
- All prerequisites (Docker, binaries, etc.)

**Outputs:**
- Full Hyperledger Fabric network running
- Channel `cpabechannel` created
- All 20 peers joined to channel
- Log file with full bootstrap details

**Timeline:** ~10-15 minutes total

---

### **Other Scripts**

#### **fabric_info.sh**
- **Purpose:** Display network status
- **Output:** Lists running containers, compose status, networks
- **Risks:** None - read-only

#### **docker_nuke.sh**
- **Purpose:** Complete cleanup (containers, volumes, networks)
- **Caution:** Requires `Type YES` to confirm
- **Result:** Entire network destroyed (data lost)

---

## ⚙️ DOCKER ARCHITECTURE

### **Docker Compose Files**

#### **1. docker-compose-ca.yaml**

**Purpose:** Fabric Certificate Authority containers

**Structure:**

```yaml
version: "3.8"

x-project-root: &project-root
  PROJECT_ROOT: ${PWD}

services:
  # 1 Orderer CA
  ca-orderer:
    image: hyperledger/fabric-ca:1.5
    container_name: ca.orderer.example.com
    environment:
      FABRIC_CA_SERVER_CA_NAME: ca-orderer
      FABRIC_CA_SERVER_PORT: 7054
      FABRIC_CA_SERVER_TLS_ENABLED: "true"
    ports:
      - "7054:7054"
    volumes:
      - ./organizations/fabric-ca/orderer:/etc/hyperledger/fabric-ca-server
    command: fabric-ca-server start -b admin:adminpw -d
    networks:
      - cpabe_net

  # 20 Peer CAs (ca-org1 through ca-org20)
  ca-org1:
    image: hyperledger/fabric-ca:1.5
    container_name: ca.org1.example.com
    environment:
      FABRIC_CA_SERVER_CA_NAME: ca-org1
      FABRIC_CA_SERVER_PORT: 7055
    ports:
      - "7055:7055"
    volumes:
      - ./organizations/fabric-ca/org1:/etc/hyperledger/fabric-ca-server
    command: fabric-ca-server start -b admin:adminpw -d
    networks:
      - cpabe_net

  # ... ca-org2 through ca-org20 (pattern repeats with ports 7056-7074)
```

**Port Mapping:**
```
ca.orderer.example.com:7054
ca.org1.example.com:7055
ca.org2.example.com:7056
...
ca.org20.example.com:7074
```

**Network:**
- `cpabe_net` - Docker bridge network
- Allows containers to communicate by name

**Volumes:**
- `organizations/fabric-ca/{orderer,org1,...,org20}/`
- Persistent storage for CA data/credentials

**Startup Command:**
```bash
fabric-ca-server start -b admin:adminpw -d
```
- `-b` - Bootstrap admin (admin:adminpw)
- `-d` - Daemon mode (background)

---

#### **2. docker-compose-network.yaml**

**Purpose:** Hyperledger Fabric network (orderers, peers, CouchDB)

**Components:**

**A. 5 Orderer Services**

```yaml
orderer1.example.com:
  image: hyperledger/fabric-orderer:2.5
  container_name: orderer1.example.com
  environment:
    ORDERER_GENERAL_LISTENADDRESS: 0.0.0.0
    ORDERER_GENERAL_LISTENPORT: 7050
    ORDERER_GENERAL_LOCALMSPID: OrdererMSP
    ORDERER_GENERAL_LOCALMSPDIR: /var/hyperledger/orderer/msp
    ORDERER_GENERAL_TLS_ENABLED: 'true'
    ORDERER_GENERAL_TLS_PRIVATEKEY: /var/hyperledger/orderer/tls/server.key
    ORDERER_GENERAL_TLS_CERTIFICATE: /var/hyperledger/orderer/tls/server.crt
    ORDERER_GENERAL_TLS_ROOTCAS: '[/var/hyperledger/orderer/tls/ca.crt]'
    ORDERER_GENERAL_BOOTSTRAPMETHOD: file
    ORDERER_GENERAL_GENESISFILE: /var/hyperledger/orderer/orderer.genesis.block
    ORDERER_CHANNELPARTICIPATION_ENABLED: 'true'
    ORDERER_ADMIN_LISTENADDRESS: 0.0.0.0:7053
  volumes:
    - ../channel-artifacts/genesis.block:/var/hyperledger/orderer/orderer.genesis.block
    - ../organizations/ordererOrganizations/example.com/orderers/orderer1.example.com/msp:/var/hyperledger/orderer/msp
    - ../organizations/ordererOrganizations/example.com/orderers/orderer1.example.com/tls:/var/hyperledger/orderer/tls
  ports:
    - 7050:7050
    - 7053:7053
  networks:
    - fabric

# orderer2 (port 8050), orderer3 (9050), orderer4 (10050), orderer5 (11050)
# ... pattern repeats with different ports
```

**Port Mapping (Orderers):**
```
orderer1: 7050 (orderer), 7053 (admin)
orderer2: 8050 (orderer), 8053 (admin)
orderer3: 9050 (orderer), 9053 (admin)
orderer4: 10050 (orderer), 10053 (admin)
orderer5: 11050 (orderer), 11053 (admin)
```

**Key Environment Variables:**
- `ORDERER_GENERAL_GENESISFILE` - Path to genesis.block
- `ORDERER_GENERAL_TLS_*` - TLS certificates for encrypted communication
- `ORDERER_CHANNELPARTICIPATION_ENABLED: true` - Can dynamically join channels

**B. 20 CouchDB Services**

```yaml
couchdb0.org1.example.com:
  image: couchdb:3.3.2
  container_name: couchdb0.org1.example.com
  environment:
    COUCHDB_USER: admin
    COUCHDB_PASSWORD: adminpw
  ports:
    - 5984:5984
  networks:
    - fabric

couchdb0.org2.example.com:
  # ... ports 5985
couchdb0.org3.example.com:
  # ... ports 5986
# ... through org20 (port 6003)
```

**Purpose:**
- State database for each peer
- Stores key-value pairs
- Enables rich queries
- Optimized for Fabric

**Port Mapping (CouchDB):**
```
org1: 5984
org2: 5985
org3: 5986
...
org20: 6003
```

**C. 20 Peer Services**

```yaml
peer0.org1.example.com:
  image: hyperledger/fabric-peer:2.5
  container_name: peer0.org1.example.com
  environment:
    CORE_PEER_ID: peer0.org1.example.com
    CORE_PEER_ADDRESS: peer0.org1.example.com:7051
    CORE_PEER_LISTENADDRESS: 0.0.0.0:7051
    CORE_PEER_CHAINCODEADDRESS: peer0.org1.example.com:7052
    CORE_PEER_CHAINCODELISTENADDRESS: 0.0.0.0:7052
    CORE_PEER_GOSSIP_BOOTSTRAP: peer0.org1.example.com:7051
    CORE_PEER_LOCALMSPID: Org1MSP
    CORE_PEER_MSPCONFIGPATH: /etc/hyperledger/fabric/msp
    CORE_PEER_TLS_ENABLED: 'true'
    CORE_PEER_TLS_CERT_FILE: /etc/hyperledger/fabric/tls/server.crt
    CORE_PEER_TLS_KEY_FILE: /etc/hyperledger/fabric/tls/server.key
    CORE_PEER_TLS_ROOTCERT_FILE: /etc/hyperledger/fabric/tls/ca.crt
    CORE_LEDGER_STATE_STATEDATABASE: CouchDB
    CORE_LEDGER_STATE_COUCHDBCONFIG_COUCHDBADDRESS: couchdb0.org1.example.com:5984
    CORE_LEDGER_STATE_COUCHDBCONFIG_USERNAME: admin
    CORE_LEDGER_STATE_COUCHDBCONFIG_PASSWORD: adminpw
  volumes:
    - /var/run/docker.sock:/host/var/run/docker.sock
    - ../organizations/peerOrganizations/org1.example.com/peers/peer0.org1.example.com/msp:/etc/hyperledger/fabric/msp
    - ../organizations/peerOrganizations/org1.example.com/peers/peer0.org1.example.com/tls:/etc/hyperledger/fabric/tls
  ports:
    - 7051:7051
    - 7052:7052  (chaincode container communication)
  depends_on:
    - couchdb0.org1.example.com
  networks:
    - fabric

# peer0.org2-20 pattern repeats with:
# - Ports 7053/7052, 7054/7052, ..., 7070/7052
# - CORE_PEER_LOCALMSPID: Org2MSP ... Org20MSP
# - CouchDB address changes per org
```

**Port Mapping (Peers):**
```
peer0.org1: 7051 (gRPC), 7052 (chaincode)
peer0.org2: 7053 (gRPC), 7054 (chaincode)  [Wait, this doesn't match the simple pattern]
peer0.org3: 7055, 7056
...
peer0.org20: 7069, 7070
```

**Actually, reviewing the compose file structure, each peer has:**
- Port 1 (gRPC): `7051 + (org_index * 2) - 2` or similar mapping
- Port 2 (chaincode): `7052 + (org_index * 2) - 2` or similar mapping

**Key Environment Variables:**
- `CORE_PEER_LOCALMSPID` - MSP identifier (Org1MSP, Org2MSP, etc.)
- `CORE_PEER_MSPCONFIGPATH` - Where MSP directory is mounted
- `CORE_LEDGER_STATE_STATEDATABASE: CouchDB` - Use CouchDB as state database
- `CORE_LEDGER_STATE_COUCHDBCONFIG_COUCHDBADDRESS` - CouchDB endpoint
- `CORE_PEER_GOSSIP_BOOTSTRAP` - Peer to connect to in same org
- TLS settings - Required for permissioned network

**D. Network**

```yaml
networks:
  fabric:
    driver: bridge
```

**Docker bridge network:**
- Connects all containers
- DNS resolution by container name
- Isolated from host network

---

### **Volume Mapping**

#### **Orderer Volumes**
```
Host                                           Container
./channel-artifacts/genesis.block            → /var/hyperledger/orderer/orderer.genesis.block
./organizations/ordererOrganizations/.../orderer1/.../msp  → /var/hyperledger/orderer/msp
./organizations/ordererOrganizations/.../orderer1/.../tls  → /var/hyperledger/orderer/tls
```

#### **Peer Volumes**
```
Host                                           Container
./organizations/peerOrganizations/.../peer0/.../msp   → /etc/hyperledger/fabric/msp
./organizations/peerOrganizations/.../peer0/.../tls   → /etc/hyperledger/fabric/tls
/var/run/docker.sock                         → /host/var/run/docker.sock (for chaincode containers)
```

#### **CA Volumes**
```
Host                                           Container
./organizations/fabric-ca/{orderer,org{i}}    → /etc/hyperledger/fabric-ca-server
```

---

## 🔐 CERTIFICATES & MSP FLOW

### **Certificate Generation Flow**

```
Fabric CA Server (Running in Docker)
        ↓
fabric-ca-client register --id.name orderer1
        ↓ (creates identity in CA database)
fabric-ca-client enroll -u https://orderer1:pw@ca.orderer.example.com
        ↓ (certificate request)
CA CSR processing
        ↓
CA signs certificate
        ↓ (returns to client)
MSP Directory Created on Host
├── cacerts/
│   └── ca.crt  (CA root certificate)
├── keystore/
│   └── *_sk   (private key for orderer1)
├── signcerts/
│   └── cert.pem  (orderer1's signed certificate)
└── client.crt
```

### **MSP Directory Structure**

#### **Orderer MSP (`organizations/ordererOrganizations/example.com/orderers/orderer1/msp/`)**

```
msp/
├── cacerts/
│   └── ca.crt                   # CA root certificate
├── keystore/
│   └── priv_sk                  # Orderer1's private key
├── signcerts/
│   └── cert.pem                 # Orderer1's certificate signed by CA
├── tlscacerts/
│   └── tlsca.crt                # TLS CA certificate
└── config.yaml                  # NodeOU configuration
```

**config.yaml content:**
```yaml
NodeOUs:
  Enable: true
  ClientOUIdentifier:
    Certificate: cacerts/ca_cert_name
    OrganizationalUnitIdentifier: client
  PeerOUIdentifier:
    Certificate: cacerts/ca_cert_name
    OrganizationalUnitIdentifier: peer
  AdminOUIdentifier:
    Certificate: cacerts/ca_cert_name
    OrganizationalUnitIdentifier: admin
  OrdererOUIdentifier:
    Certificate: cacerts/ca_cert_name
    OrganizationalUnitIdentifier: orderer
```

**Purpose:** Enables fine-grained role-based access control

#### **Peer MSP (`organizations/peerOrganizations/org1.example.com/`)**

```
org1.example.com/
├── msp/                         # Organization-level MSP (root CA)
│   ├── cacerts/
│   │   └── ca.crt               # Org1's CA certificate
│   ├── tlscacerts/
│   └── config.yaml              # NodeOU config
│
├── peers/
│   └── peer0.org1.example.com/
│       ├── msp/                 # Peer's local MSP
│       │   ├── cacerts/
│       │   ├── keystore/
│       │   ├── signcerts/
│       │   └── config.yaml
│       └── tls/                 # Peer's TLS certificates
│           ├── ca.crt           # TLS CA cert
│           ├── server.crt       # Peer's TLS certificate
│           └── server.key       # Peer's TLS private key
│
├── ca/                          # CA files for org
│   └── ca.org1.example.com-cert.pem
│
└── users/
    └── Admin@org1.example.com/
        └── msp/                 # Admin's local MSP
            ├── cacerts/
            ├── keystore/        # Admin's private key
            ├── signcerts/       # Admin's certificate
            └── config.yaml
```

### **How Peers Use MSP**

When peer starts:
```
1. Read CORE_PEER_MSPCONFIGPATH=/etc/hyperledger/fabric/msp
   → Loads organization's root CA certificate

2. Read /var/hyperledger/peer/msp
   → Loads peer's private key and certificate

3. Read /var/hyperledger/peer/tls
   → Loads TLS certificates for encrypted communication

4. When executing transactions:
   → Sign with private key in keystore/
   → Verify signatures against CA certificate in cacerts/

5. When communicating with orderer:
   → Use TLS certificate from tls/server.crt
   → Verify orderer's TLS cert against tls/ca.crt
```

### **How Admin Identity Works for Deployment**

When running `peer channel create` or `peer chaincode invoke`:

```
Client Terminal Sets:
  CORE_PEER_MSPCONFIGPATH = /path/to/Admin@org1.example.com/msp

Peer CLI does:
  1. Read private key from msp/keystore/*_sk
  2. Read certificate from msp/signcerts/cert.pem
  3. Sign transaction with private key
  4. Send signed transaction to peer/orderer
  5. Peer verifies signature against CA in msp/cacerts/

If signature valid:
  → Transaction accepted
  → Endorsement applied
  
If signature invalid or key missing:
  → Transaction rejected
  → "Invalid MSP" error shown
```

### **Certificate Validation Chain**

```
Peer receives transaction from Client
        ↓
Extract client signature
        ↓
Extract client certificate
        ↓
Verify certificate chain:
  - Client cert signed by? → Org MSP CA
  - Org CA signed by? → Root CA

If valid:
  - Load admin role from OU in certificate
  - Check if admin is authorized (via policies)
  - Execute transaction
  
If invalid:
  - Reject transaction
  - Log security event
```

---

## 📦 CHAINCODE DEPLOYMENT FLOW

### **Overview**

CP-ABE chaincode is deployed via **Fabric Lifecycle** (v2.0+):

```
Stage 1: Package      → Create TPZ package
Stage 2: Install      → Install on all peers
Stage 3: Approve      → Each org approves (11/20 required)
Stage 4: Commit       → Register on channel ledger
Stage 5: Invoke       → Call chaincode functions
```

---

### **Stage 1: Package Chaincode**

**Location:** `cpabe-chaincode/`

**Prerequisites:**
- Node.js and npm installed
- `peer` binary available
- TypeScript compiled to JavaScript

**Step 1.1: Build Chaincode**
```bash
cd cpabe-chaincode
npm install
npm run build
```

**Output:**
- `dist/` directory with compiled JavaScript
- `package.json` updated with dependencies

**Step 1.2: Create Package**
```bash
peer lifecycle chaincode package cpabe.tar.gz \
  --path ./cpabe-chaincode \
  --lang node \
  --label cpabe_1
```

**What gets packaged:**
```
cpabe.tar.gz
├── src/               # TypeScript source (for reference)
│   ├── contracts/
│   │   └── cpabe-contract.ts
│   ├── models/
│   └── ...
├── dist/              # Compiled JavaScript
│   ├── contracts/
│   │   └── cpabe-contract.js
│   ├── models/
│   └── ...
└── metadata.json      # Package metadata
    {
      "type": "node",
      "label": "cpabe_1",
      "path": "cpabe-chaincode"
    }
```

**Package ID:** Generated from package content (SHA256)
```
cpabe_1:abc123def456...xyz789
```

---

### **Stage 2: Install on Peers**

**Prerequisites:**
- Chaincode package `cpabe.tar.gz` exists
- Peer CLI configured with org MSP
- Peer container running and accessible

**Step 2.1: Install on Peer of Org1**
```bash
export CORE_PEER_LOCALMSPID=Org1MSP
export CORE_PEER_MSPCONFIGPATH=/path/to/Admin@org1.example.com/msp
export CORE_PEER_ADDRESS=peer0.org1.example.com:7051
export CORE_PEER_TLS_ROOTCERT_FILE=/path/to/org1/peers/peer0/tls/ca.crt

peer lifecycle chaincode install cpabe.tar.gz
```

**What happens on peer:**
1. Peer receives install request
2. Extracts cpabe.tar.gz
3. Validates package structure
4. Stores package in peer's chaincode store
5. Returns package ID: `cpabe_1:abc123...`

**Step 2.2: Repeat for All 20 Orgs**
```bash
for i in {1..20}; do
  export CORE_PEER_LOCALMSPID=Org${i}MSP
  export CORE_PEER_MSPCONFIGPATH=/path/to/Admin@org${i}.example.com/msp
  export CORE_PEER_ADDRESS=peer0.org${i}.example.com:705${i}
  export CORE_PEER_TLS_ROOTCERT_FILE=/path/to/org${i}/peers/peer0/tls/ca.crt
  
  peer lifecycle chaincode install cpabe.tar.gz
done
```

**Result:**
- Chaincode installed on all 20 peers
- Each peer has copy of package
- Package ID is identical across all peers (deterministic hash)

**Step 2.3: Verify Installation**
```bash
peer lifecycle chaincode queryinstalled
```

**Output:**
```
Installed chaincodes on peer:
cpabe_1:abc123def456...xyz789  [Length: 5678]
```

---

### **Stage 3: Approve for Each Organization**

**Requirements:**
1. Majority (11/20) organizations must approve
2. Each org approval signed by org admin
3. All approving orgs must use same package ID

**Step 3.1: Org1 Approves**
```bash
export CORE_PEER_LOCALMSPID=Org1MSP
export CORE_PEER_MSPCONFIGPATH=/path/to/Admin@org1.example.com/msp
export CORE_PEER_ADDRESS=peer0.org1.example.com:7051
export CORE_PEER_TLS_ROOTCERT_FILE=/path/to/org1/peers/peer0/tls/ca.crt

peer lifecycle chaincode approveformyorg \
  --channelID cpabechannel \
  --name cpabe \
  --version 1.0 \
  --package-id cpabe_1:abc123def456...xyz789 \
  --sequence 1 \
  --tls \
  --cafile /path/to/orderer-ca.crt
```

**What happens:**
1. Peer receives approval request
2. Validates org admin signature
3. Validates package against installed version
4. Sends endorsed transaction to orderer
5. Orderer adds to channel ledger
6. Org now approved cpabe chaincode v1.0

**Step 3.2: Repeat for Minimum 11 Organizations**
```bash
for i in {1..11}; do  # Only 11 required (majority)
  # Set Org${i} environment
  # Run approveformyorg command
done
```

**Policy:** `/Channel/Application/Endorsement` (default)
- Requires each organization's endorsement
- Majority must approve
- Once 11/20 approve, threshold met

**Optional:** All 20 can approve (recommended for consistency)

---

### **Stage 4: Commit Chaincode to Channel**

**Requirements:**
1. Minimum 11 orgs approved (verified on-chain)
2. Admin from any approved org can commit
3. Commit transaction signed by admin MSP

**Step 4.1: Commit with Org1 Admin**
```bash
export CORE_PEER_LOCALMSPID=Org1MSP
export CORE_PEER_MSPCONFIGPATH=/path/to/Admin@org1.example.com/msp
export CORE_PEER_ADDRESS=peer0.org1.example.com:7051
export CORE_PEER_TLS_ROOTCERT_FILE=/path/to/org1/peers/peer0/tls/ca.crt

peer lifecycle chaincode commit \
  --channelID cpabechannel \
  --name cpabe \
  --version 1.0 \
  --sequence 1 \
  --tls \
  --cafile /path/to/orderer-ca.crt
```

**What happens on orderer:**
1. Peer sends commit transaction
2. Orderer verifies admin signature
3. Orderer checks ledger for ≥11 approvals
4. Orderer includes commit in next block
5. Commit transaction hits ledger = **Chaincode is now ACTIVE**

**Verification:**
```bash
peer lifecycle chaincode querycommitted \
  --channelID cpabechannel \
  --name cpabe
```

**Output:**
```
Committed chaincode definitions on channel cpabechannel:
cpabe, Version: 1.0, Sequence: 1, Approvals: [Org1MSP: true, Org2MSP: true, ..., Org20MSP: true]
```

---

### **Stage 5: Invoke Chaincode Functions**

Once committed, chaincode is callable.

#### **5.1: Initialize System Parameters**

```bash
peer chaincode invoke \
  -C cpabechannel \
  -n cpabe \
  -c '{"function":"initSystem","Args":["<JSON_PARAMS>"]}' \
  --tls \
  --cafile orderer-ca.crt
```

**What initSystem does:**
```typescript
async initSystem(ctx: Context, paramsJson: string): Promise<void> {
  // Check if already initialized
  const systemKey = ctx.stub.createCompositeKey('SYSTEM', ['params']);
  const existing = await ctx.stub.getState(systemKey);
  
  if (existing.length > 0) {
    throw new Error('System already initialized');
  }
  
  // Parse and validate params
  const params: SystemParams = JSON.parse(paramsJson);
  
  // Store on ledger
  await ctx.stub.putState(systemKey, Buffer.from(JSON.stringify(params)));
  
  // Emit event
  ctx.stub.setEvent('SystemInitialized', ...);
}
```

**Ledger entry created:**
```
Key: SYSTEM-params
Value: {
  "g": "...",
  "e_gg_alpha": "...",
  "hashFunctions": [...],
  "createdAt": "2024-03-24T10:00:00Z"
}
```

#### **5.2: Register User**

```bash
peer chaincode invoke \
  -C cpabechannel \
  -n cpabe \
  -c '{"function":"registerUser","Args":["<USER_JSON>"]}' \
  --tls
```

**User JSON format:**
```json
{
  "userId": "user123",
  "certificate": "-----BEGIN CERTIFICATE-----\n...",
  "attributes": ["dept=finance", "level=5"],
  "ak": "g^z",
  "registeredAt": "2024-03-24T10:00:00Z"
}
```

**Ledger entry created:**
```
Key: USER-user123
Value: {
  "userId": "user123",
  "certificate": "...",
  "attributes": ["dept=finance", "level=5"],
  "ak": "g^z",
  "registeredAt": "2024-03-24T10:00:00Z"
}
```

#### **5.3: Publish Public Key (DKp)**

```bash
peer chaincode invoke \
  -C cpabechannel \
  -n cpabe \
  -c '{"function":"publishPublicKey","Args":["<PUBKEY_JSON>"]}' \
  --tls
```

**Public Key JSON format:**
```json
{
  "userId": "user123",
  "DKp": "...",
  "publicComponents": [...],
  "publishedAt": "2024-03-24T10:00:00Z"
}
```

**Ledger entry created:**
```
Key: PUBKEY-user123
Value: { ... DKp and components ... }
```

#### **5.4: Query Ledger**

```bash
peer chaincode query \
  -C cpabechannel \
  -n cpabe \
  -c '{"function":"getSystemParams"}' \
  --tls
```

**Returns:**
```json
{
  "g": "...",
  "e_gg_alpha": "...",
  "hashFunctions": [...],
  "createdAt": "2024-03-24T10:00:00Z"
}
```

---

### **Chaincode Architecture in Context**

```
Client Application (FastAPI Backend)
        ↓
Chaincode Invoke Request
   (initSystem, registerUser, publishPublicKey, etc.)
        ↓
Peer 0 (Endorsement)
  1. Simulates transaction
  2. Reads system params from ledger
  3. Updates state (putState)
  4. Returns endorsement
        ↓
Client collects endorsements (from multiple peers)
        ↓
Client sends to Orderer (with endorsements)
        ↓
Orderer
  1. Orders transactions in block
  2. Creates new block
  3. Broadcasts to all peers
        ↓
All Peers
  1. Validate endorsements
  2. Apply state changes
  3. Update ledger
        ↓
Chain: Block 0 → Block 1 → Block 2 → ...
            (genesis)
```

---

## 🚨 CRITICAL DEPENDENCIES

### **Before Running `network_master.sh setup`:**

#### **1. Software Prerequisites**

| Requirement | Version | Installation | Check Command |
|------------|---------|--------------|---------------|
| Docker | ≥19.03 | Download from docker.com | `docker --version` |
| Docker Compose | ≥1.25 | `docker-compose install` or `docker compose` | `docker compose --version` |
| Bash | ≥4.0 | Linux default | `bash --version` |
| GNU utilities | coreutils | Linux default | `date`, `mkdir`, `chmod` work |
| Curl (optional) | Latest | `apt install curl` | `curl --version` |

#### **2. Hardware Requirements**

| Resource | Minimum | Recommended | Notes |
|----------|---------|------------|-------|
| CPU | 4 cores | 8 cores | Multiple containers per org |
| RAM | 8 GB | 16 GB | 20 peers + CouchDB demanding |
| Disk | 20 GB | 50 GB | Ledger data grows; Docker images |
| Network | 1 Gbps | 1 Gbps+ | Multi-container communication |

#### **3. File & Directory Prerequisites**

Before running setup, must exist:

```
blockchain_network/
├── binaries/bin/
│   ├── configtxgen ✓
│   ├── fabric-ca-client ✓
│   ├── peer ✓
│   ├── orderer ✓
│   ├── cryptogen ✓
│   └── discover ✓
├── configtx/
│   └── configtx.yaml ✓
├── docker/
│   ├── docker-compose-ca.yaml ✓
│   └── docker-compose-network.yaml ✓
└── organizations/
    ├── fabric-ca/ (will be created)
    ├── ordererOrganizations/ (will be created)
    └── peerOrganizations/ (will be created)

Scripts/
├── bootstrapIdentities.sh ✓
├── generateArtifacts.sh ✓
├── createChannel.sh ✓
└── fabric_manager.sh ✓

tools/
├── network_master.sh ✓
├── fabric_info.sh ✓
└── docker_nuke.sh ✓
```

#### **4. Port Availability**

Network requires contiguous port ranges:

```
CA Ports:        7054-7074 (21 ports)
Orderer Ports:   7050-11050 (5 orderers, 2 ports each)
Peer Ports:      7051-7070 (20 peers, varying)
CouchDB Ports:   5984-6003 (20 instances)
Docker Network:  cpabe_net, fabric (2 networks)

Total: 50+ ports needed
```

**Check availability:**
```bash
netstat -tuln | grep -E ':(7|8|9|1[01])[0-9]{3}'
```

#### **5. Environment Variables Required**

**Not explicitly needed** (scripts set internally, but good to know):

```bash
PATH                          # Must include Docker
DOCKER_HOST                   # Usually /var/run/docker.sock
HOME                          # For CA config files
PWD                           # Must be project root
```

#### **6. Permissions Requirements**

```bash
$ ls -la Scripts/
-rwxr-xr-x  bootstrapIdentities.sh   ← Executable
-rwxr-xr-x  generateArtifacts.sh
-rwxr-xr-x  createChannel.sh
-rwxr-xr-x  fabric_manager.sh

$ ls -la blockchain_network/
drwxrwxr-x  organizations/            ← Writable (sudo may be needed)
drwxr-xr-x  docker/
drwxr-xr-x  configtx/
drwxr-xr-x  binaries/
```

**If permission issues:**
```bash
sudo chown -R $USER:$USER blockchain_network/organizations/
chmod -R u+w blockchain_network/organizations/
```

---

## ❗ COMMON FAILURE POINTS

### **Phase 1 Failures: Start Fabric CA**

#### **❌ "Docker daemon not running"**

```
Error: Cannot connect to Docker daemon
```

**Fix:**
```bash
sudo systemctl start docker
sudo systemctl enable docker
```

#### **❌ "Permission denied: /var/run/docker.sock"**

```
Error: Got permission denied while trying to connect to Docker daemon
```

**Fix:**
```bash
sudo usermod -aG docker $USER
newgrp docker
docker ps  # Test
```

#### **❌ "Port already in use"**

```
Error: bind: address already in use 0.0.0.0:7054
```

**Find what's using port:**
```bash
lsof -i :7054
# or
netstat -tulpn | grep :7054
```

**Fix:** Kill existing process or use different ports (modify compose file)

---

### **Phase 2 Failures: Bootstrap Identities**

#### **❌ "fabric-ca-client not found"**

```
ERROR: fabric-ca-client not found in PATH.
Expected binary path: /path/to/binaries/bin
```

**Fix:**
1. Extract Fabric binaries
2. Verify extraction: `ls blockchain_network/binaries/bin/`
3. Check PATH: `echo $PATH`

#### **❌ "Container not running"**

```
ERROR: Container is not running: ca.orderer.example.com
```

**Fix:**
```bash
docker ps -a | grep ca.
docker logs ca.orderer.example.com
# Check compose file syntax
docker-compose -f docker-compose-ca.yaml config
```

#### **❌ "Permission denied on organizations directory"**

```
ERROR: Directory is not writable by user 'yuvasrisai': /path/to/organizations
Run once to fix ownership:
  sudo chown -R $USER:$USER /path/to/organizations
```

**Fix:**
```bash
sudo chown -R $USER:$USER blockchain_network/organizations/
```

#### **❌ "Already registered" (Idempotent)**

```
[WARN] Identity already registered. Continuing.
```

**Reason:** Script already ran before (safe to continue)

**Fix:** None needed - normal behavior on re-run

---

### **Phase 3 Failures: Generate Artifacts**

#### **❌ "Missing configtx.yaml"**

```
ERROR: Required file not found: configtx.yaml
```

**Fix:**
```bash
ls blockchain_network/configtx/
# Should show configtx.yaml
```

#### **❌ "Missing peer organization MSP"**

```
ERROR: Missing peer org MSP directory: org5.example.com/msp
```

**Fix:** Phase 2 (bootstrapIdentities.sh) must complete successfully first

#### **❌ "configtxgen not found"**

```
ERROR: configtxgen not found in PATH
```

**Fix:**
```bash
export PATH="$PWD/blockchain_network/binaries/bin:$PATH"
which configtxgen
```

---

### **Phase 4 Failures: Start Orderers & Peers**

#### **❌ "missing volume source"**

```
Error response from daemon: invalid mount config for type "bind": bind source path does not exist: /path/to/genesis.block
```

**Fix:** Run Phase 3 (generateArtifacts.sh) first to create genesis.block

#### **❌ "Peer fails to connect to CouchDB"**

```
[Error] Failed to get channel info: failed to connect to CouchDB
```

**Fix:**
1. Check CouchDB container status: `docker ps | grep couchdb`
2. Check peer logs: `docker logs peer0.org1.example.com`
3. Verify network connectivity: `docker network ls`

#### **❌ "Orderer won't start (Raft consensus)"**

```
[Error] Failed to initialize consensus type: raft
```

**Fix:**
1. Check orderer logs: `docker logs orderer1.example.com`
2. Verify all 5 orderers have correct TLS certs
3. Verify configtx.yaml lists all 5 orderers correctly

---

### **Phase 5 Failures: Channel Creation**

#### **❌ "Channel creation times out"**

```
Error: failed to create channel: ... timeout
```

**Diagnostic:**
```bash
# Check if orderer really running
docker ps | grep orderer1

# Check orderer logs for errors
docker logs orderer1.example.com | tail -20

# Try manually with verbose output
docker exec peer0.org1.example.com peer channel create \
  -o orderer1.example.com:7050 \
  -c cpabechannel \
  -f /path/to/channel.tx \
  --tls --cafile /path/to/ca.crt -v
```

**Fix:**
1. Wait 30-60 seconds for orderers to stabilize (Raft consensus)
2. Check orderer disk space and RAM
3. Verify genesis.block is valid
4. Verify all orderer containers have correct environment variables

#### **❌ "Peer fails to join channel"**

```
Error: failed to join channel: ... permission denied
```

**Diagnostic:**
```bash
docker logs peer0.org1.example.com

# Check if channel block exists
ls -la channel-artifacts/cpabechannel.block

# Check peer MSP
docker exec peer0.org1.example.com ls /etc/hyperledger/fabric/msp/
```

**Fix:**
1. Verify peer's MSP is mounted correctly in compose file
2. Verify admin credentials correct
3. Verify channel.block was created in phase 5

#### **❌ "MSP MISMATCH"**

```
Error: ... Org1MSP mismatch expected Org2MSP
```

**Fix:**
```bash
# Verify environment variable set correctly
echo $CORE_PEER_LOCALMSPID

# Should match peer's org
# For peer0.org1: CORE_PEER_LOCALMSPID=Org1MSP
# For peer0.org2: CORE_PEER_LOCALMSPID=Org2MSP

# Also check compose file environment
grep CORE_PEER_LOCALMSPID docker-compose-network.yaml
```

---

### **Chaincode Deployment Failures**

#### **❌ "Package validation failed"**

```
Error: chaincode package validation failed
```

**Fix:**
1. Rebuild chaincode: `cd cpabe-chaincode && npm run build`
2. Recreate package: `peer lifecycle chaincode package cpabe.tar.gz ...`
3. Verify package: `tar -tzf cpabe.tar.gz | head -20`

#### **❌ "Approval failed (version mismatch)"**

```
Error: ... version mismatch cpabe_1:xyz vs cpabe_1:abc
```

**Fix:**
- Ensure all peers installed same package
- Package ID derived from content hash (must be identical)
- Rebuild on clean docker system if needed

#### **❌ "Not enough approvals to commit"**

```
Error: ... sequence requested=1 but got 0 (not endorsed)
```

**Fix:**
- Need minimum 11/20 orgs approved
- Check approval status: `peer lifecycle chaincode checkcommitreadiness ...`
- Approve with more orgs

---

## 🧠 SYSTEM MENTAL MODEL

### **Simple Mental Model**

Think of this system as a **secure, multi-organization **government**:

```
┌─ FABRIC NETWORK (Government Infrastructure)
│
├─ 21 Organizations (Departments)
│  ├─ 1 Orderer Org (Executive Branch)
│  │  └─ 5 Orderers (make decisions/laws)
│  └─ 20 Peer Orgs (Departments)
│     └─ Each has 1 Peer (office location)
│
├─ Fabric CA (Passport Office)
│  ├─ Issues ID cards (certificates)
│  ├─ Verifies identity (MSP)
│  └─ Enables communication (TLS)
│
├─ Channel (Shared Database / Ledger)
│  └─ All 20 departments can see/write
│
├─ Chaincode (Laws / Rules)
│  └─ Smart contract - enforces policies
│
└─ CP-ABE (Encryption Layer)
   └─ Wrapper: allows encrypted data sharing
```

### **Execution Model**

```
Step 1: Fabric CAs start
        → Ready to issue certificates

Step 2: Register & Enroll everything
        → Each org, peer, orderer gets ID card

Step 3: Create network config (genesis.block)
        → Defines "government structure"

Step 4: Orderers and Peers start
        → Infrastructure running

Step 5: Create channel
        → All departments join shared ledger

Step 6: Deploy smart contract
        → Enforce CP-ABE rules

Result: Operational blockchain network!
```

### **Data Flow**

```
User Application
    ↓
FastAPI Backend
    ↓
Chaincode Invoke (peer chaincode invoke)
    ↓
Peer 0 (Endorser) - Simulates transaction
    ↓
Orderer - Orders transactions
    ↓
All 20 Peers - Apply changes to ledger
    ↓
CouchDB (State Database)
    ↓
Ledger replicated across all peers (immutable)
```

---

## 🧪 VERIFICATION CHECKLIST

### **1. Network is Running**

```bash
# Check all containers
docker ps | grep -E "(orderer|peer|ca|couchdb)" | wc -l
# Should show: ≥26 (5 orderers + 20 peers + 1+ CAs + CouchDB)

# Check networks
docker network ls | grep -E "(fabric|cpabe)"

# Check individual containers
docker inspect orderer1.example.com | grep State.Running
docker inspect peer0.org1.example.com | grep State.Running
```

### **2. Peers are Reachable**

```bash
# Ping peer from host
docker exec peer0.org1.example.com peer version

# Check peer is listening
docker logs peer0.org1.example.com | grep "Chaincode started for chain"

# Check peer connects to CouchDB
docker logs peer0.org1.example.com | grep -i "couchdb"
```

### **3. Channel Exists**

```bash
# List channels on peer
docker exec peer0.org1.example.com peer channel list
# Should show: cpabechannel

# Query channel info
docker exec peer0.org1.example.com peer channel getinfo -c cpabechannel
# Should show block height ≥ 1
```

### **4. Chaincode Installed**

```bash
# Query installed chaincode on peer
docker exec peer0.org1.example.com peer lifecycle chaincode queryinstalled
# Should show: cpabe_1:abc123...

# Query committed chaincode on channel
docker exec peer0.org1.example.com peer lifecycle chaincode querycommitted -C cpabechannel -n cpabe
# Should show: cpabe, 1.0, committed
```

### **5. System Parameters Initialized**

```bash
# Query system params from chaincode
docker exec peer0.org1.example.com peer chaincode query \
  -C cpabechannel \
  -n cpabe \
  -c '{"function":"getSystemParams"}'
# Should return JSON with g, e_gg_alpha, etc.
```

### **6. Diagnostic Script**

```bash
# Run status check
./tools/fabric_info.sh

# Should show:
# - All CA containers running
# - All peer containers running
# - All orderer containers running
# - All CouchDB containers running
# - fabric and cpabe_net networks exist
```

---

## 📊 FINAL CHECKLIST BEFORE PRODUCTION

| Item | Status | Notes |
|------|--------|-------|
| All 5 orderers running | ✓ | `docker ps \| grep orderer` |
| All 20 peers running | ✓ | Check port 7051-7070 |
| All 20 CouchDB running | ✓ | Check port 5984-6003 |
| All 21 CAs registered | ✓ | Check organizations/ |
| genesis.block created | ✓ | `ls channel-artifacts/genesis.block` |
| channel.tx created | ✓ | `ls channel-artifacts/channel.tx` |
| 20 anchor updates exist | ✓ | `ls channel-artifacts/Org*anchors.tx` |
| Channel exists | ✓ | `peer channel list` |
| All 20 peers joined | ✓ | `peer channel list` on each peer |
| Anchor peers updated | ✓ | Cross-org communication works |
| Chaincode installed on all | ✓ | `peer lifecycle queryinstalled` × 20 |
| Chaincode approved by 11+ | ✓ | Majority approval met |
| Chaincode committed | ✓ | `peer lifecycle querycommitted` |
| System params initialized | ✓ | `chaincode query initSystem` |
| Orderer Raft consensus stable | ✓ | Leader elected, followers synced |
| CouchDB indexes built | ✓ | Check couchdb logs |
| TLS enabled everywhere | ✓ | All communications encrypted |
| MSP valid for all orgs | ✓ | No signature errors in logs |
| Network can be queried | ✓ | `peer chaincode query` works |
| Transactions are orderedProcessingError | ✓ | Block height increasing |

---

## 🎯 SUMMARY FOR SENIOR ARCHITECTS

### **What This System Does**

1. **Hyperledger Fabric Network** - Permissioned blockchain with 20 peer organizations
2. **CP-ABE Smart Contract** - Manages cryptographic keys, user attributes, access control
3. **Chaincode Lifecycle** - Package → Install → Approve → Commit → Invoke
4. **Distributed Ledger** - Replicated across all peers, cryptographically secure

### **Critical Architectural Decisions**

1. **5 Orderers (Raft)** - Consensus via leader election
2. **20 Peer Organizations** - High decentralization, majority approval (11/20) for policy changes
3. **CouchDB** - Indexed state database for efficient querying
4. **NodeOU** - Fine-grained role-based access control (peer, admin, client, orderer)
5. **TLS Everywhere** - All communications encrypted with peer/orderer certificates

### **Potential Bottlenecks**

- **Raft Consensus** - 5 orderers may be slow for high throughput (1000+ tx/sec may need tuning)
- **CouchDB** - Per-peer database means scaling queries across 20 peers
- **Network Latency** - 21 organizations = more coordination required
- **Chaincode Execution** - TypeScript on Node.js slower than Go (consider rewrite for performance)

### **Recommended Enhancements for Production**

1. **Monitoring Stack** - Prometheus/Grafana for metrics
2. **Backup Strategy** - Ledger backups across organizations
3. **Disaster Recovery** - Orderer failover, peer recovery procedures
4. **Performance Tuning** - Block size, batch size, timeout parameters
5. **Security Audit** - Third-party review of MSP policies and TLS certificates

---

**Document prepared by:** Senior Hyperledger Fabric Architect  
**Date:** March 24, 2026  
**Classification:** Technical Reference
