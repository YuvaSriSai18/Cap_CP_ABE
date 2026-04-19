"""
Certificate validation utilities for Fabric MSP enforcement.
"""

from __future__ import annotations

import logging
from datetime import datetime, timezone
from pathlib import Path
from typing import Iterable, List

from cryptography import x509
from cryptography.hazmat.primitives.asymmetric import padding

logger = logging.getLogger(__name__)


class CertificateValidationError(ValueError):
    """Raised when certificate validation fails."""


def _load_pem_certificates_from_dir(root_dir: Path) -> List[x509.Certificate]:
    certs: List[x509.Certificate] = []
    if not root_dir.exists():
        raise CertificateValidationError(f"MSP root certs directory not found: {root_dir}")

    for path in root_dir.rglob("*"):
        if not path.is_file():
            continue
        if path.suffix.lower() not in {".pem", ".crt", ".cer"}:
            continue
        try:
            cert_data = path.read_bytes()
            certs.append(x509.load_pem_x509_certificate(cert_data))
        except Exception as exc:
            logger.debug("Skipping non-certificate file %s: %s", path, exc)
            continue

    if not certs:
        raise CertificateValidationError(f"No MSP root certs found under: {root_dir}")

    return certs


def _verify_signature(cert: x509.Certificate, roots: Iterable[x509.Certificate]) -> bool:
    for root in roots:
        try:
            root.public_key().verify(
                cert.signature,
                cert.tbs_certificate_bytes,
                padding.PKCS1v15(),
                cert.signature_hash_algorithm,
            )
            return True
        except Exception:
            continue
    return False


def validate_certificate_pem(pem: str, root_dir: Path) -> x509.Certificate:
    """
    Validate a PEM-encoded certificate against MSP root certs.

    Checks:
    - PEM parses
    - Certificate validity window
    - Signature chains to any MSP root cert
    """
    try:
        cert = x509.load_pem_x509_certificate(pem.encode("utf-8"))
    except Exception as exc:
        raise CertificateValidationError(f"Invalid certificate PEM: {exc}") from exc

    now = datetime.now(timezone.utc)
    not_before = cert.not_valid_before.replace(tzinfo=timezone.utc)
    not_after = cert.not_valid_after.replace(tzinfo=timezone.utc)
    if not_before > now or not_after < now:
        raise CertificateValidationError("Certificate is expired or not yet valid")

    roots = _load_pem_certificates_from_dir(root_dir)
    if not _verify_signature(cert, roots):
        raise CertificateValidationError("Certificate does not chain to MSP root certs")

    return cert