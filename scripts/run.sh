#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ENV_FILE="${OPENAPI_ENV_FILE:-$ROOT/.env.openapi}"

if [[ ! -f "$ENV_FILE" ]]; then
  echo "Missing $ENV_FILE" >&2
  echo "Copy .env.openapi.example to .env.openapi and fill in your credentials." >&2
  exit 1
fi

cd "$ROOT"
exec flutter run --dart-define-from-file="$ENV_FILE" "$@"
