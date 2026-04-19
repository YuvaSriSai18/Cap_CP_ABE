**1. Paper Breakdown**
This breakdown is derived from the paper title plus the system flow documented in [steps.md](steps.md) and the cryptographic design comments in [backend/cpabe](backend/cpabe). If you want a literal paper-to-code mapping, provide the PDF so I can align section and equation numbers.

1) Blockchain (Fabric role)
- Should do: act as key-management authority and audit layer: store global public params, DKp, user status, file metadata, and traceability index; enforce revocation and integrity; gate key operations by MSP identity.
- Inputs: system params, DKp, user registrations, file metadata, revocation events.
- Outputs: persisted DKp, revocation status, traceability mapping AK -> userId, auditable events.

2) Key generation (DKs, DKp)
- Should do: user-side KeyGen_u outputs DKs (secret scalar z) and transform key TK; blockchain-side KeyGen_blockchain uses validator shares to derive DKp without reconstructing alpha.
- Inputs: GP, userId, attributes, validator shares and endorsements.
- Outputs: DKs (secret to user), TK to blockchain, DKp stored on ledger.

3) Secret sharing (Pedersen)
- Should do: distributed setup across validators so alpha is never reconstructed; only e(g,g)^alpha and g^alpha are computed by interpolation.
- Inputs: n, t, pairing group, validator randomness.
- Outputs: validator shares, public params e(g,g)^alpha and g^alpha.

4) Ledger storage (DKp)
- Should do: store DKp per user, status ACTIVE/REVOKED, allow retrieval by userId, enable AK indexing for traceability.
- Inputs: DKp + userId.
- Outputs: DKp record + AK index.

5) Encryption (CP-ABE + hybrid)
- Should do: hybrid encryption: R in GT, Keysym = H0(R), AES encrypt data, s = H1(R, file), CP-ABE encrypt s under policy using public params e(g,g)^alpha and g^alpha.
- Inputs: file bytes, policy, public params.
- Outputs: CTsym + CTabe + metadata.

6) Partial decryption (cloud role)
- Should do: verify policy satisfaction, compute CTP using DKp components and LSSS weights; return partial result without revealing plaintext.
- Inputs: CTabe, DKp, user attributes.
- Outputs: CTP and matching attributes.

7) Full decryption (user role)
- Should do: recover R using C and CTP with secret z, derive Keysym, decrypt AES, verify CTP against e(g,g)^alpha to ensure integrity.
- Inputs: CTsym, CTabe, CTP, DKs.
- Outputs: plaintext or rejection.

8) Revocation mechanism
- Should do: set user and DKp status to REVOKED; cloud must deny partial decryption for revoked users.
- Inputs: userId, revoke request.
- Outputs: updated status on ledger; decryption denied.

9) Traceability
- Should do: map AK to userId via ledger index and support audit queries.
- Inputs: AK.
- Outputs: userId.

