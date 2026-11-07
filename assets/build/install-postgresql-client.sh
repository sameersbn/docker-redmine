#!/bin/bash
set -euo pipefail

# Official PGDG repository, scoped to its own signing key (no apt-key).
install -d /usr/share/postgresql-common/pgdg
curl --fail --location --retry 3 \
  https://www.postgresql.org/media/keys/ACCC4CF8.asc \
  -o /usr/share/postgresql-common/pgdg/apt.postgresql.org.asc
cat > /etc/apt/sources.list.d/pgdg.sources <<'EOF'
Types: deb
URIs: https://apt.postgresql.org/pub/repos/apt
Suites: bookworm-pgdg
Components: main
Signed-By: /usr/share/postgresql-common/pgdg/apt.postgresql.org.asc
EOF
apt-get update
DEBIAN_FRONTEND=noninteractive apt-get install --no-install-recommends -y postgresql-client-18
# Ensure cron, backup tools, and interactive callers all select major 18.
for client in psql pg_dump pg_restore pg_isready; do
  ln -sf "/usr/lib/postgresql/18/bin/${client}" "/usr/local/bin/${client}"
  "${client}" --version
done
