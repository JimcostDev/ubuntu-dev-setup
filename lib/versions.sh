#!/usr/bin/env bash

# ==========================================================
# Ubuntu Dev Setup
# Dynamic & pinned version resolution helpers
# ==========================================================

if [[ -n "${_UBUNTU_DEV_SETUP_VERSIONS_LOADED:-}" ]]; then
    return 0
fi
readonly _UBUNTU_DEV_SETUP_VERSIONS_LOADED=1

set -Eeuo pipefail

# ==========================================================
# Official metadata endpoints (overridable for testing)
# ==========================================================

GO_DL_API_URL="${GO_DL_API_URL:-https://go.dev/dl/?mode=json}"
GO_DL_ALL_API_URL="${GO_DL_ALL_API_URL:-https://go.dev/dl/?mode=json&include=all}"
COMPASS_RELEASES_API_URL="${COMPASS_RELEASES_API_URL:-https://api.github.com/repos/mongodb-js/compass/releases?per_page=30}"
INSOMNIA_RELEASES_API_URL="${INSOMNIA_RELEASES_API_URL:-https://api.github.com/repos/Kong/insomnia/releases?per_page=30}"
NVM_RELEASES_API_URL="${NVM_RELEASES_API_URL:-https://api.github.com/repos/nvm-sh/nvm/releases/latest}"

# ==========================================================
# Validation
# ==========================================================

# Accepts only stable numeric versions like 1.24 or 1.24.2 (rejects beta/alpha/rc/nightly).
is_valid_stable_version() {
    local version="$1"
    [[ "$version" =~ ^[0-9]+\.[0-9]+(\.[0-9]+)?$ ]]
}

# ==========================================================
# Go (https://go.dev/dl/?mode=json)
# Returns: VERSION|FILENAME|SHA256
# ==========================================================

resolve_go_release() {
    local requested="${1:-latest}"
    local go_arch="${2:-auto}"

    require_command python3

    if [[ "$go_arch" == "auto" ]]; then
        go_arch="linux-$(detect_arch)"
    fi

    local os="${go_arch%%-*}"
    local arch="${go_arch#*-}"
    local api_url="$GO_DL_API_URL"

    if [[ "$requested" != "latest" ]]; then
        requested="${requested#go}"
        if ! is_valid_stable_version "$requested"; then
            error "Versión de Go inválida o no estable: '$requested'."
            return 1
        fi
        api_url="$GO_DL_ALL_API_URL"
    fi

    local payload
    if ! payload="$(fetch_url "$api_url")"; then
        error "No se pudo consultar la API oficial de descargas de Go ($api_url)."
        return 1
    fi

    if [[ -z "$payload" ]]; then
        error "Respuesta vacía de la API oficial de descargas de Go."
        return 1
    fi

    local py_script
    py_script='
import json, re, sys

requested, target_os, target_arch = sys.argv[1], sys.argv[2], sys.argv[3]
stable_re = re.compile(r"^go([0-9]+\.[0-9]+(?:\.[0-9]+)?)$")

try:
    releases = json.load(sys.stdin)
except Exception as exc:
    sys.stderr.write(f"JSON inválido de Go API: {exc}\n")
    sys.exit(1)

if not isinstance(releases, list):
    sys.stderr.write("Formato inesperado en Go API.\n")
    sys.exit(1)

for rel in releases:
    if not isinstance(rel, dict):
        continue
    ver_raw = str(rel.get("version", ""))
    match = stable_re.match(ver_raw)
    if not match:
        continue
    ver = match.group(1)

    if requested == "latest":
        if not rel.get("stable", False):
            continue
    else:
        if ver != requested:
            continue

    for f in rel.get("files", []):
        if (
            f.get("kind") == "archive"
            and f.get("os") == target_os
            and f.get("arch") == target_arch
            and str(f.get("filename", "")).endswith(".tar.gz")
        ):
            filename = f["filename"]
            sha256 = str(f.get("sha256", "")).strip()
            if not re.fullmatch(r"[0-9a-fA-F]{64}", sha256):
                sys.stderr.write(f"SHA-256 inválido para {filename}.\n")
                sys.exit(1)
            print(f"{ver}|{filename}|{sha256}")
            sys.exit(0)

sys.stderr.write(
    f"No se encontró una publicación estable de Go para {requested!r} ({target_os}-{target_arch}).\n"
)
sys.exit(1)
'

    local result
    if ! result="$(printf '%s' "$payload" | python3 -c "$py_script" "$requested" "$os" "$arch")"; then
        error "No se pudo resolver la versión de Go para '$requested' ($go_arch)."
        return 1
    fi

    echo "$result"
}

# ==========================================================
# MongoDB Compass (GitHub Releases API: mongodb-js/compass)
# Returns: VERSION|DOWNLOAD_URL
# ==========================================================

