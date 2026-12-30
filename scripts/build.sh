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

EXTRA_ARGS=()
IS_RELEASE=0
HAS_SPLIT=0
HAS_ANALYZE=0
for arg in "$@"; do
  case "$arg" in
    --release) IS_RELEASE=1 ;;
    --split-debug-info|--split-debug-info=*) HAS_SPLIT=1 ;;
    --analyze-size) HAS_ANALYZE=1 ;;
  esac
done

# Strip Dart symbol tables on release builds unless caller opts out or runs
# --analyze-size (which inspects symbol names).
if [[ $IS_RELEASE -eq 1 && $HAS_SPLIT -eq 0 && $HAS_ANALYZE -eq 0 ]]; then
  EXTRA_ARGS+=(--obfuscate "--split-debug-info=build/debug-info/$TARGET")
fi

cd "$ROOT"
exec flutter build "$TARGET" --dart-define-from-file="$ENV_FILE" ${EXTRA_ARGS[@]+"${EXTRA_ARGS[@]}"} "$@"
