# Ruby 4.0 evaluation (2026-11-08)

This historical decision used Redmine 6.1.6. See the
[Redmine 7.0 / RedMica 4.1 evaluation](RUBY40-REDMINE70.md) for the later
shared Ruby 4 adoption.

Decision: retain the shared Ruby 3.4.9 default. Redmine 6.1.6 declares
`ruby '>= 3.2.0', '< 3.5.0'`; overriding its Gemfile would change the supported
application rather than validate this image. RedMica 4.1.8 instead permits
Ruby below 4.1. A successful RedMica experiment alone cannot qualify both flavors
for a shared Ruby 4.0 default.

Sources checked at evaluation time:

- [Redmine 6.1.6 Gemfile](https://github.com/redmine/redmine/blob/6.1.6/Gemfile)
- [RedMica 4.1.8 Gemfile](https://github.com/redmica/redmica/blob/v4.1.8/Gemfile)
- [Ruby 4.0.9 release](https://www.ruby-lang.org/en/news/2026/10/23/ruby-4-0-9-released/)
- [Official Ruby image definitions](https://github.com/docker-library/ruby)

The comparison keeps Bookworm, PostgreSQL 18.4 and application versions fixed.
The product checkout starts at `52eb345`; the read-only upstream checkout is
`76a60eb` and already uses `ruby:4.0-slim-bookworm`. Its base-image change is
deferred because the fork also supports Redmine 6.1.6.

| Input | Version / identity |
|---|---|
| Baseline base | `ruby:3.4.9-slim-bookworm@sha256:2d9297477b67f010204dbd70998e682798d6e3863c562e22aab28f4bf58f23ae` |
| Candidate base | `ruby:4.0.9-slim-bookworm@sha256:7b4fd26ff09739374536c8061253a9bd4a8e0055dc71f91c68f61548af223087` |
| Candidate linux/amd64 manifest | `sha256:137ba78df0816cde1a7a0e595cdb9bc91d3bfdd9259917c5edafdcc833c52f5f` |
| Baseline Redmine image | `docker-redmine-test:plan00007-redmine`, `sha256:fed14563575fa82ea8dcee10d7bf7097fa75e4ee6571341c1e44d7bb3a592f02` |
| Baseline RedMica image | `docker-redmine-test:plan00007-redmica`, `sha256:642d4ecd57fd8aa9920cd22aacd5fee32009a6c3e4f87cf24a85b4d78a07f8c7` |
| PostgreSQL | `postgres:18.4-bookworm@sha256:501c9112cb737119b90618d7c09ad4eaab243e4b370050eb280061284cd2ed63` |
| Checklists Light | 4.1.1, directory `redmine-checklists-light/redmine_checklists-4.1.1` |
| Logs | 0.4.0, `b94296d24c54d118feec5aaa2e239fd7048ebd6b` |
| Theme Changer | 0.7.1, `70c27b22ce2e894623a1ad60fdb7adf38c46099d` |
| View Customize | 3.6.0, `cdec221825f0a29c3babe2aa501e062fecbdc97a` |

The user approved testing the local Checklists 4.1.1 and View Customize 3.6.0
sources. Those differ from the older operational versions in the workspace
plugin guide. Plugin source files were not modified or published. Checklists
source identity is SHA256
`755ac168e843e2b5a9d386bad906b124285ef1d2aaed58916a0f3e7fc708c6f3`:
sort all regular file paths relative to its directory with Python `sorted`,
concatenate `SHA256(file) + '  ' + relative_path + '\n'`, then hash that UTF-8 text.

## Reproduction

From this repository, build each candidate independently:

```sh
docker build --progress plain \
  --build-arg RUBY_IMAGE=ruby:4.0.9-slim-bookworm@sha256:7b4fd26ff09739374536c8061253a9bd4a8e0055dc71f91c68f61548af223087 \
  --build-arg REDMINE_FLAVOR=redmine --build-arg REDMINE_VERSION=6.1.6 \
  -t docker-redmine-test:plan00008-redmine-ruby40 .
```

Repeat with `REDMINE_FLAVOR=redmica`, `REDMINE_VERSION=4.1.8` and tag
`docker-redmine-test:plan00008-redmica-ruby40`. No Gemfile constraints are removed.
Run a successfully built image with all four local plugins:

```sh
PLUGIN_ROOT=/absolute/path/to/redmine-osaka-plugin \
  ./test/postgresql-integration.sh IMAGE FLAVOR VERSION
```

The same command accepts the baseline images above. It allocates a unique
Compose project and named volumes, exposes no host ports, uses dummy credentials
and cleans up its own resources. It checks plugin migrations, login, Japanese
ticket create/update/search, journal, attachments, all four plugin features,
digest asset HTTP/cache headers, DB/container restart/recreation, and runtime
dump/restore to a separate empty DB. It does not contact production services.

## Result and follow-up

The Redmine 6.1.6 candidate build fails (Docker exit 1, Bundler step exit 18):

```text
Your Ruby version is 4.0.9, but your Gemfile specified >= 3.2.0, < 3.5.0
```

The RedMica candidate builds successfully as
`docker-redmine-test:plan00008-redmica-ruby40`, image ID
`sha256:5ad8c1b6b6a0bab20aa0fc39c421dbc68d3760f66634cfc70e116b688cb5f68e`.
Both Ruby 3.4.9 baseline images pass the four-plugin integration suite again.
RedMica on Ruby 4.0.9 also passes that complete integration command, including
plugin migration, features, assets, restart/recreation and dump/restore.
All these executions use Linux amd64; other architectures are unverified.

| Flavor | Ruby 3.4.9 | Ruby 4.0.9 |
|---|---|---|
| Redmine 6.1.6 + four plugins | Integration passed | Build rejected; plugin/runtime tests not run |
| RedMica 4.1.8 + four plugins | Integration passed | Build, native loads and integration passed |

Temporary evidence is saved under `/tmp/plan00008-`: `build-redmine.log`
(exit 1), `build-redmica.log` (exit 0), `baseline-redmine.log`,
`baseline-redmica.log`, `candidate-redmica.log` (all integration exits 0), and
`native-{redmine34,redmica34,redmica40}.log` (all exit 0). The integration
containers, networks and volumes have been removed; the local test images are
retained. This document preserves the conclusions independently of temporary
logs. No image was pushed.

Native extension load checks (`require` of pg, mysql2, sqlite3, nokogiri and puma)
pass in disposable containers for all three built images. The Gem versions for
RedMica match across the two Rubies; no runtime gem upgrade was added to make
Ruby 4 work. Bundler is supplied by each pinned base image.

| Runtime | Bundler | Rails | Puma | pg | mysql2 | sqlite3 | Nokogiri |
|---|---|---|---|---|---|---|---|
| Redmine / 3.4.9 | 2.6.9 | 7.2.4 | 6.6.1 | 1.5.9 | 0.5.7 | 2.5.0 | 1.19.7 |
| RedMica / 3.4.9 | 2.6.9 | 8.1.4 | 6.6.1 | 1.6.3 | 0.5.7 | 2.9.6 | 1.19.7 |
| RedMica / 4.0.9 | 4.0.20 | 8.1.4 | 6.6.1 | 1.6.3 | 0.5.7 | 2.9.6 | 1.19.7 |

The Redmine baseline warns that Checklists loads `ostruct` from Ruby's default
gems, which changes in Ruby 4. RedMica 4.1.8 explicitly includes `ostruct` in
its Gemfile. This is another dependency to check when re-evaluating Redmine.

No Ruby 3.4→4.0→3.4 persisted-volume switch, Japanese notification delivery,
existing-data application upgrade or controlled performance measurement was
performed: the shared candidate failed the mandatory supported-version/build
gate. These are unverified, not successful or unnecessary adoption checks.
The negative adoption decision does not claim full Ruby 4 compatibility.

The 3.4.9 pin was held fixed to preserve the established baseline. Ruby's
4.0.9 release announcement also lists 3.4.12; that patch refresh requires its
own build/runtime validation and is not covered by this comparison.

Re-evaluate the shared default when both selected application releases officially
permit Ruby 4.0. Alternatively, propose separate flavor defaults as a new change.
Before adoption, repeat the complete plugin suite, native-gem load checks,
Japanese notification delivery, existing-data upgrade, Ruby 3.4→4.0→3.4 cache
invalidation and recovery, and controlled performance tests. Plugin update and
removal coverage remains in workspace plan 00009.

For a future performance comparison, use identical CPU/DB/data, three cold
starts per image, and 100 login/issue GETs after warm-up. Compare median startup
time, Puma RSS and p95 request time; initially require each within 120% of the
3.4 baseline. No performance or rollback compatibility claim follows from a
build or a fresh-volume smoke test.
