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

# shellcheck disable=SC1091
source "$PROJECT_ROOT/lib/utils.sh"

load_config

# ==========================================================
# Helpers
# ==========================================================

# Filtra únicamente líneas reales de paquetes pendientes de 'LC_ALL=C apt list --upgradable'
# sin depender de eliminar a ciegas la primera línea (maneja salida vacía o avisos de APT).
filter_upgradable_packages() {
    local raw_output="$1"
    [[ -n "$raw_output" ]] || return 0
    grep -E '^[^[:space:]]+/[^[:space:]]+[[:space:]]+.*\[upgradable from:' <<< "$raw_output" || true
}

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

    local apt_list_output
    if ! apt_list_output="$(LC_ALL=C apt list --upgradable 2>/dev/null)"; then
        error "No se pudo consultar la lista de paquetes pendientes ('apt list --upgradable' falló)."
        exit 1
    fi

    local pending
    pending="$(filter_upgradable_packages "$apt_list_output")"

    if [[ -n "$pending" ]]; then
        echo
        warning "Actualización general finalizada, pero quedan paquetes pendientes (pueden estar retenidos por phased updates, dependencias o bloqueos manuales):"
        echo "$pending"
        info "No se fuerzan actualizaciones retenidas automáticamente."
    else
        success "Sistema actualizado correctamente. No quedan paquetes pendientes."
    fi
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    main "$@"
fi
