A constructor keyed to a comdat is in the key's section group, so that the
linker drops it with the copy of the group it drops: the group of
`_ZN1SIiE1xE` holds the initializer and its `.init_array` and `.fini_array`
entries, of each priority (structor_comdat_asm.mi has the assembly).

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py ${TESTDIR}/structor_comdat.ll -o structor.s
  $ cc -w -c structor.s -o structor.o
  $ readelf -g -W structor.o | grep -v '^ *\[Index\]' | sed -e 's/\[ *[0-9]*\]//g' -e 's/  */ /g'
  
  COMDAT group section `.group' [_ZN1SIiE1xE] contains 11 sections:
   .text.init_x
   .rela.text.init_x
   .bss
   .init_array.101
   .rela.init_array.101
   .init_array
   .rela.init_array
   .fini_array.200
   .rela.fini_array.200
   .fini_array
   .rela.fini_array
  
  COMDAT group section `.group' [keyed_function] contains 3 sections:
   .text.keyed_function
   .init_array
   .rela.init_array

Two modules define the inline variable `@shared` and its initializer, keyed
to it: the program runs one of the two initializers, and both unkeyed ones.

  $ cg_test.py ${TESTDIR}/structor_comdat_a.ll -o a.s
  $ cg_test.py ${TESTDIR}/structor_comdat_b.ll -o b.s
  $ cg_test.py ${TESTDIR}/structor_comdat_check.ll -o check.s
  $ cc -w a.s b.s check.s -o check
  $ ./check
