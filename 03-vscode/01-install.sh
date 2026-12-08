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
    require_command apt
    require_command dpkg
    require_command gpg
    require_command wget

    step "Instalando Visual Studio Code"

    if command_exists code; then
        warning "Visual Studio Code ya está instalado."
        code --version
        return 0
    fi

    require_sudo

    info "Agregando repositorio oficial de Microsoft..."

    sudo install -m 0755 -d /usr/share/keyrings

    wget -qO- https://packages.microsoft.com/keys/microsoft.asc \
        | gpg --dearmor \
        | sudo tee /usr/share/keyrings/packages.microsoft.gpg >/dev/null

    sudo chmod 0644 /usr/share/keyrings/packages.microsoft.gpg

    echo "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/packages.microsoft.gpg] https://packages.microsoft.com/repos/code stable main" \
        | sudo tee /etc/apt/sources.list.d/vscode.list >/dev/null

    sudo apt update

    info "Instalando Visual Studio Code..."

    sudo apt install -y code

    success "Visual Studio Code instalado correctamente."

    echo

    code --version
}

main
