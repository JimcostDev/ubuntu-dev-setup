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

    step "Actualizando índices de paquetes"

    sudo apt update

    step "Actualizando el sistema"

    sudo apt full-upgrade -y

    success "Sistema actualizado correctamente."
}

main
