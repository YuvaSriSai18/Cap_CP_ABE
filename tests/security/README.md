# Security Tests

## Prerequisites
- Gateway running with TLS enabled
- Valid JWT tokens for admin/user

## Environment Variables
- `GATEWAY_URL`
- `JWT_ADMIN`
- `JWT_USER`
- `USER_ID`
- `FILE_ID`

## Run
```bash
bash tests/security/security_tests.sh
```
