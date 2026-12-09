"""Sample tools for the Launchpad Assistant free trial.

One small server that shows both ways to give the assistant tools:

* An MCP server at /mcp (echo, current_datetime, slow_task, fail_on_purpose).
  Registered in config/tools.json as a source of kind "mcp".
* A plain HTTP API at /notes, standing in for your product's own API.
  Described to the assistant by config/notes-skill.json, a source of kind "http".

Every call from the assistant carries the verified tenant and user in the
X-Assistant-Tenant and X-Assistant-User headers, so the notes are kept per
tenant and user. Notes live in memory and are gone when the container restarts.

Edit this file and run `docker compose up -d --build sample-tools` to try your own tools.
"""

import asyncio
import itertools
from datetime import datetime
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError

from mcp.server.fastmcp import FastMCP
from starlette.requests import Request
from starlette.responses import JSONResponse, Response

mcp = FastMCP("sample-tools", host="0.0.0.0", port=8000, stateless_http=True, json_response=True)


# ----------------------------------------------------------------------------------------------
# MCP tools
# ----------------------------------------------------------------------------------------------


@mcp.tool()
def echo(text: str) -> str:
    """Return the given text unchanged. Useful to check that tool calls work."""
    return text


@mcp.tool()
def current_datetime(timezone: str = "UTC") -> dict:
    """Return the current date and time in an IANA time zone, such as Europe/Helsinki."""
    try:
        now = datetime.now(ZoneInfo(timezone))
    except ZoneInfoNotFoundError:
        raise ValueError(f"Unknown time zone: {timezone}") from None
    return {"timezone": timezone, "iso": now.isoformat(timespec="seconds"), "weekday": now.strftime("%A")}


@mcp.tool()
async def slow_task(seconds: int = 5) -> str:
    """Wait for the given number of seconds (1 to 30), then report back. Shows a long tool call."""
    seconds = max(1, min(seconds, 30))
    await asyncio.sleep(seconds)
    return f"Finished after {seconds} seconds."


@mcp.tool()
def fail_on_purpose(reason: str = "This tool always fails.") -> str:
    """Always fail with the given reason. Shows how the assistant handles a failing tool."""
    raise RuntimeError(reason)


# ----------------------------------------------------------------------------------------------
# HTTP API: notes, scoped to the tenant and user the assistant verified
# ----------------------------------------------------------------------------------------------

NOTES: dict[tuple[str, str], list[dict]] = {}
NEXT_ID = itertools.count(1)


def owner(request: Request) -> tuple[str, str]:
    """The tenant and user a call is for, from the headers the assistant adds."""
    return request.headers.get("x-assistant-tenant", "-"), request.headers.get("x-assistant-user", "-")


@mcp.custom_route("/notes", methods=["GET"])
async def list_notes(request: Request) -> Response:
    """List the user's notes."""
    return JSONResponse(NOTES.get(owner(request), []))


@mcp.custom_route("/notes", methods=["POST"])
async def add_note(request: Request) -> Response:
    """Add a note for the user."""
    body = await request.json()
    text = str(body.get("text", "")).strip()
    if not text:
        return JSONResponse({"error": "text is required"}, status_code=400)
    note = {"id": str(next(NEXT_ID)), "text": text, "created_at": datetime.now(ZoneInfo("UTC")).isoformat(timespec="seconds")}
    NOTES.setdefault(owner(request), []).append(note)
    return JSONResponse(note, status_code=201)


@mcp.custom_route("/notes/{note_id}", methods=["DELETE"])
async def delete_note(request: Request) -> Response:
    """Delete one of the user's notes."""
    notes = NOTES.get(owner(request), [])
    note_id = request.path_params["note_id"]
    kept = [n for n in notes if n["id"] != note_id]
    if len(kept) == len(notes):
        return JSONResponse({"error": f"no note {note_id}"}, status_code=404)
    NOTES[owner(request)] = kept
    return JSONResponse({"deleted": note_id})


@mcp.custom_route("/health", methods=["GET"])
async def health(_: Request) -> Response:
    """Health check for Docker Compose."""
    return JSONResponse({"status": "ok"})


if __name__ == "__main__":
    mcp.run(transport="streamable-http")
