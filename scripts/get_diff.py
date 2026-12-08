#!/usr/bin/env python3
"""
Genera un informe de texto con los cambios reales de un repositorio Git
(staged, unstaged y archivos nuevos sin seguimiento) para revisión de código.

Ejemplos:
  gdiff                      # desde dentro de cualquier repo o subdirectorio
  gdiff <ruta-repo>          # repo concreto
  gdiff --context 10         # más contexto por cambio (default: 3)
  gdiff --context 0          # solo las líneas cambiadas
  gdiff --split              # añade diff staged y unstaged por separado
  gdiff --out-dir <carpeta>  # guarda el TXT en otra carpeta
  gdiff --strict-eol         # no ignora CRLF/LF (diff crudo)
  gdiff -h                   # ayuda
"""

from __future__ import annotations

import argparse
from dataclasses import dataclass
from datetime import datetime
import fnmatch
from pathlib import Path
import re
import subprocess
import sys
import uuid

OUTPUT_PREFIX = "diff"
DEFAULT_CONTEXT = 3
MAX_FILE_BYTES = 200_000
MAX_TOTAL_BYTES = 1_500_000
EOL_FLAG = "--ignore-space-at-eol"

EXCLUDED_DIRS = {
    ".git",
    "node_modules",
    ".venv",
    "venv",
    "__pycache__",
    "dist",
    "build",
    ".next",
    ".nuxt",
    ".pytest_cache",
    ".mypy_cache",
    ".ruff_cache",
    "coverage",
    "target",
}

SAFE_ENV_NAMES = {
    ".env.example",
    ".env.sample",
    ".env.template",
    ".env.dist",
}

SECRET_FILE_PATTERNS = (
    ".env",
    ".env.*",
    "*.pem",
    "*.key",
    "*.p12",
    "*.pfx",
    "*.jks",
    "*.keystore",
    "*.kdbx",
    "id_rsa",
    "id_rsa.*",
    "id_ed25519",
    "id_ed25519.*",
    "id_dsa",
    "id_ecdsa",
    ".netrc",
    ".npmrc",
    ".pypirc",
    "credentials.json",
    "*credentials*.json",
    "*secret*.json",
    "*secrets*.yaml",
    "*secrets*.yml",
)


@dataclass(frozen=True)
class OmittedFile:
    path: str
    reason: str


def run_git(repo: Path, *args: str, check: bool = True) -> str:
    """Ejecuta un comando git sin shell y con rutas UTF-8 sin escapar."""
    result = subprocess.run(
        ["git", "-c", "core.quotepath=false", *args],
        cwd=repo,
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
        check=check,
    )
    return result.stdout


def has_head_commit(repo: Path) -> bool:
    """Devuelve True si el repositorio tiene al menos un commit (HEAD válido)."""
    result = subprocess.run(
        ["git", "rev-parse", "--verify", "--quiet", "HEAD"],
        cwd=repo,
        capture_output=True,
        text=True,
        check=False,
    )
    return result.returncode == 0


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Genera un informe TXT con los cambios reales de un repositorio Git."
    )
    parser.add_argument(
        "repo",
        nargs="?",
        default=None,
        help="Ruta al repositorio (opcional; por defecto usa el directorio actual).",
    )
    parser.add_argument(
        "--context",
        type=int,
        default=DEFAULT_CONTEXT,
        help=f"Líneas de contexto por cambio (default: {DEFAULT_CONTEXT}).",
    )
    parser.add_argument(
        "--split",
        action="store_true",
        help="Incluir también diff staged y unstaged por separado.",
    )
    parser.add_argument(
        "--out-dir",
        default=None,
        help="Carpeta donde guardar el TXT (default: ~/Downloads/git-diffs).",
    )
    parser.add_argument(
        "--strict-eol",
        action="store_true",
        help="No ignorar cambios de fin de línea (muestra el diff 'crudo').",
    )
    args = parser.parse_args()
    if args.context < 0:
        parser.error("--context debe ser un número entero mayor o igual que 0.")
    return args


