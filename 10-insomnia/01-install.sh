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
# Main
# ==========================================================

main() {
    require_command curl
    require_command dpkg-deb
    require_command apt

    step "Instalando Insomnia"

    if command_exists insomnia; then
        warning "Insomnia ya está instalado."
        insomnia --version || true
        finish "Insomnia ya estaba instalado."
        return 0
    fi

    local requested_version="${INSOMNIA_VERSION:-latest}"
    info "Resolviendo versión de Insomnia (configurado: ${requested_version})..."

    local release_info
    release_info="$(resolve_insomnia_release "$requested_version")"

    local resolved_version insomnia_url
    IFS='|' read -r resolved_version insomnia_url <<< "$release_info"

    info "Versión seleccionada: Insomnia ${resolved_version}"

    require_sudo

    local tmp_dir
    tmp_dir="$(mktemp -d)"
    trap 'rm -rf "${tmp_dir:-}"' EXIT

    local download_path="${tmp_dir}/Insomnia.Core-${resolved_version}.deb"

    step "Descargando Insomnia ${resolved_version}"

    download_file "$insomnia_url" "$download_path"

    # Nota: Kong/insomnia no publica un archivo SHA256SUMS junto a sus .deb en GitHub Releases.
    # Se confía en HTTPS sobre GitHub Releases y se valida la estructura del paquete .deb.
    if [[ ! -s "$download_path" ]] || ! dpkg-deb --info "$download_path" >/dev/null 2>&1; then
        error "El archivo descargado no es un paquete .deb válido: $download_path"
        exit 1
    fi

    success "Paquete .deb descargado y validado."

    step "Instalando Insomnia ${resolved_version}"

    sudo apt install -y "$download_path"

    success "Insomnia instalado."

    finish "Instalación de Insomnia completada."
}

main
