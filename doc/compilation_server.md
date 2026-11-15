# Compilation server

`cg_server.py` serves LLVM-to-assembly compilation from a frozen copy of the
checkout. It binds to loopback only. Network deployment and authentication are
left for later; this version serves trusted clients on the same machine.

Start it with the checkout's Python environment and generated tables ready:

```bash
make generated
uv run python cg_server.py -j 4 --port 8765
```

Select it for llpc configurations in `bench.py` with `LLPC_SERVER`:

```bash
LLPC_SERVER=http://127.0.0.1:8765 uv run python scripts/bench.py [options]
```

Without the variable, benchmarks compile locally as before. Linking and running
remain local in either case. A configured server's failure is an error, with no
local fallback. The normal benchmark policy for dirty checkouts still applies
(`--allow-dirty` to snapshot uncommitted changes).

To compile a file directly, put client options before the input, and compiler
options after it:

```bash
LLPC_SERVER=http://127.0.0.1:8765 uv run python cg_client.py -o output.s input.ll --no-stack-coloring
```

The client computes its expected compiler content hash from its checkout,
including uncommitted compiler changes. `--expected-revision SHA256` overrides
that expectation explicitly. This is the content hash printed at server startup,
not a Git commit ID.

## Identity and snapshots

The service and benchmark harness share `scripts/compiler_identity.py`'s
manifest and hash format. Compiler source and data, untracked compiler files,
and the actual ignored generated tables in `x86/gen` and `llvm_ir/gen` contribute.
Documentation, tests and checkout paths do not. Thus a documentation-only commit
can match, while two checkouts at the same commit with different compiler edits
or generated tables cannot.

At startup the service copies the manifest's files into a private temporary
directory, verifies the copy and rechecks the original manifest. Every job runs
from that copy; later checkout edits do not alter the running compiler. Restart
the service to pick up changes. The Git commit is reported for human reference.
The benchmark assembly cache also includes the server's Python identity and
Python environment settings, rather than the client's interpreter identity.

## Protocol and execution

`GET /v1/info` reports `identity`, `commit` and `jobs`. `identity` contains
`source_sha256`, `python` and `environment`.

`POST /v1/compile` accepts a JSON object with required `source_sha256` and
`llvm_ir` strings, and an optional `args` array of compiler option strings.
The server checks the expected hash before launching a compiler and returns
HTTP 409 on mismatch, including when the expectation is missing. A completed
compilation returns `source_sha256`, `returncode`, `stdout` (assembly on success)
and `stderr`. Compiler failures retain their diagnostics and exit status.

Each job starts a fresh `cg_test.py` subprocess, avoiding shared compiler globals
between jobs. At most `--jobs` compilations run concurrently; a busy service
returns HTTP 503 and clients retry within their request deadline. There is no
server-side job queue. Jobs have a server timeout (`--timeout`, default 1800
seconds). Requests are limited to 128 MiB. The supported compilation options
are listed in `cg_server.py`; driver actions such as test updates, output paths
and debug imports, and embedded MIR RUN headers, are rejected.
