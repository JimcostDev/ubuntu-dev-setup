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

install_go_tarball() {
    local tarball_path="$1"

    info "Eliminando instalaciones anteriores..."
    sudo rm -rf /usr/local/go

    info "Instalando Go en /usr/local/go..."
    sudo tar -C /usr/local -xzf "$tarball_path"
}

verify_installation() {
    local expected_version="$1"

    if [[ -x /usr/local/go/bin/go ]] && /usr/local/go/bin/go version | grep -qw "go${expected_version}"; then
        success "Go ${expected_version} instalado correctamente."
    else
        error "La instalación de Go ${expected_version} ha fallado."
        exit 1
    fi
}

# ==========================================================
# Main
# ==========================================================

main() {
    require_command curl
    require_command tar
    require_command sha256sum

    step "Instalando Go"

    local requested_version="${GO_VERSION:-latest}"
    local requested_arch="${GO_ARCH:-auto}"

    info "Resolviendo versión de Go (configurado: ${requested_version}, arquitectura: ${requested_arch})..."

    local release_info
    release_info="$(resolve_go_release "$requested_version" "$requested_arch")"

    local resolved_version go_tarball go_sha256
    IFS='|' read -r resolved_version go_tarball go_sha256 <<< "$release_info"

    info "Versión seleccionada: Go ${resolved_version} (${go_tarball})"

    if command_exists go && go version | grep -qw "go${resolved_version}"; then
        warning "Go ${resolved_version} ya está instalado. Omitiendo."
        return 0
    fi

    if [[ -x /usr/local/go/bin/go ]] && /usr/local/go/bin/go version | grep -qw "go${resolved_version}"; then
        warning "Go ${resolved_version} ya está instalado en /usr/local/go. Omitiendo."
        return 0
    fi

    require_sudo

    local tmp_dir
    tmp_dir="$(mktemp -d)"
    trap 'rm -rf "${tmp_dir:-}"' EXIT

    local go_url="https://go.dev/dl/${go_tarball}"
    local tarball_path="${tmp_dir}/${go_tarball}"

    download_file "$go_url" "$tarball_path"
    verify_sha256 "$tarball_path" "$go_sha256"

    install_go_tarball "$tarball_path"
    verify_installation "$resolved_version"
}

main
