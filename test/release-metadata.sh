#!/bin/bash
set -euo pipefail

ROOT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)

redmine_build=$(make -s -C "${ROOT_DIR}" -n build FLAVOR=redmine)
redmica_build=$(make -s -C "${ROOT_DIR}" -n build FLAVOR=redmica)

grep -Fq -- '--build-arg REDMINE_VERSION=7.0.3' <<< "${redmine_build}"
grep -Fq -- '--tag=yassan/redmine:redmine-7.0.3' <<< "${redmine_build}"
grep -Fq -- '--build-arg REDMINE_VERSION=4.1.8' <<< "${redmica_build}"
grep -Fq -- '--tag=yassan/redmine:redmica-4.1.8' <<< "${redmica_build}"

expected_ruby_image='ruby:4.0.9-slim-bookworm@sha256:7b4fd26ff09739374536c8061253a9bd4a8e0055dc71f91c68f61548af223087'
for output in "${redmine_build}" "${redmica_build}"; do
  grep -Fq -- "${expected_ruby_image}" <<< "${output}"
  grep -Fq -- '--build-arg IMAGE_REVISION=4' <<< "${output}"
done
for file in Dockerfile .github/workflows/build.yml; do
  grep -Fq "${expected_ruby_image}" "${ROOT_DIR}/${file}"
done
grep -Fq 'CI_RUBY_VERSION ?= 4.0.9' "${ROOT_DIR}/Makefile"
grep -Fq "CI_RUBY_VERSION: '4.0.9'" "${ROOT_DIR}/.github/workflows/build.yml"

grep -Fq '4.1.*) echo "7.0.3"' "${ROOT_DIR}/assets/runtime/functions"
if grep -Eq 'build\.nokogiri|freetds-dev|libxslt1-dev|libxml2-dev' \
    "${ROOT_DIR}/assets/build/install.sh" "${ROOT_DIR}/Dockerfile"; then
  echo 'removed native build dependency or Nokogiri system-library setting returned' >&2
  exit 1
fi

echo 'release metadata tests passed'
