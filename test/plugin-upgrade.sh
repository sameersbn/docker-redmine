#!/usr/bin/env bash
set -euo pipefail
ROOT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
BASE_IMAGE=${1:?baseline Ruby 3.4 image required}
TARGET_IMAGE=${2:?target Ruby 4.0 image required}
export REDMINE_FLAVOR=${3:?flavor required}
BASE_VERSION=${4:?baseline application version required}
TARGET_VERSION=${5:?target application version required}
: "${PLUGIN_ROOT:?local plugin inputs required}"
export IMAGE=${BASE_IMAGE} REDMINE_VERSION=${BASE_VERSION} RUBY_IMAGE=unused IMAGE_REVISION=4
export TZ=Asia/Tokyo APP_PORT=80 DATA_DIR=/unused LOG_DIR=/unused POSTGRES_DATA_DIR=/unused
export DB_HOST=postgresql DB_PORT=5432 DB_USER=redmine DB_PASS=plugin-upgrade-password DB_NAME=redmine_test
export POSTGRES_SUPERUSER_PASSWORD=plugin-upgrade-superuser
PROJECT="plan00009-${REDMINE_FLAVOR}-$$"
EVIDENCE=$(mktemp -d)
compose=(docker compose -p "${PROJECT}" -f "${ROOT_DIR}/docker-compose.yml" -f "${ROOT_DIR}/test/docker-compose.postgresql.yml")
cleanup() {
  local result=$?
  if (( result != 0 )); then "${compose[@]}" logs --tail 100 >&2 || true; fi
  "${compose[@]}" down --volumes --remove-orphans >/dev/null 2>&1 || true
  rm -rf "${EVIDENCE}"
}
trap cleanup EXIT
copy_plugins() {
  local checklist_version=$1 view_ref=$2
  # Replacement must remove files/Gemfiles deleted by the new release.
  # shellcheck disable=SC2016
  "${compose[@]}" run --rm --no-deps -T --entrypoint bash redmine -c \
    'mkdir -p "$REDMINE_DATA_DIR/plugins"; rm -rf "$REDMINE_DATA_DIR/plugins/redmine_checklists" "$REDMINE_DATA_DIR/plugins/view_customize"'
  # shellcheck disable=SC2016
  tar --exclude-vcs --transform "s,^redmine-checklists-light/redmine_checklists-${checklist_version},redmine_checklists," \
    -C "${PLUGIN_ROOT}" -cf - "redmine-checklists-light/redmine_checklists-${checklist_version}" redmine_logs redmine_theme_changer \
    | "${compose[@]}" run --rm --no-deps -T --entrypoint bash redmine -c 'tar -xf - -C "$REDMINE_DATA_DIR/plugins"'
  # git archive reads an immutable local ref without changing the checkout.
  # shellcheck disable=SC2016
  git -C "${PLUGIN_ROOT}/redmine-view-customize" archive --prefix=view_customize/ "${view_ref}" \
    | "${compose[@]}" run --rm --no-deps -T --entrypoint bash redmine -c 'tar -xf - -C "$REDMINE_DATA_DIR/plugins"'
}
fixture() {
  "${compose[@]}" exec -T -e WITH_PLUGINS=1 -e FIXTURE_ACTION="$1" \
    -e EXPECTED_CHECKLISTS_VERSION="$2" -e EXPECTED_VIEW_CUSTOMIZE_VERSION="$3" redmine \
    sudo -HEu redmine bundle exec rails runner - < "${ROOT_DIR}/test/postgresql-fixture.rb"
}
query() {
  "${compose[@]}" exec -T -e PGPASSWORD="${DB_PASS}" postgresql \
    psql -X -h 127.0.0.1 -U "${DB_USER}" -d "${DB_NAME}" -At --set ON_ERROR_STOP=1 -c "$1"
}
snapshot() {
  query 'SELECT id, issue_id, subject, is_done, is_section FROM checklists ORDER BY id'
  query 'SELECT id, author_id, code, is_enabled, is_private, path_pattern, project_pattern FROM view_customizes ORDER BY id'
  query 'SELECT user_id, theme FROM theme_changer_user_settings ORDER BY id'
  query "SELECT name, value FROM settings WHERE name LIKE 'plugin_%' ORDER BY name"
  query "SELECT table_name,column_name,data_type,column_default,is_nullable FROM information_schema.columns WHERE table_schema='public' AND (table_name LIKE 'checklist%' OR table_name IN ('view_customizes','theme_changer_user_settings')) ORDER BY table_name,ordinal_position"
}
copy_plugins 4.0.2 v3.5.4
"${compose[@]}" up -d --no-build --pull never --wait --wait-timeout 360 postgresql redmine
fixture seed 4.0.2 3.5.4
snapshot > "${EVIDENCE}/before"
query 'SELECT version FROM schema_migrations ORDER BY version' > "${EVIDENCE}/before-migrations"
"${compose[@]}" stop redmine >/dev/null
export IMAGE=${TARGET_IMAGE} REDMINE_VERSION=${TARGET_VERSION}
copy_plugins 4.1.1 cdec221825f0a29c3babe2aa501e062fecbdc97a
"${compose[@]}" up -d --force-recreate --no-build --pull never --wait --wait-timeout 360 redmine
fixture verify 4.1.1 3.6.0
snapshot > "${EVIDENCE}/after"
cmp "${EVIDENCE}/before" "${EVIDENCE}/after"
query 'SELECT version FROM schema_migrations ORDER BY version' > "${EVIDENCE}/after-migrations"
test -z "$(comm -23 "${EVIDENCE}/before-migrations" "${EVIDENCE}/after-migrations")"
if [[ ${BASE_VERSION} == "${TARGET_VERSION}" ]]; then cmp "${EVIDENCE}/before-migrations" "${EVIDENCE}/after-migrations"; fi
# Old compatibility files and View Customize's removed dependency declaration
# must not survive a simple overwrite of the plugin directory.
"${compose[@]}" exec -T redmine test ! -e /home/redmine/redmine/plugins/view_customize/Gemfile
"${compose[@]}" exec -T redmine test ! -e /home/redmine/redmine/plugins/redmine_checklists/lib/redmine_checklists/patches/compatibility/open_struct_patch.rb
"${compose[@]}" restart redmine >/dev/null
"${compose[@]}" up -d --no-build --pull never --wait --wait-timeout 240 redmine >/dev/null
fixture verify 4.1.1 3.6.0
echo "PASS: ${REDMINE_FLAVOR} ${BASE_VERSION}/Ruby3.4 -> ${TARGET_VERSION}/Ruby4, Checklists 4.0.2 -> 4.1.1, View Customize 3.5.4 -> 3.6.0; plugin schema/data/settings and features retained"
