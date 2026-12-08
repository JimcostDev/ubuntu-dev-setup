#!/usr/bin/env bash

set -Eeuo pipefail

# ==========================================================
# Paths
# ==========================================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"

# ==========================================================
# Load utilities and configuration
# ==========================================================

source "$PROJECT_ROOT/lib/utils.sh"

load_config

# ==========================================================
# Main
# ==========================================================

main() {
    require_sudo
    require_command apt

    step "Instalando paquetes base"

    sudo apt install -y \
        git \
        curl \
        wget \
        build-essential \
        unzip \
        zip \
        ca-certificates \
        software-properties-common \
        apt-transport-https \
        gnupg \
        lsb-release \
        jq \
        tree \
        htop \
        vim

    success "Paquetes base instalados correctamente."
}

main
