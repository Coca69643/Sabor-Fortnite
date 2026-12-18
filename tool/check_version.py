#!/usr/bin/env python3
"""Repository version consistency & CI guard for TIMBERFALL.

Enforces:
1. Single source of truth in pubspec.yaml (`version: 0.1.X+N`, never skipping minor/major).
2. Exact match across pubspec.yaml, README.md H1 title, top README.md changelog entry,
   PR title (on pull_request), and built Android APK metadata (when --apk is given).
3. README.md layout order: version + 2..4-word name, "O que é o jogo",
   "Baixar APK mais recente" fixed latest-release URL, and "Changelog" (YYYY-MM-DD, newest first).
4. Forbidden terms ("versão não oficial", "não oficial", "rascunho", "draft", "Passo")
   absent from PR title, README.md, and release notes.
5. In PRs (and pushes to main before tagging): version is the immediate successor of the
   highest `v0.*` git tag (`0.1.0` when none exists), and Android `versionCode` after `+`
   equals `main`'s `versionCode + 1`.
"""

from __future__ import annotations

import argparse
import datetime
import json
import os
from pathlib import Path
import re
import shlex
import shutil
import subprocess
import sys
import tempfile

EXPECTED_APP_ID = "com.sabor.royale"
EXPECTED_APK_LINK = (
    "[Baixar APK mais recente]"
    "(https://github.com/Coca69643/Sabor-Fortnite/releases/latest/download/Timberfall.apk)"
)

PUBSPEC_VERSION_RE = re.compile(r"(?m)^version:\s*(\d+\.\d+\.\d+)\+(\d+)\s*$")
V0_PATCH_RE = re.compile(r"^0\.1\.(\d+)$")
V0_TAG_RE = re.compile(r"^v0\.1\.(\d+)$")
README_H1_RE = re.compile(r"^#\s+v(\d+\.\d+\.\d+)\s+—\s+(.+?)\s*$")
CHANGELOG_ENTRY_RE = re.compile(
    r"^###\s+v(\d+\.\d+\.\d+)\s+—\s+(.+?)\s+\((\d{4}-\d{2}-\d{2})\)\s*$"
)
AAPT_PACKAGE_RE = re.compile(
    r"package:\s+name='([^']+)'\s+versionCode='([^']+)'\s+versionName='([^']+)'"
)
FORBIDDEN_PATTERNS = [
    (re.compile(r"vers[aã]o\s+n[aã]o\s+oficial", re.IGNORECASE), "versão não oficial"),
    (re.compile(r"n[aã]o\s+oficial", re.IGNORECASE), "não oficial"),
    (re.compile(r"\brascunho\b", re.IGNORECASE), "rascunho"),
    (re.compile(r"\bdraft\b", re.IGNORECASE), "draft"),
    (re.compile(r"\bpasso\b", re.IGNORECASE), "Passo"),
]


class VersionCheckError(Exception):
    """Raised when any repository version invariant fails."""


def _fail(msg: str) -> None:
    raise VersionCheckError(msg)


def _check_forbidden_terms(text: str, label: str) -> None:
    for pattern, human in FORBIDDEN_PATTERNS:
        if pattern.search(text):
            _fail(f"{label} contém termo proibido ('{human}').")


def _check_name_words(name: str, label: str) -> None:
    words = [w for w in name.strip().split() if w]
    if not (2 <= len(words) <= 4):
        _fail(
            f"{label}: o nome '{name}' deve ter de 2 a 4 palavras (encontrado: {len(words)})."
        )


def parse_pubspec(pubspec_text: str, *, require_v0_series: bool = True) -> tuple[str, int]:
    matches = list(PUBSPEC_VERSION_RE.finditer(pubspec_text))
    if len(matches) != 1:
        _fail("pubspec.yaml deve conter exatamente uma linha 'version: X.Y.Z+N'.")
    version_name = matches[0].group(1)
    version_code = int(matches[0].group(2))
    if require_v0_series:
        if not V0_PATCH_RE.match(version_name):
            _fail(
                f"pubspec.yaml: versão '{version_name}' inválida. "
                "A sequência permitida é 0.1.0, 0.1.1, 0.1.2… sem pular para 0.2.0."
            )
        if version_code < 13:
            _fail(
                f"pubspec.yaml: versionCode +{version_code} deve ser >= 13 "
                "(acima da 2.6.0+12 já instalada)."
            )
    return version_name, version_code


