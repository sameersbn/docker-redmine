#!/bin/bash
set -euo pipefail

ROOT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
TEST_DIR=$(mktemp -d)
trap 'rm -rf "${TEST_DIR}"' EXIT

mkdir -p "${TEST_DIR}/bin" "${TEST_DIR}/runtime" "${TEST_DIR}/data/config" \
  "${TEST_DIR}/install/config" "${TEST_DIR}/themes/source/restricted" \
  "${TEST_DIR}/themes/destination"
printf 'test\n' > "${TEST_DIR}/VERSION"
printf 'theme\n' > "${TEST_DIR}/themes/source/restricted/theme.css"
chmod 0700 "${TEST_DIR}/themes/source/restricted"
chmod 0600 "${TEST_DIR}/themes/source/restricted/theme.css"

cat > "${TEST_DIR}/bin/mysqladmin" <<'EOF'
#!/bin/bash
printf 'MYSQL_PWD=%s\n' "${MYSQL_PWD-}" > "${COMMAND_LOG}"
printf '<%s>\n' "$@" >> "${COMMAND_LOG}"
EOF
cat > "${TEST_DIR}/bin/pg_isready" <<'EOF'
#!/bin/bash
printf '<%s>\n' "$@" > "${COMMAND_LOG}"
EOF
cat > "${TEST_DIR}/bin/mysql" <<'EOF'
#!/bin/bash
printf 'MYSQL_PWD=%s\n' "${MYSQL_PWD-}" > "${COMMAND_LOG}"
printf '<%s>\n' "$@" >> "${COMMAND_LOG}"
printf 'READ-COMMITTED\n'
EOF
chmod +x "${TEST_DIR}/bin/"*

export PATH="${TEST_DIR}/bin:${PATH}"
export COMMAND_LOG="${TEST_DIR}/command.log"
export REDMINE_RUNTIME_ASSETS_DIR="${ROOT_DIR}/assets/runtime"
export REDMINE_IMAGE_VERSION_FILE="${TEST_DIR}/VERSION"
export REDMINE_USER
REDMINE_USER=$(whoami)
export REDMINE_DATA_DIR="${TEST_DIR}/data"
export REDMINE_INSTALL_DIR="${TEST_DIR}/install"
export REDMINE_ASSETS_DIR="${TEST_DIR}/assets"
export REDMINE_ADDITIONAL_CONFIG="${TEST_DIR}/install/config/additional_environment.rb"
export REDMINE_THEMES_DIR="${TEST_DIR}/themes/source"

# shellcheck source=../assets/runtime/functions
set +u
source "${ROOT_DIR}/assets/runtime/functions"
set -u

DB_SKIP_CHECK=false
DB_ADAPTER=mysql2
DB_HOST='mysql host;not-a-command'
DB_PORT='3306'
DB_USER='user with spaces'
DB_PASS='pass word;$()'
DB_NAME='database name'
DB_ENCODING=utf8mb4
redmine_check_database_connection
grep -Fx 'MYSQL_PWD=pass word;$()' "${COMMAND_LOG}"
grep -Fx '<mysql host;not-a-command>' "${COMMAND_LOG}"
grep -Fx '<user with spaces>' "${COMMAND_LOG}"
if grep -F -- '-ppass' "${COMMAND_LOG}"; then
  echo 'database password leaked into mysqladmin arguments' >&2
  exit 1
fi

DB_ADAPTER=postgresql
DB_HOST='postgres host'
DB_PORT='5432'
DB_USER='postgres user'
DB_NAME='database name'
redmine_check_database_connection
grep -Fx '<postgres host>' "${COMMAND_LOG}"
grep -Fx '<postgres user>' "${COMMAND_LOG}"
grep -Fx '<database name>' "${COMMAND_LOG}"

DB_ADAPTER=mysql2
DB_HOST='mysql host;not-a-command'
redmine_check_mysql_database_tx_isolation
grep -Fx 'MYSQL_PWD=pass word;$()' "${COMMAND_LOG}"
grep -Fx '<--host>' "${COMMAND_LOG}"
grep -Fx '<mysql host;not-a-command>' "${COMMAND_LOG}"

: > "${REDMINE_ADDITIONAL_CONFIG}"
MEMCACHE_ENABLED=true
MEMCACHE_HOST=memcached
MEMCACHE_PORT=11211
MEMCACHED_PORT_11211_TCP_ADDR=
MEMCACHED_PORT_11211_TCP_PORT=
redmine_configure_memcached
grep -Fx 'config.action_controller.perform_caching  = true' "${REDMINE_ADDITIONAL_CONFIG}"
grep -Fx 'config.cache_store = :mem_cache_store, "memcached:11211", { pool: false }' "${REDMINE_ADDITIONAL_CONFIG}"
if grep -Eq 'config\.gem|config\.cache_classes' "${REDMINE_ADDITIONAL_CONFIG}"; then
  echo 'obsolete Rails cache configuration was generated' >&2
  exit 1
fi

install_themes
test "$(stat -c '%a' "${REDMINE_INSTALL_DIR}/themes/restricted")" = 755
test "$(stat -c '%a' "${REDMINE_INSTALL_DIR}/themes/restricted/theme.css")" = 644

# Removing a data-managed theme removes its installed copy without touching a
# built-in theme supplied by the application image.
mkdir -p "${REDMINE_INSTALL_DIR}/themes/builtin"
rm -rf "${REDMINE_THEMES_DIR}/restricted"
install_themes
test ! -e "${REDMINE_INSTALL_DIR}/themes/restricted"
test -d "${REDMINE_INSTALL_DIR}/themes/builtin"

grep -Fq 'supervisorctl restart puma' "${ROOT_DIR}/assets/tools/redmine-install-plugins"
grep -Fq 'supervisorctl restart puma' "${ROOT_DIR}/assets/tools/redmine-install-themes"
grep -Fq './bin/rails runner' "${ROOT_DIR}/assets/runtime/functions"

echo 'runtime function regression tests passed'
