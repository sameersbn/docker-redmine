#!/usr/bin/env bash
set -euo pipefail
ROOT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
TEST_DIR=$(mktemp -d)
trap 'rm -rf "${TEST_DIR}"' EXIT
export REDMINE_RUNTIME_ASSETS_DIR="${ROOT_DIR}/assets/runtime"
export REDMINE_DATA_DIR="${TEST_DIR}/data" REDMINE_INSTALL_DIR="${TEST_DIR}/app"
export REDMINE_USER REDMINE_IMAGE_VERSION_FILE="${TEST_DIR}/VERSION"
REDMINE_USER=$(id -un)
mkdir -p "${REDMINE_INSTALL_DIR}/config" "${TEST_DIR}/bin" "${TEST_DIR}/backups"
printf 'test\n' > "${REDMINE_IMAGE_VERSION_FILE}"
set +u
# shellcheck disable=SC1091
source "${REDMINE_RUNTIME_ASSETS_DIR}/functions"
set -u
# Use a fixture parser so the test can focus on process errors and SQL options.
parse_yaml() {
  if [[ $2 == config_ ]]; then
    printf 'config_default_backup_storage_path=%q\n' "${TEST_DIR}/backups"
  else
    printf '%s\n' 'database_production_adapter=postgresql' 'database_production_host=db' \
      'database_production_port=5432' 'database_production_username=app' \
      'database_production_password=test' 'database_production_database=app'
  fi
}
exec_as_redmine() { "$@"; }
export PATH="${TEST_DIR}/bin:${PATH}"
export ARGS_LOG="${TEST_DIR}/args"
cat > "${TEST_DIR}/bin/pg_dump" <<'SH'
#!/bin/bash
printf '%s\n' "$@" > "$ARGS_LOG"
printf '%s\n' 'SELECT 1;'
exit "${DUMP_EXIT:-0}"
SH
cat > "${TEST_DIR}/bin/psql" <<'SH'
#!/bin/bash
printf '%s\n' "$@" > "$ARGS_LOG"
cat >/dev/null
exit "${RESTORE_EXIT:-0}"
SH
chmod +x "${TEST_DIR}/bin/pg_dump" "${TEST_DIR}/bin/psql"
export DUMP_EXIT=1
if backup_dump_database; then echo 'failed dump reported success' >&2; exit 1; fi
test ! -e "${TEST_DIR}/backups/database.sql.gz"
test ! -e "${TEST_DIR}/backups/database.sql.tmp"
export DUMP_EXIT=0
backup_dump_database
grep -Fxq -- --if-exists "${ARGS_LOG}"
test -f "${TEST_DIR}/backups/database.sql.gz"
export RESTORE_EXIT=1
if backup_restore_database; then echo 'failed restore reported success' >&2; exit 1; fi
test -f "${TEST_DIR}/backups/database.sql.gz"
grep -Fxq -- ON_ERROR_STOP=1 "${ARGS_LOG}"
export RESTORE_EXIT=0
printf 'invalid gzip' > "${TEST_DIR}/backups/database.sql.gz"
if backup_restore_database; then echo 'corrupt gzip reported success' >&2; exit 1; fi
printf 'SELECT 1;\n' | gzip > "${TEST_DIR}/backups/database.sql.gz"
backup_restore_database
test ! -e "${TEST_DIR}/backups/database.sql.gz"
echo 'PASS: PostgreSQL dump/restore failure propagation and archive retention'
