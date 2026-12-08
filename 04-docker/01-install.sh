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
# Constants
# ==========================================================

DOCKER_KEYRING="${DOCKER_KEYRING:-/etc/apt/keyrings/docker.gpg}"
readonly DOCKER_GPG_URL="https://download.docker.com/linux/ubuntu/gpg"
# Huella oficial de "Docker Release (CE deb) <docker@docker.com>"
readonly DOCKER_GPG_FINGERPRINT="9DC858229FC7DD38854AE2D88D81803C0EBFCD88"
readonly DOCKER_REPO_URL="https://download.docker.com/linux/ubuntu"
DOCKER_REPO_DIR="${DOCKER_REPO_DIR:-/etc/apt/sources.list.d}"
DOCKER_REPO_FILE="${DOCKER_REPO_FILE:-${DOCKER_REPO_DIR}/docker.list}"

# Paquetes antiguos exclusivos de Docker (paquetes de Ubuntu/terceros)
readonly DOCKER_ONLY_CONFLICTS=(
    docker.io
    docker-doc
    docker-compose
    docker-compose-v2
    podman-docker
)

# Runtimes compartidos que pueden ser usados por Kubernetes u otros entornos
readonly SHARED_RUNTIME_CONFLICTS=(
    containerd
    runc
)

readonly PREREQ_PACKAGES=(
    ca-certificates
    curl
    gnupg
)

readonly DOCKER_PACKAGES=(
    docker-ce
    docker-ce-cli
    containerd.io
    docker-buildx-plugin
    docker-compose-plugin
)

# ==========================================================
# Helpers
# ==========================================================

get_ubuntu_codename() {
    local codename
    codename="$(
        # shellcheck disable=SC1091
        source /etc/os-release
        echo "${UBUNTU_CODENAME:-${VERSION_CODENAME:-}}"
    )"

    if [[ -z "$codename" ]]; then
        error "No se pudo detectar el codename de Ubuntu (UBUNTU_CODENAME / VERSION_CODENAME)."
        return 1
    fi

    echo "$codename"
}

is_pkg_installed() {
    local pkg="$1"
    local status
    status="$(LC_ALL=C dpkg-query -W -f='${Status}' "$pkg" 2>/dev/null || true)"
    [[ "$status" == "install ok installed" ]]
}

# Distingue el tipo real de instalación de Docker presente en el sistema:
#   docker_ce        -> Docker Engine oficial instalado (paquete docker-ce)
#   ubuntu_docker_io -> Paquete docker.io de los repositorios de Ubuntu
#   external_cli     -> Comando docker en PATH sin paquete docker-ce ni docker.io
#   not_installed    -> Instalación nueva
detect_docker_installation_state() {
    if is_pkg_installed docker-ce; then
        echo "docker_ce"
    elif is_pkg_installed docker.io; then
        echo "ubuntu_docker_io"
    elif command_exists docker; then
        echo "external_cli"
    else
        echo "not_installed"
    fi
}

get_installed_version() {
    local pkg="$1"
    if is_pkg_installed "$pkg"; then
        LC_ALL=C dpkg-query -W -f='${Version}' "$pkg" 2>/dev/null || true
    fi
}

get_candidate_version() {
    local pkg="$1"
    local candidate
    candidate="$(LC_ALL=C apt-cache policy "$pkg" 2>/dev/null | awk '/^[[:space:]]*Candidate:/ {print $2; exit}' || true)"

    if [[ -z "$candidate" || "$candidate" == "(none)" ]]; then
        echo ""
    else
        echo "$candidate"
    fi
}

