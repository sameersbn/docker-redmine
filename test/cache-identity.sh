#!/bin/bash
set -eo pipefail

REPO=$(cd "$(dirname "$0")/.." && pwd)
TEST_ROOT=$(mktemp -d)
trap 'rm -rf "${TEST_ROOT}"' EXIT

export REDMINE_USER
REDMINE_USER=$(id -un)
export REDMINE_HOME="${TEST_ROOT}/home"
export REDMINE_INSTALL_DIR="${REDMINE_HOME}/redmine"
export REDMINE_DATA_DIR="${REDMINE_HOME}/data"
export REDMINE_LOG_DIR="${TEST_ROOT}/log"
export REDMINE_ASSETS_DIR="${TEST_ROOT}/assets"
export REDMINE_RUNTIME_ASSETS_DIR="${REPO}/assets/runtime"
export REDMINE_IMAGE_VERSION_FILE="${TEST_ROOT}/VERSION"
export REDMINE_BUILD_IDENTITY_FILE="${REDMINE_ASSETS_DIR}/BUILD_IDENTITY"
export REDMINE_FLAVOR=redmine
export REDMINE_VERSION=6.1.4
export REDMINE_RELATIVE_URL_ROOT=/
export DB_TYPE=

mkdir -p "${REDMINE_INSTALL_DIR}" "${REDMINE_DATA_DIR}/tmp" "${REDMINE_ASSETS_DIR}"
printf '%s\n' '6.1.4' > "${REDMINE_IMAGE_VERSION_FILE}"

# shellcheck source=assets/runtime/functions
source "${REDMINE_RUNTIME_ASSETS_DIR}/functions"

write_identity() {
  local revision=$1
  cat > "${REDMINE_BUILD_IDENTITY_FILE}" <<EOF
schema=1
flavor=redmine
application_version=6.1.4
image_revision=${revision}
ruby_engine=ruby
ruby_version=3.4.0
ruby_platform=x86_64-linux
gemfile_lock_sha256=lock-${revision}
EOF
}

prepare_image_bundle() {
  local marker=$1
  rm -rf "${REDMINE_INSTALL_DIR}/vendor" "${REDMINE_INSTALL_DIR}/Gemfile.lock" \
    "${REDMINE_INSTALL_DIR}/public/assets"
  mkdir -p "${REDMINE_INSTALL_DIR}/vendor/bundle" "${REDMINE_INSTALL_DIR}/public/assets"
  printf '%s\n' "${marker}" > "${REDMINE_INSTALL_DIR}/vendor/bundle/marker"
  printf '%s\n' "lock-${marker}" > "${REDMINE_INSTALL_DIR}/Gemfile.lock"
  printf '%s\n' "${marker}" > "${REDMINE_INSTALL_DIR}/public/assets/marker"
}

assert_file_value() {
  local expected=$1 file=$2
  local actual
  actual=$(cat "${file}")
  [[ "${actual}" == "${expected}" ]] || {
    echo "Expected ${file} to contain '${expected}', got '${actual}'" >&2
    exit 1
  }
}

# Legacy volumes have version metadata but no build identity. They must keep
# migration state while replacing gems and invalidating the plugin success hash.
printf '%s\n' '6.1.4' > "${REDMINE_DATA_DIR}/tmp/VERSION"
printf '%s\n' 'legacy-plugin-hash' > "${REDMINE_DATA_DIR}/tmp/plugins.sha1"
mkdir -p "${REDMINE_DATA_DIR}/tmp/bundle"
mkdir -p "${REDMINE_DATA_DIR}/tmp/plugin_assets"
printf '%s\n' 'legacy' > "${REDMINE_DATA_DIR}/tmp/bundle/marker"
printf '%s\n' 'obsolete' > "${REDMINE_DATA_DIR}/tmp/plugin_assets/marker"
printf '%s\n' 'legacy-lock' > "${REDMINE_DATA_DIR}/tmp/Gemfile.lock"
write_identity 1
prepare_image_bundle image-1
version_check
assert_file_value image-1 "${REDMINE_DATA_DIR}/tmp/bundle/marker"
assert_file_value image-1 "${REDMINE_DATA_DIR}/tmp/assets/marker"
assert_file_value 6.1.4 "${REDMINE_DATA_DIR}/tmp/VERSION"
[[ ! -e "${REDMINE_DATA_DIR}/tmp/plugins.sha1" ]]
[[ ! -e "${REDMINE_DATA_DIR}/tmp/plugin_assets" ]]
cmp "${REDMINE_BUILD_IDENTITY_FILE}" "${REDMINE_DATA_DIR}/tmp/BUILD_IDENTITY"

# Recreating the same image reuses the persisted bundle.
prepare_image_bundle should-not-replace
version_check
assert_file_value image-1 "${REDMINE_DATA_DIR}/tmp/bundle/marker"
assert_file_value image-1 "${REDMINE_DATA_DIR}/tmp/assets/marker"

# A changed identity replaces the bundle and requires plugin checks again.
REDMINE_RELATIVE_URL_ROOT=/redmine
prepare_image_bundle relative-url
version_check
assert_file_value image-1 "${REDMINE_DATA_DIR}/tmp/bundle/marker"
assert_file_value relative-url "${REDMINE_DATA_DIR}/tmp/assets/marker"
grep -Fq 'relative_url_root=/redmine' "${REDMINE_DATA_DIR}/tmp/ASSET_IDENTITY"

# A changed image identity replaces both bundles and assets.
printf '%s\n' 'old-plugin-hash' > "${REDMINE_DATA_DIR}/tmp/plugins.sha1"
write_identity 2
prepare_image_bundle image-2
version_check
assert_file_value image-2 "${REDMINE_DATA_DIR}/tmp/bundle/marker"
assert_file_value image-2 "${REDMINE_DATA_DIR}/tmp/assets/marker"
[[ ! -e "${REDMINE_DATA_DIR}/tmp/plugins.sha1" ]]
cmp "${REDMINE_BUILD_IDENTITY_FILE}" "${REDMINE_DATA_DIR}/tmp/BUILD_IDENTITY"

# A failed refresh must not publish the new identity. A later retry can recover.
write_identity 3
rm -rf "${REDMINE_INSTALL_DIR}/vendor" "${REDMINE_INSTALL_DIR}/Gemfile.lock"
mkdir -p "${REDMINE_INSTALL_DIR}/vendor/bundle"
printf '%s\n' 'partial' > "${REDMINE_INSTALL_DIR}/vendor/bundle/marker"
if (version_check >/dev/null 2>&1); then
  echo 'Expected refresh without Gemfile.lock to fail' >&2
  exit 1
fi
[[ ! -e "${REDMINE_DATA_DIR}/tmp/BUILD_IDENTITY" ]]
prepare_image_bundle image-3
version_check
assert_file_value image-3 "${REDMINE_DATA_DIR}/tmp/bundle/marker"
cmp "${REDMINE_BUILD_IDENTITY_FILE}" "${REDMINE_DATA_DIR}/tmp/BUILD_IDENTITY"

echo 'PASS: build identity cache refresh, reuse, legacy migration, and retry'
