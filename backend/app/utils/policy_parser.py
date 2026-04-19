"""
Utility functions for policy parsing and validation.
"""

import re
from typing import List, Optional

_ATTRIBUTE_RE = re.compile(r"^[A-Za-z0-9_\-]{1,64}$")
_EMAIL_RE = re.compile(r"^[A-Za-z0-9_.+\-]+@[A-Za-z0-9\-]+(\.[A-Za-z0-9\-]+)+$")


def validate_policy(policy: str) -> bool:
    """
    Validate access policy format.
    
    Supports:
    - Simple attributes: "Doctor"
    - AND operations: "A AND B"
    - OR operations: "A OR B"
    - Parentheses: "(A AND B) OR C"
    - Nested: "((A OR B) AND C)"
    
    Args:
        policy: Access policy string
        
    Returns:
        bool: True if policy format is valid
        
    Example:
        >>> validate_policy("(Doctor AND HospitalA) OR Admin")
        True
        >>> validate_policy("invalid &&")
        False
    """
    if not policy or not isinstance(policy, str):
        return False
    
    # Remove whitespace
    policy = policy.strip()
    
    # Check for balanced parentheses
    paren_count = 0
    for char in policy:
        if char == '(':
            paren_count += 1
        elif char == ')':
            paren_count -= 1
        if paren_count < 0:
            return False
    
    if paren_count != 0:
        return False
    
    # Check for valid operators: AND, OR
    # Allow alphanumeric, underscore, spaces, parentheses, AND, OR
    allowed_pattern = r"^[a-zA-Z0-9_\s()]+((AND|OR)[a-zA-Z0-9_\s()]+)*$"
    if not re.match(allowed_pattern, policy):
        return False
    
    # Check that AND/OR are properly spaced
    if re.search(r"AND(?![ORA])|OR(?![RA])", policy):
        # These are okay - they're operators
        pass
    
    return True


def extract_attributes_from_policy(policy: str) -> List[str]:
    """
    Extract all attribute names from a policy.
    
    Args:
        policy: Access policy string
        
    Returns:
        List[str]: Unique attributes in policy
        
    Example:
        >>> extract_attributes_from_policy("(Doctor AND HospitalA) OR Admin")
        ['Doctor', 'HospitalA', 'Admin']
    """
    # Remove parentheses, AND, OR operators
    cleaned = policy.replace('(', ' ').replace(')', ' ')
    cleaned = re.sub(r'\s+AND\s+', ' ', cleaned)
    cleaned = re.sub(r'\s+OR\s+', ' ', cleaned)
    
    # Extract words
    attributes = re.findall(r'\b[a-zA-Z_][a-zA-Z0-9_]*\b', cleaned)
    
    # Return unique attributes
    return list(dict.fromkeys(attributes))  # Preserve order


def validate_attributes(attributes: List[str]) -> bool:
    if not attributes or not isinstance(attributes, list):
        return False
    for attr in attributes:
        if not isinstance(attr, str) or not _ATTRIBUTE_RE.match(attr):
            return False
    return True


def validate_user_id(user_id: str) -> bool:
    if not user_id or not isinstance(user_id, str):
        return False
    if "@" in user_id:
        return bool(_EMAIL_RE.match(user_id))
    return bool(_ATTRIBUTE_RE.match(user_id))


def validate_file_id(file_id: str) -> bool:
    if not file_id or not isinstance(file_id, str):
        return False
    return bool(_ATTRIBUTE_RE.match(file_id))


def policy_to_human_readable(policy: str) -> str:
    """
    Format policy for human readability.
    
    Args:
        policy: Access policy
        
    Returns:
        str: Formatted policy
        
    Example:
        >>> policy_to_human_readable("(Doctor AND HospitalA)OR Admin")
        "(Doctor AND HospitalA) OR Admin"
    """
    # Add spaces around operators
    formatted = re.sub(r'\s*(AND|OR)\s*', ' \\1 ', policy)
    # Remove multiple spaces
    formatted = re.sub(r'\s+', ' ', formatted)
    return formatted.strip()
