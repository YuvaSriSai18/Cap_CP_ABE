"""
CP-ABE Secure Data Sharing API.

FastAPI backend for CP-ABE (Ciphertext-Policy Attribute-Based Encryption) system
integrated with Hyperledger Fabric.

This package provides:
- User registration and management
- File encryption with CP-ABE
- Cloud-side partial decryption
- User-side final decryption
- Blockchain metadata storage (Hyperledger Fabric integration)

Run with:
    uvicorn app.main:app --reload --host 0.0.0.0 --port 8000
"""

__version__ = "1.0.0"
__author__ = "CP-ABE Team"
__description__ = "CP-ABE Secure Data Sharing API with Hyperledger Fabric"
