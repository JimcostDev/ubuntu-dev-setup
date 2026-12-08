#!/usr/bin/env python3
"""
Limpia ramas locales de Git que ya fueron fusionadas.

Funciona 100% en local con Git (independiente de GitHub, Bitbucket, GitLab o
repositorios sin remoto). Por defecto opera en modo DRY RUN; usa --execute para borrar.

Seguridad:
  * Nunca elimina ramas remotas (solo opera sobre refs/heads/*).
  * Nunca elimina: rama actual, rama target, main/master/develop/dev/stable,
    backup/*, ramas abiertas en otros worktrees ni patrones en --exclude.
  * Una rama cuenta como fusionada si es ancestro del target local O de su
    upstream remoto configurado (ej. origin/main).
  * Ramas nuevas sin commits propios y sin upstream se conservan.
  * Ramas squash/rebase-merged solo se marcan como integradas cuando sus patch-IDs
    coinciden exactamente en el target (usa --strict para desactivarlo).
  * Las ramas cuyo upstream desapareció ([gone]) y cuya integración NO puede
    demostrarse NUNCA se borran automáticamente (ni siquiera con --include-gone);
    se conservan con instrucciones para revisión manual.

Ejemplos:
  gclean                          # vista previa (dry-run)
  gcleanf                         # fetch --all --prune + vista previa
  gcleanx                         # borra ramas locales fusionadas verificadas
  gclean --target develop         # fija la rama base de comparación
"""

from __future__ import annotations

import argparse
from dataclasses import dataclass
import fnmatch
from pathlib import Path
import subprocess
import sys

PROTECTED_BRANCHES = {"main", "master", "develop", "dev", "stable"}
PROTECTED_PREFIXES = ("backup/",)
TARGET_CANDIDATES = ("main", "master", "develop", "dev")


class GitError(RuntimeError):
    """Error controlado al ejecutar comandos Git."""


@dataclass(frozen=True)
class Branch:
    name: str
    sha: str
    upstream: str
    gone: bool


@dataclass(frozen=True)
class DeletionCandidate:
    branch: Branch
    force: bool
    ancestor_of_remote_target: bool = False


def git(
    repo: Path, *args: str, check: bool = True
) -> subprocess.CompletedProcess[str]:
    """Ejecuta un comando git sin shell dentro del repositorio indicado."""
    result = subprocess.run(
        ["git", *args],
        cwd=repo,
        text=True,
        encoding="utf-8",
        errors="replace",
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        check=False,
    )
    if check and result.returncode != 0:
        msg = result.stderr.strip() or result.stdout.strip() or "Error desconocido de Git"
        raise GitError(msg)
    return result


def find_repo_root() -> Path:
    """Detecta la raíz del repositorio desde el directorio actual."""
    cwd = Path.cwd()
    res = subprocess.run(
        ["git", "rev-parse", "--show-toplevel"],
        cwd=cwd,
        text=True,
        encoding="utf-8",
        errors="replace",
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        check=False,
    )
    if res.returncode != 0 or not res.stdout.strip():
        raise GitError("Ejecuta el script dentro de un repositorio Git.")
    return Path(res.stdout.strip())


def has_head_commit(repo: Path) -> bool:
    return git(repo, "rev-parse", "--verify", "--quiet", "HEAD", check=False).returncode == 0


def ref_exists(repo: Path, ref: str) -> bool:
    return (
        git(repo, "rev-parse", "--verify", "--quiet", f"{ref}^{{commit}}", check=False).returncode
        == 0
    )


def rev(repo: Path, ref: str) -> str:
    return git(repo, "rev-parse", f"{ref}^{{commit}}").stdout.strip()


def list_remotes(repo: Path) -> list[str]:
    out = git(repo, "remote", check=False).stdout
    return [r.strip() for r in out.splitlines() if r.strip()]


def is_ancestor(repo: Path, branch: str, target: str) -> bool:
    result = git(repo, "merge-base", "--is-ancestor", branch, target, check=False)
    if result.returncode in (0, 1):
        return result.returncode == 0
    raise GitError(
        f"No se pudo comparar '{branch}' con '{target}': {result.stderr.strip()}"
    )


def commits_ahead(repo: Path, branch: str, ref: str) -> str:
    res = git(repo, "rev-list", "--count", f"{ref}..{branch}", check=False)
    return res.stdout.strip() if res.returncode == 0 else "?"


