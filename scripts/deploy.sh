#!/bin/bash
# Pulls the latest code of GIT_BRANCH, rebuilds the images and (re)starts IVPDS, then waits until every service is
# healthy. Run on the server as root, after render-env.sh (and sync-models.sh when models changed).
# Everything is inside main(), which bash reads entirely before running: "git pull" below may rewrite this file.
set -euo pipefail

main() {
  local root=/opt/ivpds
  local infra="$root/IVPDS-Infrastructure"
  # shellcheck source=/dev/null
  source "$root/deploy.conf"

  if [ ! -f "$root/.env" ]; then
    echo "ERROR: $root/.env is missing: run render-env.sh first." >&2
    exit 1
  fi

  echo "== Pulling $GIT_BRANCH"
  git -C "$infra" fetch --quiet origin "$GIT_BRANCH"
  git -C "$infra" merge --ff-only --quiet "origin/$GIT_BRANCH"
  git -C "$root/ivpds-backend" fetch --quiet origin "$GIT_BRANCH"
  git -C "$root/ivpds-backend" merge --ff-only --quiet "origin/$GIT_BRANCH"
  echo "   infra   $(git -C "$infra" log -1 --format='%h %s')"
  echo "   backend $(git -C "$root/ivpds-backend" log -1 --format='%h %s')"

  local compose=(docker compose -p ivpds -f "$infra/compose/compose.prod.yml"
                 --env-file "$root/.env" --env-file "$infra/compose/models.env")

  echo "== Building and starting (the first build of the AI image takes 15-25 minutes)"
  "${compose[@]}" up -d --build --remove-orphans --wait --wait-timeout 900

  "${compose[@]}" ps
  # Old image layers fill the disk after a few deploys.
  docker image prune -f >/dev/null
  echo "== Deployed. Check: https://$API_DOMAIN/actuator/health"
}

main "$@"
