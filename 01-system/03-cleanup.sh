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
    require_command apt-get

    step "Limpiando caché de APT"

    sudo apt autoclean

    step "Revisando paquetes huérfanos (autoremove)"

    local removable
    removable="$(apt-get --dry-run autoremove 2>/dev/null | awk '/^Remv / {print "  - " $2}')"

    if [[ -z "$removable" ]]; then
        success "No hay paquetes innecesarios para eliminar."
        return 0
    fi

    warning "APT propone eliminar los siguientes paquetes:"
    echo "$removable"
    echo

    if [[ ! -t 0 ]]; then
        warning "Ejecución no interactiva: se omite 'apt autoremove' para evitar eliminaciones sin revisión."
        info "Revisa y ejecuta manualmente si procede: sudo apt autoremove"
        return 0
    fi

    local reply
    read -rp "¿Deseas eliminar estos paquetes con 'sudo apt autoremove'? [s/N]: " reply

    if [[ "$reply" =~ ^[sSyY]$ ]]; then
        sudo apt autoremove
        success "Paquetes innecesarios eliminados."
    else
        info "Se omitió 'apt autoremove'. No se eliminó ningún paquete."
    fi
}

main
