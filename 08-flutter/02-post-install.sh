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

    step "Configurando Flutter"

    if ! directory_exists "$FLUTTER_INSTALL_DIR"; then
        error "Flutter no está instalado en $FLUTTER_INSTALL_DIR."
        exit 1
    fi

    append_line_if_missing "" "$profile"
    append_line_if_missing "# Flutter SDK" "$profile"

    replace_or_append \
        "export PATH=.*development/flutter.*" \
        "export PATH=\"$FLUTTER_INSTALL_DIR/bin:\$PATH\"" \
        "$profile"

    step "Habilitando Linux Desktop"

    "$FLUTTER_INSTALL_DIR/bin/flutter" config --enable-linux-desktop

    step "Verificando instalación"

    "$FLUTTER_INSTALL_DIR/bin/flutter" --version

    echo

    "$FLUTTER_INSTALL_DIR/bin/dart" --version

    echo

    "$FLUTTER_INSTALL_DIR/bin/flutter" doctor

    echo

    info "Configuración añadida en:"
    echo "  $profile"

    echo

    info "Abre una nueva terminal o ejecuta:"
    echo "  source $profile"

    finish "Flutter configurado correctamente."
}

main
