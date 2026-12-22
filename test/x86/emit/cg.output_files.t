The driver and the external backend write the assembly and the stack-usage
report through temporary files they rename once everything is written: a
failed compile leaves neither a new file nor a changed old one. Files keep
the mode a plain open would give them, and /dev/null takes the output
directly.

  $ PATH="${TESTDIR}/../../..:$PATH"
  $ input="${TESTDIR}/../isel/inline_asm_registers_reject.ll"
  $ umask 022
  $ cg_test.py --function=fits -stack-usage-file=out.su "$input" -o out.s
  $ cp out.s good.s; cp out.su good.su
  $ stat -c %a out.s out.su
  644
  644
  $ chmod 600 out.s
  $ cg_test.py -stack-usage-file=out.su "$input" -o out.s
  error: @too_many: inline assembly requires more registers than available: 'mov $$1, $0'
  [1]
  $ cmp out.s good.s && cmp out.su good.su && stat -c %a out.s
  600
  $ cg_test.py "$input" -o new.s
  error: @too_many: inline assembly requires more registers than available: 'mov $$1, $0'
  [1]
  $ llpc_backend.py "$input" -o new.s
  llpc_backend.py: @too_many: inline assembly requires more registers than available: 'mov $$1, $0'
  [1]
  $ llpc_backend.py "$input" -o out.s
  llpc_backend.py: @too_many: inline assembly requires more registers than available: 'mov $$1, $0'
  [1]
  $ cmp out.s good.s
  $ ls -A
  good.s
  good.su
  out.s
  out.su

A later good compile replaces the file and keeps its mode; a symbolic link
keeps pointing at the new file.

  $ cg_test.py --function=fits "$input" -o out.s
  $ stat -c %a out.s
  600
  $ ln -s out.s link.s
  $ cg_test.py --function=fits "$input" -o link.s
  $ test -L link.s && cmp link.s good.s
  $ cg_test.py --function=fits "$input" -o /dev/null
  $ cg_test.py --function=fits "$input" -o - > piped.s; cmp piped.s good.s

A name that stands for a descriptor is written through it, even with a
regular file behind it: /dev/stdout, /dev/fd/1 and a link to /dev/stdout
into an anonymous temporary file, and /dev/stdout inside a group of
commands redirected to one file, where the other output stays in order.

  $ python3 - "$input" <<'EOF'
  > import subprocess, sys, tempfile
  > for target in ("/dev/stdout", "/dev/fd/1", "/proc/self/fd/1"):
  >     with tempfile.TemporaryFile() as file:
  >         subprocess.run(["cg_test.py", "--function=fits", sys.argv[1], "-o", target], stdout=file, check=True)
  >         file.seek(0)
  >         print(target, file.read() == open("good.s", "rb").read())
  > EOF
  /dev/stdout True
  /dev/fd/1 True
  /proc/self/fd/1 True
  $ ln -s /dev/stdout stdout-link
  $ cg_test.py --function=fits "$input" -o stdout-link > via-link.s; cmp via-link.s good.s
  $ { echo before; cg_test.py --function=fits "$input" -o /dev/stdout; echo after; } > group.s
  $ (echo before; cat good.s; echo after) | cmp - group.s
  $ ls -A | grep -c tmp
  0
  [1]
