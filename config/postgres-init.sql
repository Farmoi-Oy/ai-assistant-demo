-- Cluster-level setup only. Schemas, tables and grants come from the Alembic migrations in
-- packages/adapters-postgres.
CREATE EXTENSION IF NOT EXISTS vector;

-- One login role per service. They own nothing, so row-level security applies to them.
CREATE ROLE platform_rw LOGIN PASSWORD 'platform_rw';
CREATE ROLE agent_rw LOGIN PASSWORD 'agent_rw';
CREATE ROLE ingest_rw LOGIN PASSWORD 'ingest_rw';
CREATE ROLE reporter_rw LOGIN PASSWORD 'reporter_rw';

-- The role that runs the migrations and so owns every table and function. It is not a
-- superuser, but BYPASSRLS lets it see all tenants, which the reaper's SECURITY DEFINER function
-- needs (FORCE ROW LEVEL SECURITY binds a table owner like anyone else). Migrations only.
CREATE ROLE aia_owner LOGIN PASSWORD 'aia_owner' BYPASSRLS;
DO $$ BEGIN
    EXECUTE format('GRANT CREATE ON DATABASE %I TO aia_owner', current_database());
END $$;
GRANT ALL ON SCHEMA public TO aia_owner;