# Verifica en la tabla de versiones de 'apt-cache policy' que la versión candidata
# exacta tiene como fuente efectiva inequívoca (mayor prioridad APT, sin empates
# con repositorios ajenos) el repositorio oficial de Docker.
is_candidate_from_docker_repo() {
    local pkg="$1"
    local candidate="$2"

    [[ -n "$candidate" ]] || return 1

    local policy_output
    if ! policy_output="$(LC_ALL=C apt-cache policy "$pkg" 2>/dev/null)"; then
        return 1
    fi

    awk -v cand="$candidate" -v repo_url="$DOCKER_REPO_URL" '
        /^[[:space:]]*Version table:/ { in_table = 1; next }
        !in_table { next }
        # Línea de versión: "     5:28.0.1... 500" o " *** 5:28.0.1... 500"
        /^[[:space:]]{1,5}(\*\*\*[[:space:]]+)?[^[:space:]]+[[:space:]]+[0-9]+/ {
            ver = ($1 == "***") ? $2 : $1
            matched_ver = (ver == cand)
            next
        }
        # Línea de origen indentada (>= 6 espacios): "        500 https://..."
        matched_ver && /^[[:space:]]{6,}[0-9]+[[:space:]]+/ {
            prio = $1 + 0
            origin = $2
            # /var/lib/dpkg/status indica estado local instalado, no un repositorio origen
            if (origin == "/var/lib/dpkg/status") {
                next
            }
            if (!has_max || prio > max_prio) {
                has_max = 1
                max_prio = prio
                docker_at_max = 0
                foreign_at_max = 0
            }
            if (prio == max_prio) {
                if (origin == repo_url || index(origin, repo_url "/") == 1) {
                    docker_at_max++
                } else {
                    foreign_at_max++
                }
            }
        }
        END {
            if (has_max && docker_at_max > 0 && foreign_at_max == 0) {
                exit 0
            }
            exit 1
        }
    ' <<< "$policy_output"
}

# Clasifica el estado de un paquete usando dpkg --compare-versions (nunca comparación de texto).
# Estados devueltos:
#   not_installed_no_candidate
#   not_installed
#   installed_no_candidate
#   upgrade_available
#   up_to_date
#   installed_newer_than_candidate
classify_package_status() {
    local installed="$1"
    local candidate="$2"

    if [[ -z "$installed" ]]; then
        if [[ -z "$candidate" ]]; then
            echo "not_installed_no_candidate"
        else
            echo "not_installed"
        fi
        return 0
    fi

    if [[ -z "$candidate" ]]; then
        echo "installed_no_candidate"
        return 0
    fi

    if dpkg --compare-versions "$installed" lt "$candidate"; then
        echo "upgrade_available"
    elif dpkg --compare-versions "$installed" eq "$candidate"; then
        echo "up_to_date"
    else
        echo "installed_newer_than_candidate"
    fi
}

