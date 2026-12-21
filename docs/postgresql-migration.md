# Migrating from sameersbn/postgresql to the official postgres image

Earlier versions of the example compose files used `sameersbn/postgresql:14-20230628`. That image has not received updates since mid-2023 and is only published for `amd64`, so the examples now use the official `postgres` image, which is actively maintained and available for `amd64`, `arm64` and `arm/v7`.

The official `postgres` image keeps its data in a different on-disk layout and uses different environment variables, so it does not read the old image's data. Your existing compose file keeps working if you do not change it.

**Do not switch the `postgresql` service to the new image without migrating.** The new image does not fail on the old data directory: it creates a new, empty database next to the old data, and redmine then runs against that empty database instead of yours (showing errors, or coming up as a fresh installation with the default `admin` login). The old data is left untouched, so switching the service back restores the previous state. If that happened, remove the `/srv/docker/redmine/postgresql/17` directory it created before following the steps below.

To move to the new image, dump the database from the old container and load it into the new one:

- **Step 1**: With your old compose file still in place, stop redmine and dump the database.

```bash
docker compose stop redmine
docker compose exec -T postgresql pg_dump -U postgres redmine_production > redmine_production.sql
```

- **Step 2**: Stop the stack.

```bash
docker compose down
```

- **Step 3**: Update the `postgresql` service in your compose file (image, environment variables and healthcheck) to match [docker-compose.yml](../docker-compose.yml), then start it on its own. It initializes an empty `redmine_production` database.

```bash
docker compose up -d --wait postgresql
```

- **Step 4**: Load the dump.

```bash
docker compose exec -T postgresql psql -v ON_ERROR_STOP=1 -U redmine -d redmine_production < redmine_production.sql
```

- **Step 5**: Start redmine.

```bash
docker compose up -d
```

The old database stays in `/srv/docker/redmine/postgresql/14`, next to the new one in `/srv/docker/redmine/postgresql/17`. Remove it once you have verified the migration.
