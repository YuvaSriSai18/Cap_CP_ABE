const fs = require('fs');
const http = require('http');
const https = require('https');
const express = require('express');
const morgan = require('morgan');
const helmet = require('helmet');
const rateLimit = require('express-rate-limit');
const jwt = require('jsonwebtoken');
const Joi = require('joi');
const crypto = require('crypto');
const path = require('path');
const { config } = require('./config');
const gateway = require('./fabricGatewayService');
const metrics = require('./metrics');

const app = express();
app.set('trust proxy', 1);
app.use(helmet());
app.use(express.json({ limit: '2mb' }));
app.use(morgan('combined'));
app.use(
  rateLimit({
    windowMs: config.rateLimitWindowMs,
    max: config.rateLimitMax,
    standardHeaders: true,
    legacyHeaders: false,
  })
);

if (config.ipAllowlist.length) {
  app.use((req, res, next) => {
    const ip = req.ip;
    if (!config.ipAllowlist.includes(ip)) {
      res.status(403).json({ error: 'IP not allowed' });
      return;
    }
    next();
  });
}

function auditLog(entry) {
  const payload = {
    timestamp: new Date().toISOString(),
    correlationId: entry.correlationId,
    ...entry,
  };
  console.log(JSON.stringify(payload));
}

app.use((req, res, next) => {
  const correlationId = req.get('X-Correlation-Id') || crypto.randomUUID();
  req.correlationId = correlationId;
  res.setHeader('X-Correlation-Id', correlationId);
  const start = Date.now();
  res.on('finish', () => {
    const duration = (Date.now() - start) / 1000;
    metrics.httpRequestDuration.labels(req.method, req.path, String(res.statusCode)).observe(duration);
    if (res.statusCode >= 400) {
      metrics.httpRequestErrors.labels(req.method, req.path, String(res.statusCode)).inc();
    }
  });
  next();
});

function authenticate(requiredRole) {
  return (req, res, next) => {
    const header = req.get('Authorization') || '';
    if (!header.startsWith('Bearer ')) {
      res.status(401).json({ error: 'Missing Bearer token' });
      return;
    }
    const token = header.slice('Bearer '.length);
    try {
      const payload = jwt.verify(token, config.jwtSecret, {
        issuer: config.jwtIssuer,
        audience: config.jwtAudience,
      });
      if (requiredRole && payload.role !== requiredRole) {
        res.status(403).json({ error: 'Insufficient role' });
        return;
      }
      req.auth = payload;
      next();
    } catch (err) {
      res.status(401).json({ error: 'Invalid token' });
    }
  };
}

function authenticateAny(allowedRoles) {
  return (req, res, next) => {
    const header = req.get('Authorization') || '';
    if (!header.startsWith('Bearer ')) {
      res.status(401).json({ error: 'Missing Bearer token' });
      return;
    }
    const token = header.slice('Bearer '.length);
    try {
      const payload = jwt.verify(token, config.jwtSecret, {
        issuer: config.jwtIssuer,
        audience: config.jwtAudience,
      });
      if (!allowedRoles.includes(payload.role)) {
        res.status(403).json({ error: 'Insufficient role' });
        return;
      }
      req.auth = payload;
      next();
    } catch (err) {
      res.status(401).json({ error: 'Invalid token' });
    }
  };
}

function requireUserMatch(req, res, next) {
  const userIdHeader = req.get('X-User-Id');
  const userId = req.auth?.sub;
  if (!userId) {
    res.status(401).json({ error: 'Missing user identity' });
    return;
  }
  if (userIdHeader && userIdHeader !== userId) {
    res.status(403).json({ error: 'User mismatch' });
    return;
  }
  req.userId = userId;
  next();
}

function validateBody(schema) {
  return (req, res, next) => {
    const { error, value } = schema.validate(req.body, { abortEarly: false });
    if (error) {
      res.status(400).json({ error: 'Validation failed', details: error.details.map((d) => d.message) });
      return;
    }
    req.body = value;
    next();
  };
}

