#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ENV_FILE="${OPENAPI_ENV_FILE:-$ROOT/.env.openapi}"

if [[ $# -lt 1 ]]; then
  echo "Usage: scripts/build.sh <target> [flutter build args...]" >&2
  echo "Example: scripts/build.sh apk --release" >&2
  exit 1
fi

TARGET="$1"
shift

if [[ ! -f "$ENV_FILE" ]]; then
  echo "Missing $ENV_FILE" >&2
  echo "Copy .env.openapi.example to .env.openapi and fill in your credentials." >&2
  exit 1
fi

cd "$ROOT"
exec flutter build "$TARGET" --dart-define-from-file="$ENV_FILE" "$@"
