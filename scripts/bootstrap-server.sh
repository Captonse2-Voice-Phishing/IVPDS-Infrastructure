#!/bin/bash
# First start of IVPDS on a new server (after terraform/app created it; user_data already installed Docker and cloned
# this repository). Clones ivpds-backend, then runs sync-models.sh, render-env.sh and deploy.sh.
# Run on the server as root:  sudo /opt/ivpds/IVPDS-Infrastructure/scripts/bootstrap-server.sh
# Safe to run again: every step skips or redoes its own work.
set -euo pipefail

ROOT=/opt/ivpds
SCRIPTS="$ROOT/IVPDS-Infrastructure/scripts"
# shellcheck source=/dev/null
source "$ROOT/deploy.conf"

if [ ! -f /var/log/ivpds-user-data.log ] || ! grep -q "ivpds user_data done" /var/log/ivpds-user-data.log; then
  echo "ERROR: first-boot setup has not finished yet (see /var/log/ivpds-user-data.log); try again in a minute." >&2
  exit 1
fi

# Private repository: read-only deploy key from Parameter Store. Public repository (no key stored): HTTPS.
backend_url="https://github.com/$BACKEND_REPO.git"
if key=$(aws ssm get-parameter --region "$REGION" --name "$SSM_PREFIX/GITHUB_DEPLOY_KEY_BACKEND" \
    --with-decryption --query Parameter.Value --output text 2>/dev/null); then
  umask 077
  printf '%s\n' "$key" > /root/.ssh/ivpds_backend
  if ! grep -q "^Host github-backend$" /root/.ssh/config 2>/dev/null; then
    cat >> /root/.ssh/config <<'SSH'
Host github-backend
  HostName github.com
  User git
  IdentityFile /root/.ssh/ivpds_backend
  IdentitiesOnly yes
SSH
  fi
  backend_url="git@github-backend:$BACKEND_REPO.git"
fi
unset key

if [ ! -d "$ROOT/ivpds-backend/.git" ]; then
  echo "== Cloning $BACKEND_REPO ($GIT_BRANCH)"
  git clone --branch "$GIT_BRANCH" "$backend_url" "$ROOT/ivpds-backend"
fi

echo "== Models"
"$SCRIPTS/sync-models.sh"
echo "== Settings"
"$SCRIPTS/render-env.sh"
echo "== Application"
"$SCRIPTS/deploy.sh"
