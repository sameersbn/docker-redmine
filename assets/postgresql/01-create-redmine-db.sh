#!/usr/bin/env bash
set -euo pipefail

# Executed only during the official image's first initialization. Keep the
# application owner separate from the cluster superuser, as in the infra role.
: "${REDMINE_USER:?REDMINE_USER is required}"
: "${REDMINE_PASSWORD:?REDMINE_PASSWORD is required}"
: "${REDMINE_DB:?REDMINE_DB is required}"
if [[ ${REDMINE_USER} == "${POSTGRES_USER:-postgres}" ]]; then
  echo 'REDMINE_USER must differ from the PostgreSQL superuser' >&2
  exit 1
fi

PGPASSWORD="${POSTGRES_PASSWORD}" psql --no-psqlrc --set ON_ERROR_STOP=1 \
  --username "${POSTGRES_USER:-postgres}" --dbname postgres \
  --set app_user="${REDMINE_USER}" --set app_password="${REDMINE_PASSWORD}" \
  --set app_db="${REDMINE_DB}" <<'SQL'
CREATE ROLE :"app_user" WITH LOGIN PASSWORD :'app_password'
  NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS;
CREATE DATABASE :"app_db" OWNER :"app_user";
SQL