def parse_readme(readme_text: str) -> dict[str, str]:
    _check_forbidden_terms(readme_text, "README.md")
    lines = readme_text.splitlines()
    non_empty = [(idx, line) for idx, line in enumerate(lines) if line.strip()]
    if not non_empty:
        _fail("README.md está vazio.")

    first_idx, first_line = non_empty[0]
    m_h1 = README_H1_RE.match(first_line)
    if not m_h1:
        _fail(
            "A primeira linha do README.md deve seguir exatamente '# vX.X.X — Nome' "
            f"(encontrado: '{first_line}')."
        )
    readme_version, readme_name = m_h1.group(1), m_h1.group(2).strip()
    _check_name_words(readme_name, "Título do README.md")

    h2_headings: list[tuple[int, str]] = []
    for idx, line in enumerate(lines):
        if idx == first_idx:
            continue
        if line.startswith("# "):
            _fail(f"README.md deve ter apenas um título '#' no topo (linha {idx + 1}).")
        if line.startswith("## "):
            h2_headings.append((idx, line.strip()))

    expected_h2 = [
        "## O que é o jogo",
        f"## {EXPECTED_APK_LINK}",
        "## Changelog",
    ]
    actual_h2 = [h for _, h in h2_headings]
    if actual_h2 != expected_h2:
        _fail(
            "README.md deve conter apenas estas seções '##' e exatamente nesta ordem: "
            f"{expected_h2} (encontrado: {actual_h2})."
        )

    about_idx = h2_headings[0][0]
    apk_idx = h2_headings[1][0]
    changelog_idx = h2_headings[2][0]

    about_body = "\n".join(lines[about_idx + 1 : apk_idx]).strip()
    if not about_body:
        _fail("Seção '## O que é o jogo' no README.md não pode estar vazia.")

    between_apk_and_changelog = "\n".join(lines[apk_idx + 1 : changelog_idx]).strip()
    if between_apk_and_changelog:
        _fail(
            "Não deve haver texto extra entre o link 'Baixar APK mais recente' e '## Changelog'."
        )

    changelog_lines = lines[changelog_idx + 1 :]
    entries: list[tuple[int, str, str, str, list[str]]] = []
    current: tuple[int, str, str, str, list[str]] | None = None

    for offset, raw_line in enumerate(changelog_lines, start=changelog_idx + 2):
        stripped = raw_line.strip()
        if raw_line.startswith("### "):
            m_entry = CHANGELOG_ENTRY_RE.match(stripped)
            if not m_entry:
                _fail(
                    f"Entrada de changelog inválida na linha {offset}: '{stripped}'. "
                    "Use '### v0.1.X — Nome (AAAA-MM-DD)'."
                )
            e_ver, e_name, e_date = (
                m_entry.group(1),
                m_entry.group(2).strip(),
                m_entry.group(3),
            )
            if not V0_PATCH_RE.match(e_ver):
                _fail(f"Versão inválida no changelog (linha {offset}): 'v{e_ver}'.")
            _check_name_words(e_name, f"Changelog v{e_ver}")
            try:
                datetime.date.fromisoformat(e_date)
            except ValueError as exc:
                _fail(f"Data inválida no changelog (linha {offset}): '{e_date}' ({exc}).")
            if current is not None:
                entries.append(current)
            current = (offset, e_ver, e_name, e_date, [])
        else:
            if current is None:
                if stripped:
                    _fail(
                        f"Texto solto antes da primeira versão em '## Changelog' (linha {offset})."
                    )
            else:
                current[4].append(raw_line)

    if current is not None:
        entries.append(current)
    if not entries:
        _fail("Seção '## Changelog' precisa ter ao menos uma entrada '### v0.1.X — Nome (AAAA-MM-DD)'.")

    patches: list[int] = []
    for line_no, e_ver, _, _, body_lines in entries:
        patch_num = int(V0_PATCH_RE.match(e_ver).group(1))  # type: ignore[union-attr]
        patches.append(patch_num)
        bullets = [b.strip() for b in body_lines if b.strip().startswith("- ")]
        non_bullet = [
            b.strip()
            for b in body_lines
            if b.strip() and not b.strip().startswith("- ")
        ]
        if not bullets:
            _fail(f"Entrada v{e_ver} (linha {line_no}) precisa ter ao menos um item '- ...'.")
        if non_bullet:
            _fail(
                f"Entrada v{e_ver} (linha {line_no}) deve conter apenas itens de lista '- ...'."
            )

    for prev_p, next_p in zip(patches, patches[1:]):
        if next_p >= prev_p:
            _fail(
                "As versões em '## Changelog' devem ficar da mais recente (no topo) para a mais antiga."
            )

    _, top_ver, top_name, top_date, top_body_lines = entries[0]
    release_notes = "\n".join(top_body_lines).strip()
    _check_forbidden_terms(release_notes, "Notas da versão no Changelog")

    return {
        "readme_version": readme_version,
        "readme_name": readme_name,
        "changelog_version": top_ver,
        "changelog_name": top_name,
        "changelog_date": top_date,
        "release_notes": release_notes,
    }


