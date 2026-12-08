#!/usr/bin/env bash

# ==========================================================
# Ubuntu Dev Setup - Bootstrap
# Prepara el repositorio antes de ejecutar la instalación.
# ==========================================================

if [[ -z "${BASH_VERSION:-}" ]]; then
    printf "[FAIL] Este script debe ejecutarse con Bash.\n" >&2
    exit 1
fi

set -Eeuo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

REQUIRED_FILES=(
    "lib/utils.sh"
    "lib/versions.sh"
    "user.conf"
    "install.sh"
)

main() {
    echo
    echo "=============================================="
    echo "     Ubuntu Dev Setup - Bootstrap"
    echo "=============================================="
    echo

    # 1. Validar archivos fundamentales
    for rel_path in "${REQUIRED_FILES[@]}"; do
        if [[ ! -f "$SCRIPT_DIR/$rel_path" ]]; then
            printf "[FAIL] Falta un archivo fundamental: %s\n" "$rel_path" >&2
            exit 1
        fi
    done

    # Cargar utilidades compartidas una vez verificadas
    PROJECT_ROOT="$SCRIPT_DIR"
    # shellcheck disable=SC1091
    source "$SCRIPT_DIR/lib/utils.sh"

    step "Validando configuración"

    if ! bash -n "$SCRIPT_DIR/user.conf"; then
        error "user.conf contiene errores de sintaxis."
        exit 1
    fi

    load_config
    require_var GIT_NAME
    require_var GIT_EMAIL
    success "user.conf cargado correctamente."

    # 2. Preparar permisos de ejecución
    step "Preparando permisos de ejecución"

    chmod +x "$SCRIPT_DIR/bootstrap.sh" "$SCRIPT_DIR/install.sh"

    if [[ -f "$SCRIPT_DIR/scripts/install-local-scripts.sh" ]]; then
        chmod +x "$SCRIPT_DIR/scripts/install-local-scripts.sh"
    fi

    local script_count=0
    while IFS= read -r -d '' script; do
        chmod +x "$script"
        ((script_count += 1))
    done < <(find "$SCRIPT_DIR" -maxdepth 2 -type f -path "$SCRIPT_DIR/[0-9][0-9]-*/*.sh" -print0)

    success "Permisos de ejecución preparados ($script_count scripts de módulos + scripts/install-local-scripts.sh + bootstrap.sh + install.sh)."

    # 3. Instrucciones claras
    echo
    info "Repositorio listo. Siguientes pasos recomendados:"
    echo
    echo "  1. Revisar configuración:   cat user.conf"
    echo "  2. Ver plan de instalación: ./install.sh --list"
    echo "  3. Ejecutar instalación:    ./install.sh"
    echo
    echo "  También puedes ejecutar módulos individuales, por ejemplo:"
    echo "    ./01-system/01-update.sh"

    finish "Bootstrap completado."
}

main "$@"
