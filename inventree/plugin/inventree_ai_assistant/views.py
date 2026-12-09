"""HTTP glue between InvenTree and the plain modules.

Every endpoint but the skill manifest takes the user's API token (``Authorization: Bearer``) and
nothing else: a browser session does not count, so no other site can make a logged-in user's
browser call a tool, and the views can be exempt from CSRF checks.
"""

from __future__ import annotations

import json
import re

from django.http import HttpRequest, JsonResponse
from django.urls import path
from django.views.decorators.csrf import csrf_exempt
from InvenTree.middleware import get_api_token, get_token_from_request

from inventree_ai_assistant.client import InvenTreeApi, InvenTreeError
from inventree_ai_assistant.identity import identity_document
from inventree_ai_assistant.manifest import skill_manifest
from inventree_ai_assistant.tools import TOOLS, BadArgument, ToolSpec

# InvenTree as this process reaches itself: the tools call its REST API like any other client.
LOCAL_API = "http://127.0.0.1:8000"


def _error(status: int, message: str) -> JsonResponse:
    """An error answer. The assistant's model reads the message, so it says what to fix."""
    return JsonResponse({"error": message}, status=status)


def _open(view):
    """Lets ``view`` do its own authentication instead of InvenTree's login redirect."""
    view = csrf_exempt(view)
    view.auth_exempt = True
    return view


def _identity_view(plugin):
    """The identity endpoint: token in, user out."""

    def view(request: HttpRequest) -> JsonResponse:
        """Answer who the token belongs to, or 401."""
        token = get_api_token(request)
        if token is None:
            return _error(401, "a valid API token is required")
        user = token.user
        return JsonResponse(
            identity_document(
                user_id=user.pk,
                username=user.username,
                display_name=user.get_full_name(),
                groups=user.groups.values_list("name", flat=True),
                is_superuser=user.is_superuser,
                tenant_id=plugin.get_setting("TENANT_ID"),
            )
        )

    return _open(view)


def _manifest_view(plugin):
    """The skill manifest. It holds no data, so it needs no token."""

    def view(request: HttpRequest) -> JsonResponse:
        """The manifest, with the tools' address as the assistant's services reach it."""
        base = plugin.get_setting("INTERNAL_URL").rstrip("/")
        return JsonResponse(skill_manifest(f"{base}/{plugin.base_url}tools"))

    return _open(view)


def _tool_view(by_method: dict[str, ToolSpec]):
    """One tool path, which may serve a read on GET and a write on POST."""

    def view(request: HttpRequest, **path_args) -> JsonResponse:
        """Run the tool for the token's user and pass InvenTree's refusals on."""
        if get_api_token(request) is None:
            return _error(401, "a valid API token is required")
        tool = by_method.get(request.method)
        if tool is None:
            return _error(405, "method not allowed")
        try:
            if request.method == "GET":
                arguments = request.GET.dict()
            else:
                arguments = json.loads(request.body or b"{}")
            if not isinstance(arguments, dict):
                return _error(400, "the arguments must be a JSON object")
            api = InvenTreeApi(LOCAL_API, get_token_from_request(request))
            return JsonResponse(tool.run(api, {**arguments, **path_args}))
        except (BadArgument, json.JSONDecodeError) as err:
            return _error(400, str(err))
        except InvenTreeError as err:
            return _error(err.status, str(err))

    return _open(view)


def urlpatterns(plugin) -> list:
    """The plugin's routes, under ``/plugin/ai-assistant/``."""
    routes: dict[str, dict[str, ToolSpec]] = {}
    for tool in TOOLS:
        routes.setdefault(tool.path, {})[tool.method] = tool
    tool_paths = [
        path(
            "tools" + re.sub(r"\{(\w+)\}", r"<int:\1>", route),
            _tool_view(by_method),
        )
        for route, by_method in routes.items()
    ]
    return [
        path("identity/", _identity_view(plugin), name="identity"),
        path("skill.json", _manifest_view(plugin), name="skill"),
        *tool_paths,
    ]