def _git(repo_root: Path, *args: str, check: bool = True) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        ["git", *args],
        cwd=repo_root,
        text=True,
        capture_output=True,
        check=check,
    )


def expected_next_v0_version(repo_root: Path) -> tuple[str, str | None]:
    res = _git(repo_root, "tag", "-l", "v0.*")
    tags = [t.strip() for t in res.stdout.splitlines() if t.strip()]
    if not tags:
        return "0.1.0", None
    max_patch = -1
    max_tag: str | None = None
    for tag in tags:
        m = V0_TAG_RE.match(tag)
        if not m:
            _fail(
                f"Tag '{tag}' fora do padrão permitido 'v0.1.X'. "
                "Nunca pule de 0.1.X para 0.2.0."
            )
        patch = int(m.group(1))
        if patch > max_patch:
            max_patch = patch
            max_tag = tag
    return f"0.1.{max_patch + 1}", max_tag


def _read_pubspec_at_ref(repo_root: Path, ref: str) -> tuple[str, int]:
    res = _git(repo_root, "show", f"{ref}:pubspec.yaml", check=False)
    if res.returncode != 0:
        _fail(
            f"Não foi possível ler '{ref}:pubspec.yaml' no git ({res.stderr.strip()}). "
            "Garanta fetch completo (fetch-depth: 0) no CI."
        )
    return parse_pubspec(res.stdout, require_v0_series=False)


def _find_aapt() -> str:
    env_aapt = os.environ.get("AAPT")
    if env_aapt and Path(env_aapt).is_file():
        return env_aapt
    which_aapt = shutil.which("aapt")
    if which_aapt:
        return which_aapt
    for sdk_var in ("ANDROID_HOME", "ANDROID_SDK_ROOT"):
        sdk = os.environ.get(sdk_var)
        if not sdk:
            continue
        bt_dir = Path(sdk) / "build-tools"
        if bt_dir.is_dir():
            candidates = sorted(bt_dir.glob("*/aapt"))
            if candidates:
                return str(candidates[-1])
    _fail("Ferramenta 'aapt' não encontrada para inspecionar os metadados do APK.")
    raise AssertionError("unreachable")


def verify_apk_badging_text(
    badging_text: str, expected_version_name: str, expected_version_code: int, label: str
) -> None:
    m = AAPT_PACKAGE_RE.search(badging_text)
    if not m:
        _fail(f"Não foi possível extrair package/versionCode/versionName de {label}.")
    pkg_name, apk_code_str, apk_ver_name = m.group(1), m.group(2), m.group(3)
    if pkg_name != EXPECTED_APP_ID:
        _fail(
            f"{label}: applicationId '{pkg_name}' difere de '{EXPECTED_APP_ID}'."
        )
    if apk_ver_name != expected_version_name:
        _fail(
            f"{label}: versionName do APK ('{apk_ver_name}') não bate com "
            f"pubspec.yaml ('{expected_version_name}')."
        )
    if int(apk_code_str) != expected_version_code:
        _fail(
            f"{label}: versionCode do APK ({apk_code_str}) não bate com "
            f"pubspec.yaml (+{expected_version_code})."
        )


