#!/usr/bin/env bash
set -euo pipefail

DATE="$(date +%-m-%-d-%y)"
BACKUP_DIR="${BACKUP_DIR:-./backups}"
COMPOSE_FILE="${COMPOSE_FILE:-docker-compose.yml}"
DATA_VOLUME="${DATA_VOLUME:-couchdb-data}"
ETC_VOLUME="${ETC_VOLUME:-couchdb-etc}"

mkdir -p "$BACKUP_DIR"

if docker compose -f "$COMPOSE_FILE" ps --status running --services 2>/dev/null | grep -q couchdb; then
    docker compose -f "$COMPOSE_FILE" stop couchdb
    RESTART=1
else
    RESTART=0
fi

trap '[[ "${RESTART:-0}" -eq 1 ]] && docker compose -f "$COMPOSE_FILE" start couchdb' EXIT

DATA_FILE="${BACKUP_DIR}/couchdb-data-backup-${DATE}.tar.gz"
ETC_FILE="${BACKUP_DIR}/couchdb-etc-backup-${DATE}.tar.gz"

echo "Backing up $DATA_VOLUME → $DATA_FILE"
docker run --rm \
    -v "${DATA_VOLUME}:/source:ro" \
    -v "$(realpath "$BACKUP_DIR"):/backup" \
    alpine tar czf "/backup/couchdb-data-backup-${DATE}.tar.gz" -C /source .

echo "Backing up $ETC_VOLUME → $ETC_FILE"
docker run --rm \
    -v "${ETC_VOLUME}:/source:ro" \
    -v "$(realpath "$BACKUP_DIR"):/backup" \
    alpine tar czf "/backup/couchdb-etc-backup-${DATE}.tar.gz" -C /source .

echo "Done."
ls -lh "$DATA_FILE" "$ETC_FILE"