The warning is on stderr and assembly still succeeds, including through
the external backend. Equality with the limit is quiet.

  $ PATH="${TESTDIR}/../../..:$PATH"
  $ input="${TESTDIR}/warn_stack_size.ll"
  $ llpc_backend.py -mcmodel=small -mrelocation-model=static "$input" -o external.s 2> actual.warn
  $ cg_test.py --relocation-model=static --reparse-after=all "$input" -o resumed.s 2> resumed.warn
  $ llc -O3 -relocation-model=static "$input" -o llvm.s 2> llvm.warn
  $ cat actual.warn
  warning: <unknown>:0:0: stack frame size (520) exceeds limit (519) in function 'over'
  $ cmp actual.warn llvm.warn
  $ cmp actual.warn resumed.warn
  $ cmp external.s resumed.s
  $ sed 's/ "warn-stack-size"="[0-9]*"//' "$input" > plain.ll
  $ cg_test.py --relocation-model=static plain.ll -o plain.s
  $ cmp external.s plain.s
  $ clang -w -c external.s -o external.o

With debug information the warning names the file and the line of the
function's scope.

  $ input="${TESTDIR}/warn_stack_size_debug.ll"
  $ cg_test.py "$input" -o debug.s
  warning: big.c:8:0: stack frame size (4008) exceeds limit (100) in function 'big'
  $ cg_test.py --reparse-after=all "$input" -o debug_resumed.s
  warning: big.c:8:0: stack frame size (4008) exceeds limit (100) in function 'big'
  $ llc "$input" -o llvm.s
  warning: big.c:8:0: stack frame size (4008) exceeds limit (100) in function 'big'
