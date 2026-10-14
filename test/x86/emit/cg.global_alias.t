An alias is its aliasee's address under another name, `name = target+offset`
after every definition, with the linkage and visibility directives of a
definition and `.type @function` for a function, as llc writes it
(x86/emit_data.py). C++ calls the complete-object constructor C1, which clang
makes an alias of the base-object constructor C2.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py -o alias.s ${TESTDIR}/global_alias.ll
  $ sed -n '/^\.size\ttable/,$p' alias.s
  .size\ttable, 16 (esc)
  .globl\tsecond (esc)
  second = table+4
  .weak\tweak_table (esc)
  weak_table = table
  .globl\thidden_table (esc)
  .hidden\thidden_table (esc)
  hidden_table = table
  local_table = table
  .globl\t_ZN1SC1Ev (esc)
  .type\t_ZN1SC1Ev,@function (esc)
  _ZN1SC1Ev = _ZN1SC2Ev
  .weak\t_ZN1SC1Ei (esc)
  .type\t_ZN1SC1Ei,@function (esc)
  _ZN1SC1Ei = _ZN1SC2Ei
  .globl\tagain (esc)
  .type\tagain,@function (esc)
  again = _ZN1SC1Ev
  .section\t.note.GNU-stack,"",@progbits (esc)

Mach-O has no `.type`; symbols take their underscore. As llc writes it, a
weak alias is a `.weak_reference`, since Mach-O has no weak definition of a
symbol set to an expression, and an alias into an object is an `.alt_entry`,
so that the linker keeps the object whole.

  $ cg_test.py -o alias_darwin.s ${TESTDIR}/global_alias_darwin.ll
  $ sed -n '/^_table:/,$p' alias_darwin.s
  _table:
  \t.long\t1 (esc)
  \t.long\t2 (esc)
  \t.long\t3 (esc)
  \t.long\t4 (esc)
  .globl\t_second (esc)
  .alt_entry\t_second (esc)
  _second = _table+4
  .weak_reference\t_weak_table (esc)
  _weak_table = _table
  .globl\t_hidden_table (esc)
  .private_extern\t_hidden_table (esc)
  _hidden_table = _table
  _local_table = _table
  .globl\t__ZN1SC1Ev (esc)
  __ZN1SC1Ev = __ZN1SC2Ev
  .weak_reference\t__ZN1SC1Ei (esc)
  __ZN1SC1Ei = __ZN1SC2Ei
  .globl\t_again (esc)
  _again = __ZN1SC1Ev
  .subsections_via_symbols
