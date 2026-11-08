# Redmine 7.0.3 migration and recovery (2026-11-08)

At this application-migration checkpoint, Redmine's default became 7.0.3,
RedMica remained 4.1.8, and the shared base was digest-pinned Ruby 3.4.9 on
Bookworm. PostgreSQL remained 18.4. For the subsequent Ruby default change,
see [the Ruby 4 evaluation](RUBY40-REDMINE70.md).
The application migration is verified independently of the subsequent Ruby 4
evaluation. All executions below used Linux amd64 and dummy data.

## Fixed inputs

- Ruby: `ruby:3.4.9-slim-bookworm@sha256:2d9297477b67f010204dbd70998e682798d6e3863c562e22aab28f4bf58f23ae`.
- PostgreSQL: `postgres:18.4-bookworm@sha256:501c9112cb737119b90618d7c09ad4eaab243e4b370050eb280061284cd2ed63`.
- Old Redmine 6.1.6: `docker-redmine-test:plan00007-redmine`, image ID
  `sha256:fed14563575fa82ea8dcee10d7bf7097fa75e4ee6571341c1e44d7bb3a592f02`.
- New Redmine 7.0.3: `docker-redmine-test:plan00010-redmine`, image ID
  `sha256:2722593e40bc8decf03600a131fdab96d2f32b6a876bc2b72a81d67c161c312a`.
- RedMica 4.1.8: `docker-redmine-test:plan00010-redmica`, image ID
  `sha256:f85e4da655cd34271ca4d5a8434f06bd72ca46c6fbfd9406ffa0b26a3e296497`.
