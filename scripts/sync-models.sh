#!/bin/bash
# Downloads the AI models from the models bucket to /opt/ivpds/models and verifies them against MANIFEST.sha256
# (made by scripts/models-manifest.ps1 before upload). Stops with an error, and the deploy must not go on, if a
# required folder is missing, has no manifest, or a file does not match. Run on the server as root.
set -euo pipefail

INFRA=/opt/ivpds/IVPDS-Infrastructure
DEST=/opt/ivpds/models
# shellcheck source=/dev/null
source /opt/ivpds/deploy.conf

# models.env (which models are served) comes from git: take the latest commit of the branch first.
git -C "$INFRA" fetch --quiet origin "$GIT_BRANCH"
git -C "$INFRA" merge --ff-only --quiet "origin/$GIT_BRANCH"
# shellcheck source=/dev/null
source "$INFRA/compose/models.env"

required=("$AI_NLP_MODEL_NAME" "$AI_NLP_MODEL_NAME_EN")
read -r -a extra <<<"$REQUIRED_MODEL_DIRS"
required+=("${extra[@]}")

mkdir -p "$DEST"
# Only the folders in use are downloaded; older versions stay in S3 (and on disk if already here, for a quick rollback).
for dir in "${required[@]}"; do
  echo "Syncing s3://$MODELS_BUCKET/$dir/ -> $DEST/$dir/"
  aws s3 sync "s3://$MODELS_BUCKET/$dir/" "$DEST/$dir/" --region "$REGION" --only-show-errors --delete
done

failed=0
for dir in "${required[@]}"; do
  if [ ! -f "$DEST/$dir/MANIFEST.sha256" ]; then
    echo "ERROR: $dir has no MANIFEST.sha256 (is the folder in s3://$MODELS_BUCKET/? was models-manifest.ps1 run?)" >&2
    failed=1
    continue
  fi
  if (cd "$DEST/$dir" && sha256sum --check --quiet --strict MANIFEST.sha256); then
    echo "OK  $dir ($(grep -c . "$DEST/$dir/MANIFEST.sha256") files verified)"
  else
    echo "ERROR: checksum mismatch in $dir" >&2
    failed=1
  fi
done

# The AI service runs as a non-root user and only needs to read.
chmod -R a+rX "$DEST"

if [ "$failed" -ne 0 ]; then
  echo "Models NOT verified: do not deploy." >&2
  exit 1
fi
echo "All models verified."