def verify_apk_file(
    apk_path: Path, expected_version_name: str, expected_version_code: int
) -> None:
    if not apk_path.is_file() or apk_path.stat().st_size == 0:
        _fail(f"Arquivo APK inexistente ou vazio: {apk_path}")
    aapt = _find_aapt()
    res = subprocess.run(
        [aapt, "dump", "badging", str(apk_path)],
        text=True,
        capture_output=True,
        check=False,
    )
    if res.returncode != 0:
        _fail(f"Falha ao executar aapt em {apk_path}: {res.stderr.strip()}")
    verify_apk_badging_text(
        res.stdout, expected_version_name, expected_version_code, str(apk_path)
    )


def validate_repository(
    repo_root: Path,
    *,
    mode: str = "auto",
    base_ref: str | None = None,
    pr_title: str | None = None,
    apk_paths: list[Path] | None = None,
    apk_badging_files: list[Path] | None = None,
) -> dict[str, str | int]:
    pubspec_path = repo_root / "pubspec.yaml"
    readme_path = repo_root / "README.md"
    if not pubspec_path.is_file():
        _fail(f"Arquivo ausente: {pubspec_path}")
    if not readme_path.is_file():
        _fail(f"Arquivo ausente: {readme_path}")

    version_name, version_code = parse_pubspec(
        pubspec_path.read_text(encoding="utf-8"), require_v0_series=True
    )
    readme_info = parse_readme(readme_path.read_text(encoding="utf-8"))

    if readme_info["readme_version"] != version_name:
        _fail(
            f"Divergência de versão: pubspec.yaml tem '{version_name}', "
            f"mas o título do README.md tem '{readme_info['readme_version']}'."
        )
    if readme_info["changelog_version"] != version_name:
        _fail(
            f"Divergência de versão: pubspec.yaml tem '{version_name}', "
            f"mas o topo do Changelog tem '{readme_info['changelog_version']}'."
        )
    if readme_info["changelog_name"] != readme_info["readme_name"]:
        _fail(
            f"Divergência de nome: título do README.md tem '{readme_info['readme_name']}', "
            f"mas o topo do Changelog tem '{readme_info['changelog_name']}'."
        )

    expected_title = f"v{version_name} — {readme_info['readme_name']}"

    event_name = os.environ.get("GITHUB_EVENT_NAME", "")
    github_ref = os.environ.get("GITHUB_REF", "")
    event_payload: dict[str, object] = {}
    event_path = os.environ.get("GITHUB_EVENT_PATH", "")
    if event_path and Path(event_path).is_file():
        event_payload = json.loads(Path(event_path).read_text(encoding="utf-8"))

    effective_mode = mode
    if effective_mode == "auto":
        if event_name == "pull_request":
            effective_mode = "pr"
        elif event_name == "push" and github_ref == "refs/heads/main":
            effective_mode = "push-main"
        elif event_name == "workflow_dispatch":
            effective_mode = "dispatch"
        else:
            effective_mode = "local"

    effective_pr_title = pr_title
    if effective_pr_title is None and effective_mode == "pr":
        pr_obj = event_payload.get("pull_request")
        if isinstance(pr_obj, dict) and isinstance(pr_obj.get("title"), str):
            effective_pr_title = pr_obj["title"]

    if effective_pr_title is not None:
        _check_forbidden_terms(effective_pr_title, "Título do PR")
        if effective_pr_title.strip() != expected_title:
            _fail(
                f"Título do PR ('{effective_pr_title.strip()}') não bate com "
                f"README.md e pubspec.yaml ('{expected_title}')."
            )

    next_v0, latest_v0_tag = expected_next_v0_version(repo_root)

    if effective_mode in ("pr", "push-main", "release"):
        if version_name != next_v0:
            tag_desc = latest_v0_tag if latest_v0_tag else "nenhuma tag v0.*"
            _fail(
                f"Versão '{version_name}' inválida para o próximo lançamento "
                f"(maior tag atual: {tag_desc}; esperada: '{next_v0}')."
            )

    if effective_mode == "pr":
        target_base = base_ref or f"origin/{os.environ.get('GITHUB_BASE_REF', 'main')}"
        _, main_code = _read_pubspec_at_ref(repo_root, target_base)
        if version_code != main_code + 1:
            _fail(
                f"Em um PR, o versionCode após '+' deve ser o da main + 1 "
                f"({target_base} tem +{main_code}; esperado +{main_code + 1}, "
                f"encontrado +{version_code})."
            )
    elif effective_mode in ("push-main", "release"):
        before_sha = event_payload.get("before")
        if (
            isinstance(before_sha, str)
            and len(before_sha) == 40
            and set(before_sha) != {"0"}
        ):
            cat = _git(repo_root, "cat-file", "-e", f"{before_sha}^{{commit}}", check=False)
            if cat.returncode == 0:
                _, prev_code = _read_pubspec_at_ref(repo_root, before_sha)
                if version_code != prev_code + 1:
                    _fail(
                        f"Push na main com versionCode +{version_code}, "
                        f"mas a main anterior ({before_sha[:7]}) tinha +{prev_code} "
                        f"(esperado +{prev_code + 1})."
                    )
    elif effective_mode in ("dispatch", "local"):
        head_tags = {
            t.strip()
            for t in _git(repo_root, "tag", "--points-at", "HEAD").stdout.splitlines()
            if t.strip()
        }
        if f"v{version_name}" not in head_tags:
            if version_name != next_v0:
                tag_desc = latest_v0_tag if latest_v0_tag else "nenhuma tag v0.*"
                _fail(
                    f"Versão aberta '{version_name}' não corresponde à próxima versão "
                    f"após {tag_desc} (esperada: '{next_v0}')."
                )
            ref_check = base_ref
            if ref_check is None:
                has_origin_main = (
                    _git(repo_root, "rev-parse", "-q", "--verify", "origin/main", check=False)
                    .returncode
                    == 0
                )
                head_oid = _git(repo_root, "rev-parse", "HEAD").stdout.strip()
                main_oid = (
                    _git(repo_root, "rev-parse", "origin/main").stdout.strip()
                    if has_origin_main
                    else ""
                )
                if has_origin_main and head_oid != main_oid:
                    ref_check = "origin/main"
            if ref_check:
                _, main_code = _read_pubspec_at_ref(repo_root, ref_check)
                if version_code != main_code + 1:
                    _fail(
                        f"O número após '+' (+{version_code}) deve ser o da {ref_check} + 1 "
                        f"(+{main_code + 1})."
                    )

    for badging_file in apk_badging_files or []:
        verify_apk_badging_text(
            badging_file.read_text(encoding="utf-8"),
            version_name,
            version_code,
            str(badging_file),
        )

    for apk_path in apk_paths or []:
        verify_apk_file(apk_path, version_name, version_code)

    return {
        "version_name": version_name,
        "version_code": version_code,
        "tag": f"v{version_name}",
        "release_title": expected_title,
        "artifact_name": f"timberfall-v{version_name}-android",
        "release_notes": str(readme_info["release_notes"]),
    }


