#!/bin/bash
# First boot of the IVPDS server. Rendered by Terraform templatefile(): dollar-brace expressions are Terraform
# values; shell variables are written without braces.
# Installs Docker, git and the AWS CLI, writes /opt/ivpds/deploy.conf and clones IVPDS-Infrastructure.
# The application itself is started by hand with scripts/bootstrap-server.sh, after the secrets are in place.
set -euo pipefail
exec > >(tee -a /var/log/ivpds-user-data.log) 2>&1
echo "ivpds user_data start $(date -Is)"

export DEBIAN_FRONTEND=noninteractive
apt-get update -y
apt-get install -y ca-certificates curl git jq unzip

# Docker Engine + Compose plugin from Docker's repository.
curl -fsSL https://get.docker.com | sh
systemctl enable --now docker

# AWS CLI v2.
curl -fsSL "https://awscli.amazonaws.com/awscli-exe-linux-x86_64.zip" -o /tmp/awscliv2.zip
unzip -q /tmp/awscliv2.zip -d /tmp
/tmp/aws/install --update
rm -rf /tmp/aws /tmp/awscliv2.zip

mkdir -p /opt/ivpds
chmod 700 /opt/ivpds
cat > /opt/ivpds/deploy.conf <<'CONF'
REGION="${region}"
SSM_PREFIX="${ssm_prefix}"
MODELS_BUCKET="${models_bucket}"
AUDIO_BUCKET="${audio_bucket}"
API_DOMAIN="${api_domain}"
GIT_BRANCH="${git_branch}"
INFRA_REPO="${infra_repo}"
BACKEND_REPO="${backend_repo}"
CONF

# GitHub's published SSH host key (https://docs.github.com/en/authentication/keeping-your-account-and-data-secure/githubs-ssh-key-fingerprints),
# pinned so the first clone cannot be redirected to another server.
mkdir -p /root/.ssh
chmod 700 /root/.ssh
echo "github.com ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl" > /root/.ssh/known_hosts

# Private repository: read-only deploy key from Parameter Store. Public repository (no key stored): HTTPS.
infra_url="https://github.com/${infra_repo}.git"
if key=$(aws ssm get-parameter --region "${region}" --name "${ssm_prefix}/GITHUB_DEPLOY_KEY_INFRA" \
    --with-decryption --query Parameter.Value --output text 2>/dev/null); then
  printf '%s\n' "$key" > /root/.ssh/ivpds_infra
  chmod 600 /root/.ssh/ivpds_infra
  cat >> /root/.ssh/config <<'SSH'
Host github-infra
  HostName github.com
  User git
  IdentityFile /root/.ssh/ivpds_infra
  IdentitiesOnly yes
SSH
  chmod 600 /root/.ssh/config
  infra_url="git@github-infra:${infra_repo}.git"
fi
unset key

if [ ! -d /opt/ivpds/IVPDS-Infrastructure/.git ]; then
  git clone --branch "${git_branch}" "$infra_url" /opt/ivpds/IVPDS-Infrastructure
fi
chmod +x /opt/ivpds/IVPDS-Infrastructure/scripts/*.sh

echo "ivpds user_data done $(date -Is). Next: sudo /opt/ivpds/IVPDS-Infrastructure/scripts/bootstrap-server.sh"
