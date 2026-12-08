# Scripts personales de Git

Utilidades Python de uso global gestionadas por `ubuntu-dev-setup`. Se instalan en `~/.local/bin/` para poder ejecutarlas desde cualquier repositorio o subdirectorio del sistema.

## Contenido

- **`get_diff.py` (`gdiff`):** genera un informe `.txt` único en `~/Downloads/git-diffs/` con los cambios reales de un repositorio Git (archivos *tracked* en *staging* y *worktree*, más archivos nuevos sin seguimiento), omitiendo secretos, binarios, enlaces simbólicos y directorios de dependencias.
- **`git_cleanup_branches.py` (`gclean`):** analiza y limpia ramas locales ya fusionadas (merge normal, squash-merge o rebase-merge verificado por patch-ID). Opera en modo *dry-run* por defecto, nunca elimina ramas remotas y protege la rama actual, ramas principales (`main`, `master`, `develop`, `dev`, `stable`), `backup/*` y ramas abiertas en otros *worktrees*.
- **`install-local-scripts.sh`:** copia ambos scripts a `~/.local/bin/`, aplica permisos `755` y configura sus alias en `~/.bashrc` de forma idempotente (sin usar `sudo`).

## Instalación y actualización

Ejecuta el instalador desde cualquier directorio (también se ejecuta automáticamente al correr `./install.sh`):

```bash
./scripts/install-local-scripts.sh
```

Si modificas los scripts en este repositorio, vuelve a ejecutar `./scripts/install-local-scripts.sh` para reemplazar las copias de `~/.local/bin/` y mantener actualizado el bloque de alias sin duplicados.

Para cargar los alias en la terminal actual:

```bash
source ~/.bashrc
```

## Alias configurados

El instalador añade o actualiza este bloque delimitado en `~/.bashrc`:

```bash
# Git Diff
alias gdiff='python3 "$HOME/.local/bin/get_diff.py"'

# Git: limpieza de ramas fusionadas
alias gclean='python3 "$HOME/.local/bin/git_cleanup_branches.py"'
alias gcleanf='python3 "$HOME/.local/bin/git_cleanup_branches.py" --fetch'
alias gcleanx='python3 "$HOME/.local/bin/git_cleanup_branches.py" --execute'
```

## Opciones principales

### `gdiff` (`get_diff.py`)

```bash
gdiff                      # diff del repositorio actual
gdiff <ruta-repo>          # diff de otro repositorio
gdiff --context 10         # más líneas de contexto (default: 3)
gdiff --split              # incluye diff staged y unstaged por separado
gdiff --out-dir <carpeta>  # guarda el TXT en otra carpeta
gdiff --strict-eol         # no ignora cambios CRLF/LF
gdiff -h                   # ayuda completa
```

### `gclean` (`git_cleanup_branches.py`)

```bash
gclean                     # vista previa (dry-run, no borra nada)
gcleanf                    # ejecuta git fetch --all --prune + vista previa
gcleanx                    # elimina las ramas locales fusionadas verificadas
gclean --target develop    # fija la rama base de comparación
gclean --strict            # solo ramas ancestro (sin detección squash/rebase)
gclean --exclude 'wip/*'   # excluye ramas que coincidan con un patrón
gclean -h                  # ayuda completa
```

## Desinstalación

Si deseas eliminar los scripts locales:

1. Borra las copias instaladas:

```bash
rm -f ~/.local/bin/get_diff.py ~/.local/bin/git_cleanup_branches.py
```

2. Elimina de `~/.bashrc` el bloque delimitado entre:

```bash
# >>> ubuntu-dev-setup: git utilities >>>
...
# <<< ubuntu-dev-setup: git utilities <<<
```

3. Recarga tu terminal con `source ~/.bashrc`.
