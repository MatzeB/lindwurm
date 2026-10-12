A remainder whose numerical result is dead still lowers, because its IDIV
state orders the subsequent store.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py --stop-after=x86.passes.x86_schedule -o srem_state.mir ${TESTDIR}/isel_srem_state.ll
  $ rg 'CDQ|IDIV32r|MOV32mi' srem_state.mir
      v.11:%RAX@sub_32bit, v.12:%RDX@sub_32bit = CDQ v.0:%RAX@sub_32bit
      v.13:state, v.14:%RAX@sub_32bit, v.15:%RDX@sub_32bit, v.16:%EFLAGS = IDIV32r v:state, v.11:%RAX@sub_32bit, v.12:%RDX@sub_32bit, v.1:GR64@sub_32bit
      v.17:state = MOV32mi (#1), 42 | v.13:state, v.2:GR64
