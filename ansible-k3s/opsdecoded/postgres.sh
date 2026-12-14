#!/bin/sh
# Run inside the PostgreSQL container with stdin and no TTY.
set +x
set -eu
export PGCONNECT_TIMEOUT=8
admin() {
    PGPASSWORD="$POSTGRES_PASSWORD" psql -X -w -qAt -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d postgres "$@"
}

owner=$(admin -c "SELECT pg_get_userbyid(datdba) FROM pg_database WHERE datname='opsdecoded'")
case "$owner" in
    ''|opsdecoded_owner) ;;
    *) echo 'Unexpected database owner' >&2; exit 1 ;;
esac

for role in opsdecoded_owner opsdecoded_runtime opsdecoded_worker opsdecoded_renderer opsdecoded_publisher; do
    IFS= read -r password
    case "$password" in ''|*[!A-Za-z0-9]*) exit 1 ;; esac
    [ "${#password}" -ge 24 ]
    existing=$(admin -c "SELECT CASE WHEN rolcanlogin AND NOT (rolsuper OR rolcreatedb OR rolcreaterole OR rolreplication OR rolbypassrls)
        AND shobj_description(oid, 'pg_authid') = 'Managed by Nasat for OpsDecoded'
        AND NOT EXISTS (SELECT 1 FROM pg_auth_members WHERE member=pg_roles.oid)
        THEN 'managed' ELSE 'foreign' END FROM pg_roles WHERE rolname='$role'")
    case "$existing" in
        '') admin -c "BEGIN; CREATE ROLE $role LOGIN NOINHERIT;
                COMMENT ON ROLE $role IS 'Managed by Nasat for OpsDecoded'; COMMIT;"
            echo "created $role" ;;
        managed) ;;
        *) echo 'Unexpected existing PostgreSQL role' >&2; exit 1 ;;
    esac
    if [ "$(admin -c "SELECT rolpassword IS NULL FROM pg_authid WHERE rolname='$role'")" = t ]; then
        # psql hashes the password before submitting the ALTER ROLE statement.
        printf '%s\n%s\n' "$password" "$password" | admin -c "SET password_encryption='scram-sha-256'" -c "\password $role"
    fi
    if [ -z "$owner" ] && [ "$role" = opsdecoded_owner ]; then
        admin -c "CREATE DATABASE opsdecoded OWNER opsdecoded_owner"
        echo 'created database'
    fi
    admin -c "REVOKE ALL ON DATABASE opsdecoded FROM PUBLIC; GRANT CONNECT ON DATABASE opsdecoded TO $role"
    PGPASSWORD="$password" PGREQUIREAUTH=scram-sha-256 psql -X -w -qAt -h postgres.nasat.svc.cluster.local \
        -U "$role" -d opsdecoded -v ON_ERROR_STOP=1 -c 'SELECT 1' >/dev/null
done

PGPASSWORD="$POSTGRES_PASSWORD" psql -X -w -q -U "$POSTGRES_USER" -d opsdecoded -v ON_ERROR_STOP=1 <<'SQL'
SET ROLE opsdecoded_owner;
REVOKE CREATE ON SCHEMA public FROM PUBLIC;
CREATE SCHEMA IF NOT EXISTS academy AUTHORIZATION opsdecoded_owner;
SQL
