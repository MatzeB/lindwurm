A `select` of structs selects member by member, as SelectionDAG splits it
(x86/isel/lower_generic.py): one `cmov` per member of the `{ ptr, i32 }`
results, on the flags of one comparison.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py -o select.s ${TESTDIR}/struct_select.ll
  $ grep -E 'cmp|cmov' select.s
  \tcmpl\t%edx, %ecx (esc)
  \tcmovlq\t%rsi, %rax (esc)
  \tcmovll\t%ecx, %edx (esc)
