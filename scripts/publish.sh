#!/usr/bin/env bash
# Runs on the GitHub-hosted runner after the tested image artifact is downloaded.
set -Eeuo pipefail
umask 077

: "${SERVER_HOST:?missing SERVER_HOST}"
: "${SERVER_USER:?missing SERVER_USER}"
: "${SERVER_SSH_KEY:?missing SERVER_SSH_KEY}"
: "${SERVER_KNOWN_HOSTS:?missing SERVER_KNOWN_HOSTS}"
: "${APP_SECRET_KEY:?missing APP_SECRET_KEY}"
SERVER_PORT="${SERVER_PORT:-22}"

[[ "$SERVER_HOST" =~ ^[a-zA-Z0-9][a-zA-Z0-9.-]*$ ]] || { echo "Use a DNS name or IPv4 address." >&2; exit 1; }
[[ "$SERVER_USER" =~ ^[a-z_][a-z0-9_-]*$ ]] || { echo "Invalid SERVER_USER." >&2; exit 1; }
[[ "$SERVER_PORT" =~ ^[0-9]{1,5}$ ]] && ((10#$SERVER_PORT >= 1 && 10#$SERVER_PORT <= 65535)) || { echo "Invalid SERVER_PORT." >&2; exit 1; }
[[ "$APP_SECRET_KEY" =~ ^[a-fA-F0-9]{64}$ ]] || { echo "APP_SECRET_KEY must be generated with openssl rand -hex 32." >&2; exit 1; }
[[ "$GITHUB_SHA" =~ ^[a-f0-9]{40}$ && "$GITHUB_RUN_ID" =~ ^[0-9]+$ && "$GITHUB_RUN_ATTEMPT" =~ ^[0-9]+$ ]] || exit 1
[[ -f image.tar.gz ]] || { echo "Built image artifact not found." >&2; exit 1; }

tmp="$(mktemp -d)"
trap 'rm -rf -- "$tmp"' EXIT
printf '%s\n' "$SERVER_SSH_KEY" > "$tmp/id"
printf '%s\n' "$SERVER_KNOWN_HOSTS" > "$tmp/known_hosts"
printf 'APP_ENV=production\nSECRET_KEY=%s\nHOST_PORT=8000\nAPP_IMAGE=dz-2:%s\n' "$APP_SECRET_KEY" "$GITHUB_SHA" > "$tmp/.env"
chmod 600 "$tmp/id" "$tmp/known_hosts" "$tmp/.env"

release="${GITHUB_SHA}-${GITHUB_RUN_ID}-${GITHUB_RUN_ATTEMPT}"
target="$SERVER_USER@$SERVER_HOST"
options=(-F /dev/null -i "$tmp/id" -o BatchMode=yes -o IdentitiesOnly=yes -o StrictHostKeyChecking=yes -o UserKnownHostsFile="$tmp/known_hosts" -o GlobalKnownHostsFile=/dev/null -o ConnectTimeout=15)

ssh "${options[@]}" -p "$SERVER_PORT" "$target" "umask 077; mkdir -p \$HOME/apps/dz-2/releases/$release"
scp "${options[@]}" -P "$SERVER_PORT" -p docker-compose.yml scripts/deploy.sh image.tar.gz "$tmp/.env" "$target:apps/dz-2/releases/$release/"
ssh "${options[@]}" -p "$SERVER_PORT" "$target" "chmod 600 \$HOME/apps/dz-2/releases/$release/.env && bash \$HOME/apps/dz-2/releases/$release/deploy.sh"
