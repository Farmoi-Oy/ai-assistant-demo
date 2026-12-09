"""A small client of InvenTree's REST API that acts as one user, with that user's own token."""

from __future__ import annotations

from collections.abc import Mapping
from typing import Any

import requests

TIMEOUT_SECONDS = 15
PAGE_SIZE = 500  # enough for the largest BOM or stock list of one part in a single request


class InvenTreeError(Exception):
    """InvenTree refused or failed a request. ``status`` is its HTTP status."""

    def __init__(self, status: int, message: str) -> None:
        """Keep the status, so the caller can pass the refusal on as it was."""
        super().__init__(message)
        self.status = status


class InvenTreeApi:
    """Calls InvenTree's REST API as the owner of ``token``.

    Every call is made with the user's token, so InvenTree's own permissions decide what it may
    read and change. This client adds no rights of its own.
    """

    def __init__(self, base_url: str, token: str, session: Any = None) -> None:
        """``base_url`` is InvenTree's address. ``session`` replaces the network (tests)."""
        self._base = base_url.rstrip("/")
        self._headers = {"Authorization": f"Token {token}", "Accept": "application/json"}
        self._session = session or requests.Session()

    def get(self, path: str, **params: Any) -> Any:
        """GET ``/api/<path>``. A parameter that is None is left out."""
        return self._send("GET", path, params={k: v for k, v in params.items() if v is not None})

    def list(self, path: str, limit: int = PAGE_SIZE, **params: Any) -> list[dict[str, Any]]:
        """The first ``limit`` records of a list endpoint."""
        body = self.get(path, limit=limit, **params)
        return body["results"] if isinstance(body, dict) else body

    def post(self, path: str, data: Mapping[str, Any]) -> Any:
        """POST ``data`` as JSON to ``/api/<path>``."""
        return self._send("POST", path, json=data)

    def delete(self, path: str) -> None:
        """DELETE ``/api/<path>``."""
        self._send("DELETE", path)

    def _send(self, method: str, path: str, **kwargs: Any) -> Any:
        """Send one request. Raises InvenTreeError for anything but success."""
        try:
            response = self._session.request(
                method,
                f"{self._base}/api/{path}",
                headers=self._headers,
                timeout=TIMEOUT_SECONDS,
                allow_redirects=False,
                **kwargs,
            )
        except requests.RequestException as err:
            raise InvenTreeError(502, f"InvenTree could not be reached: {err}") from err
        if not 200 <= response.status_code < 300:
            raise InvenTreeError(response.status_code, response.text[:1000])
        return response.json() if response.content else None
