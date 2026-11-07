#!/bin/bash
set -euo pipefail

ROOT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
WORKFLOW=${ROOT_DIR}/.github/workflows/build.yml

grep -Fq 'IMAGE_REPO: yassan/redmine' "${WORKFLOW}"
grep -Fq 'flavor: redmine' "${WORKFLOW}"
grep -Fq 'version: 7.0.3' "${WORKFLOW}"
grep -Fq 'flavor: redmica' "${WORKFLOW}"
grep -Fq 'version: 4.1.8' "${WORKFLOW}"
grep -Fq 'push: false' "${WORKFLOW}"
grep -Fq "github.event_name == 'push' && startsWith(github.ref, 'refs/tags/v')" "${WORKFLOW}"
grep -Fq 'needs: static-tests' "${WORKFLOW}"
grep -Fq 'make ci-smoke' "${WORKFLOW}"
grep -Fq 'CI_RUBY_VERSION:' "${WORKFLOW}"
grep -Fq 'steps.build.outputs.digest' "${WORKFLOW}"

if grep -Fq 'sameersbn/redmine' "${WORKFLOW}"; then
  echo 'upstream registry remains in fork workflow' >&2
  exit 1
fi

echo 'CI workflow contract tests passed'
