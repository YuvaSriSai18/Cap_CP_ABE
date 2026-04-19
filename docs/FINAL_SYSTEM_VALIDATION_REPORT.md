# CP-ABE + Hyperledger Fabric System Validation Report

Date: 31 March 2026

## Architecture Overview
- Backend: FastAPI service performing CP-ABE key generation, encryption, partial decryption, and final decryption orchestration.
- Fabric Gateway: Node.js service providing a secure REST facade over Fabric Gateway SDK.
- Fabric Network: Chaincode stores users, DKp, file metadata, revocation status, and system params.
- Storage: Ciphertexts stored on backend filesystem; metadata anchored on Fabric ledger.
- Identity: Per-user X.509 identities loaded from gateway wallet; admin identity reserved for admin-only chaincode operations.

Key components:
- Backend services: user, encryption, decryption, blockchain gateway client.
- Fabric gateway: wallet identity selection, JWT auth, TLS/mTLS, retries, circuit breaker.
- Chaincode: MSP checks, role checks, immutable metadata, revocation enforcement.

## Full Execution Flow
1) System initialization
- Backend loads or generates system params.
- Backend syncs public params to Fabric (initSystem).

2) User registration
- Backend validates user input and certificate against MSP roots.
- Backend generates DKs and TK.
- Backend computes DKp and stores user + DKp on Fabric.
- Backend returns DKs once to the user.

3) Encryption
- Backend validates policy and owner_id.
- Backend encrypts file with CP-ABE (AES-GCM only).
- Ciphertext stored locally.
- Hash of ciphertext stored in Fabric metadata.

4) Partial decryption (cloud)
- Backend fetches ciphertext by file_id.
- Backend verifies ciphertext hash against Fabric metadata.
- Backend fetches DKp + attributes from Fabric for user_id.
- Backend computes partial decryption and returns partial ciphertext.

5) Final decryption (user)
- User combines partial decryption and DKs to recover plaintext.

6) Revocation
- Admin revokes user in Fabric.
- Fabric rejects access for revoked users; backend also enforces revocation.

## Security Mechanisms
- Per-user Fabric identities (wallet-backed), admin identity isolated.
- JWT authentication for gateway endpoints with role enforcement.
- TLS/mTLS enforced for backend ↔ gateway transport.
- Strict input validation for user_id, attributes, policies, file_id.
- Ciphertext integrity checks using canonical JSON hash.
- AES-GCM only; no CBC support.
- Circuit breaker and exponential backoff for Fabric calls.
- Correlation IDs propagated end-to-end.
- Structured audit logs at the gateway (action, user_id, MSP, txId).

## Fabric Integration Details
- Gateway uses Fabric Gateway SDK with per-user certificates from wallet.
- Transactions are signed by the correct user identity.
- Admin-only chaincode functions protected by MSP + role checks.
- Chaincode functions:
  - initSystem, getSystemParams
  - registerUser, getUser
  - storePublicKey, getPublicKey
  - storeFileMetadata, getFile
  - revokeUser, traceUserByAK

## Test Results (Security + Stress)
Security tests:
- Script: tests/security/security_tests.sh
- Status: NOT EXECUTED in this environment. Provide outputs to finalize.

Stress tests:
- Script: tests/stress/load_test.py
- Status: NOT EXECUTED in this environment. Provide outputs to finalize.

## Metrics and Observations
Available metrics:
- Backend: /metrics (Prometheus)
- Gateway: /metrics (admin JWT required)

Key metrics:
- Request latency (backend + gateway)
- Error counts and retries
- Circuit breaker state

Observations:
- Pending live metrics from production run.

## Limitations
- Stress and security tests not run here; results required for final grading.
- Wallet management assumes PEM files per user; external CA/registrar integration not included.
- Ciphertexts stored on backend filesystem; HA storage requires external object store.
- Certificate validation checks chain to MSP roots; does not include CRL/OCSP.

## Future Improvements
- Integrate Fabric CA enrollment and revocation APIs for automated wallet lifecycle.
- Add CRL/OCSP validation for X.509 certificates.
- Store ciphertexts in durable object storage with signed URLs.
- Add dedicated audit log sink (WORM or SIEM) for tamper resistance.
- Add end-to-end chaos tests for network partitions and MVCC conflicts.

## Validation Summary
- Architecture and flow match research-grade CP-ABE + Fabric deployment patterns.
- Security controls cover identity, transport, data integrity, and auditability.
- Production readiness hinges on live test results and operational hardening.

## Appendix: Scripts and Docs
- Monitoring: docs/monitoring/README.md
- Security tests: tests/security/README.md
- Stress tests: tests/stress/README.md
- Validation script: tools/validate_production_readiness.py
