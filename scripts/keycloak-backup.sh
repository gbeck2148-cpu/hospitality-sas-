#!/usr/bin/env bash
set -euo pipefail

if [[ -z "${KEYCLOAK_DB_USER:-}" || -z "${KEYCLOAK_DB_PASSWORD:-}" ]]; then
  echo "Set KEYCLOAK_DB_USER and KEYCLOAK_DB_PASSWORD." >&2
  exit 1
fi

output_dir="${1:-./backups/keycloak}"
mkdir -p "$output_dir"
timestamp="$(date -u +%Y%m%dT%H%M%SZ)"
output="$output_dir/keycloak-$timestamp.sql.gz"

docker compose -f docker-compose.keycloak-prod.yml exec -T keycloak-db \
  env PGPASSWORD="$KEYCLOAK_DB_PASSWORD" \
  pg_dump -U "$KEYCLOAK_DB_USER" -d keycloak --format=custom --compress=9 \
  | gzip > "$output"

echo "Created $output"
