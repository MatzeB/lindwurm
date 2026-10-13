A remainder whose numerical result is dead still lowers, because its IDIV
state orders the subsequent store.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py --stop-after=x86.passes.x86_schedule -o srem_state.mi ${TESTDIR}/isel_srem_state.ll
  $ rg 'CDQ|IDIV32r|MOV32mi' srem_state.mi
      %12:x.rax<sub_32bit>, %13:x.rdx<sub_32bit> = x.CDQ %1:x.rax<sub_32bit>
      %14:state, %15:x.rax<sub_32bit>, %16:x.rdx<sub_32bit>, %17:x.eflags = x.IDIV32r %0:state, %12:x.rax<sub_32bit>, %13:x.rdx<sub_32bit>, %2:x.gr64<sub_32bit>
      %18:state = x.MOV32mi (#1), 42 | %14:state, %3:x.gr64
