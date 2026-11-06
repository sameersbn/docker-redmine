#!/bin/bash
set -euo pipefail

ROOT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)

redmine_build=$(make -s -C "${ROOT_DIR}" -n build FLAVOR=redmine)
redmica_build=$(make -s -C "${ROOT_DIR}" -n build FLAVOR=redmica)

grep -Fq -- '--build-arg REDMINE_VERSION=6.1.6' <<< "${redmine_build}"
grep -Fq -- '--tag=yassan/redmine:redmine-6.1.6' <<< "${redmine_build}"
grep -Fq -- '--build-arg REDMINE_VERSION=4.1.8' <<< "${redmica_build}"
grep -Fq -- '--tag=yassan/redmine:redmica-4.1.8' <<< "${redmica_build}"

for output in "${redmine_build}" "${redmica_build}"; do
  grep -Fq -- 'ruby:3.4.9-slim-bookworm@sha256:2d9297477b67f010204dbd70998e682798d6e3863c562e22aab28f4bf58f23ae' <<< "${output}"
  grep -Fq -- '--build-arg IMAGE_REVISION=3' <<< "${output}"
done

grep -Fq '4.1.*) echo "7.0.3"' "${ROOT_DIR}/assets/runtime/functions"
if grep -Eq 'build\.nokogiri|freetds-dev|libxslt1-dev|libxml2-dev' \
    "${ROOT_DIR}/assets/build/install.sh" "${ROOT_DIR}/Dockerfile"; then
  echo 'removed native build dependency or Nokogiri system-library setting returned' >&2
  exit 1
fi

echo 'release metadata tests passed'