# Valida que el keyring contiene EXACTAMENTE una clave primaria y que su huella
# coincide con la clave oficial de Docker (rechaza claves corruptas o adicionales).
is_valid_docker_gpg_key() {
    local key_file="$1"

    [[ -s "$key_file" ]] || return 1

    local gnupg_tmp
    gnupg_tmp="$(mktemp -d)"
    chmod 700 "$gnupg_tmp"

    local primary_fprs
    if ! primary_fprs="$(
        GNUPGHOME="$gnupg_tmp" gpg --batch --show-keys --with-colons "$key_file" 2>/dev/null \
            | awk -F: '
                $1 == "pub" { expect_primary_fpr = 1; next }
                $1 == "sub" { expect_primary_fpr = 0; next }
                $1 == "fpr" && expect_primary_fpr {
                    print toupper($10)
                    expect_primary_fpr = 0
                }
            '
    )"; then
        rm -rf "$gnupg_tmp"
        return 1
    fi

    rm -rf "$gnupg_tmp"

    local -a fprs=()
    local fpr
    while IFS= read -r fpr; do
        [[ -n "$fpr" ]] && fprs+=("$fpr")
    done <<< "$primary_fprs"

    [[ ${#fprs[@]} -eq 1 && "${fprs[0]}" == "$DOCKER_GPG_FINGERPRINT" ]]
}

remove_conflicting_packages() {
    local install_state="${1:-not_installed}"

    step "Comprobando paquetes antiguos o incompatibles de Docker"

    local -a found_docker_only=()
    local -a found_shared=()
    local pkg

    for pkg in "${DOCKER_ONLY_CONFLICTS[@]}"; do
        if is_pkg_installed "$pkg"; then
            found_docker_only+=("$pkg")
        fi
    done

    for pkg in "${SHARED_RUNTIME_CONFLICTS[@]}"; do
        if is_pkg_installed "$pkg"; then
            found_shared+=("$pkg")
        fi
    done

    if [[ ${#found_docker_only[@]} -eq 0 && ${#found_shared[@]} -eq 0 ]]; then
        success "No se encontraron paquetes incompatibles de Docker."
        return 0
    fi

    # 1) Docker CE ya instalado: modo reparación/actualización (no eliminar nada automáticamente)
    if [[ "$install_state" == "docker_ce" ]]; then
        if [[ ${#found_docker_only[@]} -gt 0 ]]; then
            warning "Se detectaron paquetes antiguos de Docker (${found_docker_only[*]}) junto a Docker CE."
            info "No se eliminan automáticamente durante una reparación/actualización; revísalos manualmente si procede."
        fi
        if [[ ${#found_shared[@]} -gt 0 ]]; then
            warning "Se detectaron runtimes compartidos instalados (${found_shared[*]})."
            info "No se eliminan porque pueden ser utilizados por Kubernetes u otros entornos de contenedores."
        fi
        return 0
    fi

    # 2) CLI externo de docker (snap/manual, sin docker-ce ni docker.io): detener siempre
    if [[ "$install_state" == "external_cli" ]]; then
        error "Se detectó un binario 'docker' externo que no proviene de 'docker-ce' ni 'docker.io'."
        error "No se eliminan paquetes ni se continúa automáticamente; resuelve su origen manualmente."
        return 1
    fi

    # 3) Fase de planificación y confirmaciones (transaccional: no elimina nada antes de confirmar todo)
    local -a to_remove=()
    if [[ ${#found_docker_only[@]} -gt 0 ]]; then
        to_remove+=("${found_docker_only[@]}")
    fi

    if [[ ${#found_shared[@]} -gt 0 ]]; then
        warning "Se detectaron paquetes de runtime compartidos instalados: ${found_shared[*]}"
        warning "Estos paquetes pueden ser utilizados por Kubernetes u otros entornos de contenedores y entran en conflicto con 'containerd.io'."

        if [[ ! -t 0 ]]; then
            error "Ejecución no interactiva: no se eliminarán '${found_shared[*]}' automáticamente."
            error "No se ha eliminado ningún paquete. Revísalos manualmente si deseas instalar Docker Engine."
            return 1
        fi

        local reply
        read -rp "¿Deseas eliminar '${found_shared[*]}' para continuar con la instalación de Docker? [s/N]: " reply

        if [[ "$reply" =~ ^[sSyY]$ ]]; then
            to_remove+=("${found_shared[@]}")
        else
            error "Operación cancelada por el usuario. No se ha eliminado ningún paquete."
            return 1
        fi
    fi

    # 4) Fase de ejecución (solo tras obtener todas las confirmaciones necesarias)
    if [[ ${#to_remove[@]} -gt 0 ]]; then
        if [[ "$install_state" == "ubuntu_docker_io" ]]; then
            warning "Migrando desde el paquete de Ubuntu (docker.io): eliminando ${to_remove[*]} (se conservan imágenes y volúmenes)."
        else
            warning "Eliminando paquetes incompatibles: ${to_remove[*]}"
        fi

        if ! sudo apt remove -y "${to_remove[@]}"; then
            error "Falló la eliminación de los paquetes incompatibles (${to_remove[*]}). Se detiene la migración."
            return 1
        fi

        success "Paquetes incompatibles eliminados correctamente."
    fi
}

ensure_prerequisites() {
    local -a missing=()
    local pkg
    for pkg in "${PREREQ_PACKAGES[@]}"; do
        if ! is_pkg_installed "$pkg"; then
            missing+=("$pkg")
        fi
    done

    if [[ ${#missing[@]} -eq 0 ]]; then
        success "Dependencias previas disponibles (${PREREQ_PACKAGES[*]})."
        return 0
    fi

    info "Instalando dependencias previas: ${missing[*]}..."
    sudo apt update
    sudo apt install -y "${missing[@]}"
    success "Dependencias previas instaladas."
}

_install_docker_gpg_key_step() {
    local tmp_dir="$1"
    local keyring_dir="$2"

    local raw_key="${tmp_dir}/docker.asc"
    local dearmored_key="${tmp_dir}/docker.gpg"

    if ! download_file "$DOCKER_GPG_URL" "$raw_key"; then
        error "Error al descargar la clave GPG oficial de Docker desde $DOCKER_GPG_URL."
        return 1
    fi

    if ! gpg --batch --dearmor -o "$dearmored_key" "$raw_key"; then
        error "Error al convertir la clave GPG de Docker con gpg --dearmor."
        return 1
    fi

    if ! is_valid_docker_gpg_key "$dearmored_key"; then
        error "La clave descargada no coincide exactamente con la clave primaria oficial de Docker ($DOCKER_GPG_FINGERPRINT)."
        error "Se aborta sin modificar $DOCKER_KEYRING."
        return 1
    fi

    # Escritura atómica en el mismo directorio/sistema de archivos que DOCKER_KEYRING
    if ! _DOCKER_STAGED_KEY="$(sudo mktemp "${keyring_dir}/.docker.gpg.XXXXXX")"; then
        error "No se pudo crear el archivo temporal de clave en $keyring_dir."
        return 1
    fi

    if ! sudo tee "$_DOCKER_STAGED_KEY" < "$dearmored_key" >/dev/null; then
        error "Error al escribir la clave GPG en $_DOCKER_STAGED_KEY."
        return 1
    fi

    if ! sudo chmod 0644 "$_DOCKER_STAGED_KEY"; then
        error "Error al aplicar permisos 0644 a $_DOCKER_STAGED_KEY."
        return 1
    fi

    if ! is_valid_docker_gpg_key "$_DOCKER_STAGED_KEY"; then
        error "Error de verificación sobre el archivo temporal en $_DOCKER_STAGED_KEY. Se aborta sin modificar $DOCKER_KEYRING."
        return 1
    fi

    if ! sudo mv -f "$_DOCKER_STAGED_KEY" "$DOCKER_KEYRING"; then
        error "Error al reemplazar atómicamente $DOCKER_KEYRING. Se conserva la clave anterior si existía."
        return 1
    fi

    _DOCKER_STAGED_KEY=""
    return 0
}

ensure_docker_gpg_key() {
    local keyring_dir
    keyring_dir="$(dirname "$DOCKER_KEYRING")"

    if ! sudo install -m 0755 -d "$keyring_dir"; then
        error "No se pudo preparar el directorio de keyrings $keyring_dir."
        return 1
    fi

    if is_valid_docker_gpg_key "$DOCKER_KEYRING"; then
        if ! sudo chmod 0644 "$DOCKER_KEYRING"; then
            error "No se pudieron aplicar permisos 0644 a $DOCKER_KEYRING."
            return 1
        fi
        success "Clave GPG oficial de Docker ya está instalada y verificada ($DOCKER_KEYRING)."
        return 0
    fi

    if [[ -e "$DOCKER_KEYRING" ]]; then
        warning "La clave existente en $DOCKER_KEYRING no es válida o contiene claves no autorizadas; se reemplazará."
    fi

    info "Descargando y verificando clave GPG oficial de Docker..."

    local tmp_dir
    tmp_dir="$(mktemp -d)"
    _DOCKER_STAGED_KEY=""

    local rc=0
    _install_docker_gpg_key_step "$tmp_dir" "$keyring_dir" || rc=$?

    rm -rf "$tmp_dir"
    local cleanup_rc=0
    if [[ -n "${_DOCKER_STAGED_KEY:-}" && -e "$_DOCKER_STAGED_KEY" ]]; then
        if ! sudo rm -f "$_DOCKER_STAGED_KEY"; then
            error "No se pudo eliminar el archivo temporal privilegiado: $_DOCKER_STAGED_KEY"
            cleanup_rc=1
        fi
    fi
    _DOCKER_STAGED_KEY=""

    if [[ "$rc" -ne 0 ]]; then
        return "$rc"
    fi

    if [[ "$cleanup_rc" -ne 0 ]]; then
        return "$cleanup_rc"
    fi

    success "Clave GPG oficial de Docker instalada y verificada en $DOCKER_KEYRING."
}

# Inspecciona un archivo de /etc/apt/sources.list.d/ (.list, .sources o .disabled)
# y clasifica su contenido respecto al repositorio oficial de Docker:
#   empty        -> sin entradas de repositorio (vacío o solo comentarios)
#   foreign_only -> solo contiene repositorios ajenos (no menciona Docker)
#   docker_only  -> contiene únicamente entradas del repositorio oficial de Docker
#   mixed        -> contiene entradas de Docker junto con repositorios ajenos
classify_repo_file() {
    local file="$1"

    local urls
    urls="$(
        grep -E '^[[:space:]]*#?[[:space:]]*(deb|deb-src|URIs:)' "$file" 2>/dev/null \
            | grep -oE 'https?://[^[:space:]]+' \
            | sed 's:/*$::' \
            | sort -u || true
    )"

    local has_docker=false
    local has_foreign=false
    local url
    while IFS= read -r url; do
        [[ -z "$url" ]] && continue
        if [[ "$url" == "$DOCKER_REPO_URL" ]]; then
            has_docker=true
        else
            has_foreign=true
        fi
    done <<< "$urls"

    if [[ "$has_docker" == true && "$has_foreign" == false ]]; then
        echo "docker_only"
    elif [[ "$has_docker" == true && "$has_foreign" == true ]]; then
        echo "mixed"
    elif [[ "$has_foreign" == true ]]; then
        echo "foreign_only"
    else
        echo "empty"
    fi
}

# Detecta y limpia configuraciones deshabilitadas o duplicadas de Docker
# sin tocar nunca repositorios ajenos ni archivos compartidos.
cleanup_docker_repo_conflicts() {
    local file base kind
    for file in "$DOCKER_REPO_DIR"/*; do
        [[ -f "$file" ]] || continue
        [[ "$file" == "$DOCKER_REPO_FILE" ]] && continue

        base="$(basename "$file")"
        case "$base" in
            *.list|*.sources|*.list.disabled|*.sources.disabled)
                ;;
            *)
                continue
                ;;
        esac

        kind="$(classify_repo_file "$file")"
        case "$kind" in
            empty|foreign_only)
                ;;
            docker_only)
                warning "Eliminando configuración duplicada o deshabilitada exclusiva de Docker: $file"
                if ! sudo rm -f "$file"; then
                    error "No se pudo eliminar la configuración duplicada de Docker: $file"
                    return 1
                fi
                ;;
            mixed)
                warning "El archivo $file mezcla el repositorio de Docker con otros repositorios ajenos."
                info "No se modifica automáticamente para proteger configuraciones ajenas; revísalo manualmente."
                ;;
        esac
    done
}

configure_docker_repo() {
    step "Verificando y configurando repositorio oficial de Docker"

    local arch codename
    arch="$(detect_arch)"
    codename="$(get_ubuntu_codename)"

    info "Arquitectura detectada: $arch"
    info "Codename de Ubuntu:     $codename"

    ensure_docker_gpg_key
    cleanup_docker_repo_conflicts

    local expected_line
    expected_line="deb [arch=${arch} signed-by=${DOCKER_KEYRING}] ${DOCKER_REPO_URL} ${codename} stable"

    if [[ -f "$DOCKER_REPO_FILE" ]]; then
        local target_kind
        target_kind="$(classify_repo_file "$DOCKER_REPO_FILE")"

        case "$target_kind" in
            mixed|foreign_only)
                error "El archivo $DOCKER_REPO_FILE contiene repositorios ajenos a Docker (clasificación: $target_kind)."
                error "Se aborta para evitar sobrescribir configuraciones ajenas; revisa $DOCKER_REPO_FILE manualmente."
                return 1
                ;;
            docker_only|empty)
                if [[ "$(cat "$DOCKER_REPO_FILE")" == "$expected_line" ]]; then
                    sudo chmod 0644 "$DOCKER_REPO_FILE"
                    success "Repositorio oficial de Docker ya configurado correctamente en $DOCKER_REPO_FILE."
                    return 0
                fi
                ;;
        esac
    fi

    info "Escribiendo configuración del repositorio en $DOCKER_REPO_FILE..."
    printf '%s\n' "$expected_line" | sudo tee "$DOCKER_REPO_FILE" >/dev/null
    sudo chmod 0644 "$DOCKER_REPO_FILE"
    success "Repositorio oficial de Docker configurado para '${codename}' (${arch})."
}

# Actualiza específicamente el repositorio oficial de Docker y verifica que no hubo
# errores en él (aislándolo de advertencias o fallos de otros repositorios del sistema).
update_docker_apt_index() {
    step "Actualizando índices del repositorio oficial de Docker"

    local update_output=""
    local rc=0
    update_output="$(
        LC_ALL=C sudo apt-get update \
            -o "Dir::Etc::sourcelist=${DOCKER_REPO_FILE}" \
            -o "Dir::Etc::sourceparts=-" \
            -o "APT::Get::List-Cleanup=0" 2>&1
    )" || rc=$?

    if [[ -n "$update_output" ]]; then
        echo "$update_output"
    fi

    if [[ "$rc" -ne 0 ]] || grep -Eq '^(Err:|E:)|does not have a Release file|NO_PUBKEY|Failed to fetch' <<< "$update_output"; then
        error "Falló la actualización del repositorio oficial de Docker ($DOCKER_REPO_FILE)."
        error "No se utilizarán índices antiguos para evaluar versiones candidatas."
        return 1
    fi

    success "Índices del repositorio oficial de Docker actualizados correctamente."
}

ensure_docker_service() {
    step "Verificando servicio Docker"

    if ! systemctl is-enabled --quiet docker; then
        info "Habilitando servicio Docker..."
        sudo systemctl enable docker
    fi

    if ! systemctl is-active --quiet docker; then
        info "Iniciando servicio Docker..."
        sudo systemctl start docker
    fi

    if systemctl is-active --quiet docker; then
        success "Servicio Docker habilitado y en ejecución."
    else
        error "El servicio Docker no quedó activo."
        return 1
    fi
}

# ==========================================================
# Main
# ==========================================================

main() {
    require_ubuntu
    require_command apt
    require_command apt-get
    require_command apt-cache
    require_command dpkg
    require_command dpkg-query
    require_command gpg
    require_command systemctl
    require_sudo

    step "Instalación y verificación de Docker"

    local install_state
    install_state="$(detect_docker_installation_state)"

    case "$install_state" in
        docker_ce)
            info "Docker CE ya está instalado ($(docker --version 2>/dev/null || echo 'paquete docker-ce presente')). Se verificará el repositorio oficial y las actualizaciones disponibles."
            ;;
        ubuntu_docker_io)
            warning "Se detectó Docker de Ubuntu (docker.io). Se preparará la migración a Docker CE oficial."
            ;;
        external_cli)
            error "Se detectó un binario 'docker' externo en $(command -v docker) que no pertenece a 'docker-ce' ni a 'docker.io'."
            error "Resuelve manualmente su origen (p. ej. Snap o instalación manual) antes de ejecutar este instalador."
            exit 1
            ;;
        not_installed)
            info "Docker no está instalado. Se realizará una instalación nueva desde el repositorio oficial."
            ;;
    esac

    remove_conflicting_packages "$install_state"
    ensure_prerequisites
    configure_docker_repo
    update_docker_apt_index

    step "Comprobando versiones instaladas frente a candidatas de APT"

    local -a packages_to_apply=()
    local repo_missing_candidate=false
    local has_newer_installed=false
    local pkg installed candidate status

    for pkg in "${DOCKER_PACKAGES[@]}"; do
        installed="$(get_installed_version "$pkg")"
        candidate="$(get_candidate_version "$pkg")"
        status="$(classify_package_status "$installed" "$candidate")"

        case "$status" in
            not_installed_no_candidate)
                error "${pkg}: no instalado y sin candidato en APT (repositorio no accesible o codename no soportado)."
                repo_missing_candidate=true
                ;;
            not_installed)
                if ! is_candidate_from_docker_repo "$pkg" "$candidate"; then
                    error "${pkg}: la candidata (${candidate}) NO procede del repositorio oficial ${DOCKER_REPO_URL}."
                    repo_missing_candidate=true
                else
                    info "${pkg}: no instalado → candidata oficial ${candidate}"
                    packages_to_apply+=("$pkg")
                fi
                ;;
            installed_no_candidate)
                error "${pkg}: instalado (${installed}), pero sin candidato disponible en APT."
                repo_missing_candidate=true
                ;;
            upgrade_available)
                if ! is_candidate_from_docker_repo "$pkg" "$candidate"; then
                    error "${pkg}: la candidata (${candidate}) NO procede del repositorio oficial ${DOCKER_REPO_URL}."
                    repo_missing_candidate=true
                else
                    warning "${pkg}: actualización oficial disponible (${installed} → ${candidate})"
                    packages_to_apply+=("$pkg")
                fi
                ;;
            up_to_date)
                if ! is_candidate_from_docker_repo "$pkg" "$candidate"; then
                    error "${pkg}: versión instalada (${installed}) coincide con la candidata, pero la fuente efectiva NO es el repositorio oficial ${DOCKER_REPO_URL}."
                    repo_missing_candidate=true
                else
                    success "${pkg}: instalado y actualizado desde repositorio oficial (${installed})"
                fi
                ;;
            installed_newer_than_candidate)
                warning "${pkg}: versión instalada (${installed}) superior a la candidata en APT (${candidate}); se conserva sin degradar."
                has_newer_installed=true
                ;;
        esac
    done

    if [[ "$repo_missing_candidate" == true ]]; then
        error "APT no dispone de candidato válido para uno o más paquetes de Docker."
        error "Comprueba que $DOCKER_REPO_FILE sea accesible y que el codename de Ubuntu esté soportado por Docker."
        exit 1
    fi

    if [[ ${#packages_to_apply[@]} -gt 0 ]]; then
        step "Instalando / actualizando paquetes de Docker"
        info "Paquetes a instalar o actualizar: ${packages_to_apply[*]}"
        sudo apt install -y "${packages_to_apply[@]}"
        success "Paquetes de Docker instalados/actualizados correctamente."
    elif [[ "$has_newer_installed" == true ]]; then
        warning "No hay actualizaciones pendientes, pero uno o más paquetes tienen instalada una versión superior a la candidata en APT."
    else
        success "Todos los paquetes de Docker están instalados y actualizados. No es necesario reinstalar."
    fi

    ensure_docker_service

    echo
    step "Versiones instaladas"
    docker --version
    docker compose version

    finish "Docker verificado y listo."
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    main "$@"
fi
