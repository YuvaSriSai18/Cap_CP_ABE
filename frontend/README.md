# Frontend

Static frontend for the existing FastAPI backend.

## Covers

- backend health and setup status
- user registration
- encryption with searchable keywords
- trapdoor generation and search
- partial decryption and final decryption
- blockchain metadata lookup and integrity verification

## Usage

1. Start the backend.
2. Open `frontend/index.html` in a browser.
3. Paste a valid bearer token.
4. Register the current JWT subject and keep the returned secret key safe.
5. Use the encrypt, search, and decrypt panels.

## Notes

- The frontend does not mint JWTs.
- Full end-to-end execution still depends on live Fabric and optional IPFS services.
- Secret key material is stored in browser `localStorage` for convenience.
