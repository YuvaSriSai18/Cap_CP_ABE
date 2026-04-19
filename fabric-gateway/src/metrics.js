const client = require('prom-client');

const register = new client.Registry();
client.collectDefaultMetrics({ register });

const httpRequestDuration = new client.Histogram({
  name: 'gateway_http_request_duration_seconds',
  help: 'HTTP request duration in seconds',
  labelNames: ['method', 'path', 'status'],
  registers: [register],
});

const httpRequestErrors = new client.Counter({
  name: 'gateway_http_request_errors_total',
  help: 'HTTP request errors',
  labelNames: ['method', 'path', 'status'],
  registers: [register],
});

const fabricRequestDuration = new client.Histogram({
  name: 'gateway_fabric_request_duration_seconds',
  help: 'Fabric request duration in seconds',
  labelNames: ['operation', 'status'],
  registers: [register],
});

const fabricRequestErrors = new client.Counter({
  name: 'gateway_fabric_request_errors_total',
  help: 'Fabric request errors',
  labelNames: ['operation'],
  registers: [register],
});

const fabricRequestRetries = new client.Counter({
  name: 'gateway_fabric_request_retries_total',
  help: 'Fabric request retries',
  labelNames: ['operation'],
  registers: [register],
});

const fabricCircuitState = new client.Gauge({
  name: 'gateway_fabric_circuit_state',
  help: 'Fabric circuit breaker state (0 closed, 1 open, 2 half-open)',
  registers: [register],
});

module.exports = {
  register,
  httpRequestDuration,
  httpRequestErrors,
  fabricRequestDuration,
  fabricRequestErrors,
  fabricRequestRetries,
  fabricCircuitState,
};
