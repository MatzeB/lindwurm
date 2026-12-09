ELF globals with conflicting section flags have separate section identities.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py ${TESTDIR}/explicit_section_flags.ll -o sections.s
  $ grep -c 'rodata.mixed,"aw",@progbits,unique,1' sections.s
  1
  $ grep -c 'rodata.mixed,"a",@progbits,unique,2' sections.s
  2
  $ grep -c 'rodata.ordinary,"a",@progbits$' sections.s
  2
  $ cc -w sections.s -o sections
  $ ./sections
