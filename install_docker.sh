#!/usr/bin/env bash
# install_docker.sh — Install Docker CE from the official Docker repositories.
# Supports: Ubuntu, Debian, CentOS, RHEL, Fedora, Rocky Linux, AlmaLinux.
# Usage: sudo bash install_docker.sh [--user <username>]
#   --user <username>  Add the specified user to the 'docker' group after installation.
#                      If omitted, the invoking non-root user (SUDO_USER) is added when available.

set -euo pipefail

# ── Colours ─────────────────────────────────────────────────────────────────
RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; NC='\033[0m'
info()    { echo -e "${GREEN}[INFO]${NC}  $*"; }
warning() { echo -e "${YELLOW}[WARN]${NC}  $*"; }
error()   { echo -e "${RED}[ERROR]${NC} $*" >&2; exit 1; }

# ── Root check ───────────────────────────────────────────────────────────────
[[ $EUID -ne 0 ]] && error "Please run this script as root or with sudo."

# ── Argument parsing ─────────────────────────────────────────────────────────
TARGET_USER="${SUDO_USER:-}"
while [[ $# -gt 0 ]]; do
    case "$1" in
        --user) TARGET_USER="${2:?'--user requires a username'}"; shift 2 ;;
        *)      error "Unknown option: $1" ;;
    esac
done

# ── Detect distro ────────────────────────────────────────────────────────────
if [[ -f /etc/os-release ]]; then
    # shellcheck source=/dev/null
    source /etc/os-release
    DISTRO_ID="${ID,,}"
    DISTRO_ID_LIKE="${ID_LIKE,,:-}"
else
    error "/etc/os-release not found. Unsupported OS."
fi

is_debian_based() {
    [[ "$DISTRO_ID" == "debian" || "$DISTRO_ID" == "ubuntu" || "$DISTRO_ID" == "linuxmint" \
       || "$DISTRO_ID_LIKE" == *"debian"* || "$DISTRO_ID_LIKE" == *"ubuntu"* ]]
}

is_rhel_based() {
    [[ "$DISTRO_ID" =~ ^(centos|rhel|fedora|rocky|almalinux|ol)$ \
       || "$DISTRO_ID_LIKE" == *"rhel"* || "$DISTRO_ID_LIKE" == *"fedora"* ]]
}

# ── Install on Debian / Ubuntu ───────────────────────────────────────────────
install_debian() {
    info "Detected Debian-based distro: $PRETTY_NAME"

    # Remove legacy packages
    info "Removing legacy Docker packages (if any)…"
    apt-get remove -y docker docker-engine docker.io containerd runc || true

    info "Installing prerequisites…"
    apt-get update -qq
    apt-get install -y --no-install-recommends \
        ca-certificates curl gnupg lsb-release

    # Add Docker's official GPG key
    info "Adding Docker GPG key…"
    install -m 0755 -d /etc/apt/keyrings
    curl -fsSL "https://download.docker.com/linux/${DISTRO_ID}/gpg" \
        | gpg --dearmor --yes -o /etc/apt/keyrings/docker.gpg
    chmod a+r /etc/apt/keyrings/docker.gpg

    # Add the stable repository
    info "Adding Docker repository…"
    echo \
        "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] \
https://download.docker.com/linux/${DISTRO_ID} \
$(lsb_release -cs) stable" \
        | tee /etc/apt/sources.list.d/docker.list > /dev/null

    # Install Docker Engine
    info "Installing Docker CE…"
    apt-get update -qq
    apt-get install -y --no-install-recommends \
        docker-ce docker-ce-cli containerd.io \
        docker-buildx-plugin docker-compose-plugin
}

# ── Install on RHEL / CentOS / Fedora ───────────────────────────────────────
install_rhel() {
    info "Detected RHEL-based distro: $PRETTY_NAME"

    # Choose the correct package manager
    if command -v dnf &>/dev/null; then PM="dnf"; else PM="yum"; fi

    # Remove legacy packages
    info "Removing legacy Docker packages (if any)…"
    $PM remove -y docker docker-client docker-client-latest docker-common \
        docker-latest docker-latest-logrotate docker-logrotate docker-engine \
        podman runc || true

    info "Installing prerequisites…"
    $PM install -y yum-utils

    # Add the Docker repository
    info "Adding Docker repository…"
    yum-config-manager --add-repo \
        https://download.docker.com/linux/centos/docker-ce.repo

    # Install Docker Engine
    info "Installing Docker CE…"
    $PM install -y \
        docker-ce docker-ce-cli containerd.io \
        docker-buildx-plugin docker-compose-plugin
}

# ── Dispatch ─────────────────────────────────────────────────────────────────
if is_debian_based; then
    install_debian
elif is_rhel_based; then
    install_rhel
else
    error "Unsupported distribution: $DISTRO_ID. Supported: Ubuntu, Debian, CentOS, RHEL, Fedora, Rocky, AlmaLinux."
fi

# ── Enable and start Docker ──────────────────────────────────────────────────
info "Enabling and starting Docker service…"
systemctl enable --now docker

# ── Add user to the docker group ─────────────────────────────────────────────
if [[ -n "$TARGET_USER" ]]; then
    if id "$TARGET_USER" &>/dev/null; then
        usermod -aG docker "$TARGET_USER"
        info "User '$TARGET_USER' added to the 'docker' group."
        info "Log out and back in (or run 'newgrp docker') to apply group membership."
    else
        warning "User '$TARGET_USER' does not exist; skipping group assignment."
    fi
fi

# ── Verify installation ───────────────────────────────────────────────────────
info "Docker version installed:"
docker --version
docker compose version

info "Installation complete! Run 'docker run hello-world' to verify."
