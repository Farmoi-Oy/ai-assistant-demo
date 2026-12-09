"""The InvenTree plugin: the endpoints the assistant calls.

It adds nothing to InvenTree's interface. The assistant is on screen through the demo's
side-by-side page (demo/shell), because InvenTree gives plugins no place beside every page.
"""

from __future__ import annotations

import os

from django.utils.translation import gettext_lazy as _
from plugin import InvenTreePlugin
from plugin.mixins import SettingsMixin, UrlsMixin

from inventree_ai_assistant import views


class AIAssistantPlugin(SettingsMixin, UrlsMixin, InvenTreePlugin):
    """Serves the assistant's identity endpoint and tools."""

    NAME = "AIAssistant"
    SLUG = "ai-assistant"
    TITLE = _("Assistant")
    DESCRIPTION = _("An assistant for parts, stock, builds and purchasing")
    VERSION = "0.1.0"

    # Defaults come from the environment, so a container deployment needs no clicking.
    SETTINGS = {
        "INTERNAL_URL": {
            "name": _("InvenTree internal address"),
            "description": _("Where the assistant's services reach InvenTree, without /api"),
            "default": os.environ.get("AI_ASSISTANT_INTERNAL_URL", "http://localhost:8000"),
        },
        "TENANT_ID": {
            "name": _("Tenant"),
            "description": _("The assistant's tenant for the users of this InvenTree"),
            "default": os.environ.get("AI_ASSISTANT_TENANT_ID", "default"),
        },
    }

    def setup_urls(self):
        """The identity endpoint, the skill manifest and one route per tool path."""
        return views.urlpatterns(self)
