  $ PATH=${TESTDIR}/../..:$PATH
  $ llvm-as ${TESTDIR}/mixed_md5.ll -o /dev/null
  $ cg_test.py ${TESTDIR}/mixed_md5.ll -o mixed.s
  $ grep -E '^[[:space:]]*\.file[[:space:]]+[0-9]' mixed.s | sed 's/^[[:space:]]*//'
  .file	0 "/src" "main.c"
  .file	1 "/src" "header.h"
  $ cc -w -c mixed.s -o mixed.o
