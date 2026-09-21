A remainder whose numerical result is dead still lowers, because its IDIV
state orders the subsequent store.

  $ PATH=${TESTDIR}/..:$PATH

  $ cg_test.py --stop-after=schedule -o srem_state.mir ${TESTDIR}/isel_srem_state.ll
  $ rg 'CDQ|IDIV32r|MOV32mi' srem_state.mir
      v.10:%RAX@sub_32bit, v.11:%RDX@sub_32bit = CDQ v.0:%RAX@sub_32bit
      v.12:state, v.13:%RAX@sub_32bit, v.14:%RDX@sub_32bit, v.15:%EFLAGS = IDIV32r v:state, v.10:%RAX@sub_32bit, v.11:%RDX@sub_32bit, v.1:GR64@sub_32bit
      v.16:state = MOV32mi (#1), 42 | v.12:state, v.2:GR64