**2. Codebase Mapping Table**
| Component | Status | Code Location | Issue |
| --- | --- | --- | --- |
| Blockchain (Fabric role) | Partial | [cpabe-chaincode/src/contracts/cpabe-contract.ts](cpabe-chaincode/src/contracts/cpabe-contract.ts), [backend/app/services/blockchain_service.py](backend/app/services/blockchain_service.py), [backend/app/config.py](backend/app/config.py) | Chaincode exists but backend uses in-memory mock and FABRIC_ENABLED is false by default; no SDK integration to invoke chaincode or enforce MSP identity. |
| KeyGen_u (DKs, TK) | Partial | [backend/cpabe/keygen.py](backend/cpabe/keygen.py), [backend/app/services/user_service.py](backend/app/services/user_service.py) | KeyGen_u reads public_params['g_alpha'] but setup produces 'g1'; g_alpha is missing. TK generation likely fails. |
| KeyGen_blockchain (DKp) | Partial | [backend/cpabe/keygen_blockchain.py](backend/cpabe/keygen_blockchain.py), [backend/app/services/user_service.py](backend/app/services/user_service.py) | Uses simplified sum of shares and requires alpha from load_params (alpha is not stored). User service bypasses validator math and reuses TK fields to fabricate DKp. |
| Pedersen secret sharing | Implemented (local) | [backend/cpabe/pedersen.py](backend/cpabe/pedersen.py), [backend/cpabe/abe_setup.py](backend/cpabe/abe_setup.py), [backend/cpabe/validate_pedersen.py](backend/cpabe/validate_pedersen.py) | Pedersen setup is local-only; validator coordination is simulated, not tied to Fabric peers or endorsements. |
| Ledger storage (DKp) | Partial | [cpabe-chaincode/src/contracts/cpabe-contract.ts](cpabe-chaincode/src/contracts/cpabe-contract.ts), [cpabe-chaincode/src/models/publicKey.ts](cpabe-chaincode/src/models/publicKey.ts), [backend/app/services/blockchain_service.py](backend/app/services/blockchain_service.py) | Ledger schema exists in chaincode, but backend stores DKp in memory; no chaincode calls. |
| Encryption (CP-ABE + hybrid) | Partial | [backend/cpabe/encrypt.py](backend/cpabe/encrypt.py), [backend/app/services/encryption_service.py](backend/app/services/encryption_service.py) | Encryption depends on g1 from load_params, but load_params sets g1 to None; CP-ABE component may break. |
| Partial decryption (cloud) | Partial | [backend/cpabe/partial_decrypt.py](backend/cpabe/partial_decrypt.py), [backend/app/services/decryption_service.py](backend/app/services/decryption_service.py) | LSSS weight computation uses float least-squares and rounding; not valid over Zp. Policy parser class is referenced from app.utils.policy_parser but does not exist. |
| Full decryption (user) | Implemented (logic) | [backend/cpabe/final_decrypt.py](backend/cpabe/final_decrypt.py), [backend/app/services/decryption_service.py](backend/app/services/decryption_service.py) | Logic matches paper flow but depends on correct CTP and valid g1/e_gg_alpha inputs. |
| Revocation | Partial | [cpabe-chaincode/src/contracts/cpabe-contract.ts](cpabe-chaincode/src/contracts/cpabe-contract.ts) | Chaincode supports revokeUser, but backend has no route/service using it and no cloud-side check against ledger. |
| Traceability | Partial | [cpabe-chaincode/src/contracts/cpabe-contract.ts](cpabe-chaincode/src/contracts/cpabe-contract.ts) | AK index exists in chaincode, but no backend invocation or audit endpoint. |

**3. Execution Flow Analysis**
1) User registration
- Implemented in backend via [backend/app/routers/user_routes.py](backend/app/routers/user_routes.py) and [backend/app/services/user_service.py](backend/app/services/user_service.py).
- Key issue: KeyGen_u references g_alpha which is not provided by load_params; DKs/TK generation is likely broken.

2) Key generation
- User-side: [backend/cpabe/keygen.py](backend/cpabe/keygen.py) tries to build TK and DKs.
- Blockchain-side: [backend/cpabe/keygen_blockchain.py](backend/cpabe/keygen_blockchain.py) expects alpha, but alpha is never stored; user_service fabricates DKp from TK fields.
- Result: the DKp path is not faithful to distributed keygen in the paper.

3) Key storage on blockchain
- Chaincode supports storing DKp and AK index in [cpabe-chaincode/src/contracts/cpabe-contract.ts](cpabe-chaincode/src/contracts/cpabe-contract.ts).
- Backend uses a placeholder in-memory store in [backend/app/services/blockchain_service.py](backend/app/services/blockchain_service.py).
- Integration gap: no Fabric SDK or Gateway client; chaincode is not invoked.

4) Encryption
- Implemented in [backend/cpabe/encrypt.py](backend/cpabe/encrypt.py) and wired in [backend/app/services/encryption_service.py](backend/app/services/encryption_service.py).
- Critical gap: g1 is not loaded from system params; CP-ABE component depends on g1 = g^alpha which is missing from load_params.

5) Decryption (partial + full)
- Partial decryption in [backend/cpabe/partial_decrypt.py](backend/cpabe/partial_decrypt.py) and [backend/app/services/decryption_service.py](backend/app/services/decryption_service.py).
- Full decryption in [backend/cpabe/final_decrypt.py](backend/cpabe/final_decrypt.py).
- Critical gaps: LSSS weight math is not in the finite field; policy parser reference is broken; revocation status is not consulted.

6) Revocation
- Chaincode has revokeUser and key status updates in [cpabe-chaincode/src/contracts/cpabe-contract.ts](cpabe-chaincode/src/contracts/cpabe-contract.ts).
- Backend does not expose a route or enforce revocation in the cloud partial decrypt path.