def compute_patch_ids(repo: Path, diff_text: str) -> set[str]:
    """Calcula los patch-IDs estables de uno o varios diffs en modo solo lectura."""
    if not diff_text.strip():
        return set()
    res = subprocess.run(
        ["git", "patch-id", "--stable"],
        cwd=repo,
        input=diff_text,
        text=True,
        encoding="utf-8",
        errors="replace",
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        check=False,
    )
    if res.returncode != 0:
        return set()
    ids: set[str] = set()
    for line in res.stdout.splitlines():
        parts = line.split()
        if parts:
            ids.add(parts[0])
    return ids


def merged_by_content(repo: Path, branch: str, ref: str) -> str | None:
    """
    Detecta ramas integradas mediante squash-merge o rebase-merge en modo
    estrictamente solo lectura (sin crear objetos en .git/objects).
    """
    ahead = commits_ahead(repo, branch, ref)
    if ahead in ("0", "?"):
        return None

    base_res = git(repo, "merge-base", ref, branch, check=False)
    if base_res.returncode != 0:
        return None
    base = base_res.stdout.strip()

    # Exigir que la rama introduzca cambios reales respecto al merge-base.
    # Evita marcar como integradas ramas con solo commits vacíos o revertidos.
    diff_res = git(repo, "diff", "--quiet", f"{base}..{branch}", check=False)
    if diff_res.returncode == 0:
        return None

    # 1) Squash-merge (solo lectura): compara el patch-ID del diff acumulado
    #    base..branch contra los patch-IDs de los commits en base..ref.
    branch_diff = git(repo, "diff", "--binary", base, branch, check=False)
    if branch_diff.returncode == 0:
        branch_ids = compute_patch_ids(repo, branch_diff.stdout)
        if len(branch_ids) == 1:
            ref_log = git(
                repo, "log", "--no-merges", "-p", "--binary", f"{base}..{ref}", check=False
            )
            if ref_log.returncode == 0:
                ref_ids = compute_patch_ids(repo, ref_log.stdout)
                if next(iter(branch_ids)) in ref_ids:
                    return "squash-merge"

    # 2) Rebase-merge / cherry-pick (solo lectura): todos los commits tienen
    #    patch-id equivalente en ref.
    cherry = git(repo, "cherry", ref, branch, check=False)
    lines = [ln for ln in cherry.stdout.splitlines() if ln.strip()]
    if cherry.returncode == 0 and lines and all(ln.startswith("-") for ln in lines):
        return "rebase-merge"

    return None


def get_branches(repo: Path) -> list[Branch]:
    """Lista únicamente ramas locales (refs/heads)."""
    fmt = "%(refname:short)%09%(objectname)%09%(upstream:short)%09%(upstream:track)"
    out = git(repo, "for-each-ref", f"--format={fmt}", "refs/heads").stdout
    branches: list[Branch] = []
    for line in out.splitlines():
        if not line.strip():
            continue
        name, sha, upstream, track = (line.split("\t") + ["", "", "", ""])[:4]
        branches.append(Branch(name, sha, upstream, track.strip() == "[gone]"))
    return branches


def worktree_branches(repo: Path) -> dict[str, str]:
    """Devuelve un mapa branch -> ruta de worktree donde está abierta."""
    out = git(repo, "worktree", "list", "--porcelain", check=False).stdout
    mapping: dict[str, str] = {}
    path = ""
    for line in out.splitlines():
        if line.startswith("worktree "):
            path = line[len("worktree "):]
        elif line.startswith("branch refs/heads/"):
            mapping[line[len("branch refs/heads/"):]] = path
    return mapping


def detect_remote_default_branch(repo: Path, remotes: list[str]) -> str | None:
    """Consulta refs/remotes/<remote>/HEAD para detectar la rama principal oficial."""
    ordered = (["origin"] if "origin" in remotes else []) + [
        r for r in remotes if r != "origin"
    ]
    for remote in ordered:
        sym = git(
            repo,
            "symbolic-ref",
            "--quiet",
            f"refs/remotes/{remote}/HEAD",
            check=False,
        )
        if sym.returncode == 0 and sym.stdout.strip():
            full_ref = sym.stdout.strip()
            prefix = f"refs/remotes/{remote}/"
            if full_ref.startswith(prefix):
                branch_name = full_ref[len(prefix):]
                if ref_exists(repo, f"refs/heads/{branch_name}"):
                    return branch_name
                if ref_exists(repo, f"refs/remotes/{remote}/{branch_name}"):
                    return f"{remote}/{branch_name}"
    return None


