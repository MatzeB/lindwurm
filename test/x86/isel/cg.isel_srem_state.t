A remainder whose numerical result is dead still lowers, because its IDIV
state orders the subsequent store.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py --stop-after=x86.passes.x86_schedule -o srem_state.mir ${TESTDIR}/isel_srem_state.ll
  $ rg 'CDQ|IDIV32r|MOV32mi' srem_state.mir
      %12:$RAX:sub_32bit, %13:$RDX:sub_32bit = CDQ %1:$RAX:sub_32bit
      %14:state, %15:$RAX:sub_32bit, %16:$RDX:sub_32bit, %17:$EFLAGS = IDIV32r %0:state, %12:$RAX:sub_32bit, %13:$RDX:sub_32bit, %2:GR64:sub_32bit
      %18:state = MOV32mi (#1), 42 | %14:state, %3:GR64
