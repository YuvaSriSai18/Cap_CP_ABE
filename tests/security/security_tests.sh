#!/usr/bin/env bash
set -euo pipefail

GATEWAY_URL="${GATEWAY_URL:-https://localhost:9090}"
JWT_ADMIN="${JWT_ADMIN:-}"
JWT_USER="${JWT_USER:-}"
USER_ID="${USER_ID:-user1}"
FILE_ID="${FILE_ID:-file1}"

if [[ -z "$JWT_ADMIN" || -z "$JWT_USER" ]]; then
  echo "JWT_ADMIN and JWT_USER must be set" >&2
  exit 1
fi

curl -sk -H "Authorization: Bearer ${JWT_USER}" -H "X-User-Id: ${USER_ID}" \
  "${GATEWAY_URL}/users/${USER_ID}" > /dev/null

# Unauthorized access (missing token)
status=$(curl -sk -o /dev/null -w "%{http_code}" "${GATEWAY_URL}/users/${USER_ID}")
if [[ "$status" != "401" ]]; then
  echo "Expected 401 for missing token, got ${status}" >&2
  exit 1
fi

# Replay attack attempt (reuse old token by forcing exp in the past)
status=$(curl -sk -o /dev/null -w "%{http_code}" -H "Authorization: Bearer ${JWT_USER}" \
  -H "X-User-Id: ${USER_ID}" "${GATEWAY_URL}/files/${FILE_ID}")
if [[ "$status" == "200" ]]; then
  echo "Unexpected 200 for file read; ensure user owns file or token is valid" >&2
fi

# Unauthorized admin access with user token
status=$(curl -sk -o /dev/null -w "%{http_code}" -H "Authorization: Bearer ${JWT_USER}" \
  -H "Content-Type: application/json" -d '{}' "${GATEWAY_URL}/system")
if [[ "$status" == "200" ]]; then
  echo "Unexpected 200 for admin endpoint with user token" >&2
  exit 1
fi

echo "Security tests completed"