def detect_target(
    repo: Path, requested: str | None, current: str, remotes: list[str]
) -> str:
    """Detecta de forma segura la rama base de comparación."""
    if requested:
        return requested

    if current in TARGET_CANDIDATES and ref_exists(repo, f"refs/heads/{current}"):
        return current

    remote_default = detect_remote_default_branch(repo, remotes)
    if remote_default:
        return remote_default

    for name in TARGET_CANDIDATES:
        if ref_exists(repo, f"refs/heads/{name}"):
            return name

    ordered = (["origin"] if "origin" in remotes else []) + [
        r for r in remotes if r != "origin"
    ]
    for remote in ordered:
        for name in TARGET_CANDIDATES:
            if ref_exists(repo, f"refs/remotes/{remote}/{name}"):
                return f"{remote}/{name}"

    raise GitError(
        "No se pudo detectar la rama base (main/master/develop/dev). "
        "Indícala explícitamente con --target <rama>."
    )


def target_refs(repo: Path, target: str) -> list[str]:
    """Devuelve el target local + su upstream remoto configurado (si existe)."""
    refs = [target]
    up = git(repo, "rev-parse", "--abbrev-ref", f"{target}@{{upstream}}", check=False)
    upstream_ref = up.stdout.strip()
    if up.returncode == 0 and upstream_ref and ref_exists(repo, upstream_ref):
        if upstream_ref not in refs:
            refs.append(upstream_ref)
    return refs


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Limpia ramas locales ya fusionadas (dry-run por defecto)."
    )
    parser.add_argument(
        "--target",
        help="Rama base de referencia (por defecto: autodetecta rama actual principal, HEAD remoto o main/master/develop/dev).",
    )
    parser.add_argument(
        "--execute",
        action="store_true",
        help="Ejecuta la eliminación de las ramas locales elegibles.",
    )
    parser.add_argument(
        "--fetch",
        action="store_true",
        help="Ejecuta 'git fetch --all --prune' antes de analizar.",
    )
    parser.add_argument(
        "--include-gone",
        action="store_true",
        help=(
            "Muestra un recordatorio explícito para ramas [gone] cuya integración no pudo "
            "verificarse. Por seguridad, nunca fuerza el borrado de ramas no verificadas."
        ),
    )
    parser.add_argument(
        "--strict",
        action="store_true",
        help=(
            "Solo considera fusionadas las ramas ancestro del target "
            "(desactiva la detección de squash/rebase por patch-ID)."
        ),
    )
    parser.add_argument(
        "--exclude",
        action="append",
        default=[],
        metavar="PATRON",
        help="Patrón glob de ramas a conservar (repetible), ej: --exclude 'wip/*'",
    )
    return parser.parse_args()


