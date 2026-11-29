#!/usr/bin/env bash
# Runs the migration on a throwaway Postgres in Docker and checks who can read and change what.
#   backend/test/run.sh          (PG_IMAGE=postgres:16 by default)
set -euo pipefail
cd "$(dirname "$0")/.."
name=spanther-backend-test
docker rm -f "$name" >/dev/null 2>&1 || true
docker run -d --name "$name" -e POSTGRES_PASSWORD=test "${PG_IMAGE:-postgres:16}" >/dev/null
trap 'docker rm -f "$name" >/dev/null' EXIT
# Over TCP: the image's first, setup-only server listens on the socket alone.
for _ in $(seq 60); do
    docker exec "$name" psql -U postgres -h 127.0.0.1 -qtc 'select 1' >/dev/null 2>&1 && break
    sleep 1
done
run() { docker exec -i "$name" psql -U postgres -h 127.0.0.1 -v ON_ERROR_STOP=1 -q "$@"; }
run < test/auth_stub.sql
# Someone who signed up before the migrations ran (roles_test.sql checks the backfill gave them an account).
echo "insert into auth.users (id, email) values ('e0000000-0000-4000-8000-000000000007', 'g@test');" | run
for f in supabase/migrations/*.sql; do run < "$f"; done
run < test/rls_test.sql
run < test/ai_reports_test.sql
run < test/roles_test.sql
