from __future__ import annotations

from fastapi import APIRouter, Depends, HTTPException, status
from pydantic import BaseModel, Field

from app.dependencies import get_current_user_id, get_token_payload, get_user_service
from app.models.user import UserRegisterRequest
from app.services.user_service import UserService

router = APIRouter(tags=["users"])


class RevokeUserRequest(BaseModel):
    reason: str = Field(default="administrator-request", max_length=512)


@router.post("/register")
@router.post("/users/register")
async def register_user(
    payload: UserRegisterRequest,
    token_payload: dict = Depends(get_token_payload),
    user_service: UserService = Depends(get_user_service),
):
    try:
        # For local/demo flows, treat the form email as the canonical user identifier.
        effective_user_id = payload.email.strip().lower()
        token_payload = {**token_payload, "sub": effective_user_id}
        return user_service.register_user(effective_user_id, payload, token_payload)
    except Exception as exc:
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail=str(exc)) from exc


@router.post("/users/{user_id}/revoke")
async def revoke_user(
    user_id: str,
    payload: RevokeUserRequest,
    current_user_id: str = Depends(get_current_user_id),
    user_service: UserService = Depends(get_user_service),
):
    try:
        return user_service.revoke_user(user_id, current_user_id, payload.reason)
    except ValueError as exc:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail=str(exc)) from exc


@router.get("/users/{user_id}")
async def get_user(user_id: str, user_service: UserService = Depends(get_user_service)):
    try:
        return user_service.get_user_record(user_id)
    except ValueError as exc:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail=str(exc)) from exc
