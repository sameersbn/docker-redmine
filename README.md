# docker-redmine

This repository is a fork of [sameersbn/docker-redmine](https://github.com/sameersbn/docker-redmine).

The fork exists to continue maintaining a practical Docker image and runtime setup for both Redmine and Redmica. In particular, Redmica-specific maintenance should live here instead of depending on upstream support.

## Why This Fork Exists

The upstream repository is a strong base, but this fork has a different maintenance goal:

- keep Redmine support working
- add and maintain Redmica as a first-class build target
- make local and server operations explicit through this repository
- accept that upstream and this fork may evolve at different speeds

This repository should be read as an operational fork, not as a mirror of upstream.

## Scope

This repository maintains:

- Docker build and runtime definitions for Redmine and Redmica
- `docker compose` based startup for PostgreSQL-backed deployments
- flavor-specific builds through `REDMINE_FLAVOR`
- operational fixes required to keep the images usable

This repository does not guarantee:

- compatibility with every third-party plugin or theme
- immediate synchronization with upstream changes
- support for every historical image tag published by upstream

## Supported Flavors

The image can be built in two flavors:

- `redmine`
- `redmica`

Current defaults in this repository:

- `redmine`: `7.0.3`
- `redmica`: `4.1.8`

The flavor is selected at build time through `REDMINE_FLAVOR`, and the application archive is downloaded accordingly.

## Project Layout

The main operational entrypoints in this repository are:

- [`Makefile`](./Makefile): build, startup, logs, config, release helpers
- [`Dockerfile`](./Dockerfile): common image definition
- [`docker-compose.yml`](./docker-compose.yml): PostgreSQL-backed runtime
- [`assets/build/install.sh`](./assets/build/install.sh): flavor-aware install logic

## Quick Start

### Requirements

- Docker Engine with Compose support
- `make`
- `sudo` access to create bind mount directories under `/srv/docker/redmine`

Set `POSTGRES_SUPERUSER_PASSWORD` in your environment before starting either
flavor. Use a password distinct from the application user's `DB_PASS`.

### Start Redmine

```bash
make up-redmine
```

This uses the defaults below:

- flavor: `redmine`
- version: `7.0.3`
- app port: `10083`
- database name: `redmine_production`

### Start Redmica

```bash
make up-redmica
```

This uses the defaults below:

- flavor: `redmica`
- version: `4.1.8`
- app port: `10084`
- database name: `redmica_production`

### Open the Application

After startup, access:

- Redmine: `http://localhost:10083`
- Redmica: `http://localhost:10084`

Please allow the application a short time to bootstrap on the first run.

## Common Commands

### Build

```bash
make build FLAVOR=redmine VERSION=7.0.3
make build FLAVOR=redmica VERSION=4.1.8
```

### Push

Push an already-built image using either the generic target or a flavor-specific shortcut:

```bash
make push FLAVOR=redmine VERSION=7.0.3
make push FLAVOR=redmica VERSION=4.1.8
make push-redmine
make push-redmica
```

### Start

```bash
make up FLAVOR=redmine VERSION=7.0.3 APP_PORT=10083
make up FLAVOR=redmica VERSION=4.1.8 APP_PORT=10084
```

### Stop

```bash
make down FLAVOR=redmine VERSION=7.0.3
make down FLAVOR=redmica VERSION=4.1.8
```

### Logs

```bash
make logs FLAVOR=redmine VERSION=7.0.3
make logs FLAVOR=redmica VERSION=4.1.8
```

### Render Effective Compose Config

```bash
make config FLAVOR=redmine VERSION=7.0.3
make config FLAVOR=redmica VERSION=4.1.8
```

Run `make help` for the shortcut targets and examples bundled with this repository.

## Configuration Model

The default runtime is driven by variables exported through the `Makefile` into `docker compose`.

Important parameters:

- `FLAVOR`: `redmine` or `redmica`
- `VERSION`: application version to build; defaults to the selected flavor's version
- `REDMINE_VERSION`: default Redmine version, currently `7.0.3`
- `REDMICA_VERSION`: default RedMica version, currently `4.1.8`
- `RUBY_IMAGE`: Ruby base image, currently `ruby:4.0.9-slim-bookworm` pinned to the tested manifest digest in the Makefile
- `CI_RUBY_VERSION`: exact Ruby version expected by `make ci-smoke`, currently `4.0.9`; override it when testing a custom Ruby base
- `IMAGE_REVISION`: persisted cache compatibility revision, currently `4`
- `APP_PORT`: published HTTP port
- `TZ`: container timezone, default `Asia/Tokyo`
- `DB_HOST`
- `DB_PORT`
- `DB_USER`
- `DB_PASS`
- `DB_NAME`
- `POSTGRES_SUPERUSER_PASSWORD`: required for the bundled PostgreSQL service; keep it distinct from `DB_PASS`
- `IMAGE_REPO`: image repository name, default `yassan/redmine`

Example:

```bash
make up FLAVOR=redmica VERSION=4.1.8 APP_PORT=11084 IMAGE_REPO=yassan/redmine
```

## CI and Release Tags

GitHub Actions builds and smoke-tests both supported flavors for pull requests,
the default branch, `*.*-stable` branches, and manual runs. Those events do not
log in to a registry and never push images. A pushed Git tag matching
`v*.*.*` is the only publishing event, and publication runs only after the
same locally loaded image has passed its flavor smoke test.

Each release publishes versioned and flavor-specific moving tags to Docker
Hub. For the current versions these are `yassan/redmine:redmine-7.0.3`,
`yassan/redmine:redmine-latest`, `yassan/redmine:redmica-4.1.8`, and
`yassan/redmine:redmica-latest`. There is intentionally no unqualified
`latest`, because it would not identify an application flavor. The workflow
records the tested build digest and the pushed repository digest in the job
summary. Create the release tag only after updating the version matrix,
Makefile defaults, changelog, and release metadata tests together.

`make build FLAVOR=redmica` selects `REDMICA_VERSION`; an explicit `VERSION`
still overrides that default. Pin `RUBY_IMAGE` to a tested tag or digest in
release automation when reproducible rebuilds are required.

## Upgrade Notes for Redmine 7.0.3 / RedMica 4.1.8

Before replacing a running container, create and verify an application backup.
Keep the old database and data volume untouched until the new image has passed
the `/up` check and an authenticated smoke test. The first start refreshes the
persisted Gem bundle and runs database migrations; do not point the old image at
the migrated database afterward.

Redmine 7.0.3 and RedMica 4.1.8 use Rails 8.1.4. Both images are built and
tested with Ruby 4.0.9 on Bookworm. Their Gem dependency versions differ;
validate plugins separately for each flavor.
The image now uses Nokogiri's native Linux gem rather than forcing system
libxml2/libxslt at build time.

The shared default is now Ruby 4.0.9. The
[current Ruby evaluation](test/RUBY40-REDMINE70.md) covers both flavors with
four approved plugins, Ruby 3.4→4.0→3.4→4.0 switching, native-gem/cache
refresh, Japanese notifications, backup/restore and controlled performance.
The [previous evaluation](test/RUBY40.md) used Redmine 6.1.6, whose Ruby
constraint differs from 7.0.3. Building 6.1.x for recovery requires an explicit
Ruby 3.4 `RUBY_IMAGE`; retain the verified old image and pre-upgrade backup.

For Redmine 6.1.6 → 7.0.3, follow the
[migration and recovery rehearsal](test/REDMINE70.md). The upgrade includes
database migrations; recovery uses the old image and the backup made before
the upgrade in a separate empty database/data volume. An old image must not
be pointed at the upgraded database.

Redmine 7 data/archives are also rejected on RedMica 4.1: its migration set
differs, even though the runtime's compatibility ordering number is the same.
Restore RedMica's own pre-upgrade backup when recovering that flavor.

Third-party plugins and themes are not covered unless they are explicitly
included in a release test. Validate each production plugin against the target
flavor and version before deployment.

## Asset Cache and Custom Themes

The complete Propshaft `public/assets` tree is persisted under the data
volume's `tmp/assets` directory. An unchanged image reuses that manifest;
changing the application, Ruby platform, lockfile, or `IMAGE_REVISION` removes
it and builds a fresh tree. Legacy `tmp/plugin_assets` caches are removed after
the full-tree cache has been prepared.

Custom themes are copied before plugin migrations so any Rails boot triggered
by a plugin sees the theme assets. The runtime tracks only theme directory
names originating in the data volume, allowing a removed custom theme to be
deleted without removing Redmine's built-in themes. Redmine 7.0.3 and RedMica
4.1.8 detect added, changed, and removed assets by content, including files
from archives whose modification times are older than the current manifest.

For sub-URI deployments, set `REDMINE_RELATIVE_URL_ROOT` (for example,
`/redmine`) before the first start. It is exported to rake-driven precompiles,
and changing it invalidates the persisted asset manifest automatically while
leaving the compatible persisted Gem bundle in place.

## Persisted Gem Cache

The image copies its bundled gems and `Gemfile.lock` into the data volume on
first start. A build identity prevents a new application or Ruby image from
silently reusing incompatible gems. It includes the flavor and application
version, `IMAGE_REVISION`, Ruby engine/version/platform, and the lockfile hash.

Increase `IMAGE_REVISION` whenever a runtime or native-library change requires
a fresh bundle but does not otherwise change those fields. When the identity
changes, only the persisted bundle, lockfile, and plugin success hash are
invalidated; database migration metadata, thumbnails, and plugin assets remain.
The new identity is stored only after the replacement bundle and lockfile have
both been copied, so a failed copy is retried on the next start.

Legacy volumes without build identity metadata are refreshed once. To recover
from a damaged cache, stop the container, back up the data volume, and remove
only `tmp/bundle`, `tmp/Gemfile.lock`, and `tmp/BUILD_IDENTITY`; the next start
restores them from the image. Do not remove `tmp/VERSION`, `tmp/FLAVOR`, or
`tmp/COMPAT_VERSION`, because they track database migration compatibility.

## Runtime Directories

By default the repository uses bind mounts under `/srv/docker/redmine`.

For each flavor, the following directories are used:

- application data: `/srv/docker/redmine/<flavor>`
- application logs: `/srv/docker/redmine/<flavor>-logs`
- PostgreSQL 18 data: `/srv/docker/redmine/<flavor>-postgresql-18`

Examples:

- Redmine data: `/srv/docker/redmine/redmine`
- Redmica data: `/srv/docker/redmine/redmica`

These directories are created by `make up` via the `prepare-dirs` target.

## PostgreSQL 18.4

The default, SSL, and Memcached Compose examples use `postgres:18.4-bookworm`,
matching `redmine-osaka-infra/group_vars/redmine_hosts.yml`. Export
`POSTGRES_SUPERUSER_PASSWORD` before running `make up` or `make config`.
The official image uses that password for the `postgres` administrator;
Redmine uses `DB_USER`, `DB_PASS`, and `DB_NAME` instead.

On an empty volume, `assets/postgresql/01-create-redmine-db.sh` creates the
application database and its owner with login permission but without
superuser, role creation, or database creation privileges. `DB_CREATE=false`
lets Rails migrate the database already provisioned by PostgreSQL. Changing
initialization variables on an existing volume does not change its passwords,
users, or databases; apply such changes explicitly using your DB administration
procedure. Health checks use TCP so the temporary initialization server is not
mistaken for a ready application database. PostgreSQL is not published on a
host port by the primary Compose file.

Like infra, the container mounts its data at `/var/lib/postgresql/data` and
explicitly sets `PGDATA=/var/lib/postgresql/data/pgdata`. Keep these settings
together; the explicit value is intentional for this PostgreSQL 18 setup.
Both local and host authentication are initialized with SCRAM-SHA-256.
Unlike infra's application role, the local role has no `CREATEDB` privilege;
the init script creates the database in advance. Local examples do not create
infra's monitoring role or require its external backend network.

The application image installs `postgresql-client-18` from the official signed
[PGDG Debian repository](https://www.postgresql.org/download/linux/debian/).
`psql`, `pg_dump`, `pg_restore`, and `pg_isready` select major 18 through
`/usr/local/bin`, including from cron. Client minor versions follow the PGDG
packages available at build time; record `--version` output when releasing.
Image revision 4 refreshes persisted gems after the client/libpq change.

The previous sameersbn 14 data paths are not reused: the primary path now ends
in `-postgresql-18`, and the standalone SSL/Memcached examples use
`postgresql-18-ssl` and `postgresql-18-memcached`. Do not point these mounts at
old 14 data or copy physical files between major versions. An existing local
14 deployment needs a separately planned logical dump/restore into a new
volume. The actual infra database is already 18.4; this change does not migrate
that database.

To run the isolated PostgreSQL integration test after building an app image,
first make `postgres:18.4-bookworm` available locally with `docker pull`:

```bash
./test/postgresql-integration.sh IMAGE redmine 7.0.3
./test/postgresql-integration.sh IMAGE redmica 4.1.8
```

Each run uses project-scoped volumes and removes only that test project's
resources on exit. It checks server/client versions, initialization, role
privileges, restart/recreation, and the runtime's dump/restore into a separate
empty PostgreSQL 18.4 database. To include the workspace's approved Checklists
4.1.1, Logs 0.4.0, Theme Changer 0.7.1, and View Customize 3.6.0 sources, set
`PLUGIN_ROOT=/absolute/path/to/redmine-osaka-plugin` when running the script.
The plugin sources are copied to a test volume and their data and representative
features are checked before and after DB restoration. Additional update/removal
compatibility checks and the actual older-plugin upgrade rehearsal are recorded
in [the plugin assessment](test/PLUGINS.md), including version/commit identities,
dependency/license inventory and deployment directory names.

## Image Behavior

The image is built from a single [`Dockerfile`](./Dockerfile) and switches behavior by flavor:

- `REDMINE_FLAVOR=redmine` downloads Redmine from `redmine.org`
- `REDMINE_FLAVOR=redmica` downloads Redmica from `github.com/redmica/redmica`

The build installs the application, bundles gems, and prepares an nginx + puma runtime managed by supervisor.

## Other Compose Files

This repository still contains additional compose examples inherited from upstream, such as:

- [`docker-compose-mysql.yml`](./docker-compose-mysql.yml)
- [`docker-compose-mariadb.yml`](./docker-compose-mariadb.yml)
- [`docker-compose-sqlite3.yml`](./docker-compose-sqlite3.yml)
- [`docker-compose-ssl.yml`](./docker-compose-ssl.yml)
- [`docker-compose-memcached.yml`](./docker-compose-memcached.yml)

The Memcached example waits for PostgreSQL readiness before starting Redmine and uses
the cache client directly for compatibility across the supported Rails versions. Runtime
database checks preserve individual connection arguments, including values containing
spaces, and pass MySQL passwords through `MYSQL_PWD` rather than command-line options.

Treat them as secondary examples. The primary supported path in this fork is the default PostgreSQL-based `docker-compose.yml`.

## Configuration

This fork no longer documents every historical option inline, but the runtime still supports the main upstream-style environment model.

The default compose path in this repository actively uses:

- database settings: `DB_ADAPTER`, `DB_HOST`, `DB_PORT`, `DB_USER`, `DB_PASS`, `DB_NAME`, `DB_SSL_MODE`
- app URL settings: `REDMINE_PORT`, `REDMINE_HTTPS`, `REDMINE_RELATIVE_URL_ROOT`
- app behavior: `REDMINE_SECRET_TOKEN`, `REDMINE_SUDO_MODE_ENABLED`, `REDMINE_SUDO_MODE_TIMEOUT`, `REDMINE_CONCURRENT_UPLOADS`
- nginx settings: `NGINX_MAX_UPLOAD_SIZE`
- mail settings: `SMTP_*`
- incoming mail settings: `IMAP_*`

The runtime also supports additional options implemented in [`assets/runtime/functions`](./assets/runtime/functions), including:

- `DATABASE_URL`
- `MEMCACHE_HOST`, `MEMCACHE_PORT`
- `REDMINE_BACKUP_SCHEDULE`, `REDMINE_BACKUP_TIME`, `REDMINE_BACKUP_EXPIRY`
- `REDMINE_FETCH_COMMITS`
- `SSL_CERTIFICATE_PATH`, `SSL_KEY_PATH`, `SSL_DHPARAM_PATH`
- `NGINX_ENABLED`, `NGINX_WORKERS`, `NGINX_HSTS_ENABLED`, `NGINX_HSTS_MAXAGE`
- `USERMAP_UID`, `USERMAP_GID`

Generated application config is written inside the container under:

- `/home/redmine/redmine/config/database.yml`
- `/home/redmine/redmine/config/configuration.yml`
- `/home/redmine/redmine/config/additional_environment.rb`
- `/home/redmine/redmine/config/puma.rb`

User-managed files should live in the data volume under `/home/redmine/data`, especially:

- `/home/redmine/data/plugins`
- `/home/redmine/data/themes`
- `/home/redmine/data/config`
- `/home/redmine/data/entrypoint.custom.sh`
- `/home/redmine/data/certs`

If you need low-level option details that are unchanged from upstream behavior, refer to the upstream README as supplemental background:

- [sameersbn/docker-redmine README](https://github.com/sameersbn/docker-redmine/blob/master/README.md)

Use the upstream document as reference, but prefer this repository's `Makefile`, compose files, and runtime scripts when behavior differs.

## Plugins

Plugins are still supported in this fork.

Place plugins in the data volume directory:

- `/srv/docker/redmine/<flavor>/plugins`

At startup, the entrypoint copies plugin files into the application, installs any required gems, and runs `redmine:plugins:migrate` when plugin contents change.

This fork also keeps support for optional lifecycle hooks:

- `plugins/pre-install.sh`
- `plugins/post-install.sh`

Use these only when a plugin needs extra packages, setup, or cron configuration.

Plugin compatibility remains version-specific. Redmine and Redmica upgrades can break plugin APIs, so test plugin-heavy environments before rolling out new images.

For plugin management patterns that are still broadly applicable, you can also consult:

- [sameersbn/docker-redmine plugin docs](https://github.com/sameersbn/docker-redmine/blob/master/README.md#plugins)

## Themes

Themes are still supported in this fork.

Place themes in the data volume directory:

- `/srv/docker/redmine/<flavor>/themes`

At startup, the entrypoint copies themes from the data volume into the application theme directory.

Theme compatibility is application-version dependent, especially when moving between Redmine and Redmica releases. Treat themes as application-level assets that need their own validation during upgrades.

For background details that still apply, see:

- [sameersbn/docker-redmine theme docs](https://github.com/sameersbn/docker-redmine/blob/master/README.md#themes)

## Maintenance

The container entrypoint still exposes the main maintenance commands:

- `app:init`
- `app:start`
- `app:rake`
- `app:backup:create`
- `app:backup:restore`

These are defined in [`entrypoint.sh`](./entrypoint.sh).

### Rake Tasks

You can run Redmine rake tasks against a running container with `docker compose exec` or `docker exec`.

Example:

```bash
docker compose exec redmine /sbin/entrypoint.sh app:rake redmine:email:test[admin] RAILS_ENV=production
```

### Backups

Backup and restore support is still implemented in the runtime scripts.

Create a backup:

```bash
docker compose exec redmine /sbin/entrypoint.sh app:backup:create
```

Restore a backup:

```bash
docker compose exec redmine /sbin/entrypoint.sh app:backup:restore
```

Backups include database content plus files, dotfiles, plugins, and themes from the data volume. By default they are stored under the configured backup path in the data directory.

For PostgreSQL 18, the application image must provide the major-18 clients.
Use a matching application DB owner on the restore target, create an empty
database using the init script, and restore while the destination app is
stopped. Run the restore command in a one-off app container attached to the
destination DB and data volume. The SQL dump uses `--clean --if-exists`, and
restore stops at the first SQL error. A failed dump is not compressed as a
successful backup, and a failed restore retains `database.sql.gz` for diagnosis.
Check the command exit status and verify data before starting the destination
app. Restores are destructive to the target database, so use a separate test
environment when rehearsing.

If you use scheduled backups, configure:

- `REDMINE_BACKUP_SCHEDULE`
- `REDMINE_BACKUP_TIME`
- `REDMINE_BACKUP_EXPIRY`

### Shell Access

For debugging or inspection:

```bash
docker compose exec redmine bash
```

### Upgrade Practice

For this fork, the safe upgrade flow is:

- back up the current environment
- build the target flavor and version explicitly
- boot it against a test copy of the data when plugins or themes are installed
- confirm migrations complete successfully
- then replace production containers

The upstream maintenance notes are still useful as background for generic Redmine container operations:

- [sameersbn/docker-redmine maintenance docs](https://github.com/sameersbn/docker-redmine/blob/master/README.md#maintenance)

## Upgrade Policy

This fork intends to upgrade Redmine and Redmica intentionally, not automatically.

When bumping versions:

- verify the target version builds cleanly
- confirm the runtime boots with the default PostgreSQL compose setup
- review plugin and theme breakage risk separately
- document notable version changes in [`Changelog.md`](./Changelog.md) when appropriate

## Differences From Upstream

Important differences from `sameersbn/docker-redmine`:

- this repository treats Redmica as a supported flavor
- the recommended workflow is local build plus `docker compose`, not pulling a prebuilt upstream image
- issue tracking and changes for this fork should stay in this repository
- upstream release timing does not define this fork's roadmap

## Contributing

Contributions are welcome, especially for:

- Redmine or Redmica version bumps
- build fixes
- runtime fixes
- compose improvements
- documentation fixes

When contributing, please state clearly:

- which flavor you tested
- which version you tested
- whether the change affects build time, boot time, or runtime behavior

## Notes On Compatibility

Plugins, themes, and custom patches can break across Redmine or Redmica upgrades. This repository can provide the base image and runtime, but application-level compatibility remains environment-specific.

If your deployment depends on many third-party extensions, test upgrades in an isolated environment before replacing production containers.
