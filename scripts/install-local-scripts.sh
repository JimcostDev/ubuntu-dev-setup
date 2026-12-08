#!/usr/bin/env bash

# ==========================================================
# Ubuntu Dev Setup - Install Local Git Utility Scripts
# Instala get_diff.py y git_cleanup_branches.py en ~/.local/bin
# y configura sus alias en ~/.bashrc de forma idempotente.
# ==========================================================

set -Eeuo pipefail

# ==========================================================
# Paths
# ==========================================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"

# ==========================================================
# Load shared utilities
# ==========================================================

# shellcheck disable=SC1091
source "$PROJECT_ROOT/lib/utils.sh"

# ==========================================================
# Configuration
# ==========================================================

readonly TARGET_BIN_DIR="$HOME/.local/bin"
readonly BASHRC_FILE="$HOME/.bashrc"

readonly BLOCK_START="# >>> ubuntu-dev-setup: git utilities >>>"
readonly BLOCK_END="# <<< ubuntu-dev-setup: git utilities <<<"

readonly MANAGED_SCRIPTS=(
    "get_diff.py"
    "git_cleanup_branches.py"
)

# ==========================================================
# Functions
# ==========================================================

render_alias_block() {
    cat <<EOF
${BLOCK_START}
# Git Diff
alias gdiff='python3 "\$HOME/.local/bin/get_diff.py"'

# Git: limpieza de ramas fusionadas
alias gclean='python3 "\$HOME/.local/bin/git_cleanup_branches.py"'
alias gcleanf='python3 "\$HOME/.local/bin/git_cleanup_branches.py" --fetch'
alias gcleanx='python3 "\$HOME/.local/bin/git_cleanup_branches.py" --execute'
${BLOCK_END}
EOF
}

validate_sources() {
    local script_name
    for script_name in "${MANAGED_SCRIPTS[@]}"; do
        if [[ ! -f "$SCRIPT_DIR/$script_name" ]]; then
            error "No se encontró el script requerido: $SCRIPT_DIR/$script_name"
            exit 1
        fi
    done
}

install_scripts() {
    step "Instalando scripts personales en $TARGET_BIN_DIR"

    mkdir -p "$TARGET_BIN_DIR"

    local script_name
    for script_name in "${MANAGED_SCRIPTS[@]}"; do
        local src="$SCRIPT_DIR/$script_name"
        local dst="$TARGET_BIN_DIR/$script_name"

        if [[ -f "$dst" ]]; then
            info "Actualizando $dst..."
        else
            info "Copiando $script_name a $TARGET_BIN_DIR..."
        fi

        cp "$src" "$dst"
        chmod 755 "$dst"
        success "Instalado: $dst"
    done
}

configure_bashrc_aliases() {
    step "Configurando alias en $BASHRC_FILE"

    touch "$BASHRC_FILE"

    local tmp_file
    tmp_file="$(mktemp)"
    trap 'rm -f "${tmp_file:-}"' RETURN

    if grep -qxF "$BLOCK_START" "$BASHRC_FILE" && grep -qxF "$BLOCK_END" "$BASHRC_FILE"; then
        info "Bloque de alias existente detectado; actualizando en su lugar..."

        local block_content
        block_content="$(render_alias_block)"

        awk -v start="$BLOCK_START" -v end="$BLOCK_END" -v repl="$block_content" '
            $0 == start {
                print repl
                in_block = 1
                next
            }
            $0 == end && in_block {
                in_block = 0
                next
            }
            !in_block {
                print
            }
        ' "$BASHRC_FILE" > "$tmp_file"

        mv "$tmp_file" "$BASHRC_FILE"
        success "Bloque de alias actualizado en $BASHRC_FILE."
    else
        info "Añadiendo bloque de alias al final de $BASHRC_FILE..."

        cp "$BASHRC_FILE" "$tmp_file"

        if [[ -s "$tmp_file" ]]; then
            # Asegurar salto de línea previo antes del nuevo bloque
            if [[ -n "$(tail -c 1 "$tmp_file")" ]]; then
                printf '\n' >> "$tmp_file"
            fi
            printf '\n' >> "$tmp_file"
        fi

        render_alias_block >> "$tmp_file"
        mv "$tmp_file" "$BASHRC_FILE"
        success "Bloque de alias añadido en $BASHRC_FILE."
    fi
}

# ==========================================================
# Main
# ==========================================================

main() {
    validate_sources
    install_scripts
    configure_bashrc_aliases

    echo
    info "Alias configurados:"
    echo "  gdiff   → get_diff.py"
    echo "  gclean  → git_cleanup_branches.py (dry-run)"
    echo "  gcleanf → git_cleanup_branches.py --fetch"
    echo "  gcleanx → git_cleanup_branches.py --execute"

    echo
    warning "Para cargar los alias en la terminal actual, ejecuta:"
    echo "  source ~/.bashrc"

    finish "Scripts personales instalados correctamente."
}

main "$@"
