"""
JWT token and authentication utilities.
"""

from datetime import datetime, timedelta
from typing import Optional, Dict, Any
import jwt
from app.config import config


def create_token(
    user_id: str,
    expires_delta: Optional[timedelta] = None
) -> str:
    """
    Create a JWT token for user.
    
    Args:
        user_id: User identifier
        expires_delta: Token expiration time (defaults to configured hours)
        
    Returns:
        str: Encoded JWT token
        
    Example:
        >>> token = create_token("user_123")
        >>> # Token can be used for authorization
    """
    if expires_delta is None:
        expires_delta = timedelta(hours=config.JWT_EXPIRATION_HOURS)
    
    expire = datetime.utcnow() + expires_delta
    
    payload = {
        "sub": user_id,
        "exp": expire,
        "iat": datetime.utcnow()
    }
    
    token = jwt.encode(
        payload,
        config.JWT_SECRET,
        algorithm=config.JWT_ALGORITHM
    )
    
    return token


def verify_token(token: str) -> Optional[Dict[str, Any]]:
    """
    Verify and decode JWT token.
    
    Args:
        token: JWT token string
        
    Returns:
        Dict: Decoded payload if valid, None if invalid
        
    Example:
        >>> payload = verify_token(token)
        >>> if payload:
        ...     user_id = payload.get("sub")
    """
    try:
        payload = jwt.decode(
            token,
            config.JWT_SECRET,
            algorithms=[config.JWT_ALGORITHM]
        )
        return payload
    except jwt.ExpiredSignatureError:
        # Token expired
        return None
    except jwt.InvalidTokenError:
        # Invalid token
        return None


def get_user_id_from_token(token: str) -> Optional[str]:
    """
    Extract user_id from token.
    
    Args:
        token: JWT token
        
    Returns:
        str: User ID if valid, None otherwise
    """
    payload = verify_token(token)
    if payload:
        return payload.get("sub")
    return None
