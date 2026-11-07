# Local verification

Run from this repository:

```sh
./scripts/verify.sh > /tmp/docker-redmine-verify.json
```

From the workspace root, use `./docker-redmine/scripts/verify.sh`. The script
resolves its repository independently of the working directory.

Requires Bash, `date`, `dirname`, `env`, GNU Make, `grep`, `head`, and `cut`.
No Docker daemon, network access, credentials, Python, or jq is required.
Tests run with a clean environment (only PATH and LC_ALL are passed), so local
Make flags and version overrides do not affect the repository defaults tested.

stdout contains one `verify-result.v1` JSON document; progress and test output
go to stderr. Exit codes are `0` for all passed, `1` for failed or skipped,
and `2` for an internal script error. Missing suite tools produce `skipped`
with an installation hint. A skipped suite is not verified.

## Initial coverage

These routine checks use the existing GitHub Actions static-test commands:

| Suite | Coverage |
| --- | --- |
| shell-syntax | Check each entrypoint, build/runtime shell file, `test/*.sh`, and `scripts/verify.sh` separately with `bash -n` |
| release-metadata | Existing `test/release-metadata.sh`; Make dry runs and static release assertions |
| assets-configuration | Existing `test/assets-configuration.sh`; static asset configuration assertions |
| ci-workflow | Existing `test/ci-workflow.sh`; read-only workflow assertions |

This bootstrap deliberately includes only syntax and read-only static checks.
`test/cache-identity.sh` and `test/runtime-functions.sh` execute runtime functions
against temporary fixtures and remain separate task-specific regression checks.
No CI configuration is changed by this entrypoint.

Docker image builds, `make ci-smoke`, `make test-release`, deployment, and
publication are outside this entrypoint. No opt-in operations are configured;
these excluded checks do not appear as skipped suites in the routine result.

Passing this script does not establish application, Ruby, database, or plugin
compatibility. The workspace's four operational plugins (Checklists, Logs,
Theme Changer, and View Customize) still need their planned migration, restart,
update/removal, Propshaft, dump/restore, and representative feature tests per
flavor/Ruby. Checklists' documented deployed version 4.0.2 versus local source
description 4.1.1 must be resolved before that compatibility testing. See
`../../redmine-osaka-plugin/AGENTS.md` and the workspace exec-plans.
