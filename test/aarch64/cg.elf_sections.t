Cold code and its exception table share a group. Other exception tables
and jump tables follow their functions. Global data gets separate sections.
Use an ordinary global for @seen here to check BSS and address significance.

  $ PATH=${TESTDIR}/../..:$PATH
  $ sed -e 's/^@seen = thread_local /@seen = /' -e 's/^define void @rethrow() noinline/$rethrow = comdat any\ndefine linkonce_odr void @rethrow() cold comdat/' ${TESTDIR}/../unit/aarch64_run/eh_check.ll > cold.ll
  $ cg_test.py -function-sections -data-sections cold.ll > cold.s
  $ grep '^\.section' cold.s | grep -E 'rethrow|main|input|seen'
  .section\t.text.unlikely.rethrow,"axG",@progbits,rethrow,comdat (esc)
  .section\t.gcc_except_table.rethrow,"aG",@progbits,rethrow,comdat (esc)
  .section\t.text.main,"ax",@progbits (esc)
  .section\t.gcc_except_table.main,"a",@progbits (esc)
  .section\t.data.input,"aw",@progbits (esc)
  .section\t.bss.seen,"aw",@nobits (esc)
  $ cg_test.py -function-sections --start-after=llvm2mir ${TESTDIR}/jump_tables_linux_asm.mi > tables.s
  $ grep '^\.section' tables.s | grep ten_cases
  .section\t.text.ten_cases,"ax",@progbits (esc)
  .section\t.rodata.ten_cases,"a",@progbits (esc)

Clang normally requests address significance on ELF. Static relocation
also accepts position-independent addressing.

  $ llpc_backend.py -mrelocation-model=static -addrsig cold.ll -o static.s
  $ grep 'addrsig' static.s | grep -E 'addrsig$| (input|seen)$'
  \t.addrsig (esc)
  \t.addrsig_sym input (esc)
  \t.addrsig_sym seen (esc)
