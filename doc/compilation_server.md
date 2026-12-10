# Compilation server

`cg_server.py` serves LLVM-to-assembly compilation from a frozen copy of the
checkout. It binds to loopback by default. Use `--host` to select a different
IPv4 address or hostname. The service has no authentication and is intended for
trusted clients.

Start it with the checkout's Python environment and generated tables ready:

```bash
make generated
uv run python cg_server.py -j 4 --port 8765
```

To accept connections from other machines on all IPv4 interfaces:

```bash
./cg_server.py --host 0.0.0.0 -j 4 --port 8765
```

On those machines, set `LLPC_SERVER=http://SERVER_HOSTNAME:8765`.

Select it for llpc configurations in `bench.py` with `LLPC_SERVER`:

```bash
LLPC_SERVER=http://127.0.0.1:8765 uv run python scripts/bench.py [options]
```

Without the variable, benchmarks compile locally as before. Linking and running
remain local in either case. `bench.py --remote-jobs N` bounds the requests in
flight, by default 1.3 times the `jobs` that `GET /v1/info` reports; the
server still runs at most its own `--jobs` compilations at once. By default, a configured server's failure is an
error. `LLPC_REMOTE_FALLBACK=local` permits local compilation when a multiplexer
rejects revision admission. Compiler errors and revision mismatches still fail.
The normal benchmark policy for dirty checkouts still applies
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
The JSON text uses UTF-8 surrogate escapes for assembly bytes that are
invalid UTF-8. The client and benchmark builder restore the original bytes.

Each job starts a fresh `cg_test.py` subprocess, avoiding shared compiler globals
between jobs. At most `--jobs` compilations run concurrently; a busy service
returns HTTP 503 and clients retry within their request deadline. There is no
server-side job queue. Jobs have a server timeout (`--timeout`, default 1800
seconds). Requests are limited to 128 MiB. The supported compilation options
are listed in `cg_server.py`; driver actions such as test updates, output paths
and debug imports, and embedded MIR RUN headers, are rejected.

## Multiple revisions

Start the multiplexer with a repository that already contains the requested
commits (it does not fetch):

```bash
./cg_mux.py --repository /path/to/llparse --host 0.0.0.0 -j 8 --revisions 5 --replacement-interval 300
```

Workers use the same `LLPC_SERVER` variable. Their checkout must be pristine,
including staged changes and untracked files; dirty configurations are rejected
by the multiplexer even if `bench.py --allow-dirty` would allow a single server.
Requests name both the full Git commit ID and expected compiler content hash.
The worker's and server's generated tables must agree. Hash mismatches fail
before any LLVM compilation and never trigger local fallback.

The multiplexer creates one detached Git worktree per resident commit, runs
`make generated`, then starts a server on a private Unix socket. Each server
still takes a frozen compiler snapshot. The service wrapper comes from the
multiplexer's checkout, so requested compiler revisions do not themselves need
to contain the server scripts. The child servers all use the multiplexer's
Python interpreter. `--startup-timeout` bounds preparation and startup;
`--timeout` bounds individual compilations.

All revisions share the `-j` job limit. Up to five revisions are resident by
default. Empty slots fill immediately; one bringup runs at a time. With all slots
occupied, a new revision replaces the least recently requested idle revision,
at most once every 300 seconds by default. Active requests are never evicted.
If all revisions are busy, preparation is already in progress, or replacement
would violate the cooldown, the request receives HTTP 503 with `Retry-After`
and a `revision_all_busy`, `revision_starting` or `revision_cooldown` reason.
Retired revisions may return later under the same admission rules.

To compile locally on these admission rejections:

```bash
LLPC_SERVER=http://SERVER_HOSTNAME:8765 LLPC_REMOTE_FALLBACK=local uv run python scripts/bench.py [options]
```

The standalone client also accepts `--remote-fallback local`. It sends its HEAD
commit by default; `--revision REVISION` chooses a different local Git revision
and can be combined with `--expected-revision HASH`. Local fallback requires
the local compiler to match that expected hash. `bench.py` retries under the
local compiler's assembly cache key, preserving cache provenance. Busy compile
slots are retried by clients within their request deadline; revision admission
rejections are returned immediately. There is no server-side job queue.

The multiplexer shows a live terminal row for each revision, including its active
job count, a starting row during preparation, and total jobs versus capacity.
The queued count is explicitly zero because jobs are not queued on the server.
Redirected output uses plain status lines on changes; `--no-status` disables the
display. Ctrl-C or SIGTERM shuts down the children and removes their worktrees
and Git worktree registrations. SIGKILL cannot perform this cleanup.

## Revision launcher and Unix sockets

The checkout/build/start/retire instructions also live in a standalone launcher:

```bash
./cg_revision.py HEAD /tmp/my-llpc-revision --repository /path/to/llparse -j 4
```

The working directory must not exist. It holds `checkout/`, `server.sock` and
`server.log`. The launcher prints the endpoint and content hash once ready;
on exit it kills the child process group, removes the Git worktree through Git,
and removes the owned working directory. Failed builds are cleaned up too, with
the log tail included in the error.

To serve an existing checkout over a Unix socket without creating a worktree:

```bash
./cg_server.py --socket /tmp/llpc.sock -j 4
LLPC_SERVER=unix:///tmp/llpc.sock ./cg_client.py -o output.s input.ll
```

`--root PATH` selects the compiler checkout to snapshot. Socket paths should be
short: macOS limits Unix socket addresses to roughly 100 bytes. An existing
socket path is never overwritten, and normal server shutdown removes its socket.

Multiplexers add `POST /v1/ensure` to prepare/check a revision before compilation.
`GET /v1/info` identifies a multiplexer and reports its resident commits and
capacity. Both ensure and compile requests require `revision`, `pristine: true`
and `source_sha256`. Single-revision servers also accept ensure requests but
continue to check content identity independently of commit identity.
