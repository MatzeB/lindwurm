File-scope assembly defines symbols and macros for the whole module. The
standalone MIR must retain globals that only the assembler text names.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py "${TESTDIR}/module_asm.ll" -o direct.s
  $ cg_test.py "${TESTDIR}/module_asm.ll" --reparse-after=all -o reparsed.s
  $ cg_test.py "${TESTDIR}/module_asm_asm.mi" -o captured.s
  $ cmp direct.s reparsed.s
  $ cmp direct.s captured.s
  $ cg_test.py "${TESTDIR}/module_asm_check.ll" -o check.s
  $ cc -w -o check captured.s check.s
  $ ./check

An assembly-only input has a preamble even when no function is emitted.

  $ printf 'module asm ".data\\0Amodule_only: .byte 7"\n' > only.ll
  $ cg_test.py only.ll -o only.s
  $ grep -c '^module_only: .byte 7$' only.s
  1

  $ sed -n '1,3p' "${TESTDIR}/module_asm_asm.mi" > only.mi
  $ { printf 'data {\n'; cat only.ll; printf '}\n'; } >> only.mi
  $ cg_test.py only.mi -o only-mir.s
  $ cmp only.s only-mir.s
