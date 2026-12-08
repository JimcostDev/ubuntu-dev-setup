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
    local profile
    profile="$(get_shell_profile)"

    step "Configurando Node.js"

    append_line_if_missing "" "$profile"
    append_line_if_missing "# NVM" "$profile"
    append_line_if_missing 'export NVM_DIR="$HOME/.nvm"' "$profile"
    append_line_if_missing '[ -s "$NVM_DIR/nvm.sh" ] && \. "$NVM_DIR/nvm.sh"' "$profile"

    export NVM_DIR="$HOME/.nvm"

    if [[ ! -s "$NVM_DIR/nvm.sh" ]]; then
        error "No se encontró $NVM_DIR/nvm.sh. Ejecuta primero ./07-node/01-install.sh"
        exit 1
    fi

    set +u
    # shellcheck disable=SC1091
    source "$NVM_DIR/nvm.sh"
    set -u

    corepack enable

    success "NVM configurado en $profile."

    echo

    step "Verificando instalación"

    node -v
    npm -v
    npx -v
    corepack --version

    echo

    success "Node.js configurado correctamente."

    finish "Configuración completada."
}

main
