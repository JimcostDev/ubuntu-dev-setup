#!/usr/bin/env bash

# ==========================================================
# Ubuntu Dev Setup
# Shared utility functions
# ==========================================================

if [[ -n "${_UBUNTU_DEV_SETUP_UTILS_LOADED:-}" ]]; then
    return 0
fi
readonly _UBUNTU_DEV_SETUP_UTILS_LOADED=1

set -Eeuo pipefail

# ==========================================================
# Colors
# ==========================================================

readonly GREEN="\033[0;32m"
readonly RED="\033[0;31m"
readonly YELLOW="\033[1;33m"
readonly BLUE="\033[0;34m"
readonly CYAN="\033[0;36m"
readonly NC="\033[0m"

# ==========================================================
# Output
# ==========================================================

print_line() {
    printf "%b\n" "${CYAN}====================================================${NC}"
}

step() {
    echo
    print_line
    printf "${CYAN}%s${NC}\n" "$1"
    print_line
}

info() {
    printf "%b\n" "${BLUE}[INFO]${NC} $1"
}

success() {
    printf "%b\n" "${GREEN}[ OK ]${NC} $1"
}

warning() {
    printf "%b\n" "${YELLOW}[WARN]${NC} $1"
}

error() {
    printf "%b\n" "${RED}[FAIL]${NC} $1" >&2
}

finish() {
    echo
    success "$1"
}

# ==========================================================
# Helpers
# ==========================================================

command_exists() {
    command -v "$1" >/dev/null 2>&1
}

file_exists() {
    [[ -f "$1" ]]
}

directory_exists() {
    [[ -d "$1" ]]
}

append_line_if_missing() {
    local line="$1"
    local file="$2"

    touch "$file"
    grep -qxF "$line" "$file" 2>/dev/null || echo "$line" >> "$file"
}

replace_or_append() {
    local pattern="$1"
    local newline="$2"
    local file="$3"

    touch "$file"
    if grep -Eq "$pattern" "$file" 2>/dev/null; then
        sed -Ei "s|$pattern.*|$newline|" "$file"
    else
        echo "$newline" >> "$file"
    fi
}

fetch_url() {
    local url="$1"

    require_command curl

    curl -fsSL \
        --connect-timeout 15 \
        --max-time 60 \
        --retry 3 \
        --retry-delay 2 \
        -H "User-Agent: ubuntu-dev-setup" \
        "$url"
}

download_file() {
    local url="$1"
    local output="$2"

    require_command curl

    info "Descargando $(basename "$output")..."

    curl --progress-bar -fSL \
        --connect-timeout 15 \
        --retry 3 \
        --retry-delay 2 \
        "$url" \
        -o "$output"
}

verify_sha256() {
    local file="$1"
    local expected="$2"

    require_command sha256sum

    if [[ -z "$expected" ]]; then
        error "No se proporcionó un hash SHA-256 válido para verificar $(basename "$file")."
        return 1
    fi

    local actual
    actual="$(sha256sum "$file" | awk '{print $1}')"

    if [[ "$actual" != "$expected" ]]; then
        error "Fallo de integridad SHA-256 en $(basename "$file")."
        error "Esperado: $expected"
        error "Obtenido: $actual"
        return 1
    fi

    success "Integridad SHA-256 verificada para $(basename "$file")."
}

detect_arch() {
    if command_exists dpkg; then
        dpkg --print-architecture
    else
        case "$(uname -m)" in
            x86_64)  echo "amd64" ;;
            aarch64) echo "arm64" ;;
            *)       uname -m ;;
        esac
    fi
}

# ==========================================================
# Shell
# ==========================================================

get_shell_profile() {
    if [[ "${SHELL:-}" == */zsh ]]; then
        echo "$HOME/.zshrc"
    else
        echo "$HOME/.profile"
    fi
}

# ==========================================================
# Configuration
# ==========================================================

PROJECT_ROOT="${PROJECT_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
CONFIG_FILE="${CONFIG_FILE:-$PROJECT_ROOT/user.conf}"

load_config() {
    if [[ ! -f "$CONFIG_FILE" ]]; then
        error "No se encontró user.conf en $CONFIG_FILE"
        exit 1
    fi

    # shellcheck disable=SC1090
    source "$CONFIG_FILE"
}

require_var() {
    local var_name="$1"
    local value="${!var_name:-}"

    if [[ -z "$value" ]]; then
        error "La variable requerida '$var_name' no está definida en user.conf."
        exit 1
    fi
}

# ==========================================================
# Validation
# ==========================================================

require_sudo() {
    require_command sudo

    info "Solicitando permisos de administrador..."

    sudo -v
}

require_command() {
    if ! command_exists "$1"; then
        error "No se encontró el comando '$1'."
        exit 1
    fi
}

require_ubuntu() {
    if [[ ! -f /etc/os-release ]]; then
        error "Sistema operativo no soportado."
        exit 1
    fi

    # shellcheck disable=SC1091
    source /etc/os-release

    if [[ "${ID:-}" != "ubuntu" ]]; then
        error "Este proyecto solo es compatible con Ubuntu."
        exit 1
    fi
}

# ==========================================================
# Information
# ==========================================================

print_version() {
    local cmd="$1"

    require_command "$cmd"

    echo
    info "$cmd"

    "$cmd" --version | head -n 1
}
