"""The skill manifest the assistant reads to learn the server tools (served at ``skill.json``)."""

from __future__ import annotations

from typing import Any

from inventree_ai_assistant.tools import TOOLS


def skill_manifest(tools_url: str) -> dict[str, Any]:
    """The manifest of the tools served under ``tools_url``.

    Calls carry the user's own token (``user_token``), so each tool can do only what that user may
    do in InvenTree.
    """
    return {
        "description": "InvenTree: parts, stock, bills of materials, build and purchase orders.",
        "base_url": tools_url.rstrip("/"),
        "auth": {"mode": "user_token"},
        "tools": [
            {
                "name": tool.name,
                "description": tool.description,
                "mode": tool.mode,
                "method": tool.method,
                "path": tool.path,
                "input_schema": {
                    "type": "object",
                    "properties": dict(tool.properties),
                    "required": list(tool.required),
                },
            }
            for tool in TOOLS
        ],
    }
