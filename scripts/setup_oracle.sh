#!/usr/bin/env bash
# setup_oracle.sh — creates and starts the project's Oracle Database Free container.
#
# Safe by design:
#   * refuses to touch an existing container/volume with the same name
#   * only creates resources prefixed ums-g22-
#   * port bound to 127.0.0.1 only (not reachable from the network)
#
# Container layout
#   volume ums-g22-oradata  -> /opt/oracle/oradata   database files (persistent)
#   ./                      -> /opt/ums  (read-only) project scripts
#   ./backups               -> /opt/oracle/backup    backups land on the Mac, outside Docker
source "$(dirname "$0")/common.sh"

if docker container inspect "$ORACLE_CONTAINER" >/dev/null 2>&1; then
  echo "Container $ORACLE_CONTAINER already exists — nothing created."
  echo "Start it with: docker start $ORACLE_CONTAINER"
  exit 0
fi
if docker volume inspect "$ORACLE_VOLUME" >/dev/null 2>&1; then
  echo "Volume $ORACLE_VOLUME already exists and will be reused (existing database kept)."
else
  docker volume create "$ORACLE_VOLUME" >/dev/null
  echo "Created volume $ORACLE_VOLUME"
fi

mkdir -p "$ROOT/backups/datapump" "$ROOT/backups/rman"
# The container's 'oracle' user (uid 54321) must be able to write backups
chmod 777 "$ROOT/backups" "$ROOT/backups/datapump" "$ROOT/backups/rman"

# ORACLE_PWD is passed by NAME (-e ORACLE_PWD), so its value never appears in
# this command line. Note: docker stores it in the container config
# (visible to anyone who can run `docker inspect` on this machine).
docker run -d \
  --name "$ORACLE_CONTAINER" \
  --platform linux/arm64 \
  -p "127.0.0.1:${ORACLE_HOST_PORT}:1521" \
  -e ORACLE_PWD \
  -e ORACLE_CHARACTERSET=AL32UTF8 \
  -v "${ORACLE_VOLUME}:/opt/oracle/oradata" \
  -v "${ROOT}:${C_PROJECT}:ro" \
  -v "${ROOT}/backups:${C_BACKUP}" \
  "$ORACLE_IMAGE" >/dev/null
echo "Started container $ORACLE_CONTAINER — waiting for the database to become healthy"
echo "(first start creates the database and can take several minutes) ..."

for i in $(seq 1 120); do
  status="$(docker inspect -f '{{.State.Health.Status}}' "$ORACLE_CONTAINER" 2>/dev/null || echo unknown)"
  if [[ "$status" == "healthy" ]]; then
    echo "Database is healthy after ~$((i * 10))s."
    break
  fi
  if [[ "$(docker inspect -f '{{.State.Running}}' "$ORACLE_CONTAINER")" != "true" ]]; then
    echo "Container stopped unexpectedly. Last log lines:"; docker logs --tail 30 "$ORACLE_CONTAINER"; exit 1
  fi
  sleep 10
done
[[ "$status" == "healthy" ]] || { echo "Timed out waiting for the database."; exit 1; }

echo "SELECT banner_full FROM v\$version;" | sql_sysdba