**4. Fabric Role Evaluation**
- Current role in code: Fabric is a deployment artifact (scripts + chaincode) but not a live authority in the runtime path.
- Evidence: Backend uses in-memory storage, and FABRIC_ENABLED is false by default in [backend/app/config.py](backend/app/config.py). No SDK calls exist to invoke chaincode.
- Consequence: Fabric is not acting as the key management authority, so endorsement, MSP checks, and ledger-backed DKp storage are missing from actual execution.

**5. Crypto Validation**
- CP-ABE construction is outlined in [backend/cpabe/encrypt.py](backend/cpabe/encrypt.py) and [backend/cpabe/final_decrypt.py](backend/cpabe/final_decrypt.py) and matches the intended hybrid flow at a high level.
- Critical correctness gaps:
  - g1 is required for Ci computation but is not loaded by load_params; encryption likely fails or uses None.
  - KeyGen_u expects g_alpha but setup provides g1; parameter mismatch breaks keygen.
  - KeyGen_blockchain uses simplified sums and expects alpha from disk; this contradicts Pedersen where alpha must never be reconstructed.
  - LSSS reconstruction uses floating-point least squares with rounding; this is invalid in Zp and can yield incorrect weights.
  - Policy parser referenced in partial_decrypt wrapper does not exist in app.utils.policy_parser.

**6. Gap Analysis**
1) Missing Fabric runtime integration
- Why wrong: Paper requires blockchain authority for DKp and status; current runtime bypasses ledger.
- Impact: No on-chain enforcement of DKp, revocation, or traceability. Security assumptions collapse to a single off-chain service.

2) Keygen parameter mismatch (g_alpha vs g1)
- Why wrong: KeyGen_u depends on g^alpha but load_params does not provide it.
- Impact: User key generation fails or produces invalid TK; all downstream encryption/decryption breaks.

3) DKp generation not distributed
- Why wrong: KeyGen_blockchain uses simplified additive shares and expects alpha. Paper requires threshold computation from validator shares without reconstructing alpha.
- Impact: DKp is not tied to validator endorsements; any security claims about distributed key management are invalid.

4) LSSS reconstruction in partial decrypt is not in Zp
- Why wrong: Using float least-squares and rounding is not a valid field operation.
- Impact: CTP may be incorrect, leading to decryption failure or false access outcomes.

5) Policy parser mismatch in partial decrypt wrapper
- Why wrong: Code calls a non-existent PolicyParser class in app.utils.policy_parser.
- Impact: partial_decrypt wrapper fails at runtime.

6) Revocation and traceability not enforced in cloud path
- Why wrong: Paper requires cloud to check DKp status; code never queries ledger.
- Impact: Revoked users can still request partial decryption if they hold DKp.

**7. Fix Roadmap**
1) Make Fabric authoritative in runtime
- Add Fabric Gateway/SDK client in backend and replace in-memory storage in [backend/app/services/blockchain_service.py](backend/app/services/blockchain_service.py).
- Enforce MSP identity checks in chaincode (ctx.clientIdentity) for key and user operations in [cpabe-chaincode/src/contracts/cpabe-contract.ts](cpabe-chaincode/src/contracts/cpabe-contract.ts).

2) Fix system params consistency
- Persist g1 during setup and load it in load_params, or recompute g1 from validator shares and store it on the ledger via initSystem.
- Align KeyGen_u to use g1 consistently.

3) Implement true distributed DKp derivation
- Remove simplified share summation in [backend/cpabe/keygen_blockchain.py](backend/cpabe/keygen_blockchain.py).
- Use validator contributions and Lagrange interpolation over shares without ever reconstructing alpha.

4) Correct LSSS reconstruction math
- Replace float least-squares with proper finite-field linear algebra over Zp.
- Ensure weights are computed in Zp and serialized correctly for cloud/user flow.

5) Fix policy parser usage
- Use policy_lsss.PolicyParser or expose a single policy parser module and remove the broken import in [backend/cpabe/partial_decrypt.py](backend/cpabe/partial_decrypt.py).

6) Enforce revocation and traceability
- Add backend routes to call revokeUser and traceUserByAK, and consult DKp status during partial decrypt.
- Cloud should query ledger before producing CTP.