const schemas = {
  system: Joi.object({
    g: Joi.string().min(1).required(),
    e_gg_alpha: Joi.string().min(1).required(),
    hashFunctions: Joi.array().items(Joi.string().min(1)).min(1).required(),
    createdAt: Joi.string().optional(),
  }).required(),
  user: Joi.object({
    userId: Joi.string().min(3).max(64).required(),
    attributes: Joi.array().items(Joi.string().min(1).max(64)).min(1).required(),
    certificate: Joi.string().min(64).required(),
    email: Joi.string().email().optional(),
    organization: Joi.string().max(128).optional(),
  }).required(),
  publicKey: Joi.object({
    userId: Joi.string().min(3).max(64).required(),
    AK: Joi.string().min(8).required(),
    K: Joi.string().min(8).required(),
    L: Joi.string().min(8).required(),
    attributes: Joi.object().pattern(Joi.string(), Joi.string().min(8)).required(),
    createdAt: Joi.string().optional(),
  }).required(),
  file: Joi.object({
    fileId: Joi.string().min(8).required(),
    ownerId: Joi.string().min(3).max(64).required(),
    policy: Joi.string().min(3).max(512).required(),
    fileHash: Joi.string().min(16).required(),
    storagePath: Joi.string().min(1).required(),
    fileName: Joi.string().max(256).optional(),
    cid: Joi.string().max(256).optional(),
    storageBackend: Joi.string().max(32).optional(),
  }).required(),
  searchIndex: Joi.object({
    fileId: Joi.string().min(1).required(),
    policy: Joi.string().min(1).required(),
    keywordDigest: Joi.string().length(64).required(),
    createdAt: Joi.string().optional(),
  }).required(),
  searchNonce: Joi.object({
    userId: Joi.string().min(3).max(64).required(),
    nonce: Joi.string().min(1).max(128).required(),
    timestamp: Joi.string().min(1).max(64).required(),
    keywordDigest: Joi.string().length(64).required(),
  }).required(),
  chainSearch: Joi.object({
    userId: Joi.string().min(3).max(64).required(),
    nonce: Joi.string().min(1).max(128).required(),
    timestamp: Joi.string().min(1).max(64).required(),
    keywordDigest: Joi.string().length(64).required(),
    padTo: Joi.number().integer().min(0).max(100).optional(),
  }).required(),
  wallet: Joi.object({
    userId: Joi.string().min(3).max(64).required(),
    certificatePem: Joi.string().min(64).required(),
    privateKeyPem: Joi.string().min(64).required(),
    mspId: Joi.string().max(64).optional(),
  }).required(),
  walletRevoke: Joi.object({
    userId: Joi.string().min(3).max(64).required(),
  }).required(),
};

function parsePayload(buffer) {
  if (!buffer) {
    return null;
  }
  const text = Buffer.isBuffer(buffer)
    ? buffer.toString('utf8')
    : Buffer.from(buffer).toString('utf8');
  if (!text) {
    return null;
  }
  try {
    return JSON.parse(text);
  } catch (_err) {
    return text;
  }
}

app.get('/health', (_req, res) => {
  res.json({ status: 'ok' });
});

app.get('/metrics', authenticate('admin'), async (_req, res) => {
  res.set('Content-Type', metrics.register.contentType);
  res.send(await metrics.register.metrics());
});

app.post('/system', authenticate('admin'), validateBody(schemas.system), async (req, res) => {
  try {
    const result = await gateway.submitTransaction('admin', null, 'initSystem', JSON.stringify(req.body));
    auditLog({ action: 'initSystem', role: 'admin', txId: result.txId, mspId: result.mspId, outcome: 'success', correlationId: req.correlationId });
    res.json({ status: 'initialized', txId: result.txId });
  } catch (err) {
    auditLog({ action: 'initSystem', role: 'admin', outcome: 'error', error: String(err), correlationId: req.correlationId });
    res.status(500).json({ error: err.message || String(err) });
  }
});

app.get('/system', authenticate('admin'), async (req, res) => {
  try {
    const result = await gateway.evaluateTransaction('admin', null, 'getSystemParams');
    res.json(parsePayload(result.result));
  } catch (err) {
    res.status(500).json({ error: err.message || String(err) });
  }
});

