const fs = require('fs');
const path = require('path');
const crypto = require('crypto');
const grpc = require('@grpc/grpc-js');
const { connect, signers } = require('@hyperledger/fabric-gateway');
const { config } = require('./config');
const metrics = require('./metrics');

const connectionCache = new Map();
const circuitBreaker = {
  state: 'CLOSED',
  failures: 0,
  openedAt: 0,
};

function newGrpcClient() {
  const tlsRootCert = fs.readFileSync(config.tlsCertPath);
  const tlsCredentials = grpc.credentials.createSsl(tlsRootCert);
  const options = {};
  if (config.peerHostAlias) {
    options['grpc.ssl_target_name_override'] = config.peerHostAlias;
  }
  return new grpc.Client(config.peerEndpoint, tlsCredentials, options);
}

function nowMs() {
  return Date.now();
}

function sleep(ms) {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

function computeBackoff(attempt) {
  const base = config.retryBaseDelayMs;
  const max = config.retryMaxDelayMs;
  const exp = Math.min(max, base * (2 ** (attempt - 1)));
  const jitter = Math.floor(Math.random() * base);
  return Math.min(max, exp + jitter);
}

function isRetryableError(err, isSubmit) {
  if (!err) {
    return false;
  }
  const code = err.code;
  const message = String(err.message || '').toUpperCase();
  if (code === grpc.status.UNAVAILABLE || code === grpc.status.DEADLINE_EXCEEDED) {
    return true;
  }
  if (isSubmit && (code === grpc.status.ABORTED || code === grpc.status.FAILED_PRECONDITION)) {
    return true;
  }
  if (isSubmit && message.includes('MVCC_READ_CONFLICT')) {
    return true;
  }
  if (isSubmit && message.includes('PHANTOM_READ_CONFLICT')) {
    return true;
  }
  return false;
}

function openCircuit() {
  circuitBreaker.state = 'OPEN';
  circuitBreaker.openedAt = nowMs();
}

function closeCircuit() {
  circuitBreaker.state = 'CLOSED';
  circuitBreaker.failures = 0;
  circuitBreaker.openedAt = 0;
}

function recordFailure() {
  circuitBreaker.failures += 1;
  if (circuitBreaker.failures >= config.circuitFailureThreshold) {
    openCircuit();
  }
}

function recordSuccess() {
  closeCircuit();
}

function ensureCircuitOpenState() {
  if (circuitBreaker.state !== 'OPEN') {
    return;
  }
  const elapsed = nowMs() - circuitBreaker.openedAt;
  if (elapsed >= config.circuitOpenMs) {
    circuitBreaker.state = 'HALF_OPEN';
  }
}

function isCircuitOpen() {
  ensureCircuitOpenState();
  return circuitBreaker.state === 'OPEN';
}

function updateCircuitMetric() {
  const state = circuitBreaker.state;
  if (state === 'OPEN') {
    metrics.fabricCircuitState.set(1);
  } else if (state === 'HALF_OPEN') {
    metrics.fabricCircuitState.set(2);
  } else {
    metrics.fabricCircuitState.set(0);
  }
}

function resolveIdentity(role, userId) {
  if (role === 'admin') {
    return {
      mspId: config.adminMspId,
      certPath: config.adminIdentityCertPath,
      keyPath: config.adminIdentityKeyPath,
      identityKey: 'admin',
    };
  }
  if (role === 'user') {
    if (!userId) {
      throw new Error('userId is required for user identity');
    }
    const safeUserId = path.basename(userId);
    if (safeUserId !== userId) {
      throw new Error('Invalid userId');
    }
    const userDir = path.join(config.walletPath, safeUserId);
    const metaPath = path.join(userDir, config.walletMetaName);
    let mspId = config.userMspId;
    if (fs.existsSync(metaPath)) {
      try {
        const metadata = JSON.parse(fs.readFileSync(metaPath, 'utf8'));
        if (metadata && metadata.mspId) {
          mspId = metadata.mspId;
        }
      } catch (err) {
        throw new Error(`Invalid wallet metadata for ${safeUserId}`);
      }
    }
    return {
      mspId,
      certPath: path.join(userDir, config.walletCertName),
      keyPath: path.join(userDir, config.walletKeyName),
      identityKey: `user:${safeUserId}`,
    };
  }
  throw new Error(`Unknown role: ${role}`);
}

function cleanupExpiredConnections() {
  const now = nowMs();
  for (const [key, entry] of connectionCache.entries()) {
    if (now - entry.lastUsed > config.identityCacheTtlMs) {
      if (entry.gateway) {
        entry.gateway.close();
      }
      if (entry.client) {
        entry.client.close();
      }
      connectionCache.delete(key);
    }
  }
}

async function ensureConnected(role, userId) {
  cleanupExpiredConnections();
  const identity = resolveIdentity(role, userId);
  const cacheKey = identity.identityKey;

  const existing = connectionCache.get(cacheKey);
  if (existing && existing.contract) {
    existing.lastUsed = nowMs();
    return { contract: existing.contract, mspId: identity.mspId, network: existing.network };
  }

  if (connectionCache.size >= config.identityCacheMax) {
    const oldestKey = Array.from(connectionCache.keys())[0];
    const entry = connectionCache.get(oldestKey);
    if (entry) {
      if (entry.gateway) {
        entry.gateway.close();
      }
      if (entry.client) {
        entry.client.close();
      }
      connectionCache.delete(oldestKey);
    }
  }

  const client = newGrpcClient();
  const credentials = fs.readFileSync(identity.certPath);
  const privateKeyPem = fs.readFileSync(identity.keyPath);
  const privateKey = crypto.createPrivateKey(privateKeyPem);
  const signer = signers.newPrivateKeySigner(privateKey);

  const gateway = connect({
    client,
    identity: {
      mspId: identity.mspId,
      credentials,
    },
    signer,
    evaluateOptions: (options) => {
      options = options || {};
      options.deadline = Date.now() + 5000;
      return options;
    },
    endorseOptions: (options) => {
      options = options || {};
      options.deadline = Date.now() + 15000;
      return options;
    },
    submitOptions: (options) => {
      options = options || {};
      options.deadline = Date.now() + 15000;
      return options;
    },
    commitStatusOptions: (options) => {
      options = options || {};
      options.deadline = Date.now() + 15000;
      return options;
    },
  });

  const network = gateway.getNetwork(config.channelName);
  const contract = network.getContract(config.chaincodeName);

  connectionCache.set(cacheKey, {
    gateway,
    contract,
    network,
    client,
    lastUsed: nowMs(),
  });

  return { contract, mspId: identity.mspId, network };
}

async function executeWithRetry(operation, isSubmit, operationName) {
  updateCircuitMetric();
  if (isCircuitOpen()) {
    throw new Error('Gateway circuit breaker open');
  }

  let lastError;
  for (let attempt = 1; attempt <= config.retryMaxAttempts; attempt += 1) {
    try {
      const result = await operation();
      recordSuccess();
      updateCircuitMetric();
      return result;
    } catch (err) {
      lastError = err;
      if (!isRetryableError(err, isSubmit)) {
        recordFailure();
        updateCircuitMetric();
        throw err;
      }
      recordFailure();
      updateCircuitMetric();
      metrics.fabricRequestRetries.labels(operationName).inc();
      const delay = computeBackoff(attempt);
      await sleep(delay);
    }
  }

  throw lastError;
}

async function submitTransaction(role, userId, fn, ...args) {
  const operation = async () => {
    const { contract, mspId } = await ensureConnected(role, userId);
    const start = nowMs();
    let txId = null;
    let result;
    if (contract && typeof contract.newTransaction === 'function') {
      const tx = contract.newTransaction(fn);
      txId = typeof tx.getTransactionId === 'function' ? tx.getTransactionId() : null;
      result = await tx.submit(...args);
    } else if (contract && typeof contract.submitTransaction === 'function') {
      result = await contract.submitTransaction(fn, ...args);
    } else if (contract && typeof contract.submit === 'function') {
      result = await contract.submit(fn, ...args);
    } else {
      throw new Error('Fabric contract does not support submit transactions');
    }
    const duration = (nowMs() - start) / 1000;
    metrics.fabricRequestDuration.labels('submit', 'success').observe(duration);
    return { result, txId, mspId };
  };

  try {
    return await executeWithRetry(operation, true, 'submit');
  } catch (err) {
    metrics.fabricRequestErrors.labels('submit').inc();
    throw err;
  }
}

async function evaluateTransaction(role, userId, fn, ...args) {
  const operation = async () => {
    const { contract, mspId } = await ensureConnected(role, userId);
    const start = nowMs();
    let result;
    if (contract && typeof contract.evaluateTransaction === 'function') {
      result = await contract.evaluateTransaction(fn, ...args);
    } else if (contract && typeof contract.evaluate === 'function') {
      result = await contract.evaluate(fn, ...args);
    } else {
      throw new Error('Fabric contract does not support evaluate transactions');
    }
    const duration = (nowMs() - start) / 1000;
    metrics.fabricRequestDuration.labels('evaluate', 'success').observe(duration);
    return { result, mspId };
  };

  try {
    return await executeWithRetry(operation, false, 'evaluate');
  } catch (err) {
    metrics.fabricRequestErrors.labels('evaluate').inc();
    throw err;
  }
}

async function startEventListeners() {
  try {
    const { network } = await ensureConnected('admin', null);
    if (network && typeof network.getChaincodeEvents === 'function') {
      const events = await network.getChaincodeEvents(config.chaincodeName);
      if (!events || typeof events[Symbol.asyncIterator] !== 'function') {
        console.log('Chaincode events stream not supported by current gateway SDK runtime');
        return;
      }
      (async () => {
        try {
          for await (const event of events) {
            const payload = event.payload ? event.payload.toString('utf8') : '';
            console.log(JSON.stringify({
              timestamp: new Date().toISOString(),
              type: 'chaincode_event',
              eventName: event.eventName,
              txId: event.transactionId,
              payload,
            }));
          }
        } catch (err) {
          console.error('Chaincode event listener stopped', err);
        }
      })();
    } else {
      console.log('Chaincode events not supported by gateway SDK');
    }
  } catch (err) {
    console.error('Failed to start event listeners', err);
  }
}

async function close() {
  for (const entry of connectionCache.values()) {
    if (entry.gateway) {
      entry.gateway.close();
    }
    if (entry.client) {
      entry.client.close();
    }
  }
  connectionCache.clear();
}

module.exports = {
  submitTransaction,
  evaluateTransaction,
  startEventListeners,
  close,
};
