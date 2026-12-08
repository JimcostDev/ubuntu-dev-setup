#!/usr/bin/env bash

# ==========================================================
# Ubuntu Dev Setup - Main Installer
# ==========================================================

set -Eeuo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$SCRIPT_DIR"

# shellcheck disable=SC1091
source "$PROJECT_ROOT/lib/utils.sh"

# Módulos que requieren intervención manual, hardware o sesión gráfica
readonly MANUAL_MODULES=(
    "12-obs"
    "13-gnome"
)

# Scripts interactivos que se omiten en la ejecución automática
readonly MANUAL_SCRIPTS=(
    "02-git/02-ssh.sh"
)

# Instalador de utilidades personales locales (~/.local/bin + ~/.bashrc)
readonly LOCAL_SCRIPTS_INSTALLER="scripts/install-local-scripts.sh"

DRY_RUN=false
LIST_ONLY=false
CURRENT_MODULE=""
CURRENT_SCRIPT=""

on_error() {
    local exit_code="$?"
    echo
    if [[ -n "$CURRENT_SCRIPT" ]]; then
        error "La instalación se detuvo con código $exit_code en el módulo '$CURRENT_MODULE' (script: $CURRENT_SCRIPT)."
    else
        error "La instalación se detuvo con código $exit_code durante la fase inicial."
    fi
    exit "$exit_code"
}

trap on_error ERR

usage() {
    cat <<'EOF'
Uso: ./install.sh [opción]

Opciones:
  --list      Muestra los módulos y scripts en orden de ejecución sin ejecutar nada.
  --dry-run   Valida requisitos y muestra el plan de ejecución sin instalar nada.
  -h, --help  Muestra esta ayuda.
EOF
}

is_in_list() {
    local needle="$1"
    shift
    local item
    for item in "$@"; do
        if [[ "$item" == "$needle" ]]; then
            return 0
        fi
    done
    return 1
}

parse_args() {
    while [[ $# -gt 0 ]]; do
        case "$1" in
            --dry-run)
                DRY_RUN=true
                ;;
            --list)
                LIST_ONLY=true
                ;;
            -h|--help)
                usage
                exit 0
                ;;
            *)
                error "Opción no reconocida: $1"
                usage
                exit 1
                ;;
        esac
        shift
    done
}

discover_modules() {
    local dir
    local name
    for dir in "$PROJECT_ROOT"/[0-9][0-9]-*; do
        [[ -d "$dir" ]] || continue
        name="$(basename "$dir")"
        echo "$name"
    done | sort
}

main() {
    parse_args "$@"

    step "Ubuntu Dev Setup"

    if [[ "$LIST_ONLY" == true ]]; then
        info "Módulos detectados en $PROJECT_ROOT:"
        echo
        local module
        while IFS= read -r module; do
            [[ -z "$module" ]] && continue
            if is_in_list "$module" "${MANUAL_MODULES[@]}"; then
                echo "  [MANUAL] $module/"
                continue
            fi
            echo "  [AUTO]   $module/"
            local script
            for script in "$PROJECT_ROOT/$module"/*.sh; do
                [[ -f "$script" ]] || continue
                local rel="${module}/$(basename "$script")"
                if is_in_list "$rel" "${MANUAL_SCRIPTS[@]}"; then
                    echo "             - $(basename "$script") [MANUAL]"
                else
                    echo "             - $(basename "$script")"
                fi
            done
        done < <(discover_modules)
        if [[ -f "$PROJECT_ROOT/$LOCAL_SCRIPTS_INSTALLER" ]]; then
            echo "  [AUTO]   scripts/"
            echo "             - $(basename "$LOCAL_SCRIPTS_INSTALLER")"
        fi
        echo
        finish "Listado completado."
        return 0
    fi

    # 1. Validación inicial
    step "Validando requisitos previos"

    require_ubuntu
    require_command bash
    require_command curl
    require_command apt

    load_config
    require_var GIT_NAME
    require_var GIT_EMAIL

    success "Sistema Ubuntu y configuración validados."

    if [[ "$DRY_RUN" != true ]]; then
        require_sudo
    else
        warning "Modo --dry-run activo: no se ejecutarán instalaciones ni cambios en el sistema."
    fi

    # 2. Ejecución ordenada de módulos
    local -a executed_modules=()
    local -a skipped_modules=()
    local module

    while IFS= read -r module; do
        [[ -z "$module" ]] && continue

        if is_in_list "$module" "${MANUAL_MODULES[@]}"; then
            skipped_modules+=("$module")
            info "Omitiendo módulo manual: $module"
            continue
        fi

        CURRENT_MODULE="$module"
        step "Módulo: $module"

        local script
        for script in "$PROJECT_ROOT/$module"/*.sh; do
            [[ -f "$script" ]] || continue

            local script_name
            script_name="$(basename "$script")"
            local rel="${module}/${script_name}"

            if is_in_list "$rel" "${MANUAL_SCRIPTS[@]}"; then
                info "Omitiendo script interactivo: $rel"
                continue
            fi

            CURRENT_SCRIPT="$rel"

            if [[ "$DRY_RUN" == true ]]; then
                info "[DRY-RUN] Ejecutaría: $rel"
            else
                info "Ejecutando $rel"
                bash "$script"
            fi
        done

        executed_modules+=("$module")
        CURRENT_SCRIPT=""
    done < <(discover_modules)

    if [[ -f "$PROJECT_ROOT/$LOCAL_SCRIPTS_INSTALLER" ]]; then
        CURRENT_MODULE="scripts"
        CURRENT_SCRIPT="$LOCAL_SCRIPTS_INSTALLER"
        step "Módulo: scripts (utilidades Git locales)"

        if [[ "$DRY_RUN" == true ]]; then
            info "[DRY-RUN] Ejecutaría: $LOCAL_SCRIPTS_INSTALLER"
        else
            info "Ejecutando $LOCAL_SCRIPTS_INSTALLER"
            bash "$PROJECT_ROOT/$LOCAL_SCRIPTS_INSTALLER"
        fi

        executed_modules+=("scripts")
        CURRENT_SCRIPT=""
    fi

    CURRENT_MODULE=""

    # 3. Resumen final
    step "Resumen de instalación"

    info "Módulos procesados (${#executed_modules[@]}):"
    local m
    for m in "${executed_modules[@]}"; do
        echo "  - $m"
    done

    if [[ ${#skipped_modules[@]} -gt 0 ]]; then
        echo
        info "Módulos manuales omitidos (${#skipped_modules[@]}):"
        for m in "${skipped_modules[@]}"; do
            echo "  - $m"
        done
    fi

    echo
    step "Pasos manuales pendientes"
    info "Para completar la puesta a punto del entorno, realiza los siguientes pasos:"
    echo "  1. Ejecuta ./02-git/02-ssh.sh para generar/registrar tu clave SSH en GitHub."
    echo "  2. Cierra sesión y vuelve a entrar (logout/login) para aplicar el grupo 'docker'."
    echo "  3. Ejecuta ./12-obs/ si deseas instalar OBS y restaurar tu backup."
    echo "  4. Ejecuta ./13-gnome/ desde una sesión gráfica en GNOME para aplicar los atajos."
    echo "  5. Recarga tu terminal o ejecuta 'source ~/.bashrc' y 'source ~/.profile' para aplicar alias y PATH."

    if [[ "$DRY_RUN" == true ]]; then
        finish "Simulación (--dry-run) finalizada correctamente."
    else
        finish "Ubuntu Dev Setup finalizado correctamente."
    fi
}

main "$@"
