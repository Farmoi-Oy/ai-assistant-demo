#!/bin/sh
# Starts InvenTree with its demo dataset and the assistant embedded in it. Safe to run again:
# the dataset is loaded once. reset.sh puts the data back as the first run left it.
set -eu
. "$(dirname "$0")/lib.sh"

# A file the agent mounts; it must exist before compose creates the container.
mkdir -p .state
[ -f .state/inventree-skill.json ] || echo '{}' >.state/inventree-skill.json

step "Building InvenTree with our plugin"
compose build --quiet

step "Preparing InvenTree's database"
compose up -d --wait inventree-db inventree-cache
# The snapshot is made last, so its presence means the dataset was loaded completely.
if [ "$(inventree_sql "SELECT 1 FROM pg_database WHERE datname = 'inventree_snapshot'")" != 1 ]; then
    compose rm -sf inventree-proxy inventree-worker inventree-server >/dev/null
    inventree_sql 'DROP DATABASE IF EXISTS inventree WITH (FORCE)' >/dev/null
    inventree_sql 'CREATE DATABASE inventree' >/dev/null
    echo "Loading InvenTree's demo dataset (a few minutes; log in inventree/.state/dataset.log)"
    if ! compose run --rm -T --no-deps -v ./dataset:/demo:ro inventree-server \
        sh /demo/load-dataset.sh >.state/dataset.log 2>&1; then
        tail -n 40 .state/dataset.log >&2
        exit 1
    fi
    inventree_sql 'CREATE DATABASE inventree_snapshot TEMPLATE inventree' >/dev/null
fi

step "Starting InvenTree"
compose up -d --wait inventree-server inventree-worker inventree-proxy

step "Reading the plugin's tools"
curl -fsS --retry 10 --retry-all-errors --retry-delay 2 \
    "$URL/plugin/ai-assistant/skill.json" >.state/inventree-skill.json.new
if cmp -s .state/inventree-skill.json.new .state/inventree-skill.json; then
    rm .state/inventree-skill.json.new
else
    # Written in place: the container's mount follows the file, not the name.
    cat .state/inventree-skill.json.new >.state/inventree-skill.json
    rm .state/inventree-skill.json.new
    compose rm -sf agent-service >/dev/null
fi

step "Starting the assistant"
compose up -d --wait agent-service platform-service web-host
compose up -d ingest-worker

step "Indexing the company documents"
compose run --rm -T knowledge >/dev/null
expected=$(find knowledge -name '*.md' | wc -l)
tries=0
until [ "$(compose exec -T postgres psql -U postgres -d aia -tAc \
    "SELECT count(*) FROM platform.document WHERE tenant_id = 'brightforge' AND status = 'ready'")" -ge "$expected" ]; do
    tries=$((tries + 1))
    if [ "$tries" -ge 150 ]; then
        echo "The documents were not indexed. See: docker compose -f inventree/compose.yaml logs ingest-worker" >&2
        exit 1
    fi
    sleep 2
done

cat <<MSG

Ready. Open $URL/assistant/web/manufacturing/build-order/11 and sign in.

  Login       Password           The assistant may
  viewer      viewer-demo-1      look and answer
  purchaser   purchaser-demo-1   also order parts and move stock
  planner     planner-demo-1     also create build orders and move stock
  admin       admin-demo-1       do everything

Restore the starting data: inventree/reset.sh
Stop: docker compose -f inventree/compose.yaml down   (add -v to delete everything)
MSG
