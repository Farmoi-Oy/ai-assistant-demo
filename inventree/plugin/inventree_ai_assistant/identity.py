"""The assistant's identity schema, filled from an InvenTree user.

The assistant has no login: it asks this endpoint who a token belongs to (the schema is
``openapi/identity.json`` of the assistant, version 1).
"""

from __future__ import annotations

from collections.abc import Iterable
from datetime import UTC, datetime, timedelta
from typing import Any

# InvenTree groups of these names become the user's roles in the assistant. The assistant's tools
# file says which tools each role may use; what a call may actually do is still up to InvenTree.
ROLES = ("viewer", "purchaser", "planner")
ADMIN_ROLE = "admin"
# How long the assistant may reuse an answer. Short, so a revoked token or a changed group
# reaches it soon.
IDENTITY_LIFETIME = timedelta(minutes=5)


def roles_for(groups: Iterable[str], is_superuser: bool) -> list[str]:
    """The roles of a user in ``groups`` (matched without case). A superuser holds them all.

    A user in none of the role groups gets no roles, and so no tools.
    """
    if is_superuser:
        return [*ROLES, ADMIN_ROLE]
    names = {group.strip().lower() for group in groups}
    return [role for role in ROLES if role in names]


def identity_document(
    *,
    user_id: int,
    username: str,
    display_name: str,
    groups: Iterable[str],
    is_superuser: bool,
    tenant_id: str,
    now: datetime | None = None,
) -> dict[str, Any]:
    """The identity of one InvenTree user, as the assistant expects it."""
    return {
        "schema_version": "1",
        "user_id": f"inventree-{user_id}",
        "tenant_id": tenant_id,
        "roles": roles_for(groups, is_superuser),
        "display_name": display_name or username,
        "metadata": {"source": "inventree", "username": username},
        "expires_at": ((now or datetime.now(UTC)) + IDENTITY_LIFETIME).isoformat(),
    }
