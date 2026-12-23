#!/bin/bash
set -euo pipefail

gomplate --file /pg_back.conf.tmpl --out /etc/pg_back/pg_back.conf

if [[ -n "${POSTGRES_PASSWORD_FILE:-}" ]]; then
    if [[ -n "${POSTGRES_PASSWORD:-}" ]]; then
        echo "Both POSTGRES_PASSWORD and POSTGRES_PASSWORD_FILE are set; use only one" >&2
        exit 1
    fi
    if [[ ! -f "${POSTGRES_PASSWORD_FILE}" || ! -r "${POSTGRES_PASSWORD_FILE}" ]]; then
        echo "POSTGRES_PASSWORD_FILE is set to '${POSTGRES_PASSWORD_FILE}' but the file is missing or unreadable" >&2
        exit 1
    fi
    POSTGRES_PASSWORD=$(< "${POSTGRES_PASSWORD_FILE}")
fi
if [[ -z "${POSTGRES_PASSWORD:-}" ]]; then
    if [[ -n "${POSTGRES_PASSWORD_FILE:-}" ]]; then
        echo "POSTGRES_PASSWORD_FILE is set to '${POSTGRES_PASSWORD_FILE}' but the file is empty" >&2
    else
        echo "No postgres password given (set POSTGRES_PASSWORD or POSTGRES_PASSWORD_FILE); aborting" >&2
    fi
    exit 1
fi

echo "${POSTGRES_HOST}:${POSTGRES_PORT}:*:${POSTGRES_USER}:${POSTGRES_PASSWORD}" > ~/.pgpass
chmod 0600 ~/.pgpass

PG_CLIENT_DIR="/usr/libexec/postgresql${POSTGRES_VERSION}"
if [ ! -d "$PG_CLIENT_DIR" ]; then
    AVAILABLE_VERSIONS="$(ls -d /usr/libexec/postgresql[0-9]* | sed 's|.*/postgresql||' | tr '\n' ' ')"
    echo "Error: PostgreSQL ${POSTGRES_VERSION} client is not installed. Available versions: ${AVAILABLE_VERSIONS% }" >&2
    exit 1
fi
rm -f /usr/libexec/postgresql
ln -s "$PG_CLIENT_DIR" /usr/libexec/postgresql

# Set up environment variables to let aws cli access to the object
# storage environment that has the backups made by pg_back
if [[ -n "${S3_ENDPOINT:-}" ]]; then
    export AWS_ACCESS_KEY_ID="${S3_KEY_ID:-}"
    export AWS_SECRET_ACCESS_KEY="${S3_SECRET:-}"
    export AWS_ENDPOINT_URL="${S3_ENDPOINT}"
    export AWS_DEFAULT_REGION="${S3_REGION:-}"
fi

if [[ $# -ne 0 ]]; then
    exec "$@"
fi

echo "$BACKUP_CRON /usr/local/bin/pg_back" > /main.crontab

if [[ "${DISABLE_CRON,,}" == "true" ]] || [[ "${DISABLE_CRON,,}" == "yes" ]] || [[ "${DISABLE_CRON,,}" == "1" ]]; then
    tail -f /dev/null
else
    supercronic /main.crontab
fi
