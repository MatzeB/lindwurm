"""Writes Python's canonical print of each given .mi file into the directory argument; uses python/ with its venv.
The output is the fixture set tests/fixtures/generic_mir/canonical (generic-dialect files only)."""
import sys, os
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'python'))
from io import StringIO
from x86.parse import parse_mir
from mir_print.print import print_file
from x86.print import print_context
out_dir = sys.argv[1]
ok = bad = 0
for path in sys.argv[2:]:
    text = open(path).read()
    target = os.path.join(out_dir, path.replace('/', '__'))
    try:
        module = parse_mir(StringIO(text))
        out = StringIO()
        print_file(print_context(out), module)
        open(target, 'w').write(out.getvalue())
        ok += 1
    except Exception as error:
        open(target + '.err', 'w').write(f"{type(error).__name__}: {error}\n")
        bad += 1
print(ok, bad)
