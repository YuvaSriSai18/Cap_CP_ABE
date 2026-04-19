# CP-ABE Project

This project now runs as a local full-stack application with:

- a static frontend at `http://127.0.0.1:3000/index.html`
- a token helper page at `http://127.0.0.1:3000/set_token.html`
- a FastAPI backend at `http://127.0.0.1:8000`
- SQLite persistence for the main application data

The previous Charm-Crypto-dependent backend is no longer the active runtime path. The current backend is a Charm-free, database-backed implementation designed to keep the frontend working in this local environment.

## Current Status

- Frontend is runnable locally with Python static hosting.
- Backend boots cleanly without `charm`, `charm.core`, or Charm-Crypto.
- Key frontend-facing endpoints are working:
  - `GET /health`
  - `GET /setup/status`
  - `POST /users/register`
  - `POST /encrypt`
- Compatibility endpoints used by the frontend are also available:
  - `POST /decrypt/partial`
  - `POST /decrypt/final`
  - `POST /search/trapdoor`
  - `POST /search`
  - `GET /blockchain/user/{user_id}`
  - `GET /blockchain/file/{file_id}`
  - `POST /blockchain/verify-file/{file_id}`
  - `GET /blockchain/stats`

## Requirements Achieved

### 1. Charm / Charm-Crypto dependency removed from active backend

Achieved:

- The live backend no longer imports or requires `charm`, `charm.core`, or Charm-Crypto.
- Startup no longer fails because of missing `charm.core`.
- `backend.Dockerfile` no longer installs PBC or Charm.
- `backend/requirements.txt` no longer includes Charm-related setup expectations.
- The old CP-ABE runtime path was removed from the active backend implementation.

Removed from the runtime path:

- `backend/cpabe/`
- `backend/charm/`
- `backend/scripts/install_charm.sh`
- old Charm-based test and helper scripts

### 2. Stub backend promoted to the main backend

Achieved:

- The working lightweight backend behavior is now the real backend implementation.
- The main FastAPI app lives in `backend/app/main.py`.
- `backend/main.py` is the supported backend entrypoint.
- `backend_stub.py` now acts only as a compatibility launcher to the real backend.
- The backend response shapes were kept compatible with the current frontend flow.

### 3. Data is persisted in the database

Achieved with SQLite and SQLAlchemy.

Database location:

- `backend/data/app.db`

Persisted entities:

- `users`
- `files`
- `encryption_jobs`
- `key_metadata`
- `system_state`

Stored data includes:

- user identity and profile metadata
- password hash placeholder storage for local persistence
- token-related metadata
- uploaded file metadata
- encryption request metadata
- policy metadata
- setup/system mode state

If an older incompatible SQLite schema is found, the backend automatically backs it up and creates the new schema.

### 4. Current endpoints preserved

Achieved:

- `GET /health` returns service health
- `GET /setup/status` returns system readiness
- `POST /users/register` stores the user and returns a compatible secret-key payload
- `POST /encrypt` stores file metadata, encryption-job metadata, and uploaded file contents on disk

The frontend contract was preserved so the browser UI continues to work without requiring API shape changes.

### 5. Clean architecture refactor

Achieved:

- DB setup centralized in `backend/app/database.py`
- configuration centralized in `backend/app/config.py`
- models separated under `backend/app/models/`
- services separated under `backend/app/services/`
- routers separated under `backend/app/routers/`
- startup initialization handled in `backend/app/main.py`

## Backend Architecture

### Core files

- `backend/app/main.py`
- `backend/app/database.py`
- `backend/app/config.py`
- `backend/main.py`
- `backend_stub.py`

### Models

- `backend/app/models/user.py`
- `backend/app/models/file.py`
- `backend/app/models/encryption_job.py`
- `backend/app/models/key_metadata.py`
- `backend/app/models/system_state.py`

### Services

- `backend/app/services/user_service.py`
- `backend/app/services/encryption_service.py`
- `backend/app/services/decryption_service.py`
- `backend/app/services/search_service.py`
- `backend/app/services/blockchain_service.py`

### Routers

- `backend/app/routers/user_routes.py`
- `backend/app/routers/encryption_routes.py`
- `backend/app/routers/decryption_routes.py`
- `backend/app/routers/search_routes.py`
- `backend/app/routers/blockchain_routes.py`

## Storage Model

### Database

SQLite stores:

- users
- file metadata
- encryption job records
- key and policy metadata
- setup and mode state

### Disk-backed file storage

Uploaded file contents are stored on disk under:

- `backend/data/uploads/`

The DB stores the metadata and path reference for each uploaded file.

## Placeholder Cryptography Behavior

Real Charm-based CP-ABE is no longer used.

The backend now uses a safe local placeholder flow to preserve the application behavior:

- registration returns a placeholder secret-key structure
- encryption records metadata and returns a placeholder ciphertext payload
- partial decryption returns a placeholder share
- final decryption returns the stored file contents as base64 for local compatibility testing

This keeps the current UI and local workflow functional without the broken Charm dependency.

## Run Locally

### Backend

From `backend/`:

```bash
python -m uvicorn main:app --host 127.0.0.1 --port 8000
```

Or from the project root:

```bash
python -m uvicorn backend.main:app --host 127.0.0.1 --port 8000
```

### Frontend

From `frontend/`:

```bash
python -m http.server 3000 --bind 127.0.0.1
```

Then open:

- `http://127.0.0.1:3000/index.html`
- `http://127.0.0.1:3000/set_token.html`

## Verified Local URLs

- Frontend: `http://127.0.0.1:3000/index.html`
- Demo token page: `http://127.0.0.1:3000/set_token.html`
- Backend: `http://127.0.0.1:8000`
- Health: `http://127.0.0.1:8000/health`
- Setup status: `http://127.0.0.1:8000/setup/status`

## Requirements

Backend Python dependencies are in:

- `backend/requirements.txt`

Current backend dependencies:

- `fastapi[standard]`
- `sqlalchemy`
- `PyJWT`
- `python-multipart`
- test dependencies for local verification

## Frontend Notes

- The frontend is static HTML/CSS/JS.
- It stores the bearer token and returned secret-key payload in `localStorage`.
- No frontend API response-shape changes were required for the current working flow.

## Known Notes

- Some historical markdown documents in the repository still describe the old Fabric/Charm design and have not all been rewritten.
- Fabric-related folders remain in the repository as historical or optional infrastructure artifacts, but they are not required for the current local backend runtime.
- The current backend mode reported by the API is `database-backed`.

## Summary

The project is now operating as a local full-stack application with a Charm-free backend. The previously working stub behavior has been promoted into the main backend, important application data is persisted in SQLite, and the frontend-compatible API surface remains intact.
