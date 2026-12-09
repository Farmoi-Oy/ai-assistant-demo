# Shared by run.sh and reset.sh.
cd "$(dirname "$0")"
if [ ! -f ../.env ]; then
    echo "No .env in the kit folder. Set up the kit first (README.md, Quick start)." >&2
    exit 1
fi
compose() { docker compose --env-file ../.env -f compose.yaml "$@"; }
step() { printf '\n== %s\n' "$*"; }
# Runs SQL in InvenTree's database server, against the maintenance database.
inventree_sql() { compose exec -T inventree-db psql -v ON_ERROR_STOP=1 -U inventree -d postgres -tAc "$1"; }
URL=http://localhost:8100
