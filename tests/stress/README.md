# Stress Tests

## Prerequisites
- Gateway running with TLS enabled
- Valid JWT user token

## Environment Variables
- `GATEWAY_URL`
- `JWT_USER`
- `USER_ID`
- `FILE_ID`
- `CONCURRENCY`
- `ITERATIONS`

## Run
```bash
python tests/stress/load_test.py
```
