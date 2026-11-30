# Development

Enable the repository's Git hook in each clone, especially before letting coding
agents work on it:

```bash
git config --local core.hooksPath .githooks
```

The hook rejects updates to `main` whose history contains merge commits,
including fast-forwards to branches that already contain merges. Rebase onto
`main`, then integrate with `git merge --ff-only`; use `git pull --rebase` when
updating from a remote. Other branches and tags are unaffected.

This is a local guard: it depends on keeping the hook installed and enabled.

`nix develop` provides `uv`, Python for table generation, Bash and the native
build tools. With direnv configured, run `direnv allow` to load the shell
when you enter the checkout.

Python 3.12+ is required. Run the checks with:

```bash
bash scripts/lint.sh
bash scripts/test.sh
```

Parallel tests are grouped by file so module-scoped compiled libraries are
built once per fixture parameter. For just the unit tests, run
`uv run pytest -q -n auto test/unit ir/tests`. Override the worker count with
`LLPARSE_PYTEST_JOBS` when using the test script, or `-n` with pytest.

See [AGENTS.md](../AGENTS.md) for the project layout and development
conventions, and the other documents in [doc/](.) for backend design notes.
