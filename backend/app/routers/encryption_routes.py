from __future__ import annotations

from fastapi import APIRouter, Depends, File, Form, HTTPException, UploadFile, status

from app.dependencies import get_current_user_id, get_encryption_service, get_token_payload
from app.services.encryption_service import EncryptionService

router = APIRouter(tags=["encryption"])


@router.post("/encrypt")
async def encrypt_file(
    file: UploadFile = File(...),
    access_policy: str = Form(...),
    keywords: str | None = Form(default=None),
    current_user_id: str = Depends(get_current_user_id),
    token_payload: dict = Depends(get_token_payload),
    encryption_service: EncryptionService = Depends(get_encryption_service),
):
    try:
        file_bytes = await file.read()
        if not file_bytes:
            raise ValueError("Uploaded file is empty")
        return encryption_service.encrypt_file(
            user_id=current_user_id,
            file_name=file.filename or "upload.bin",
            content_type=file.content_type,
            file_bytes=file_bytes,
            access_policy=access_policy,
            keywords=keywords,
            token_payload=token_payload,
        )
    except ValueError as exc:
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail=str(exc)) from exc
