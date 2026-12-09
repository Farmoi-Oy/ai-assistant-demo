#!/bin/sh
# Puts InvenTree's data back as the first run left it and clears the assistant's chats.
set -eu
. "$(dirname "$0")/lib.sh"

if [ "$(inventree_sql "SELECT 1 FROM pg_database WHERE datname = 'inventree_snapshot'" 2>/dev/null)" != 1 ]; then
    echo "Nothing to restore yet. Start with inventree/run.sh first." >&2
    exit 1
fi

step "Restoring InvenTree"
compose stop inventree-proxy inventree-server inventree-worker web-host platform-service agent-service ingest-worker >/dev/null
inventree_sql 'DROP DATABASE inventree WITH (FORCE)' >/dev/null
inventree_sql 'CREATE DATABASE inventree TEMPLATE inventree_snapshot' >/dev/null
compose rm -sf inventree-cache >/dev/null

step "Clearing the assistant"
compose rm -sf postgres aws-emulator migrate >/dev/null
docker volume rm launchpad-inventree_assistant-db >/dev/null

exec ./run.sh
