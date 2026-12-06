-- Runs once on first initialization of the shared cluster.
-- Reads passwords from mounted secrets; no password appears in this file.
-- Idempotent: safe to re-run manually after a restore.
\set ON_ERROR_STOP on

SELECT format('CREATE ROLE nextcloud LOGIN PASSWORD %L',
              pg_read_file('/run/secrets/nextcloud-postgres'))
WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'nextcloud')
\gexec

SELECT 'CREATE DATABASE nextcloud OWNER nextcloud'
WHERE NOT EXISTS (SELECT 1 FROM pg_database WHERE datname = 'nextcloud')
\gexec
REVOKE ALL ON DATABASE nextcloud FROM PUBLIC;
GRANT CONNECT ON DATABASE nextcloud TO nextcloud;

SELECT format('CREATE ROLE paperless LOGIN PASSWORD %L',
              pg_read_file('/run/secrets/paperless-ngx-postgres'))
WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'paperless')
\gexec

SELECT 'CREATE DATABASE paperless OWNER paperless'
WHERE NOT EXISTS (SELECT 1 FROM pg_database WHERE datname = 'paperless')
\gexec
REVOKE ALL ON DATABASE paperless FROM PUBLIC;
GRANT CONNECT ON DATABASE paperless TO paperless;

-- Read-only monitoring role for postgres_exporter. It must never be an
-- application role or a superuser.
SELECT format('CREATE ROLE monitoring LOGIN PASSWORD %L',
              pg_read_file('/run/secrets/postgres-monitoring'))
WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'monitoring')
\gexec
GRANT pg_monitor TO monitoring;
GRANT CONNECT ON DATABASE postgres TO monitoring;
