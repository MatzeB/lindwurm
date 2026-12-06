Static and PIC code use their respective jump table and symbol encodings.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ input="${TESTDIR}/static_addressing.ll"
  $ llpc_backend.py -mcmodel=small -mrelocation-model=static "$input" -o static.s
  $ llpc_backend.py -mcmodel=small -mrelocation-model=pic "$input" -o pic.s
  $ grep -Eq 'jmpq[[:space:]]+\*\.LJTI[^()]*\(,%rdi,8\)' static.s
  $ grep -Eq '\.quad[[:space:]]+\.LBB' static.s
  $ grep -Eq 'movq[[:space:]]+local_values\(,%rdi,8\)' static.s
  $ grep -Eq 'movq[[:space:]]+local_values\(%rdi\)' static.s
  $ grep -Eq 'movl[[:space:]]+\$local_values\+16' static.s
  $ grep -Eq '\.long[[:space:]]+\.LBB[^-]*-\.LJTI' pic.s
  $ grep -Eq 'leaq[[:space:]]+local_values\(%rip\)' pic.s
  $ grep -q 'external_values@GOTPCREL' static.s && grep -q 'external_values@GOTPCREL' pic.s
  $ cg_test.py --relocation-model=static --reparse-after=all "$input" -o reparsed.s
  $ cmp static.s reparsed.s
  $ cg_test.py --relocation-model=static --check-regalloc "$input" -o checked.s
  $ cmp static.s checked.s
  $ cg_test.py "${TESTDIR}/static_addressing_check.ll" -o check.s
  $ llc -O3 -relocation-model=static "$input" -o oracle.s
  $ cc -w -no-pie static.s check.s -o static
  $ cc -w -pie pic.s check.s -o pic
  $ cc -w -no-pie oracle.s check.s -o oracle
  $ ./static && ./pic && ./oracle
