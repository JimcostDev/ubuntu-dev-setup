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

    step "Configurando Go"

    mkdir -p "$HOME/go"/{bin,pkg,src}

    append_line_if_missing "" "$profile"
    append_line_if_missing "# Go" "$profile"
    append_line_if_missing "export GOROOT=/usr/local/go" "$profile"
    append_line_if_missing "export GOPATH=\$HOME/go" "$profile"
    append_line_if_missing "export PATH=\$PATH:\$GOROOT/bin:\$GOPATH/bin" "$profile"

    success "Variables de entorno configuradas en $profile."

    echo

    warning "Recarga el perfil o abre una nueva terminal."

    echo

    info "También puedes ejecutar:"

    echo
    echo "source $profile"
    echo

    success "Configuración completada."
}

main
