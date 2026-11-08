# Ruby 4.0 on Redmine 7.0 / RedMica 4.1 (2026-11-08)

This evaluation holds Redmine 7.0.3, RedMica 4.1.8, PostgreSQL 18.4 and
Bookworm fixed while comparing Ruby 3.4.9 with 4.0.9. It follows the
[application migration rehearsal](REDMINE70.md). The
[earlier evaluation](RUBY40.md) used Redmine 6.1.6 and is historical evidence.

## Inputs and isolation

| Input | Fixed identity |
|---|---|
| Ruby baseline | `ruby:3.4.9-slim-bookworm@sha256:2d9297477b67f010204dbd70998e682798d6e3863c562e22aab28f4bf58f23ae` |
| Ruby candidate | `ruby:4.0.9-slim-bookworm@sha256:7b4fd26ff09739374536c8061253a9bd4a8e0055dc71f91c68f61548af223087` |
| Redmine baseline image | `docker-redmine-test:plan00010-redmine`, `sha256:2722593e40bc8decf03600a131fdab96d2f32b6a876bc2b72a81d67c161c312a` |
| RedMica baseline image | `docker-redmine-test:plan00010-redmica`, `sha256:f85e4da655cd34271ca4d5a8434f06bd72ca46c6fbfd9406ffa0b26a3e296497` |
| Redmine candidate image | `docker-redmine-test:plan00011-redmine`, `sha256:20ba8e790d3b633f1824eef76b6353f53f3ac7b71a0232a4f3d741bb84fe1700` |
| RedMica candidate image | `docker-redmine-test:plan00011-redmica`, `sha256:8d36c34f24a35175b542e49998c3291b05cd52ca2a745f885619c61036e584f1` |

The approved plugin inputs are Checklists Light 4.1.1, Logs 0.4.0, Theme
Changer 0.7.1 and View Customize 3.6.0, with the commit/hash identities in
[REDMINE70.md](REDMINE70.md). Sources are copied into disposable volumes and
are never changed in their original checkouts or published in image layers.

The application has 2 CPU cores of quota, a 2 GiB memory limit and two Puma
workers; PostgreSQL has 1 CPU core of quota and 1 GiB memory. The host reports
no swap-limit capability, so only the memory limit is applied. Each flavor's
comparison runs alone, sequentially, against its own database and SMTP sink.
No host ports or production data are used. All executions use Linux amd64.

The native extension load checks require pg, mysql2, sqlite3, Nokogiri and
Puma in temporary containers with all three database adapters configured.
Application dependency versions match between the Rubies for each flavor.
Bundler is 2.6.9 on the baseline and 4.0.20 on the candidate; the activated
spec lists also differ in the presence of pathname. These runtime differences
are recorded rather than disguised as application dependency upgrades.
The measured native packages match: libpq5 `18.6-1.pgdg12+2`, libmariadb3
`1:10.11.19-0+deb12u1`, libssl3 `3.0.22-1~deb12u2` and libyaml `0.2.5-1`.
The Ruby-provided Psych version changes from 5.2.2 to 5.3.1. Raw OpenSSL,
Zlib and package version output is retained in the library evidence files.

## Reproduction and mandatory checks

Build each candidate with the pinned Ruby build argument, keeping the
application flavor/version explicit, then run the comparison from this repo:

```sh
export PLUGIN_ROOT=/absolute/path/to/redmine-osaka-plugin
./test/ruby-comparison.sh docker-redmine-test:plan00010-redmine \
  docker-redmine-test:plan00011-redmine redmine 7.0.3 /tmp/plan00011-redmine
./test/ruby-comparison.sh docker-redmine-test:plan00010-redmica \
  docker-redmine-test:plan00011-redmica redmica 4.1.8 /tmp/plan00011-redmica
```

Run those commands sequentially so their performance measurements do not
compete. `RUN_LIFECYCLE=0` can reuse an already successful lifecycle run while
repeating the performance and Ruby-switch checks. The harness provides:

- Four-plugin migrations and authenticated Japanese issue/wiki, permissions,
  journal, attachments, checklist, theme, customization and Logs features.
- Synthetic CSS changes to all four plugin copies, plugin-hash changes and
  manifest regeneration. Each plugin is then removed and reinstalled
  individually, checking the remaining features and retained database state.
  This is a content-update test, not certification of a different plugin release.
- The actual Japanese issue and two-file notification mailers, delivered to
  the local SMTP sink. Decoded subjects/body and envelope/header recipients
  are checked. Self-notification is explicitly enabled for the fixture author.