def main() -> int:
    args = parse_args()

    try:
        repo = find_repo_root()

        if not has_head_commit(repo):
            print(f"Repositorio:      {repo}")
            print("El repositorio no tiene commits todavía. No hay ramas que limpiar.")
            return 0

        current = git(repo, "branch", "--show-current").stdout.strip()
        if not current:
            print(
                "ERROR: HEAD desacoplado (detached). Cambia a una rama antes de ejecutar gclean.",
                file=sys.stderr,
            )
            return 2

        remotes = list_remotes(repo)

        if args.fetch:
            if remotes:
                print(f"Ejecutando git fetch --all --prune ({', '.join(remotes)}) ...")
                git(repo, "fetch", "--all", "--prune")
            else:
                print("Nota: no hay remotos configurados; se omite fetch.")

        target = detect_target(repo, args.target, current, remotes)
        if not ref_exists(repo, target):
            print(f"ERROR: El target '{target}' no existe.", file=sys.stderr)
            return 2

        refs = target_refs(repo, target)
        target_shas = {rev(repo, r) for r in refs}
        wt = worktree_branches(repo)
        target_local_name = target.split("/", 1)[-1] if "/" in target else target

        print(f"Repositorio:      {repo}")
        print(f"Remotos:          {', '.join(remotes) if remotes else '(ninguno)'}")
        print(f"Rama actual:      {current}")
        print(f"Target:           {', '.join(refs)}")
        print(
            "Modo:             "
            + ("EJECUTAR" if args.execute else "DRY RUN (no se borra nada)")
        )
        if args.include_gone:
            print(
                "Seguridad:        --include-gone no fuerza el borrado de ramas [gone] no verificadas."
            )
        if remotes and not args.fetch:
            print(
                "Nota:             sin --fetch; usa 'gcleanf' si deseas actualizar referencias remotas."
            )
        if git(repo, "status", "--porcelain", check=False).stdout.strip():
            print("Nota:             hay cambios sin commitear; no afectan al borrado de ramas.")
        print()

        to_delete: list[DeletionCandidate] = []
        kept = 0

        for b in get_branches(repo):
            reason = None
            if b.name == current:
                reason = "rama actual"
            elif b.name in (target, target_local_name):
                reason = "rama target"
            elif b.name in PROTECTED_BRANCHES:
                reason = "rama protegida"
            elif b.name.startswith(PROTECTED_PREFIXES):
                reason = "rama backup"
            elif b.name in wt:
                reason = f"abierta en otro worktree: {wt[b.name]}"
            elif any(fnmatch.fnmatch(b.name, pat) for pat in args.exclude):
                reason = "excluida por --exclude"

            if reason:
                print(f"KEEP       {b.name} ({reason})")
                kept += 1
                continue

            ancestor_local = is_ancestor(repo, b.name, refs[0])
            ancestor_remote = any(is_ancestor(repo, b.name, r) for r in refs[1:])
            merged = ancestor_local or ancestor_remote

            how = None
            if not merged and not args.strict:
                for r in refs:
                    how = merged_by_content(repo, b.name, r)
                    if how:
                        break

            tag = " [upstream borrado]" if b.gone else ""

            if merged:
                if b.sha in target_shas and not b.upstream:
                    print(
                        f"KEEP       {b.name} (mismo commit que {target}, sin upstream: parece nueva)"
                    )
                    kept += 1
                else:
                    print(f"DELETE     {b.name}{tag}")
                    to_delete.append(
                        DeletionCandidate(
                            branch=b,
                            force=False,
                            ancestor_of_remote_target=ancestor_remote,
                        )
                    )
            elif how:
                print(f"DELETE*    {b.name} (integrada por {how}){tag}")
                to_delete.append(DeletionCandidate(branch=b, force=True))
            else:
                ahead = commits_ahead(repo, b.name, refs[-1])
                if b.gone:
                    print(
                        f"KEEP       {b.name} ({ahead} commit(s) no verificados en {refs[-1]})"
                        f"{tag} — revisión manual: git log {refs[-1]}..{b.name}"
                    )
                else:
                    print(
                        f"KEEP       {b.name} ({ahead} commit(s) que no están en {refs[-1]})"
                    )
                kept += 1

        print()
        if not to_delete:
            print("No hay ramas locales elegibles para borrar.")
            return 0

        if not args.execute:
            print(
                f"Dry run: se borrarían {len(to_delete)} rama(s) local(es), se conservarían {kept}."
            )
            print("Revisa la lista y ejecuta con --execute (o 'gcleanx') para confirmar.")
            return 0

        deleted = 0
        failed = 0
        for item in to_delete:
            b = item.branch
            flag = "-D" if item.force else "-d"
            res = git(repo, "branch", flag, "--", b.name, check=False)

            if (
                res.returncode != 0
                and not item.force
                and item.ancestor_of_remote_target
                and "not fully merged" in (res.stderr + res.stdout)
            ):
                res = git(repo, "branch", "-D", "--", b.name, check=False)

            if res.returncode == 0:
                print(f"DELETED    {b.name} (era {b.sha[:8]})")
                deleted += 1
            else:
                msg = res.stderr.strip() or res.stdout.strip() or "Git rechazó el borrado"
                print(f"FAILED     {b.name}: {msg}")
                failed += 1

        print()
        print(f"Terminado: {deleted} borradas, {failed} fallidas, {kept} conservadas.")
        print("Para recuperar una rama borrada: git branch <nombre> <sha-mostrado>")
        return 1 if failed else 0

    except GitError as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
