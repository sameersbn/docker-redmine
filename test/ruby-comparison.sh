#!/usr/bin/env bash
set -euo pipefail
ROOT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
BASE_IMAGE=${1:?Ruby 3.4 image required}
CANDIDATE_IMAGE=${2:?Ruby 4.0 image required}
export REDMINE_FLAVOR=${3:?flavor required} REDMINE_VERSION=${4:?version required}
EVIDENCE=${5:?evidence directory required}
mkdir -p "${EVIDENCE}"
: "${PLUGIN_ROOT:?approved local plugin sources required}"
export IMAGE=${BASE_IMAGE} SMTP_IMAGE=${BASE_IMAGE} RUBY_IMAGE=unused IMAGE_REVISION=4 TZ=Asia/Tokyo APP_PORT=80
export DATA_DIR=/unused LOG_DIR=/unused POSTGRES_DATA_DIR=/unused
export DB_HOST=postgresql DB_PORT=5432 DB_USER=redmine DB_PASS=ruby-test-password DB_NAME=redmine_test
export POSTGRES_SUPERUSER_PASSWORD=ruby-test-superuser
PROJECT="plan00011-${REDMINE_FLAVOR}-$$"
compose=(docker compose -p "${PROJECT}" -f "${ROOT_DIR}/docker-compose.yml" \
  -f "${ROOT_DIR}/test/docker-compose.postgresql.yml" -f "${ROOT_DIR}/test/docker-compose.ruby.yml")
cleanup() {
  local result=$?
  "${compose[@]}" exec -T smtp cat /messages/messages.jsonl > "${EVIDENCE}/smtp.jsonl" 2>/dev/null || true
  if (( result != 0 )); then "${compose[@]}" logs --tail 100 >&2 || true; fi
  "${compose[@]}" down --volumes --remove-orphans >/dev/null 2>&1 || true
}
trap cleanup EXIT
runner() {
  "${compose[@]}" exec -T redmine sudo -HEu redmine bundle exec rails runner - < "${ROOT_DIR}/test/$1"
}
fixture() {
  "${compose[@]}" exec -T -e WITH_PLUGINS=1 -e FIXTURE_ACTION="$1" -e REMOVED_PLUGIN="${2:-}" redmine \
    sudo -HEu redmine bundle exec rails runner - < "${ROOT_DIR}/test/postgresql-fixture.rb"
}
ready() {
  for _ in $(seq 1 240); do
    if "${compose[@]}" exec -T redmine curl -fsS http://localhost/up >/dev/null 2>&1; then return 0; fi
    sleep 0.25
  done
  return 1
}
snapshot() {
  for sql in \
    'SELECT version FROM schema_migrations ORDER BY version' \
    'SELECT id, subject, project_id, author_id FROM issues ORDER BY id' \
    'SELECT id, text FROM wiki_contents ORDER BY id' \
    'SELECT id, digest, disk_filename, filesize FROM attachments ORDER BY id' \
    'SELECT user_id, project_id FROM members ORDER BY id' \
    'SELECT id, issue_id, subject, is_done FROM checklists ORDER BY id' \
    "SELECT name, value FROM settings WHERE name LIKE 'plugin_%' ORDER BY name"; do
    "${compose[@]}" exec -T -e PGPASSWORD="${DB_PASS}" postgresql \
      psql -X -h 127.0.0.1 -U "${DB_USER}" -d "${DB_NAME}" -At --set ON_ERROR_STOP=1 -c "${sql}"
  done
}
installer() {
  "${compose[@]}" exec -T redmine redmine-install-plugins
  ready
}
plugin_lifecycle() {
  local before after plugin
  before=$("${compose[@]}" exec -T redmine cat /home/redmine/data/tmp/plugins.sha1)
  for plugin in redmine_checklists redmine_logs redmine_theme_changer view_customize; do
    # shellcheck disable=SC2016
    "${compose[@]}" exec -T redmine bash -c \
      'mkdir -p "/home/redmine/data/plugins/$1/assets/stylesheets"; echo "/* synthetic update */" > "/home/redmine/data/plugins/$1/assets/stylesheets/plan00011_$1.css"' _ "${plugin}"
  done
  installer
  after=$("${compose[@]}" exec -T redmine cat /home/redmine/data/tmp/plugins.sha1)
  test "${before}" != "${after}"
  for plugin in redmine_checklists redmine_logs redmine_theme_changer view_customize; do
    "${compose[@]}" exec -T redmine grep -F "plan00011_${plugin}.css" /home/redmine/data/tmp/assets/.manifest.json >/dev/null
    "${compose[@]}" exec -T redmine rm "/home/redmine/data/plugins/${plugin}/assets/stylesheets/plan00011_${plugin}.css"
  done
  installer
  fixture verify
  for plugin in redmine_checklists redmine_logs redmine_theme_changer view_customize; do
    "${compose[@]}" exec -T redmine mv "/home/redmine/data/plugins/${plugin}" "/home/redmine/data/disabled-${plugin}"
    installer
    fixture verify "${plugin}"
    snapshot > "${EVIDENCE}/removed-${plugin}.data"
    cmp "${EVIDENCE}/before.data" "${EVIDENCE}/removed-${plugin}.data"
    "${compose[@]}" exec -T redmine mv "/home/redmine/data/disabled-${plugin}" "/home/redmine/data/plugins/${plugin}"
    installer
    fixture verify
  done
  echo "PASS: ${REDMINE_FLAVOR} plugin content update, each removal/reinstall and retained database state"
}
clock() { python3 -c 'import time; print(time.monotonic())'; }
performance() {
  local label=$1 iteration start finish output http_output issue_id
  issue_id=$("${compose[@]}" exec -T -e PGPASSWORD="${DB_PASS}" postgresql \
    psql -X -h 127.0.0.1 -U "${DB_USER}" -d "${DB_NAME}" -Atc "SELECT id FROM issues WHERE subject = 'PG18 日本語更新済み'")
  for iteration in 1 2 3; do
    "${compose[@]}" stop redmine >/dev/null
    start=$(clock)
    "${compose[@]}" up -d --force-recreate --no-build --pull never redmine >/dev/null
    ready
    finish=$(clock)
    http_output=$("${compose[@]}" exec -T -e ISSUE_ID="${issue_id}" smtp ruby /test/http-benchmark.rb)
    output=$(runner ruby-benchmark.rb)
    python3 - "${start}" "${finish}" "${EVIDENCE}/${label}-${iteration}.json" "${output}" "${http_output}" <<'PY'
import json,sys
line=next(x for x in sys.argv[4].splitlines() if x.startswith('BENCHMARK_JSON='))
data=json.loads(line.split('=',1)[1]);data['startup_seconds']=float(sys.argv[2])-float(sys.argv[1])
http_line=next(x for x in sys.argv[5].splitlines() if x.startswith('HTTP_BENCHMARK_JSON='))
data.update(json.loads(http_line.split('=',1)[1]))
with open(sys.argv[3],'w') as f:json.dump(data,f,indent=2)
print(json.dumps(data))
PY
  done
}
check_cache() {
  "${compose[@]}" exec -T -e EXPECTED_RUBY="$1" redmine sudo -HEu redmine bundle exec rails runner - < "${ROOT_DIR}/test/ruby-cache.rb"
}
switch_image() {
  # shellcheck disable=SC2016
  "${compose[@]}" exec -T redmine bash -c 'touch "$REDMINE_DATA_DIR/tmp/bundle/.old-ruby"'
  export IMAGE=$1
  "${compose[@]}" up -d --force-recreate --no-build --pull never redmine >/dev/null
  ready
  check_cache "$2"
  fixture verify
  snapshot > "${EVIDENCE}/$2.data"
  cmp "${EVIDENCE}/before.data" "${EVIDENCE}/$2.data"
}
# shellcheck disable=SC2016
tar --exclude-vcs \
  --transform 's,^redmine-checklists-light/redmine_checklists-4.1.1,redmine_checklists,' \
  --transform 's,^redmine-view-customize,view_customize,' \
  -C "${PLUGIN_ROOT}" -cf - redmine-checklists-light/redmine_checklists-4.1.1 \
    redmine_logs redmine_theme_changer redmine-view-customize \
  | "${compose[@]}" run --rm --no-deps -T --entrypoint bash redmine -c \
    'mkdir -p "$REDMINE_DATA_DIR/plugins"; tar -xf - -C "$REDMINE_DATA_DIR/plugins"'
