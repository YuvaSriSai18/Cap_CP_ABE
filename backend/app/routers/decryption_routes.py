from __future__ import annotations

from fastapi import APIRouter, Depends, HTTPException, status

from app.dependencies import get_current_user_id, get_decryption_service
from app.models.file import DecryptFinalRequest, DecryptPartialRequest
from app.services.decryption_service import DecryptionService

router = APIRouter(prefix="/decrypt", tags=["decryption"])


@router.post("/partial")
async def partial_decrypt(
    payload: DecryptPartialRequest,
    current_user_id: str = Depends(get_current_user_id),
    service: DecryptionService = Depends(get_decryption_service),
):
    try:
        return service.partial_decrypt(payload.file_id, current_user_id)
    except ValueError as exc:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail=str(exc)) from exc


@router.post("/final")
async def final_decrypt(
    payload: DecryptFinalRequest,
    service: DecryptionService = Depends(get_decryption_service),
):
    try:
        return service.final_decrypt(payload.file_id, payload.user_secret_key, payload.partial_ciphertext)
    except ValueError as exc:
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail=str(exc)) from exc
    except Exception as exc:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Final decrypt failed. Ensure file_id, secret key, and partial ciphertext belong to the same user/file.",
        ) from exc
