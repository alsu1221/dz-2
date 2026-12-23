#!/usr/bin/env bash
# Runs on the VPS. The release directory contains .env, the Compose file and image.tar.gz.
set -Eeuo pipefail
umask 077

release="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
base="$(cd "$release/../.." && pwd)"
[[ "$release" == "$base/releases/"* ]] || { echo "Invalid release path" >&2; exit 1; }
exec 9>"$base/deploy.lock"
flock -x 9

compose() {
  local dir="$1"
  shift
  docker compose --project-name dz-2 --env-file "$dir/.env" -f "$dir/docker-compose.yml" "$@"
}

check_health() {
  curl --fail --silent --show-error --max-time 5 http://127.0.0.1:8000/health |
    python3 -c 'import json, sys; data=json.load(sys.stdin); assert data["status"]=="healthy" and data["database"]=="sqlite_connected"; print(data)'
}

previous="$(readlink -f "$base/current" || true)"
[[ -f "$previous/docker-compose.yml" && -f "$previous/.env" && "$previous" == "$base/releases/"* ]] || previous=""
trap 'rm -f -- "$release/image.tar.gz"' EXIT

docker load --input "$release/image.tar.gz"
compose "$release" config --quiet

if compose "$release" up -d --no-build --pull never --wait --wait-timeout 90 && check_health; then
  ln -sfn "$release" "$base/current.new"
  mv -Tf "$base/current.new" "$base/current"
  compose "$release" ps
  echo "Deployment successful."
else
  echo "Deployment failed; restoring previous release if available." >&2
  compose "$release" logs --tail=100 app || true
  if [[ -n "$previous" ]]; then
    if compose "$previous" up -d --no-build --pull never --wait --wait-timeout 90 && check_health; then
      echo "Previous release restored."
    else
      echo "Rollback failed; inspect the server manually." >&2
    fi
  else
    # Preserve the named SQLite volume even after failed first deployment.
    compose "$release" down || true
  fi
  exit 1
fi