"${compose[@]}" up -d --no-build --pull never --wait --wait-timeout 360 postgresql smtp redmine
fixture seed
runner ruby-notifications.rb
snapshot > "${EVIDENCE}/before.data"
check_cache 3.4.9
if [[ ${RUN_LIFECYCLE:-1} == 1 ]]; then plugin_lifecycle; fi
performance ruby34
switch_image "${CANDIDATE_IMAGE}" 4.0.9
runner ruby-notifications.rb
if [[ ${RUN_LIFECYCLE:-1} == 1 ]]; then plugin_lifecycle; fi
performance ruby40
switch_image "${BASE_IMAGE}" 3.4.9
switch_image "${CANDIDATE_IMAGE}" 4.0.9
python3 - "${EVIDENCE}" <<'PY'
import json,sys,statistics
from pathlib import Path
p=Path(sys.argv[1]);groups={}
for name in ('ruby34','ruby40'):
 rows=[json.loads((p/f'{name}-{i}.json').read_text()) for i in (1,2,3)]
 groups[name]={key:statistics.median(row[key] for row in rows) for key in rows[0] if isinstance(rows[0][key],(int,float))}
ratios={key:groups['ruby40'][key]/groups['ruby34'][key] for key in groups['ruby34']}
result={'medians':groups,'ratios':ratios,'passed':all(value<=1.2 for value in ratios.values())}
(p/'comparison.json').write_text(json.dumps(result,indent=2)+'\n');print(json.dumps(result))
assert result['passed'], 'performance threshold exceeded; retain evidence and investigate before adoption'
PY
echo "PASS: ${REDMINE_FLAVOR}, Ruby 3.4 -> 4.0 -> 3.4 -> 4.0, lifecycle=${RUN_LIFECYCLE:-1}, SMTP, cache, data and performance"
