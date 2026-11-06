#!/bin/bash
set -euo pipefail

ROOT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)

for template in \
  "${ROOT_DIR}/assets/runtime/config/nginx/redmine" \
  "${ROOT_DIR}/assets/runtime/config/nginx/redmine-ssl"; do
  grep -Fq 'Cache-Control "public, max-age=31536000, immutable"' "${template}"
  grep -Fq 'X-Content-Type-Options nosniff' "${template}"
  grep -Fq 'location ~* ^{{REDMINE_RELATIVE_URL_ROOT}}/?(?<file>assets/' "${template}"
  if grep -Fq 'plugin_assets' "${template}"; then
    echo "obsolete plugin_assets route remains in ${template}" >&2
    exit 1
  fi
done

start_line=$(grep -n 'install_themes' "${ROOT_DIR}/entrypoint.sh" | head -1 | cut -d: -f1)
plugin_line=$(grep -n 'install_plugins' "${ROOT_DIR}/entrypoint.sh" | head -1 | cut -d: -f1)
test "${start_line}" -lt "${plugin_line}"

grep -Fq 'export RAILS_RELATIVE_URL_ROOT=' "${ROOT_DIR}/assets/runtime/env-defaults"
grep -Fq 'tmp/assets' "${ROOT_DIR}/assets/runtime/functions"
if grep -Fq 'tmp/plugin_assets' "${ROOT_DIR}/assets/build/install.sh"; then
  echo 'obsolete build-time plugin_assets link remains' >&2
  exit 1
fi

echo 'asset configuration tests passed'