def _run_self_tests() -> None:
    def make_readme(ver: str = "0.1.0", name: str = "Ilha do Eco", extra_old: str = "") -> str:
        base = (
            f"# v{ver} — {name}\n\n"
            "## O que é o jogo\n\n"
            "Jogo de sobrevivência na ilha.\n\n"
            f"## {EXPECTED_APK_LINK}\n\n"
            "## Changelog\n\n"
            f"### v{ver} — {name} (2026-12-04)\n\n"
            "- Primeira mudança importante na ilha.\n"
        )
        return base + ("\n" + extra_old.strip() + "\n" if extra_old else "")

    with tempfile.TemporaryDirectory() as tmp:
        repo = Path(tmp)
        _git(repo, "init", "-b", "main")
        _git(repo, "config", "user.email", "ci@example.com")
        _git(repo, "config", "user.name", "CI")

        # Simulate historical main at 2.6.0+12 with legacy tag v2.6.0
        (repo / "pubspec.yaml").write_text("name: sabor_royale\nversion: 2.6.0+12\n", encoding="utf-8")
        (repo / "README.md").write_text("old\n", encoding="utf-8")
        _git(repo, "add", ".")
        _git(repo, "commit", "-m", "main baseline 2.6.0+12")
        _git(repo, "tag", "v2.6.0")
        _git(repo, "update-ref", "refs/remotes/origin/main", "HEAD")

        # Branch for PR v0.1.0+13 (two commits in same PR must both pass)
        _git(repo, "checkout", "-b", "feature")
        (repo / "pubspec.yaml").write_text("name: sabor_royale\nversion: 0.1.0+13\n", encoding="utf-8")
        (repo / "README.md").write_text(make_readme("0.1.0", "Ilha do Eco"), encoding="utf-8")
        badging = repo / "badging.txt"
        badging.write_text(
            "package: name='com.sabor.royale' versionCode='13' versionName='0.1.0'\n",
            encoding="utf-8",
        )
        _git(repo, "add", ".")
        _git(repo, "commit", "-m", "commit 1 in PR")

        meta = validate_repository(
            repo,
            mode="pr",
            base_ref="origin/main",
            pr_title="v0.1.0 — Ilha do Eco",
            apk_badging_files=[badging],
        )
        assert meta["version_name"] == "0.1.0"
        assert meta["version_code"] == 13
        assert meta["tag"] == "v0.1.0"

        # Second commit in same PR keeps 0.1.0+13 and adds bullet -> still passes
        (repo / "README.md").write_text(
            make_readme("0.1.0", "Ilha do Eco") + "- Segunda melhoria no mesmo PR.\n",
            encoding="utf-8",
        )
        _git(repo, "add", "README.md")
        _git(repo, "commit", "-m", "commit 2 in same PR")
        validate_repository(
            repo,
            mode="pr",
            base_ref="origin/main",
            pr_title="v0.1.0 — Ilha do Eco",
            apk_badging_files=[badging],
        )

        def expect_fail(fn_desc: str, **kwargs: object) -> None:
            try:
                validate_repository(repo, **kwargs)  # type: ignore[arg-type]
            except VersionCheckError:
                return
            raise AssertionError(f"Deveria ter falhado: {fn_desc}")

        # Forbidden PR title words
        expect_fail(
            "PR title with Passo",
            mode="pr",
            base_ref="origin/main",
            pr_title="v0.1.0 — Passo Inicial",
        )
        expect_fail(
            "PR title mismatch",
            mode="pr",
            base_ref="origin/main",
            pr_title="v0.1.0 — Outro Nome",
        )

        # APK mismatch
        wrong_apk = repo / "wrong_apk.txt"
        wrong_apk.write_text(
            "package: name='com.sabor.royale' versionCode='12' versionName='0.1.0'\n",
            encoding="utf-8",
        )
        expect_fail(
            "APK versionCode mismatch",
            mode="pr",
            base_ref="origin/main",
            pr_title="v0.1.0 — Ilha do Eco",
            apk_badging_files=[wrong_apk],
        )

        # Wrong +versionCode (not main + 1)
        (repo / "pubspec.yaml").write_text("name: sabor_royale\nversion: 0.1.0+14\n", encoding="utf-8")
        expect_fail("versionCode +14 when main is +12", mode="pr", base_ref="origin/main")

        # Skipping 0.1.0 -> 0.2.0
        (repo / "pubspec.yaml").write_text("name: sabor_royale\nversion: 0.2.0+13\n", encoding="utf-8")
        (repo / "README.md").write_text(make_readme("0.2.0", "Ilha do Eco"), encoding="utf-8")
        expect_fail("skipping minor 0.2.0", mode="pr", base_ref="origin/main")

        # Simulate merge of v0.1.0+13 onto main + tagging v0.1.0, then test v0.1.1+14
        (repo / "pubspec.yaml").write_text("name: sabor_royale\nversion: 0.1.0+13\n", encoding="utf-8")
        (repo / "README.md").write_text(make_readme("0.1.0", "Ilha do Eco"), encoding="utf-8")
        _git(repo, "add", ".")
        _git(repo, "commit", "-m", "release 0.1.0+13")
        _git(repo, "tag", "v0.1.0")
        _git(repo, "update-ref", "refs/remotes/origin/main", "HEAD")

        # Reusing 0.1.0 in next PR after tag v0.1.0 exists must fail
        expect_fail("reusing tagged 0.1.0 in new PR", mode="pr", base_ref="origin/main")

        # Next PR must be 0.1.1+14 (and 0.1.2 must fail)
        (repo / "pubspec.yaml").write_text("name: sabor_royale\nversion: 0.1.2+14\n", encoding="utf-8")
        (repo / "README.md").write_text(
            make_readme(
                "0.1.2",
                "Combate na Vila",
                "### v0.1.0 — Ilha do Eco (2026-12-04)\n\n- Versão inicial.",
            ),
            encoding="utf-8",
        )
        expect_fail("skipping patch 0.1.0 -> 0.1.2", mode="pr", base_ref="origin/main")

        (repo / "pubspec.yaml").write_text("name: sabor_royale\nversion: 0.1.1+14\n", encoding="utf-8")
        (repo / "README.md").write_text(
            make_readme(
                "0.1.1",
                "Combate na Vila",
                "### v0.1.0 — Ilha do Eco (2026-12-04)\n\n- Versão inicial.",
            ),
            encoding="utf-8",
        )
        meta2 = validate_repository(
            repo,
            mode="pr",
            base_ref="origin/main",
            pr_title="v0.1.1 — Combate na Vila",
        )
        assert meta2["version_name"] == "0.1.1"
        assert meta2["version_code"] == 14

    print("check_version.py self-tests passed.")


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Validate TIMBERFALL versioning rules.")
    parser.add_argument(
        "--repo-root",
        type=Path,
        default=Path(__file__).resolve().parent.parent,
        help="Path to repository root.",
    )
    parser.add_argument(
        "--mode",
        choices=("auto", "pr", "push-main", "release", "dispatch", "local"),
        default="auto",
    )
    parser.add_argument("--base-ref", default=None)
    parser.add_argument("--pr-title", default=None)
    parser.add_argument("--apk", type=Path, action="append", default=[])
    parser.add_argument("--apk-badging-file", type=Path, action="append", default=[])
    parser.add_argument("--shell-vars", action="store_true")
    parser.add_argument("--print-tag", action="store_true")
    parser.add_argument("--github-output", type=Path, default=None)
    parser.add_argument("--extract-release-notes", type=Path, default=None)
    parser.add_argument("--self-test", action="store_true")
    args = parser.parse_args(argv)

    if args.self_test:
        _run_self_tests()
        return 0

    if args.print_tag:
        try:
            ver, _ = parse_pubspec(
                (args.repo_root.resolve() / "pubspec.yaml").read_text(encoding="utf-8")
            )
        except VersionCheckError as exc:
            print(f"ERRO DE VERSÃO: {exc}", file=sys.stderr)
            return 1
        print(f"v{ver}")
        return 0

    try:
        meta = validate_repository(
            args.repo_root.resolve(),
            mode=args.mode,
            base_ref=args.base_ref,
            pr_title=args.pr_title,
            apk_paths=args.apk,
            apk_badging_files=args.apk_badging_file,
        )
    except VersionCheckError as exc:
        print(f"ERRO DE VERSÃO: {exc}", file=sys.stderr)
        return 1

    if args.extract_release_notes is not None:
        args.extract_release_notes.parent.mkdir(parents=True, exist_ok=True)
        args.extract_release_notes.write_text(
            str(meta["release_notes"]) + "\n", encoding="utf-8"
        )

    if args.github_output is not None:
        with args.github_output.open("a", encoding="utf-8") as fh:
            for key in (
                "version_name",
                "version_code",
                "tag",
                "release_title",
                "artifact_name",
            ):
                fh.write(f"{key}={meta[key]}\n")

    if args.shell_vars:
        print(f"VERSION_NAME={shlex.quote(str(meta['version_name']))}")
        print(f"VERSION_CODE={shlex.quote(str(meta['version_code']))}")
        print(f"TAG={shlex.quote(str(meta['tag']))}")
        print(f"RELEASE_TITLE={shlex.quote(str(meta['release_title']))}")
        print(f"ARTIFACT_NAME={shlex.quote(str(meta['artifact_name']))}")
    else:
        print(
            f"Versão verificada: {meta['release_title']} "
            f"(+{meta['version_code']}, artefato {meta['artifact_name']})"
        )
    return 0


if __name__ == "__main__":
    sys.exit(main())
