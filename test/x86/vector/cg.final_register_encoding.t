The result may have a widened MIR constraint before encoding is chosen.
The final instruction must be able to name its assigned register.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --start-before=x86.evex.x86_use_evex_forms --stop-after=x86.evex.x86_use_evex_forms "${TESTDIR}/final_register_encoding.mi" > diagnostic 2>&1
  [1]
  $ grep -o 'result 1 (dst) uses \$YMM17, which is not in the final opcode class vr256' diagnostic
  result 1 (dst) uses $YMM17, which is not in the final opcode class vr256