def find_repo(repo_arg: str | None) -> Path:
    """Resuelve la raíz del repositorio desde la ruta indicada o el cwd."""
    if repo_arg:
        candidate = Path(repo_arg).expanduser().resolve()
        if not candidate.exists():
            sys.exit(f"ERROR: La ruta no existe: {candidate}")
        search_dir = candidate if candidate.is_dir() else candidate.parent
        try:
            top = run_git(search_dir, "rev-parse", "--show-toplevel").strip()
            return Path(top)
        except (subprocess.CalledProcessError, OSError):
            sys.exit(f"ERROR: La ruta no pertenece a un repositorio Git: {candidate}")

    candidate = Path.cwd()
    try:
        top = run_git(candidate, "rev-parse", "--show-toplevel").strip()
        return Path(top)
    except (subprocess.CalledProcessError, OSError):
        sys.exit(
            "ERROR: El directorio actual no pertenece a un repositorio Git.\n"
            "Entra en un repositorio o indica su ruta:\n"
            "  gdiff <ruta-al-repo>"
        )


def is_binary(path: Path) -> bool:
    """Detecta archivos binarios comprobando presencia de byte nulo en los primeros 8 KiB."""
    try:
        with path.open("rb") as f:
            return b"\0" in f.read(8192)
    except OSError:
        return True


def exclusion_reason(rel_path: str) -> str | None:
    """Devuelve el motivo si una ruta relativa debe excluirse por seguridad o ruido."""
    parts = Path(rel_path).parts
    for part in parts[:-1]:
        if part in EXCLUDED_DIRS:
            return f"directorio excluido ({part}/)"

    name = Path(rel_path).name
    lower_name = name.lower()

    if lower_name in EXCLUDED_DIRS:
        return f"directorio excluido ({name})"

    if lower_name in SAFE_ENV_NAMES:
        return None

    for pattern in SECRET_FILE_PATTERNS:
        if fnmatch.fnmatch(lower_name, pattern):
            return f"posible secreto o credencial ({pattern})"

    return None


def inspect_file_safety(
    root: Path,
    rel_path: str,
    *,
    is_tracked: bool,
    output: Path,
    out_dir: Path,
    total_bytes: int,
) -> tuple[str | None, int]:
    """
    Aplica las mismas reglas de seguridad y límites a archivos tracked y untracked.
    Devuelve (motivo_de_omisión | None, tamaño_en_bytes).
    """
    path = root / rel_path

    if not is_tracked and (
        path.resolve() == output.resolve() or is_previous_output(path, out_dir)
    ):
        return ("archivo de salida anterior de gdiff", 0)

    reason = exclusion_reason(rel_path)
    if reason:
        return (reason, 0)

    # Un archivo tracked eliminado ya no existe en disco: permitir que el diff
    # muestre la eliminación siempre que no haya coincidido con reglas de exclusión.
    if is_tracked and not path.exists() and not path.is_symlink():
        return (None, 0)

    if path.is_symlink():
        return ("enlace simbólico omitido", 0)

    if not path.is_file():
        return ("no es un archivo regular", 0)

    if is_binary(path):
        return ("archivo binario omitido", 0)

    try:
        size = path.stat().st_size
    except OSError as exc:
        return (f"no se pudo leer tamaño: {exc}", 0)

    if size > MAX_FILE_BYTES:
        return (
            f"tamaño {size:,} bytes excede el límite por archivo ({MAX_FILE_BYTES:,} bytes)",
            0,
        )

    if total_bytes + size > MAX_TOTAL_BYTES:
        return (
            f"límite total de informe alcanzado ({MAX_TOTAL_BYTES:,} bytes)",
            0,
        )

    return (None, size)


def build_output_path(
    root: Path,
    branch: str,
    head: str,
    out_dir: Path,
    now: datetime,
    uid: str,
) -> Path:
    """Nombre descriptivo y único: repo + rama + fecha/hora + hash corto + id único."""
    safe_repo = re.sub(r"[^A-Za-z0-9._-]+", "-", root.name).strip("-")[:40] or "repo"
    safe_branch = re.sub(r"[^A-Za-z0-9._-]+", "-", branch or "detached")
    safe_branch = safe_branch.strip("-")[:50] or "detached"
    stamp = now.strftime("%Y%m%d-%H%M%S")
    short_head = head[:7] if head and head != "[no commits yet]" else "nohead"

    name = f"{OUTPUT_PREFIX}_{safe_repo}_{safe_branch}_{stamp}_{short_head}_{uid}.txt"
    return out_dir / name


def is_previous_output(path: Path, out_dir: Path) -> bool:
    """True si el fichero es un TXT generado antes por este script."""
    try:
        return (
            path.parent.resolve() == out_dir.resolve()
            and path.name.startswith(f"{OUTPUT_PREFIX}_")
            and path.suffix == ".txt"
        )
    except OSError:
        return False


