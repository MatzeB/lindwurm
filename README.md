# llparse

An LLVM IR parser and experimental x86-64 backend, lowering `.ll` files through
instruction selection, scheduling and register allocation to assembly.

## Development setup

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

Python 3.12+ is required. Run the checks with:

```bash
bash scripts/lint.sh
bash scripts/test.sh
```

See [AGENTS.md](AGENTS.md) for the project layout and development conventions,
and [doc/](doc/) for backend design notes.
