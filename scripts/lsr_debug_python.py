"""Run Python's cg_test.py with strength reduction's DEBUG output on, for comparison with
Rust's `LLPARSE_LSR_DEBUG=1 cg_test`:

    python/.venv/bin/python scripts/lsr_debug_python.py [--python-repo DIR] CG_TEST_ARGS...

Both print, per loop, "LSR on loop %header:" with the uses and their initial formulas, and
"LSR function %header:" with the chosen plan."""
import os
import sys

repo = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "python")
args = sys.argv[1:]
if args and args[0] == "--python-repo":
    repo, args = args[1], args[2:]
args = [os.path.abspath(a) if os.path.exists(a) else a for a in args]
os.chdir(repo)
sys.path.insert(0, ".")
import llvm_transform.strength_reduction as strength_reduction  # noqa: E402

strength_reduction.DEBUG = True
import cg_test  # noqa: E402

sys.argv = ["cg_test.py", *args]
cg_test.main()
