Ws takes a symbol with an optional addend, or a block label.

  $ PATH="${TESTDIR}/../../..:$PATH"
  $ input="${TESTDIR}/inline_asm_ws.ll"
  $ cg_test.py "$input" -o actual.s
  $ llc -O3 "$input" -o llvm.s
  $ cg_test.py "${TESTDIR}/inline_asm_ws_check.ll" -o check.s
  $ sed -n '/^symbol_without_offset:/,/size.*symbol_without_offset/p' llvm.s | grep -q 'leaq.*table(%rip)'
  $ cc -w actual.s check.s -o actual
  $ ./actual

A null pointer does not satisfy the constraint.

  $ sed 's/ptr @table)$/ptr null)/' "$input" > bad.ll
  $ cg_test.py bad.ll -o /dev/null 2> error
  [1]
  $ grep -o 'inline asm constraint \^Ws requires a symbol or block label' error | tail -1
  inline asm constraint ^Ws requires a symbol or block label
