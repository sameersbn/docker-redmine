#!/usr/bin/env bash
set -uo pipefail

# Lightweight local checks selected from .github/workflows/build.yml.
# See scripts/README.md for prerequisites and coverage limits.
# stdout must contain only verify-result.v1 JSON. Human diagnostics go to stderr.

ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)" || exit 2
cd -- "$ROOT_DIR" || exit 2
command -v date >/dev/null 2>&1 || { printf 'date is required\n' >&2; exit 2; }
started_epoch="$(date -u +%s)" || exit 2
started_at="$(date -u +"%Y-%m-%dT%H:%M:%SZ")" || exit 2

SUITE_JSON=()
HAD_FAILED=0
HAD_SKIPPED=0

log() {
  printf '%s\n' "$*" >&2
}

timestamp_utc() {
  date -u +"%Y-%m-%dT%H:%M:%SZ"
}

json_escape() {
  local s="${1-}"
  s=${s//\\/\\\\}
  s=${s//\"/\\\"}
  s=${s//$'\n'/\\n}
  s=${s//$'\r'/\\r}
  s=${s//$'\t'/\\t}
  printf '%s' "$s"
}

json_value() {
  if [[ $# -eq 0 || "${1-__NULL__}" == "__NULL__" ]]; then
    printf 'null'
  else
    printf '"%s"' "$(json_escape "$1")"
  fi
}

add_suite() {
  local name="$1"
  local status="$2"
  local step="$3"
  local failed_test="${4-__NULL__}"
  local reason="${5-__NULL__}"
  local retryable="$6"
  local human_required="$7"
  local cleanup_required="$8"
  local log_hint="${9-__NULL__}"

  case "$status" in
    passed) ;;
    failed) HAD_FAILED=1 ;;
    skipped) HAD_SKIPPED=1 ;;
    *)
      log "internal error: invalid suite status: $status"
      emit_result "failed"
      exit 2
      ;;
  esac

  SUITE_JSON+=("$(printf '{"name":%s,"status":%s,"step":%s,"failed_test":%s,"reason":%s,"retryable":%s,"human_required":%s,"cleanup_required":%s,"log_hint":%s}' \
    "$(json_value "$name")" \
    "$(json_value "$status")" \
    "$(json_value "$step")" \
    "$(json_value "$failed_test")" \
    "$(json_value "$reason")" \
    "$retryable" \
    "$human_required" \
    "$cleanup_required" \
    "$(json_value "$log_hint")")")
}

join_suites() {
  local first=1
  local suite
  for suite in "${SUITE_JSON[@]}"; do
    if [[ "$first" -eq 1 ]]; then
      first=0
    else
      printf ','
    fi
    printf '%s' "$suite"
  done
}

top_status() {
  if [[ "$HAD_FAILED" -eq 1 ]]; then
    printf 'failed'
  elif [[ "$HAD_SKIPPED" -eq 1 ]]; then
    printf 'skipped'
  else
    printf 'passed'
  fi
}

emit_result() {
  local status="${1:-$(top_status)}"
  local finished_epoch finished_at duration
  finished_epoch="$(date -u +%s)" || exit 2
  finished_at="$(timestamp_utc)" || exit 2
  duration=$((finished_epoch - started_epoch))
  (( duration >= 0 )) || duration=0

  printf '{'
  printf '"schema_version":"verify-result.v1",'
  printf '"status":%s,' "$(json_value "$status")"
  printf '"started_at":%s,' "$(json_value "$started_at")"
  printf '"finished_at":%s,' "$(json_value "$finished_at")"
  printf '"duration_seconds":%s,' "$duration"
  printf '"suites":['
  join_suites
  printf ']}'
  printf '\n'
}

run_command_suite() {
  local name="$1"
  local step="$2"
  shift 2

  log "running $name"
  if "$@" >&2; then
    add_suite "$name" "passed" "$step" "__NULL__" "__NULL__" false false false "$name completed successfully"
  else
    add_suite "$name" "failed" "$step" "$step" "command_failed" true false false "see stderr for $name output"
  fi
}

command_exists() {
  command -v "$1" >/dev/null 2>&1
}

# bash -n accepts one script; check each file separately, not as arguments
# to the first file. This includes the verification entrypoint itself.
shell_syntax() {
  local file result=0
  for file in entrypoint.sh assets/build/install.sh assets/runtime/env-defaults \
    assets/runtime/functions test/*.sh scripts/verify.sh; do
    env -i PATH="$PATH" LC_ALL=C bash -n "$file" >&2 || result=1
  done
  return "$result"
}

run_local_suite() {
  local name="$1" prerequisites="$2" dependency
  shift 2
  for dependency in $prerequisites; do
    if ! command_exists "$dependency"; then
      add_suite "$name" skipped "$name" __NULL__ "missing_tool:$dependency" \
        true true false "install $dependency and rerun scripts/verify.sh"
      return
    fi
  done
  run_command_suite "$name" "$name" "$@"
}

run_routine_checks() {
  run_local_suite shell-syntax 'env bash' shell_syntax
  # Clear inherited Make flags, flavor/version overrides, BASH_ENV and exported
  # functions. These checks read repository files and make's dry-run output.
  run_local_suite release-metadata 'env bash dirname make grep' \
    env -i PATH="$PATH" LC_ALL=C bash test/release-metadata.sh
  run_local_suite assets-configuration 'env bash dirname grep head cut' \
    env -i PATH="$PATH" LC_ALL=C bash test/assets-configuration.sh
  run_local_suite ci-workflow 'env bash dirname grep' \
    env -i PATH="$PATH" LC_ALL=C bash test/ci-workflow.sh
}

main() {
  log "starting routine verification"
  run_routine_checks

  local status
  status="$(top_status)"
  emit_result "$status"

  case "$status" in
    passed) exit 0 ;;
    failed|skipped) exit 1 ;;
    *) exit 2 ;;
  esac
}

main "$@"