def list_untracked_files(root: Path) -> list[str]:
    """Lista archivos nuevos sin seguimiento respetando .gitignore (separados por NUL)."""
    raw = run_git(root, "ls-files", "--others", "--exclude-standard", "-z")
    return [item for item in raw.split("\0") if item]


def list_tracked_changed_paths(root: Path, has_head: bool) -> list[str]:
    """Devuelve las rutas únicas con cambios tracked (staged o unstaged)."""
    paths: list[str] = []
    seen: set[str] = set()

    if has_head:
        raw = run_git(root, "diff", "HEAD", "--name-only", "-z")
        candidates = [p for p in raw.split("\0") if p]
    else:
        raw_cached = run_git(root, "diff", "--cached", "--name-only", "-z")
        raw_wt = run_git(root, "diff", "--name-only", "-z")
        candidates = [p for p in (raw_cached + raw_wt).split("\0") if p]

    for p in candidates:
        if p not in seen:
            seen.add(p)
            paths.append(p)
    return paths


def main() -> None:
    args = parse_args()
    root = find_repo(args.repo)
    unified = f"--unified={args.context}"
    has_head = has_head_commit(root)

    eol_opts = [] if args.strict_eol else [EOL_FLAG]
    diff_opts = [
        "--find-renames",
        "--find-copies",
        "--no-color",
        *eol_opts,
    ]

    branch = run_git(root, "branch", "--show-current").strip()
    head = run_git(root, "rev-parse", "HEAD").strip() if has_head else "[no commits yet]"

    now = datetime.now()
    uid = uuid.uuid4().hex[:6]
    out_dir = (
        Path(args.out_dir).expanduser().resolve()
        if args.out_dir
        else (Path.home() / "Downloads" / "git-diffs")
    )
    out_dir.mkdir(parents=True, exist_ok=True)
    output = build_output_path(root, branch, head, out_dir, now, uid)

    omitted: list[OmittedFile] = []
    included_tracked: list[str] = []
    excluded_tracked_pathspecs: list[str] = []
    total_bytes = 0

    for rel_path in list_tracked_changed_paths(root, has_head):
        omit_reason, size = inspect_file_safety(
            root,
            rel_path,
            is_tracked=True,
            output=output,
            out_dir=out_dir,
            total_bytes=total_bytes,
        )
        if omit_reason:
            omitted.append(OmittedFile(rel_path, f"tracked omitido: {omit_reason}"))
            excluded_tracked_pathspecs.append(f":(exclude,literal){rel_path}")
        else:
            total_bytes += size
            included_tracked.append(rel_path)

    diff_pathspec_args = (
        ["--", ".", *excluded_tracked_pathspecs] if excluded_tracked_pathspecs else []
    )

    untracked_candidates = list_untracked_files(root)
    included_untracked: list[tuple[str, str]] = []

    for rel_path in untracked_candidates:
        omit_reason, size = inspect_file_safety(
            root,
            rel_path,
            is_tracked=False,
            output=output,
            out_dir=out_dir,
            total_bytes=total_bytes,
        )
        if omit_reason:
            omitted.append(OmittedFile(rel_path, omit_reason))
            continue

        path = root / rel_path
        try:
            content = path.read_text(encoding="utf-8", errors="replace")
        except (OSError, UnicodeError) as exc:
            omitted.append(OmittedFile(rel_path, f"archivo no legible: {exc}"))
            continue

        total_bytes += size
        included_untracked.append((rel_path, content))

    sections: list[str] = []

    sections.append("===== REPOSITORY =====\n")
    sections.append(f"REPO: {root.name}\n")
    sections.append(f"ROOT: {root}\n")
    sections.append(f"BRANCH: {branch or '[detached HEAD]'}\n")
    sections.append(f"HEAD: {head}\n")
    sections.append(f"GENERATED: {now.strftime('%Y-%m-%d %H:%M:%S')}\n")
    sections.append(f"RUN ID: {uid}\n")
    sections.append(
        "EOL MODE: "
        + (
            "strict (se muestran cambios de fin de línea)"
            if args.strict_eol
            else f"{EOL_FLAG} (se ignora CRLF/LF y espacios finales)"
        )
        + "\n"
    )
    sections.append("\n")

    sections.append("===== GIT STATUS =====\n")
    status = run_git(root, "status", "--short", "--branch")
    sections.append(status or "[working tree clean]\n")

    sections.append("\n===== INCLUDED FILES =====\n")
    if not included_tracked and not included_untracked:
        sections.append("[none]\n")
    else:
        for rel_path in included_tracked:
            sections.append(f"- [tracked]   {rel_path}\n")
        for rel_path, _ in included_untracked:
            sections.append(f"- [untracked] {rel_path}\n")

    sections.append("\n===== OMITTED FILES =====\n")
    if not omitted:
        sections.append("[none]\n")
    else:
        for item in omitted:
            sections.append(f"- {item.path} ({item.reason})\n")

    sections.append("\n===== AFFECTED FILES =====\n")
    if has_head:
        name_status = run_git(
            root, "diff", "HEAD", "--name-status", *diff_opts, *diff_pathspec_args
        )
    else:
        name_status = run_git(
            root, "diff", "--cached", "--name-status", *diff_opts, *diff_pathspec_args
        )
    sections.append(name_status or "[no tracked changes]\n")

    sections.append("\n===== GIT DIFF STAT =====\n")
    if has_head:
        diff_stat = run_git(
            root, "diff", "HEAD", "--stat=200", *diff_opts, *diff_pathspec_args
        )
    else:
        diff_stat = run_git(
            root, "diff", "--cached", "--stat=200", *diff_opts, *diff_pathspec_args
        )
    sections.append(diff_stat or "[no tracked changes]\n")

    sections.append("\n===== GIT DIFF HEAD =====\n")
    if has_head:
        diff_head = run_git(
            root, "diff", "HEAD", "--full-index", unified, *diff_opts, *diff_pathspec_args
        )
        sections.append(diff_head or "[no tracked changes]\n")
    else:
        diff_cached = run_git(
            root,
            "diff",
            "--cached",
            "--full-index",
            unified,
            *diff_opts,
            *diff_pathspec_args,
        )
        sections.append(diff_cached or "[no staged changes (repo sin commits aún)]\n")

    if args.split:
        sections.append("\n===== GIT DIFF CACHED =====\n")
        staged_diff = run_git(
            root,
            "diff",
            "--cached",
            "--full-index",
            unified,
            *diff_opts,
            *diff_pathspec_args,
        )
        sections.append(staged_diff or "[no staged changes]\n")

        sections.append("\n===== GIT DIFF WORKTREE =====\n")
        worktree_diff = run_git(
            root,
            "diff",
            "--full-index",
            unified,
            *diff_opts,
            *diff_pathspec_args,
        )
        sections.append(worktree_diff or "[no unstaged changes]\n")

    sections.append("\n===== UNTRACKED FILES =====\n")
    if not included_untracked:
        sections.append("[none]\n")
    else:
        for rel_path, _ in included_untracked:
            sections.append(f"- {rel_path}\n")

    sections.append("\n===== UNTRACKED FILE CONTENT =====\n")
    if not included_untracked:
        sections.append("[none]\n")
    else:
        for rel_path, content in included_untracked:
            sections.append(f"\n===== NEW FILE: {rel_path} =====\n")
            sections.append(content)
            if not content.endswith("\n"):
                sections.append("\n")

    sections.append("\n===== GIT DIFF CHECK =====\n")
    if has_head:
        diff_check = run_git(
            root,
            "-c",
            "core.whitespace=cr-at-eol",
            "diff",
            "HEAD",
            "--check",
            "--no-color",
            *diff_pathspec_args,
            check=False,
        )
    else:
        diff_check = run_git(
            root,
            "-c",
            "core.whitespace=cr-at-eol",
            "diff",
            "--cached",
            "--check",
            "--no-color",
            *diff_pathspec_args,
            check=False,
        )
    sections.append(diff_check or "[OK - no whitespace errors]\n")

    with output.open("x", encoding="utf-8", newline="\n") as f:
        f.write("".join(sections))

    print(f"Repo:     {root}")
    print(f"Branch:   {branch or '[detached HEAD]'}")
    print(f"HEAD:     {head}")
    print(
        f"Archivos: {len(included_tracked)} tracked, "
        f"{len(included_untracked)} untracked incluidos, "
        f"{len(omitted)} omitidos"
    )
    print(f"Diff:     {output.resolve()}")


if __name__ == "__main__":
    main()
