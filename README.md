# Ubuntu Dev Setup

Instalador modular en Bash para preparar una instalación limpia de Ubuntu y convertirla en un entorno de desarrollo reproducible, seguro y fácil de mantener.

> **Alcance:** este proyecto está pensado exclusivamente para **instalaciones nuevas de Ubuntu** (o reconstrucción tras formateo), no como herramienta de mantenimiento periódico sobre una máquina ya configurada.

## Objetivo y filosofía

En lugar de repetir manualmente decenas de pasos tras instalar Ubuntu, cada área del entorno está organizada en un módulo independiente y verificable:

1. Automatizar todo lo razonablemente automatizable sin introducir complejidad innecesaria.
2. Usar repositorios y fuentes oficiales siempre que sea posible.
3. Mantener los scripts independientes, legibles e idempotentes.
4. Separar la configuración específica del usuario (`user.conf`) de la lógica.
5. Comprobar requisitos antes de modificar el sistema y verificar el resultado al terminar.
6. Evitar software innecesario: menos dependencias significa menos mantenimiento y menor superficie de ataque.

## Requisitos previos

- Ubuntu (probado en Ubuntu 24.04 LTS, arquitectura `amd64`).
- `bash`, `git`, `sudo`, `apt`, `curl`, `python3` (incluidos en Ubuntu).
- Conexión a Internet.

## Flujo de ejecución

```bash
git clone <url-del-repositorio>
cd ubuntu-dev-setup
./bootstrap.sh
./install.sh
```

### 1. Preparación (`bootstrap.sh`)

`bootstrap.sh` prepara el repositorio antes de instalar nada:

- Comprueba que se ejecuta con Bash.
- Verifica que existen los archivos fundamentales (`lib/utils.sh`, `lib/versions.sh`, `user.conf`, `install.sh`).
- Valida la sintaxis y variables mínimas de `user.conf`.
- Concede permisos de ejecución (`chmod +x`) a `bootstrap.sh`, `install.sh` y a los scripts de todos los módulos.

### 2. Instalación principal (`install.sh`)

`install.sh` actúa únicamente como orquestador (no contiene lógica de instalación). Valida Ubuntu, dependencias y `user.conf`, ejecuta los módulos automáticos en orden e informa exactamente en qué módulo y script se detuvo si ocurre algún error.

Opciones disponibles:

- `./install.sh --help`: muestra la ayuda y opciones.
- `./install.sh --list`: lista los módulos y scripts en orden de ejecución (automáticos y manuales) sin ejecutar nada.
- `./install.sh --dry-run`: valida requisitos y `user.conf` y simula el plan de ejecución sin modificar el sistema.
- `./install.sh`: ejecuta la instalación completa de los módulos automáticos.

### 3. Ejecución modular

Cada módulo puede ejecutarse de forma individual en cualquier momento:

```bash
./05-go/01-install.sh
./05-go/02-post-install.sh
```

Los módulos interactivos o dependientes de hardware/sesión gráfica se omiten en `./install.sh` y se ejecutan manualmente:

```bash
./02-git/02-ssh.sh
./12-obs/01-install-obs.sh
./13-gnome/01-check-gnome.sh
./13-gnome/02-configure-keybindings.sh
./13-gnome/03-post-install.sh
```

## Estructura y módulos