resolve_mongodb_compass_release() {
    local requested="${1:-latest}"
    local arch
    arch="$(detect_arch)"

    if [[ "$requested" != "latest" ]]; then
        requested="${requested#v}"
        if ! is_valid_stable_version "$requested"; then
            error "Versión de MongoDB Compass inválida o no estable: '$requested'."
            return 1
        fi
        echo "${requested}|https://downloads.mongodb.com/compass/mongodb-compass_${requested}_${arch}.deb"
        return 0
    fi

    require_command python3

    local payload
    if ! payload="$(fetch_url "$COMPASS_RELEASES_API_URL")"; then
        error "No se pudo consultar la API oficial de releases de MongoDB Compass."
        return 1
    fi

    if [[ -z "$payload" ]]; then
        error "Respuesta vacía al consultar releases de MongoDB Compass."
        return 1
    fi

    local py_script
    py_script='
import json, re, sys

arch = sys.argv[1]
tag_re = re.compile(r"^v([0-9]+\.[0-9]+\.[0-9]+)$")

try:
    releases = json.load(sys.stdin)
except Exception as exc:
    sys.stderr.write(f"JSON inválido de GitHub API (Compass): {exc}\n")
    sys.exit(1)

if not isinstance(releases, list):
    sys.stderr.write("Formato inesperado en GitHub API (Compass).\n")
    sys.exit(1)

for rel in releases:
    if not isinstance(rel, dict):
        continue
    if rel.get("draft") or rel.get("prerelease"):
        continue
    tag = str(rel.get("tag_name", ""))
    match = tag_re.match(tag)
    if not match:
        continue
    ver = match.group(1)
    expected_name = f"mongodb-compass_{ver}_{arch}.deb"

    for asset in rel.get("assets", []):
        if asset.get("name") == expected_name and asset.get("browser_download_url"):
            url = asset["browser_download_url"]
            print(f"{ver}|{url}")
            sys.exit(0)

sys.stderr.write(f"No se encontró un paquete .deb estable de MongoDB Compass para {arch}.\n")
sys.exit(1)
'

    local result
    if ! result="$(printf '%s' "$payload" | python3 -c "$py_script" "$arch")"; then
        error "No se pudo resolver la última versión estable de MongoDB Compass."
        return 1
    fi

    echo "$result"
}

# ==========================================================
# Insomnia (GitHub Releases API: Kong/insomnia)
# Returns: VERSION|DOWNLOAD_URL
# ==========================================================

resolve_insomnia_release() {
    local requested="${1:-latest}"

    if [[ "$requested" != "latest" ]]; then
        requested="${requested#core@}"
        if ! is_valid_stable_version "$requested"; then
            error "Versión de Insomnia inválida o no estable: '$requested'."
            return 1
        fi
        echo "${requested}|https://github.com/Kong/insomnia/releases/download/core%40${requested}/Insomnia.Core-${requested}.deb"
        return 0
    fi

    require_command python3

    local payload
    if ! payload="$(fetch_url "$INSOMNIA_RELEASES_API_URL")"; then
        error "No se pudo consultar la API oficial de releases de Insomnia."
        return 1
    fi

    if [[ -z "$payload" ]]; then
        error "Respuesta vacía al consultar releases de Insomnia."
        return 1
    fi

    local py_script
    py_script='
import json, re, sys

tag_re = re.compile(r"^core@([0-9]+\.[0-9]+\.[0-9]+)$")

try:
    releases = json.load(sys.stdin)
except Exception as exc:
    sys.stderr.write(f"JSON inválido de GitHub API (Insomnia): {exc}\n")
    sys.exit(1)

if not isinstance(releases, list):
    sys.stderr.write("Formato inesperado en GitHub API (Insomnia).\n")
    sys.exit(1)

for rel in releases:
    if not isinstance(rel, dict):
        continue
    if rel.get("draft") or rel.get("prerelease"):
        continue
    tag = str(rel.get("tag_name", ""))
    match = tag_re.match(tag)
    if not match:
        continue
    ver = match.group(1)
    expected_name = f"Insomnia.Core-{ver}.deb"

    for asset in rel.get("assets", []):
        if asset.get("name") == expected_name and asset.get("browser_download_url"):
            url = asset["browser_download_url"]
            print(f"{ver}|{url}")
            sys.exit(0)

sys.stderr.write("No se encontró un paquete .deb estable de Insomnia Core.\n")
sys.exit(1)
'

    local result
    if ! result="$(printf '%s' "$payload" | python3 -c "$py_script")"; then
        error "No se pudo resolver la última versión estable de Insomnia."
        return 1
    fi

    echo "$result"
}

# ==========================================================
# NVM (GitHub Releases API: nvm-sh/nvm)
# Returns: vX.Y.Z
# ==========================================================

resolve_nvm_version() {
    local requested="${1:-latest}"

    if [[ "$requested" != "latest" ]]; then
        local clean="${requested#v}"
        if ! is_valid_stable_version "$clean"; then
            error "Versión de NVM inválida o no estable: '$requested'."
            return 1
        fi
        echo "v${clean}"
        return 0
    fi

    require_command python3

    local payload
    if ! payload="$(fetch_url "$NVM_RELEASES_API_URL")"; then
        error "No se pudo consultar la API oficial de releases de NVM."
        return 1
    fi

    if [[ -z "$payload" ]]; then
        error "Respuesta vacía al consultar releases de NVM."
        return 1
    fi

    local py_script
    py_script='
import json, re, sys

tag_re = re.compile(r"^v([0-9]+\.[0-9]+\.[0-9]+)$")

try:
    rel = json.load(sys.stdin)
except Exception as exc:
    sys.stderr.write(f"JSON inválido de GitHub API (NVM): {exc}\n")
    sys.exit(1)

if not isinstance(rel, dict) or rel.get("draft") or rel.get("prerelease"):
    sys.stderr.write("No se encontró una release estable de NVM.\n")
    sys.exit(1)

tag = str(rel.get("tag_name", ""))
if not tag_re.match(tag):
    sys.stderr.write(f"Tag de NVM inesperado: {tag}\n")
    sys.exit(1)

print(tag)
'

    local result
    if ! result="$(printf '%s' "$payload" | python3 -c "$py_script")"; then
        error "No se pudo resolver la última versión estable de NVM."
        return 1
    fi

    echo "$result"
}
