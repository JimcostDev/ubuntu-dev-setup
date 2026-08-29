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
CURSOR_CLI_COMMAND="agent"
CURSOR_CLI_INSTALLER="https://cursor.com/install"

# ==========================================================
# Main
# ==========================================================

main() {

    step "Verificando configuración de Cursor"

    require_command dpkg-query
    require_command curl

    # ======================================================
    # Cursor Desktop
    # ======================================================

    step "Cursor"

    if dpkg-query -W -f='${Status}' "$CURSOR_PACKAGE" 2>/dev/null |
        grep -q "install ok installed"; then

        success "Cursor está instalado."

        if command_exists cursor; then

            info "Ejecutable:"
            echo "  $(command -v cursor)"

        fi

    else

        error "Cursor no está instalado."

        info "Ejecuta:"
        echo "  ./14-cursor/01-install.sh"

        exit 1
    fi

    # ======================================================
    # Cursor Agent CLI
    # ======================================================

    step "Cursor Agent CLI"

    if command_exists "$CURSOR_CLI_COMMAND"; then

        success "Cursor Agent CLI está instalado."

        info "Versión:"
        echo "  $("$CURSOR_CLI_COMMAND" --version)"

    else

        info "Cursor Agent CLI no está instalado."

        info "Instalando Cursor Agent CLI."

        curl "$CURSOR_CLI_INSTALLER" -fsS | bash

        if command_exists "$CURSOR_CLI_COMMAND"; then

            success "Cursor Agent CLI instalado correctamente."

        else

            warning "Cursor Agent CLI fue instalado pero no está disponible en PATH."

            info "Puede ser necesario abrir una nueva terminal."

            info "Ruta esperada:"
            echo "  \$HOME/.local/bin"

        fi
    fi

    # ======================================================
    # Summary
    # ======================================================

    echo

    info "Resumen"

    echo
    echo "  Cursor:"
    echo "    Instalado"

    if command_exists cursor; then
        echo "    Ejecutable: $(command -v cursor)"
    fi

    echo
    echo "  Cursor Agent CLI:"

    if command_exists "$CURSOR_CLI_COMMAND"; then
        echo "    Instalado"
        echo "    Versión: $("$CURSOR_CLI_COMMAND" --version)"
    else
        echo "    Requiere nueva terminal"
    fi

    echo

    info "Login:"
    echo "  Abre Cursor y realiza el inicio de sesión manualmente."

    echo

    finish "Cursor configurado correctamente."
}

main
