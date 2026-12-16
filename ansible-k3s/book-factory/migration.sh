#!/bin/sh
set +x
set -eu
IFS= read -r password
password=${password%"$(printf '\r')"}
case "$password" in ''|*[!a-f0-9]*) exit 11 ;; esac
[ "${#password}" = 40 ]
admin() {
    PGPASSWORD="$POSTGRES_PASSWORD" psql -X -w -q -At -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d book_factory "$@"
}
[ "$(admin -c "SELECT count(*) FROM pg_catalog.pg_authid WHERE rolname='book_factory_migrator' AND rolcanlogin AND NOT rolsuper AND rolpassword IS NULL")" = 1 ]
printf '%s\n%s\n' "$password" "$password" | admin -c "SET password_encryption = 'scram-sha-256'" -c '\password book_factory_migrator' >/dev/null 2>&1
owner=$(PGCONNECT_TIMEOUT=5 PGREQUIREAUTH=scram-sha-256 PGPASSWORD="$password" psql -X -w -Atq -v ON_ERROR_STOP=1 -h postgres.nasat.svc.cluster.local -U book_factory_migrator -d book_factory -c 'SET ROLE book_factory_owner' -c 'SELECT current_user')
[ "$owner" = book_factory_owner ]
echo migration-login-verified