```text
ubuntu-dev-setup/
├── .editorconfig
├── .gitignore
├── README.md
├── bootstrap.sh           # Valida repositorio, user.conf y prepara permisos +x
├── install.sh             # Orquestador principal (--help, --list, --dry-run)
├── user.conf              # Configuración personal y estrategia de versiones
├── lib/
│   ├── utils.sh           # Logging, descargas con reintentos, SHA-256 y validaciones
│   └── versions.sh        # Resolución oficial de últimas versiones estables
├── scripts/               # Utilidades Git globales (get_diff.py, git_cleanup_branches.py) e instalador local
├── 01-system/             # Actualización APT, paquetes base (incl. jq) y limpieza interactiva
├── 02-git/                # Configuración global de Git y clave SSH (manual)
├── 03-vscode/             # Visual Studio Code desde el repositorio oficial de Microsoft
├── 04-docker/             # Docker Engine, Compose plugin y grupo docker
├── 05-go/                 # Go oficial (con verificación SHA-256) y PATH/GOPATH
├── 06-python/             # python3-pip, python3-venv, python3-dev, python3-full
├── 07-node/               # NVM (último tag estable) + Node.js LTS + Corepack
├── 08-flutter/            # Dependencias Linux Desktop + Flutter SDK (canal stable)
├── 09-mongodb-compass/    # MongoDB Compass (.deb oficial)
├── 10-insomnia/           # Insomnia Core (.deb oficial)
├── 12-obs/                # OBS Studio y restauración de perfil/escenas AORUS (manual)
└── 13-gnome/              # GNOME System Monitor y atajos de teclado (manual, sesión gráfica)
```

### Notas sobre módulos clave

- **Scripts personales de Git (`scripts/`):** `install.sh` ejecuta automáticamente `scripts/install-local-scripts.sh`, que copia `get_diff.py` y `git_cleanup_branches.py` a `~/.local/bin/` y configura los alias `gdiff`, `gclean`, `gcleanf` y `gcleanx` en `~/.bashrc` de forma idempotente (ver `scripts/README.md`).
- **Editor principal (`03-vscode/`):** Visual Studio Code (`code`) es el único editor independiente gestionado por el proyecto. Antigravity se utiliza mediante su extensión integrada en VS Code (`google.google-antigravity`).
- **Limpieza APT (`01-system/03-cleanup.sh`):** ejecuta `apt autoclean`, simula `apt-get --dry-run autoremove` y muestra los paquetes candidatos pidiendo confirmación explícita antes de eliminar nada (en modo no interactivo omite `autoremove`).
- **OBS Studio (`12-obs/`):** instala OBS Studio y restaura la configuración adaptada al equipo AORUS (encoder NVIDIA NVENC, captura PipeWire y eliminación automática de credenciales heredadas).
- **GNOME (`13-gnome/`):** verifica/instala `gnome-system-monitor` y configura únicamente los atajos necesarios, manteniendo `Super + V` con el comportamiento original de GNOME y sin gestores de portapapeles externos:

| Atajo | Acción |
|---|---|
| `Super + E` | Archivos (`nautilus`) |
| `Super + X` | Menú de apagado (`gnome-session-quit --power-off`) |
| `Super + T` | Terminal (`gnome-terminal`) |
| `Ctrl + Shift + Esc` | Monitor del sistema (`gnome-system-monitor`) |

## Configuración (`user.conf`) y gestión de versiones

Todas las preferencias y versiones se definen en `user.conf`:

```bash
GIT_NAME="Tu Nombre"
GIT_EMAIL="tu@correo.com"

GO_VERSION="latest"              # "latest" o versión estable fija (ej. "1.24.2")
GO_ARCH="auto"                   # "auto" (linux-amd64 / linux-arm64) o explícita

NVM_VERSION="latest"             # "latest" o tag estable (ej. "v0.40.1"); solo en instalación inicial
NODE_VERSION="lts/*"             # Canal LTS oficial de NVM o versión fija (ej. "22")

FLUTTER_CHANNEL="stable"         # Canal oficial de Flutter
FLUTTER_INSTALL_DIR="$HOME/development/flutter"

MONGODB_COMPASS_VERSION="latest" # "latest" o versión estable fija (ej. "1.49.14")
INSOMNIA_VERSION="latest"        # "latest" o versión estable fija (ej. "13.1.0")
```

### Cómo funciona la resolución de versiones

`lib/versions.sh` consulta únicamente APIs y metadatos oficiales, descarta `draft`, `prerelease`, `beta`, `alpha`, `rc` y `nightly`, y aborta el script ante errores de red o respuestas inválidas:

- **Go:** consulta `https://go.dev/dl/?mode=json` (o `&include=all` para versiones fijadas) y verifica el **SHA-256 oficial** del tarball antes de extraerlo.
- **NVM / Node.js:** resuelve el último tag estable de `nvm-sh/nvm` en GitHub Releases (evitando `master`) y usa el canal `lts/*` de NVM. **Nota:** si `~/.nvm` ya existe, el instalador la conserva intacta; `NVM_VERSION="latest"` solo se aplica durante una instalación inicial.
- **Flutter:** clona la rama oficial `stable` de `flutter/flutter`.
- **MongoDB Compass:** consulta releases estables `vX.Y.Z` de `mongodb-js/compass` en GitHub con asset `amd64.deb` oficial.
- **Insomnia:** consulta releases estables `core@X.Y.Z` de `Kong/insomnia` en GitHub con asset `Insomnia.Core-X.Y.Z.deb` oficial.
- **Paquetes APT** (`code`, `docker-ce`, `python3-*`, `obs-studio`, `gnome-system-monitor`): gestionados desde sus repositorios oficiales con `signed-by`.

En cualquier herramienta con `"latest"` puedes fijar una versión estable concreta en `user.conf` para reproducibilidad estricta.

## Idempotencia

Los scripts están diseñados para poder re-ejecutarse sin efectos secundarios indeseados:

- Comprueban si la herramienta ya está instalada antes de descargar o reinstalar (`code`, `docker`, `go`, `~/.nvm`, Flutter, `mongodb-compass`, `insomnia`, `gnome-system-monitor`).
- Evitan duplicar líneas en `~/.profile` / `~/.zshrc` (`append_line_if_missing`, `replace_or_append`).
- Verifican atajos de GNOME existentes antes de crear entradas nuevas.
- No sobrescriben claves SSH ni pertenencias al grupo `docker` ya configuradas.

## Seguridad y limitaciones conocidas

- **Secretos fuera de Git:** nunca almacenar contraseñas, tokens, claves privadas, cookies ni variables sensibles en `README.md`, `user.conf`, scripts o commits.
- **Credenciales heredadas en OBS:** el módulo `12-obs/` elimina credenciales antiguas antes de reutilizar configuraciones restauradas.
- **Repositorios APT:** todos los repositorios de terceros (Microsoft VS Code, Docker) utilizan `signed-by` con keyrings dedicados.
- **Checksums en `.deb` (limitación conocida):** ni MongoDB Compass ni Insomnia (`Kong/insomnia`) publican archivos `.sha256`/`SHA256SUMS` independientes junto a sus `.deb`. En ambos casos se descarga exclusivamente por HTTPS desde el origen oficial y se valida el paquete con `dpkg-deb --info` antes de instalarlo.
- **Límite de GitHub API (limitación conocida):** las consultas sin autenticar a `api.github.com` (NVM, Compass e Insomnia) tienen un límite de 60 peticiones/hora por IP. Si se alcanzara el límite, basta con fijar las versiones en `user.conf`.

## Reinstalación y variables de entorno personales

Tras reinstalar Ubuntu desde cero y ejecutar `./install.sh`:

1. Completa los pasos manuales que muestra el resumen final (`02-git/02-ssh.sh`, logout/login para el grupo `docker`, `12-obs/`, `13-gnome/`).
2. Crea manualmente tus variables de entorno sensibles en `~/.profile` (no se guardan en `user.conf`):

```bash
# Development environment
export MONGO_URI="mongodb+srv://<user>:<password>@<cluster>/<database>"
export JWT_SECRET_KEY="<secret>"
```

3. Recarga el perfil y verifica:

```bash
source ~/.profile
printenv MONGO_URI
printenv JWT_SECRET_KEY
```

## Verificación

Cada módulo incluye scripts de comprobación (`02-post-install.sh` / `03-post-install.sh`). Para validar la estructura y configuración del repositorio sin instalar nada:

```bash
./bootstrap.sh
./install.sh --list
./install.sh --dry-run
```
