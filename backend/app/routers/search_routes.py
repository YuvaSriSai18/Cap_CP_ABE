from __future__ import annotations

import base64
import json

from fastapi import APIRouter, Depends, HTTPException, status

from app.dependencies import get_current_user_id, get_search_service
from app.models.search_model import SearchRequest, SearchTrapdoorRequest
from app.services.search_service import SearchService

router = APIRouter(prefix="/search", tags=["search"])


@router.post("/trapdoor")
async def trapdoor(
    payload: SearchTrapdoorRequest,
    current_user_id: str = Depends(get_current_user_id),
    service: SearchService = Depends(get_search_service),
):
    requested_user_id = payload.user_secret_key.get("user_id")
    # In local/demo mode (blockchain disabled), allow the key owner to drive identity.
    if requested_user_id not in {None, current_user_id} and service.blockchain_provider.enabled:
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Secret key user mismatch")
    return service.build_trapdoor(payload.keyword, payload.user_secret_key, payload.nonce, payload.timestamp)


@router.post("")
async def search(
    payload: SearchRequest,
    current_user_id: str = Depends(get_current_user_id),
    service: SearchService = Depends(get_search_service),
):
    try:
        effective_user_id = current_user_id
        if not service.blockchain_provider.enabled:
            try:
                trapdoor_payload = json.loads(base64.b64decode(payload.trapdoor.encode("utf-8")).decode("utf-8"))
                trapdoor_user_id = trapdoor_payload.get("user_id")
                if trapdoor_user_id:
                    effective_user_id = str(trapdoor_user_id)
            except Exception:
                pass
        return service.search_files(effective_user_id, payload.trapdoor)
    except ValueError as exc:
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail=str(exc)) from exc