- The downloaded [official Redmine 7.0.3 archive](https://www.redmine.org/projects/redmine/wiki/Download)
  matches published SHA256
  `0b6b24c033341a9d7ad52cfcfa7b1bc913c191c7a604f740d863f16249dd3c15`.

| Runtime | Ruby / Bundler | Rails | pg / SQLite | Rouge / i18n | CommonMarker / Rubyzip |
|---|---|---|---|---|---|
| Redmine 7.0.3 | 3.4.9 / 2.6.9 | 8.1.4 | 1.6.3 / 2.9.6 | 5.1.0 / 1.15.2 | 2.8.3 / 3.4.1 |
| RedMica 4.1.8 | 3.4.9 / 2.6.9 | 8.1.4 | 1.6.3 / 2.9.6 | 4.7.0 / 1.14.8 | 2.6.3 / 3.3.1 |

Both images resolve Puma 6.6.1, Nokogiri 1.19.7, Propshaft 1.3.2 and mysql2
0.5.7. The legacy `/VERSION` file is retained as an image-history marker;
`REDMINE_VERSION` and `BUILD_IDENTITY` identify the actual application version.
The application version/lock hash change invalidates Redmine's old bundle and
asset cache. The flavor guard does not require rebuilding RedMica's bundle,
so `IMAGE_REVISION=4` remains appropriate.

The approved local plugin sources are Checklists Light 4.1.1, Logs 0.4.0,
Theme Changer 0.7.1 and View Customize 3.6.0, with redmineup 1.1.18 at runtime.
Checklists SHA256 is
`755ac168e843e2b5a9d386bad906b124285ef1d2aaed58916a0f3e7fc708c6f3`
using the relative-path file-list algorithm in [RUBY40.md](RUBY40.md).
Git commits are respectively:

- Logs: `b94296d24c54d118feec5aaa2e239fd7048ebd6b`.
- Theme Changer: `70c27b22ce2e894623a1ad60fdb7adf38c46099d`.
- View Customize: `cdec221825f0a29c3babe2aa501e062fecbdc97a`.

Plugin source checkouts were unchanged. Their older operational versions in
the workspace guide differ from these user-approved test inputs.

## Migration boundaries

Comparing the actual old image and the 7.0.3 distribution finds five added
migrations: webhooks; two login indexes; persisting the default issue start
date setting; and `20260520164915_add_private_by_default_to_trackers`.
No migration files were removed. Three historical migration bodies changed;
an existing DB retains their recorded migration IDs rather than replaying them.

RedMica 4.1.8 lacks the last migration above. The existing compatibility
number `7.0.3` is an ordering input, not proof of schema equivalence.
The runtime now rejects **Redmine 7 → RedMica 4.1** for both a persisted
data volume and a backup, before database migration/import. It also retains
the existing same-flavor guard against **Redmine 7 → Redmine 6.1**.
These checks do not certify other flavor-switching paths.

## Reproduction

Build both images from this repository and supply the old 6.1.6 image from
the fixed inputs (or record a newly rebuilt old image's identity):

```sh
docker build --build-arg REDMINE_FLAVOR=redmine --build-arg REDMINE_VERSION=7.0.3 \
  -t docker-redmine-test:plan00010-redmine .
docker build --build-arg REDMINE_FLAVOR=redmica --build-arg REDMINE_VERSION=4.1.8 \
  -t docker-redmine-test:plan00010-redmica .
export PLUGIN_ROOT=/absolute/path/to/redmine-osaka-plugin
./test/redmine70-upgrade.sh docker-redmine-test:plan00007-redmine \
  docker-redmine-test:plan00010-redmine docker-redmine-test:plan00010-redmica
./test/postgresql-integration.sh docker-redmine-test:plan00010-redmine redmine 7.0.3
./test/postgresql-integration.sh docker-redmine-test:plan00010-redmica redmica 4.1.8
./test/http-assets.sh docker-redmine-test:plan00010-redmine
./test/ci-smoke.sh docker-redmine-test:plan00010-redmine redmine 7.0.3 3.4.9
./test/ci-smoke.sh docker-redmine-test:plan00010-redmica redmica 4.1.8 3.4.9
```

These tests create unique containers/networks/volumes, expose no host ports,
and clean up only their own resources. Keep plugin inputs local; they are
copied into test volumes, not application image layers or a public registry.

The migration rehearsal uses the actual `app:backup:create` and
`app:backup:restore BACKUP=...` entrypoints and their metadata checks:

1. Seed Redmine 6.1.6 with Japanese issue/wiki, a restricted project reader,
   attachment/journal, four plugin datasets, a dotfile and a custom theme.
   Stop the app before creating its archive; keep its DB/data untouched.
2. Restore that archive into an empty DB/data volume using the 7.0.3 image.
   Start normally to migrate and rebuild caches; verify data, HTTP features,
   migrations, plugin settings/assets and directory markers, then restart.
3. Create a 7.0.3 archive. Verify that the old Redmine image and RedMica 4.1
   reject the upgraded volume and this archive. Compare migrations/data after
   rejected startup, and require the rejected restore's target DB to stay empty.
4. Restore the **pre-upgrade** archive with the old image into that separate
   empty DB/data volume. Verify that migration IDs and representative records
   match the original, and exercise plugin features, wiki, reader permissions,
   attachment HTTP delivery and directory markers again.

The runtime archive contains DB, attachments, dotfiles (including generated SSH
keys), plugins, themes and version metadata. Keep deployment environment/Compose
configuration and its supplied secrets, data/config custom templates and
certificates separately; the archive does not package those inputs.
This rehearsal uses generated configuration and dummy
credentials. Production recovery must restore its separately retained inputs.
An application image rollback alone does not reverse database migrations.

## Results and limits

All commands above passed. New-instance PostgreSQL integration passes for both
flavors with all four plugins, including login, Japanese ticket/wiki, restricted
reader permissions, journal/attachment delivery, plugin features, digest CSS,
restart/recreation and separate-DB dump/restore. Redmine's HTTP/HTTPS asset test
passes at both `/` and `/redmine`, including `nginx -t`, immutable caching and
nosniff headers. Both CI smoke entrypoints pass on the final images.

The standard verification entrypoint reports valid `verify-result.v1`, exit 0,
all four suites passed. Cache identity, runtime functions, backup failure tests
and ShellCheck for the new scripts also pass.

Temporary evidence is in `/tmp/plan00010-{build-redmine,build-redmica,upgrade,
integration-redmine,integration-redmica,http-assets,ci-redmine,ci-redmica,
source-comparison,metadata-redmine,metadata-redmica,cache,runtime,backup}.log`
and `/tmp/plan00010-verify.{json,stderr}`. Test resources are removed on exit;
the local test images remain available. Nothing was pushed or deployed.

The initial extended wiki HTTP assertion compared binary response bytes with
UTF-8 text and failed in the fixture; it now compares bytes explicitly, and
all integration paths were rerun. Checklists emits the previously observed
ostruct warning on the old 6.1.6 recovery image; it does not prevent recovery.

Subsequent plugin version upgrade/removal checks are recorded in
[the plugin assessment](PLUGINS.md), and Ruby 4 switching/notifications/performance
in [the Ruby evaluation](RUBY40-REDMINE70.md). Other architectures remain
unverified. MySQL production migration and arbitrary cross-flavor
migrations are outside this PostgreSQL rehearsal.
