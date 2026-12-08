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
source "$PROJECT_ROOT/lib/versions.sh"

load_config

# ==========================================================
# Functions
# ==========================================================

install_nvm() {
    # Este proyecto está pensado para instalaciones nuevas de Ubuntu:
    # si ~/.nvm ya existe, se conserva sin sobrescribirlo ni actualizarlo.
    # NVM_VERSION="latest" solo se resuelve en la instalación inicial.
    if directory_exists "$HOME/.nvm"; then
        warning "NVM ya está instalado en $HOME/.nvm (no se modifica)."
        return 0
    fi

    step "Instalando NVM"

    require_command curl

    local requested_nvm="${NVM_VERSION:-latest}"
    info "Resolviendo versión de NVM (configurado: ${requested_nvm})..."

    local nvm_tag
    nvm_tag="$(resolve_nvm_version "$requested_nvm")"
    info "Versión seleccionada de NVM: ${nvm_tag}"

    local tmp_dir
    tmp_dir="$(mktemp -d)"
    trap 'rm -rf "${tmp_dir:-}"' RETURN

    # NVM se distribuye oficialmente mediante su script install.sh versionado por tag.
    # Descargamos primero el script a un archivo temporal antes de ejecutarlo.
    local installer_url="https://raw.githubusercontent.com/nvm-sh/nvm/${nvm_tag}/install.sh"
    local installer_path="${tmp_dir}/install-nvm.sh"

    download_file "$installer_url" "$installer_path"

    PROFILE=/dev/null bash "$installer_path"

    success "NVM ${nvm_tag} instalado."
}

install_node() {
    step "Instalando Node.js"

    local target_node="${NODE_VERSION:-lts/*}"

    export NVM_DIR="$HOME/.nvm"

    if [[ ! -s "$NVM_DIR/nvm.sh" ]]; then
        error "No se encontró $NVM_DIR/nvm.sh tras instalar NVM."
        exit 1
    fi

    # NVM no es completamente compatible con 'set -u' en algunas versiones
    set +u
    # shellcheck disable=SC1091
    source "$NVM_DIR/nvm.sh"
    nvm install "$target_node"
    nvm alias default "$target_node"
    nvm use default
    set -u

    success "Node.js (${target_node}) instalado."
}

# ==========================================================
# Main
# ==========================================================

main() {
    install_nvm
    install_node

    finish "Instalación completada."
}

main
