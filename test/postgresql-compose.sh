#!/usr/bin/env bash
set -euo pipefail
ROOT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
export POSTGRES_SUPERUSER_PASSWORD=compose-test-superuser
export IMAGE=test:postgresql REDMINE_VERSION=6.1.6 REDMINE_FLAVOR=redmine
export RUBY_IMAGE=unused IMAGE_REVISION=4 TZ=Asia/Tokyo APP_PORT=18087
export DATA_DIR=/tmp/test-app LOG_DIR=/tmp/test-logs POSTGRES_DATA_DIR=/tmp/test-pg18
export DB_HOST=postgresql DB_PORT=5432 DB_USER=redmine DB_PASS=compose-test-app DB_NAME=redmine_test
for file in docker-compose.yml docker-compose-ssl.yml docker-compose-memcached.yml; do
  docker compose -f "${ROOT_DIR}/${file}" config --format json | python3 -c '
import json,sys
from pathlib import Path
c=json.load(sys.stdin); pg=c["services"]["postgresql"]; app=c["services"]["redmine"]
assert pg["image"]=="postgres:18.4-bookworm"
e=pg["environment"]
assert e["PGDATA"]=="/var/lib/postgresql/data/pgdata"
assert e["POSTGRES_PASSWORD"] != e["REDMINE_PASSWORD"]
assert "DB_USER" not in e
assert e["POSTGRES_INITDB_ARGS"]=="--auth-local=scram-sha-256 --auth-host=scram-sha-256"
assert app["environment"]["DB_CREATE"]=="false"
assert app["depends_on"]["postgresql"]["condition"]=="service_healthy"
assert e["REDMINE_USER"]==app["environment"]["DB_USER"]
assert e["REDMINE_DB"]==app["environment"]["DB_NAME"]
assert e["REDMINE_PASSWORD"]==app["environment"]["DB_PASS"]
data=next(v for v in pg["volumes"] if v["target"]=="/var/lib/postgresql/data")
assert data["source"] not in ["/srv/docker/redmine/postgresql", "/srv/docker/redmine/redmine-postgresql"]
init=next(v for v in pg["volumes"] if v["target"].endswith("01-create-redmine-db.sh"))
assert init["read_only"] and Path(init["source"]).is_file()
assert "127.0.0.1" in pg["healthcheck"]["test"][1]
print("PASS: rendered PostgreSQL image, credentials, data path, init mount, healthcheck, app wiring")'
done
