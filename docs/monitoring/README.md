# Monitoring Setup

## Metrics Endpoints
- Backend: `GET /metrics`
- Gateway: `GET /metrics` (admin JWT required)

## Prometheus Scrape Example
```yaml
scrape_configs:
  - job_name: backend
    static_configs:
      - targets: ["backend:8000"]
  - job_name: gateway
    metrics_path: /metrics
    bearer_token: ${GATEWAY_JWT_ADMIN}
    static_configs:
      - targets: ["gateway:9090"]
```

## Correlation IDs
- Clients should send `X-Correlation-Id`.
- Backend propagates to gateway using the same header.
- Gateway includes correlation id in audit logs.
