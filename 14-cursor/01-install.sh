#!/usr/bin/env bash

set -euo pipefail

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
# Configuration
# ==========================================================

CURSOR_PACKAGE="cursor"

CURSOR_KEYRING="/etc/apt/keyrings/cursor.gpg"
CURSOR_REPOSITORY_FILE="/etc/apt/sources.list.d/cursor.list"

CURSOR_KEY_URL="https://downloads.cursor.com/keys/anysphere.asc"
CURSOR_REPOSITORY="deb [arch=amd64,arm64 signed-by=$CURSOR_KEYRING] https://downloads.cursor.com/aptrepo stable main"

# ==========================================================
# Main
# ==========================================================

main() {

    step "Instalando Cursor"

    require_command apt-get
    require_command curl
    require_command gpg
    require_command dpkg

    # ======================================================
    # Architecture
    # ======================================================

    step "Verificando arquitectura"

    local architecture

    architecture="$(dpkg --print-architecture)"

    if [[ "$architecture" == "amd64" ]]; then

        success "Arquitectura $architecture compatible."

    else

        error "Arquitectura $architecture no soportada por este módulo."

        exit 1
    fi

    # ======================================================
    # Existing installation
    # ======================================================

    step "Verificando Cursor"

    if dpkg-query -W -f='${Status}' "$CURSOR_PACKAGE" 2>/dev/null |
        grep -q "install ok installed"; then

        success "Cursor ya está instalado."

        finish "Cursor ya estaba instalado correctamente."

        exit 0
    fi

    # ======================================================
    # APT keyring
    # ======================================================

    step "Configurando repositorio de Cursor"

    require_sudo

    sudo install -d -m 0755 /etc/apt/keyrings

    info "Instalando clave GPG de Cursor."

    curl -fsSL "$CURSOR_KEY_URL" |
        gpg --dearmor |
        sudo tee "$CURSOR_KEYRING" > /dev/null

    sudo chmod 0644 "$CURSOR_KEYRING"

    # ======================================================
    # Repository
    # ======================================================

    info "Configurando repositorio APT de Cursor."

    echo "$CURSOR_REPOSITORY" |
        sudo tee "$CURSOR_REPOSITORY_FILE" > /dev/null

    sudo chmod 0644 "$CURSOR_REPOSITORY_FILE"

    # ======================================================
    # Installation
    # ======================================================

    step "Instalando paquete de Cursor"

    sudo apt-get update

    sudo apt-get install -y "$CURSOR_PACKAGE"

    # ======================================================
    # Validation
    # ======================================================

    if dpkg-query -W -f='${Status}' "$CURSOR_PACKAGE" 2>/dev/null |
        grep -q "install ok installed"; then

        success "Cursor instalado correctamente."

    else

        error "Cursor no quedó instalado correctamente."

        exit 1
    fi

    finish "Instalación de Cursor completada correctamente."
}

main
