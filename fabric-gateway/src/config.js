const path = require('path');

function requireEnv(name, fallback) {
  const value = process.env[name] || fallback;
  if (!value) {
    throw new Error(`Missing required env var: ${name}`);
  }
  return value;
}

const config = {
  port: parseInt(process.env.FABRIC_GATEWAY_PORT || '9090', 10),
  channelName: requireEnv('FABRIC_CHANNEL_NAME', 'cpabechannel'),
  chaincodeName: requireEnv('FABRIC_CHAINCODE_NAME', 'cpabe'),
  peerEndpoint: requireEnv('FABRIC_PEER_ENDPOINT', ''),
  peerHostAlias: requireEnv('FABRIC_PEER_HOST_ALIAS', ''),
  adminMspId: requireEnv('FABRIC_MSP_ID', ''),
  adminIdentityCertPath: requireEnv('FABRIC_IDENTITY_CERT', ''),
  adminIdentityKeyPath: requireEnv('FABRIC_IDENTITY_KEY', ''),
  userMspId: requireEnv('FABRIC_USER_MSP_ID', ''),
  tlsCertPath: requireEnv('FABRIC_TLS_CERT', ''),
  walletPath: requireEnv('FABRIC_WALLET_PATH', ''),
  walletCertName: process.env.FABRIC_WALLET_CERT_NAME || 'cert.pem',
  walletKeyName: process.env.FABRIC_WALLET_KEY_NAME || 'key.pem',
  walletMetaName: process.env.FABRIC_WALLET_META_NAME || 'identity.json',
  jwtSecret: requireEnv('FABRIC_GATEWAY_JWT_SECRET', ''),
  jwtIssuer: process.env.FABRIC_GATEWAY_JWT_ISSUER || 'cpabe-gateway',
  jwtAudience: process.env.FABRIC_GATEWAY_JWT_AUDIENCE || 'cpabe-backend',
  rateLimitWindowMs: parseInt(process.env.GATEWAY_RATE_LIMIT_WINDOW_MS || '60000', 10),
  rateLimitMax: parseInt(process.env.GATEWAY_RATE_LIMIT_MAX || '200', 10),
  ipAllowlist: (process.env.GATEWAY_IP_ALLOWLIST || '').split(',').map((v) => v.trim()).filter(Boolean),
  tlsEnabled: (process.env.GATEWAY_TLS_ENABLED || 'true').toLowerCase() === 'true',
  tlsCert: process.env.GATEWAY_TLS_CERT || '',
  tlsKey: process.env.GATEWAY_TLS_KEY || '',
  mtlsEnabled: (process.env.GATEWAY_MTLS_ENABLED || 'true').toLowerCase() === 'true',
  mtlsCaCert: process.env.GATEWAY_MTLS_CA_CERT || '',
  retryMaxAttempts: parseInt(process.env.GATEWAY_RETRY_MAX_ATTEMPTS || '4', 10),
  retryBaseDelayMs: parseInt(process.env.GATEWAY_RETRY_BASE_DELAY_MS || '200', 10),
  retryMaxDelayMs: parseInt(process.env.GATEWAY_RETRY_MAX_DELAY_MS || '5000', 10),
  circuitFailureThreshold: parseInt(process.env.GATEWAY_CIRCUIT_FAILURE_THRESHOLD || '5', 10),
  circuitOpenMs: parseInt(process.env.GATEWAY_CIRCUIT_OPEN_MS || '15000', 10),
  identityCacheMax: parseInt(process.env.GATEWAY_IDENTITY_CACHE_MAX || '200', 10),
  identityCacheTtlMs: parseInt(process.env.GATEWAY_IDENTITY_CACHE_TTL_MS || '300000', 10),
};

module.exports = { config };