app.post('/users', authenticate('admin'), validateBody(schemas.user), async (req, res) => {
  try {
    const result = await gateway.submitTransaction('admin', null, 'registerUser', JSON.stringify(req.body));
    auditLog({ action: 'registerUser', role: 'admin', userId: req.body.userId, txId: result.txId, mspId: result.mspId, outcome: 'success', correlationId: req.correlationId });
    res.json({ status: 'registered', txId: result.txId });
  } catch (err) {
    auditLog({ action: 'registerUser', role: 'admin', userId: req.body?.userId, outcome: 'error', error: String(err), correlationId: req.correlationId });
    res.status(500).json({ error: err.message || String(err) });
  }
});

app.get('/users/:userId', authenticateAny(['user', 'admin']), requireUserMatch, async (req, res) => {
  if (req.auth?.role === 'user' && req.userId !== req.params.userId) {
    res.status(403).json({ error: 'User mismatch' });
    return;
  }
  try {
    const role = req.auth?.role === 'admin' ? 'admin' : 'user';
    const userId = role === 'admin' ? null : req.userId;
    const result = await gateway.evaluateTransaction(role, userId, 'getUser', req.params.userId);
    res.json(parsePayload(result.result));
  } catch (err) {
    res.status(404).json({ error: err.message || String(err) });
  }
});

app.post('/users/:userId/revoke', authenticate('admin'), async (req, res) => {
  try {
    const result = await gateway.submitTransaction('admin', null, 'revokeUser', req.params.userId);
    auditLog({ action: 'revokeUser', role: 'admin', userId: req.params.userId, txId: result.txId, mspId: result.mspId, outcome: 'success', correlationId: req.correlationId });
    res.json({ status: 'revoked', txId: result.txId });
  } catch (err) {
    auditLog({ action: 'revokeUser', role: 'admin', userId: req.params.userId, outcome: 'error', error: String(err), correlationId: req.correlationId });
    res.status(500).json({ error: err.message || String(err) });
  }
});

app.get('/users/:userId/revocation', authenticateAny(['user', 'admin']), requireUserMatch, async (req, res) => {
  if (req.auth?.role === 'user' && req.userId !== req.params.userId) {
    res.status(403).json({ error: 'User mismatch' });
    return;
  }
  try {
    const role = req.auth?.role === 'admin' ? 'admin' : 'user';
    const userId = role === 'admin' ? null : req.userId;
    const result = await gateway.evaluateTransaction(role, userId, 'getRevocationStatus', req.params.userId);
    res.json(parsePayload(result.result));
  } catch (err) {
    res.status(404).json({ error: err.message || String(err) });
  }
});

app.post('/keys', authenticate('admin'), validateBody(schemas.publicKey), async (req, res) => {
  try {
    const result = await gateway.submitTransaction('admin', null, 'storePublicKey', JSON.stringify(req.body));
    auditLog({ action: 'storePublicKey', role: 'admin', userId: req.body.userId, txId: result.txId, mspId: result.mspId, outcome: 'success', correlationId: req.correlationId });
    res.json({ status: 'stored', txId: result.txId });
  } catch (err) {
    auditLog({ action: 'storePublicKey', role: 'admin', userId: req.body?.userId, outcome: 'error', error: String(err), correlationId: req.correlationId });
    res.status(500).json({ error: err.message || String(err) });
  }
});

app.get('/keys/:userId', authenticate('user'), requireUserMatch, async (req, res) => {
  if (req.userId !== req.params.userId) {
    res.status(403).json({ error: 'User mismatch' });
    return;
  }
  try {
    const result = await gateway.evaluateTransaction('user', req.userId, 'getPublicKey', req.params.userId);
    res.json(parsePayload(result.result));
  } catch (err) {
    res.status(404).json({ error: err.message || String(err) });
  }
});

app.get('/trace/:ak', authenticate('admin'), async (req, res) => {
  try {
    const result = await gateway.evaluateTransaction('admin', null, 'traceUserByAK', req.params.ak);
    res.json({ userId: result.result.toString() });
  } catch (err) {
    res.status(404).json({ error: err.message || String(err) });
  }
});

