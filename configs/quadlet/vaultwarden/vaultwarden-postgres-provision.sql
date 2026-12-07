-- Runs once on first initialization of the isolated Vaultwarden cluster.
-- The bootstrap superuser is postgres; Vaultwarden gets its own non-superuser
-- login role. Passwords are read from mounted secrets, never from this file.
\set ON_ERROR_STOP on

SELECT format('CREATE ROLE vaultwarden LOGIN PASSWORD %L',
              pg_read_file('/run/secrets/vaultwarden-postgres'))
WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'vaultwarden')
\gexec

SELECT 'CREATE DATABASE vaultwarden OWNER vaultwarden'
WHERE NOT EXISTS (SELECT 1 FROM pg_database WHERE datname = 'vaultwarden')
\gexec

REVOKE ALL ON DATABASE vaultwarden FROM PUBLIC;
GRANT CONNECT ON DATABASE vaultwarden TO vaultwarden;

-- The role must never be a superuser, create databases or create roles.
ALTER ROLE vaultwarden NOSUPERUSER NOCREATEDB NOCREATEROLE;
