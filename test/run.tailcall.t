Exercise forwarded integer, byte, and pointer results, duplicated and permuted
arguments, and tail calls following an ordinary call. Check preserved registers,
stack alignment, and the variadic AL input even when the result occupies RAX.

  $ [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null || exit 80
  $ PATH=${TESTDIR}/..:$PATH
  $ cg_test.py -o tailcall.s ${TESTDIR}/tailcall.ll
  $ cc -O2 -fomit-frame-pointer -no-pie -o tailcall tailcall.s ${TESTDIR}/tailcall.c
  $ ./tailcall
  tail calls: OK