app.post('/files', authenticateAny(['user', 'admin']), requireUserMatch, validateBody(schemas.file), async (req, res) => {
  const effectiveUserId = req.auth?.role === 'admin' ? req.body.ownerId : req.userId;
  if (!effectiveUserId || req.body.ownerId !== effectiveUserId) {
    res.status(403).json({ error: 'Owner mismatch' });
    return;
  }
  try {
    const role = req.auth?.role === 'admin' ? 'admin' : 'user';
    const result = await gateway.submitTransaction(role, role === 'admin' ? null : effectiveUserId, 'storeFileMetadata', JSON.stringify(req.body));
    auditLog({ action: 'storeFileMetadata', role, userId: effectiveUserId, txId: result.txId, mspId: result.mspId, outcome: 'success', correlationId: req.correlationId });
    res.json({ status: 'stored', txId: result.txId });
  } catch (err) {
    auditLog({ action: 'storeFileMetadata', role: req.auth?.role || 'user', userId: effectiveUserId, outcome: 'error', error: String(err), correlationId: req.correlationId });
    res.status(500).json({ error: err.message || String(err) });
  }
});

app.get('/files/:fileId', authenticate('user'), requireUserMatch, async (req, res) => {
  try {
    const result = await gateway.evaluateTransaction('user', req.userId, 'getFile', req.params.fileId);
    res.json(parsePayload(result.result));
  } catch (err) {
    res.status(404).json({ error: err.message || String(err) });
  }
});

app.post('/search-index', authenticateAny(['user', 'admin']), requireUserMatch, validateBody(schemas.searchIndex), async (req, res) => {
  try {
    const role = req.auth?.role === 'admin' ? 'admin' : 'user';
    const result = await gateway.submitTransaction(role, role === 'admin' ? null : req.userId, 'storeSearchIndex', JSON.stringify(req.body));
    res.json({ status: 'stored', txId: result.txId });
  } catch (err) {
    res.status(500).json({ error: err.message || String(err) });
  }
});

app.get('/search-index', authenticate('admin'), async (_req, res) => {
  try {
    const result = await gateway.evaluateTransaction('admin', null, 'listSearchIndexes');
    res.json(parsePayload(result.result));
  } catch (err) {
    res.status(500).json({ error: err.message || String(err) });
  }
});

app.get('/search-index/:fileId', authenticate('admin'), async (req, res) => {
  try {
    const result = await gateway.evaluateTransaction('admin', null, 'getSearchIndexByFile', req.params.fileId);
    res.json(parsePayload(result.result));
  } catch (err) {
    res.status(404).json({ error: err.message || String(err) });
  }
});

app.post('/search-nonce', authenticateAny(['user', 'admin']), requireUserMatch, validateBody(schemas.searchNonce), async (req, res) => {
  const effectiveUserId = req.auth?.role === 'admin' ? req.body.userId : req.userId;
  if (!effectiveUserId || req.body.userId !== effectiveUserId) {
    res.status(403).json({ error: 'User mismatch' });
    return;
  }
  try {
    const role = req.auth?.role === 'admin' ? 'admin' : 'user';
    const result = await gateway.submitTransaction(role, role === 'admin' ? null : effectiveUserId, 'registerSearchNonce', JSON.stringify(req.body));
    res.json({ status: 'registered', txId: result.txId });
  } catch (err) {
    res.status(500).json({ error: err.message || String(err) });
  }
});

app.post('/search-chain', authenticateAny(['user', 'admin']), requireUserMatch, validateBody(schemas.chainSearch), async (req, res) => {
  const effectiveUserId = req.auth?.role === 'admin' ? req.body.userId : req.userId;
  if (!effectiveUserId || req.body.userId !== effectiveUserId) {
    res.status(403).json({ error: 'User mismatch' });
    return;
  }
  try {
    const role = req.auth?.role === 'admin' ? 'admin' : 'user';
    const result = await gateway.submitTransaction(role, role === 'admin' ? null : effectiveUserId, 'searchByTrapdoor', JSON.stringify(req.body));
    res.json(parsePayload(result.result));
  } catch (err) {
    res.status(500).json({ error: err.message || String(err) });
  }
});

function ensureWalletDir(userId) {
  const safeUserId = path.basename(userId);
  if (safeUserId !== userId) {
    throw new Error('Invalid userId');
  }
  const userDir = path.join(config.walletPath, safeUserId);
  fs.mkdirSync(userDir, { recursive: true, mode: 0o700 });
  return userDir;
}

function writePemFile(targetPath, data) {
  const tempPath = `${targetPath}.tmp`;
  fs.writeFileSync(tempPath, data, { mode: 0o600 });
  fs.renameSync(tempPath, targetPath);
}

