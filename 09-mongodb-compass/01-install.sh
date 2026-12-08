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
    require_command dpkg
    require_command dpkg-deb
    require_command apt

    step "Instalando MongoDB Compass"

    if command_exists mongodb-compass; then
        warning "MongoDB Compass ya está instalado."
        mongodb-compass --version || true
        finish "MongoDB Compass ya estaba instalado."
        return 0
    fi

    local requested_version="${MONGODB_COMPASS_VERSION:-latest}"
    info "Resolviendo versión de MongoDB Compass (configurado: ${requested_version})..."

    local release_info
    release_info="$(resolve_mongodb_compass_release "$requested_version")"

    local resolved_version compass_url
    IFS='|' read -r resolved_version compass_url <<< "$release_info"

    info "Versión seleccionada: MongoDB Compass ${resolved_version}"

    require_sudo

    local tmp_dir
    tmp_dir="$(mktemp -d)"
    trap 'rm -rf "${tmp_dir:-}"' EXIT

    local download_path="${tmp_dir}/mongodb-compass_${resolved_version}.deb"

    step "Descargando MongoDB Compass ${resolved_version}"

    download_file "$compass_url" "$download_path"

    # Nota: MongoDB Compass no publica archivos .sha256 independientes junto a sus .deb.
    # Se confía en HTTPS sobre el origen oficial y se valida la estructura del paquete .deb.
    if [[ ! -s "$download_path" ]] || ! dpkg-deb --info "$download_path" >/dev/null 2>&1; then
        error "El archivo descargado no es un paquete .deb válido: $download_path"
        exit 1
    fi

    success "Paquete .deb descargado y validado."

    step "Instalando MongoDB Compass ${resolved_version}"

    sudo apt install -y "$download_path"

    success "MongoDB Compass instalado."

    finish "Instalación de MongoDB Compass completada."
}

main
