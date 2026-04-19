"""
Prometheus metrics for the backend API and Fabric gateway calls.
"""

from prometheus_client import Counter, Histogram

REQUEST_LATENCY_SECONDS = Histogram(
    "backend_request_latency_seconds",
    "Backend request latency in seconds",
    ["method", "path", "status"],
)

REQUEST_ERRORS_TOTAL = Counter(
    "backend_request_errors_total",
    "Backend request errors",
    ["method", "path", "status"],
)

FABRIC_LATENCY_SECONDS = Histogram(
    "fabric_gateway_latency_seconds",
    "Fabric gateway request latency in seconds",
    ["method", "path", "status"],
)

FABRIC_ERRORS_TOTAL = Counter(
    "fabric_gateway_errors_total",
    "Fabric gateway request errors",
    ["method", "path"],
)

FABRIC_RETRIES_TOTAL = Counter(
    "fabric_gateway_retries_total",
    "Fabric gateway request retries",
    ["method", "path"],
)
