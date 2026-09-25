"""Exercise the linear-history hook through real Git reference updates."""

from __future__ import annotations

import os
import shutil
import subprocess
from pathlib import Path

import pytest


def _git(
    repo: Path, *args: str, check: bool = True
) -> subprocess.CompletedProcess[str]:
    git = shutil.which("git")
    assert git is not None
    return subprocess.run(
        [git, *args], cwd=repo, capture_output=True, text=True, check=check
    )


def _commit(repo: Path, name: str) -> None:
    (repo / name).write_text(name, encoding="utf-8")
    _git(repo, "add", name)
    _git(repo, "commit", "-m", name)


@pytest.fixture
def repo(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> Path:
    for name in os.environ:
        if name.startswith("GIT_"):
            monkeypatch.delenv(name)
    monkeypatch.setenv("GIT_CONFIG_NOSYSTEM", "1")
    monkeypatch.setenv("GIT_CONFIG_GLOBAL", os.devnull)
    _git(tmp_path, "init", "-b", "main")
    _git(tmp_path, "config", "user.name", "Hook Test")
    _git(tmp_path, "config", "user.email", "hook@example.invalid")
    hooks = Path(__file__).resolve().parents[2] / ".githooks"
    shutil.copytree(hooks, tmp_path / ".githooks")
    _git(tmp_path, "config", "core.hooksPath", ".githooks")
    _git(tmp_path, "add", ".githooks")
    _git(tmp_path, "commit", "-m", "root")
    return tmp_path


def test_linear_commits_amend_rebase_and_fast_forward(repo: Path) -> None:
    _commit(repo, "main-change")
    _git(repo, "commit", "--amend", "-m", "amended")
    _git(repo, "switch", "-c", "feature")
    _commit(repo, "feature-change")
    _git(repo, "switch", "main")
    _commit(repo, "another-main-change")
    _git(repo, "switch", "feature")
    _git(repo, "rebase", "main")
    _git(repo, "switch", "main")
    _git(repo, "merge", "--ff-only", "feature")
    assert _git(repo, "rev-list", "--count", "--merges", "main").stdout.strip() == "0"


@pytest.mark.parametrize("manual_commit", [False, True])
def test_reject_merge_on_main(repo: Path, manual_commit: bool) -> None:
    _git(repo, "switch", "-c", "feature")
    _commit(repo, "feature-change")
    _git(repo, "switch", "main")
    before = _git(repo, "rev-parse", "main").stdout
    if manual_commit:
        _git(repo, "merge", "--no-ff", "--no-commit", "feature")
        result = _git(repo, "commit", "--no-verify", "-m", "merge", check=False)
    else:
        result = _git(
            repo,
            "merge",
            "--no-ff",
            "--no-verify",
            "-m",
            "merge",
            "feature",
            check=False,
        )
    assert result.returncode != 0
    assert "main must have linear history" in result.stderr
    assert _git(repo, "rev-parse", "main").stdout == before


def test_reject_fast_forward_with_merge_ancestor(repo: Path) -> None:
    _git(repo, "switch", "-c", "feature")
    _commit(repo, "feature-change")
    _git(repo, "switch", "main")
    _commit(repo, "main-change")
    before = _git(repo, "rev-parse", "main").stdout
    _git(repo, "switch", "feature")
    _git(repo, "merge", "-m", "merge allowed on feature", "main")
    _git(repo, "tag", "merge-backup")
    _commit(repo, "after-merge")
    # Main is protected even when another branch is checked out.
    result = _git(repo, "update-ref", "refs/heads/main", "HEAD", check=False)
    assert result.returncode != 0
    assert "main must have linear history" in result.stderr
    _git(repo, "switch", "main")
    result = _git(repo, "merge", "--ff-only", "feature", check=False)
    assert result.returncode != 0
    assert "main must have linear history" in result.stderr
    assert _git(repo, "rev-parse", "main").stdout == before
