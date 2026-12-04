#!/usr/bin/env bash
set -euo pipefail

# Hostinger KVM2 Hardening Script (Ubuntu 24.04 LTS, run as root)
DEPLOY_USER="${DEPLOY_USER:-deploy}"

apt-get update && apt-get upgrade -y
apt-get install -y ufw fail2ban curl ca-certificates gnupg

if ! id "$DEPLOY_USER" &>/dev/null; then
  adduser --disabled-password --gecos "" "$DEPLOY_USER"
  usermod -aG sudo "$DEPLOY_USER"
  mkdir -p "/home/$DEPLOY_USER/.ssh"
  cp /root/.ssh/authorized_keys "/home/$DEPLOY_USER/.ssh/" 2>/dev/null || true
  chown -R "$DEPLOY_USER:$DEPLOY_USER" "/home/$DEPLOY_USER/.ssh"
  chmod 700 "/home/$DEPLOY_USER/.ssh"
fi

# Harden SSH (key-only, no root login)
sed -i 's/^#\?PermitRootLogin.*/PermitRootLogin no/' /etc/ssh/sshd_config
sed -i 's/^#\?PasswordAuthentication.*/PasswordAuthentication no/' /etc/ssh/sshd_config
systemctl restart ssh

# Firewall: SSH, HTTP, HTTPS only
ufw default deny incoming
ufw default allow outgoing
ufw allow 22/tcp
ufw allow 80/tcp
ufw allow 443/tcp
ufw --force enable

# Fail2ban for SSH
systemctl enable --now fail2ban

echo "[hardening] Complete. Install Docker from https://get.docker.com and add $DEPLOY_USER to docker group."