- The same DB/data volume through Ruby 3.4.9 → 4.0.9 → 3.4.9 → 4.0.9.
  Native-gem ABI paths, bundle/asset build identities, stale-bundle marker
  removal and authenticated features are checked at every switch. Migration
  IDs, issue/wiki, membership, attachment digests, checklists and plugin
  settings must remain unchanged.

New-instance restart and same-version dump/restore are additionally checked
with `PLUGIN_ROOT=... ./test/postgresql-integration.sh IMAGE FLAVOR VERSION`.
CI uses `./test/ci-smoke.sh IMAGE FLAVOR VERSION EXPECTED_RUBY`; its Ruby
assertion checks the exact runtime version rather than omitting the assertion.

## Performance method

Each Ruby has three process-cold container recreations after its data and
bundle have been initialized. Persisted data/caches are retained, as on a
normal restart; this is not a measurement of an empty-volume installation.
Startup runs from the recreate command to the first successful `/up` request.
Each repetition warms up ten requests, then measures 100 authenticated GETs
for each issue, login and wiki route, reporting p95 in milliseconds. HTTP uses
the same baseline Ruby 3.4.9 client in a separate container for both server
Rubies, outside the application's CPU quota.

The direct wiki test disables formatted-text caching. It warms up five renders
then measures 50 renders of the same 100-paragraph Japanese CommonMark/Textile
input for each format, reporting median render time. Puma memory is the sum
of master/worker VmRSS from procfs after the workload, not total host memory.
The comparison uses the median of three repetitions for each metric.

The acceptance threshold was fixed before measurement: every candidate metric
must be at most 120% of the matching baseline. Raw JSON repetitions and a
machine-checked summary are retained; startup, RSS or wiki regressions cannot
be hidden by improvements to other metrics.

The first Redmine run also passed all thresholds, but its HTTP client ran
inside each application's Ruby runtime. The performance portion was repeated
with the fixed external client to remove client-version/CPU-contention effects;
the successful plugin lifecycle evidence was reused. The initial measurements
remain in `/tmp/plan00011-redmine-initial` for comparison.

## Outcome

Adopt the pinned Ruby 4.0.9 image as the shared default. Both flavors pass
the required functional/lifecycle, native-gem, SMTP, Ruby-switch/recovery,
new-instance restart/dump/restore and exact-version CI smoke checks.
Ruby 3.4 baseline dump/restore evidence is retained in the application
migration record, using the same baseline image IDs above.

The following values are candidate/baseline ratios of the three-repetition
medians; lower is faster or uses less RSS. Every metric satisfies the 120%
threshold. Raw samples and machine-checked summaries are committed in
[ruby40-2026-11-08.json](results/ruby40-2026-11-08.json).

| Flavor | Startup | Puma RSS | Issue p95 | Login p95 | Wiki p95 | CommonMark | Textile |
|---|---|---|---|---|---|---|---|
| redmine | 97.2% | 95.5% | 82.9% | 89.4% | 81.8% | 81.5% | 86.5% |
| redmica | 102.6% | 96.8% | 94.5% | 106.6% | 81.7% | 89.1% | 76.7% |

The existing build identity includes the full Ruby version, so the tested
version switch already invalidates persisted gems and assets. The stale
bundle marker disappears and native gem paths use the correct ABI directory
on each switch. No runtime-library change requiring another independent
invalidation was introduced; `IMAGE_REVISION=4` is retained.

The standard verification entrypoint emits valid `verify-result.v1`, exit 0,
all four suites passed. Cache/runtime/backup failure checks, new shell-script
ShellCheck and workflow actionlint also pass. Ruby 4 emits upstream Gemfile
Windows-platform deprecation notices; these do not prevent the tested paths.

The successful Ruby rollback keeps each application version fixed. An
application downgrade requires the pre-upgrade recovery procedure in the
application migration record. Other architectures and production deployment
remain outside this local verification.

Temporary evidence includes `/tmp/plan00011-build-{redmine,redmica}.log`,
`/tmp/plan00011-image-ids.log`, `/tmp/plan00011-native-*.log`, the comparison
logs and per-flavor evidence directories. The harness captures SMTP messages
containing only dummy addresses/data, and removes its own containers/networks/
volumes on exit. Local application images and evidence files are retained.

At this evaluation checkpoint, workspace plan 00009 was still unfinished.
Its approved sources and the plan 00010 fixture were reused because the user
requested plan 00011 first. The subsequent
[plugin assessment](PLUGINS.md) completes the remaining inventory and actual
older-plugin upgrade checks using this lifecycle evidence.
Production deployment, other CPU architectures and arbitrary plugin releases
are outside this local comparison.
