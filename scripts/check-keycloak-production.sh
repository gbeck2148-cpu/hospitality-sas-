#!/usr/bin/env bash
set -euo pipefail

if [[ -z "${KEYCLOAK_PUBLIC_URL:-}" || -z "${HOSPITALITY_PUBLIC_URL:-}" ]]; then
  echo "Set KEYCLOAK_PUBLIC_URL and HOSPITALITY_PUBLIC_URL." >&2
  exit 1
fi

for url in \
  "$KEYCLOAK_PUBLIC_URL/realms/hospitality/.well-known/openid-configuration" \
  "$HOSPITALITY_PUBLIC_URL/login"; do
  if [[ "$url" != https://* ]]; then
    echo "Production URL must use HTTPS: $url" >&2
    exit 1
  fi
  curl --fail --silent --show-error --location --max-time 15 "$url" >/dev/null
  echo "OK $url"
done