app.post('/wallet/enroll', authenticate('admin'), validateBody(schemas.wallet), (req, res) => {
  try {
    const userDir = ensureWalletDir(req.body.userId);
    const certPath = path.join(userDir, config.walletCertName);
    const keyPath = path.join(userDir, config.walletKeyName);
    const metaPath = path.join(userDir, config.walletMetaName);
    writePemFile(certPath, req.body.certificatePem);
    writePemFile(keyPath, req.body.privateKeyPem);
    writePemFile(metaPath, JSON.stringify({ mspId: req.body.mspId || config.userMspId }, null, 2));
    auditLog({ action: 'walletEnroll', role: 'admin', userId: req.body.userId, outcome: 'success', correlationId: req.correlationId });
    res.json({ status: 'enrolled' });
  } catch (err) {
    auditLog({ action: 'walletEnroll', role: 'admin', userId: req.body?.userId, outcome: 'error', error: String(err), correlationId: req.correlationId });
    res.status(500).json({ error: err.message || String(err) });
  }
});

app.post('/wallet/rotate', authenticate('admin'), validateBody(schemas.wallet), (req, res) => {
  try {
    const userDir = ensureWalletDir(req.body.userId);
    const certPath = path.join(userDir, config.walletCertName);
    const keyPath = path.join(userDir, config.walletKeyName);
    const metaPath = path.join(userDir, config.walletMetaName);
    const backupSuffix = `.${Date.now()}.bak`;
    if (fs.existsSync(certPath)) {
      fs.renameSync(certPath, `${certPath}${backupSuffix}`);
    }
    if (fs.existsSync(keyPath)) {
      fs.renameSync(keyPath, `${keyPath}${backupSuffix}`);
    }
    writePemFile(certPath, req.body.certificatePem);
    writePemFile(keyPath, req.body.privateKeyPem);
    writePemFile(metaPath, JSON.stringify({ mspId: req.body.mspId || config.userMspId }, null, 2));
    auditLog({ action: 'walletRotate', role: 'admin', userId: req.body.userId, outcome: 'success', correlationId: req.correlationId });
    res.json({ status: 'rotated' });
  } catch (err) {
    auditLog({ action: 'walletRotate', role: 'admin', userId: req.body?.userId, outcome: 'error', error: String(err), correlationId: req.correlationId });
    res.status(500).json({ error: err.message || String(err) });
  }
});

app.post('/wallet/revoke', authenticate('admin'), validateBody(schemas.walletRevoke), (req, res) => {
  try {
    const userDir = ensureWalletDir(req.body.userId);
    fs.rmSync(userDir, { recursive: true, force: true });
    auditLog({ action: 'walletRevoke', role: 'admin', userId: req.body.userId, outcome: 'success', correlationId: req.correlationId });
    res.json({ status: 'revoked' });
  } catch (err) {
    auditLog({ action: 'walletRevoke', role: 'admin', userId: req.body?.userId, outcome: 'error', error: String(err), correlationId: req.correlationId });
    res.status(500).json({ error: err.message || String(err) });
  }
});

process.on('SIGINT', async () => {
  await gateway.close();
  process.exit(0);
});

if (!config.tlsEnabled) {
  http.createServer(app).listen(config.port, () => {
    console.log(`Fabric gateway service listening on :${config.port} (TLS disabled)`);
    gateway.startEventListeners();
  });
} else {
  if (!config.tlsCert || !config.tlsKey) {
    throw new Error('GATEWAY_TLS_CERT and GATEWAY_TLS_KEY are required');
  }

  const tlsOptions = {
    cert: fs.readFileSync(config.tlsCert),
    key: fs.readFileSync(config.tlsKey),
    requestCert: config.mtlsEnabled,
    rejectUnauthorized: config.mtlsEnabled,
  };

  if (config.mtlsEnabled) {
    if (!config.mtlsCaCert) {
      throw new Error('GATEWAY_MTLS_CA_CERT is required when mTLS is enabled');
    }
    tlsOptions.ca = fs.readFileSync(config.mtlsCaCert);
  }

  https.createServer(tlsOptions, app).listen(config.port, () => {
    console.log(`Fabric gateway service listening on :${config.port} (TLS enabled)`);
    gateway.startEventListeners();
  });
}
