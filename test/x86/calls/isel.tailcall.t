Select tail calls from LLVM's call/return relationship, before scheduling. An
unchanged result is defined on the ABI exit edge, not read before the jump.
Dead pure instructions may intervene; observable or trapping operations,
modified results, allocas, and frame-dependent argument conventions prevent
selection. The latter conventions are not yet fully lowered by this backend.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --stop-after=x86.isel.x86_select_instructions -o tailcall.mir ${TESTDIR}/tailcall.ll
  $ grep -E '^mi_function| = (TAILJMP|CALL)|^    RET|^    > exit:' tailcall.mir
  mi_function tail_void {
      v.10:state = TAILJMPd64 record@PLT | v:state, v.0:%RDI, v.0:%RSI, v.0:%RDX, v.0:%RCX, v.0:%R8, v.0:%R9, v.9:state
      > exit: v.10, v.1, v.2, v.3, v.4, v.5, v.6, v.7
  mi_function tail_integer {
      v.10:state, v.11:%RAX = TAILJMPd64 integer_sink@PLT | v:state, v.0:%RDI, v.9:state
      > exit: v.10, v.11, v.1, v.2, v.3, v.4, v.5, v.6, v.7
  mi_function tail_byte {
      v.10:state, v.11:%RAX = TAILJMPd64 byte_sink@PLT | v:state, v.0:%RDI, v.9:state
      > exit: v.10, v.11, v.1, v.2, v.3, v.4, v.5, v.6, v.7
  mi_function tail_pointer {
      v.10:state, v.11:%RAX = TAILJMPd64 pointer_sink@PLT | v:state, v.0:%RDI, v.9:state
      > exit: v.10, v.11, v.1, v.2, v.3, v.4, v.5, v.6, v.7
  mi_function tail_swap {
      v.15:state = TAILJMPd64 record@PLT | v:state, v.5:%RDI, v.4:%RSI, v.3:%RDX, v.2:%RCX, v.1:%R8, v.0:%R9, v.14:state
      > exit: v.15, v.6, v.7, v.8, v.9, v.10, v.11, v.12
  mi_function tail_variadic {
      v.12:state, v.13:%RAX = TAILJMPd64 variadic_sink@PLT | v:state, v.1:%RDI, v.0:%RSI, v.11:%RAX@sub_8bit, v.10:state
      > exit: v.12, v.13, v.2, v.3, v.4, v.5, v.6, v.7, v.8
  mi_function tail_after_call {
      v.21:state = CALL64pcrel32 touch@PLT, 0x1e7ffff0c0000000200000000fc8010ff0000067ffffffffffffe001f80002f9000080003c0000c3 | v:state, v.14:state
      v.22:state, v.23:%RAX = TAILJMPd64 variadic_sink@PLT | v.21:state, v.16:%RDI, v.0:%RSI, v.15:%RAX@sub_8bit, v.14:state
      > exit: v.22, v.23, v.6, v.7, v.8, v.9, v.10, v.11, v.12
  mi_function ordinary_modified {
      v.12:state, v.11:%RAX = CALL64pcrel32 integer_sink@PLT, 0x1e7ffff0c0000000200000000fc8010ff0000067ffffffffffffe001f80002f9000080003c0000c3 | v:state, v.0:%RDI, v.9:state
      RET64
      > exit: v.12, v.10, v.1, v.2, v.3, v.4, v.5, v.6, v.7
  mi_function ordinary_different {
      v.11:state, v.12:%RAX = CALL64pcrel32 integer_sink@PLT, 0x1e7ffff0c0000000200000000fc8010ff0000067ffffffffffffe001f80002f9000080003c0000c3 | v:state, v.0:%RDI, v.9:state
      RET64
      > exit: v.11, v.10, v.1, v.2, v.3, v.4, v.5, v.6, v.7
  mi_function ordinary_store {
      v.11:state, v.12:%RAX = CALL64pcrel32 integer_sink@PLT, 0x1e7ffff0c0000000200000000fc8010ff0000067ffffffffffffe001f80002f9000080003c0000c3 | v:state, v.0:%RDI, v.10:state
      RET64
      > exit: v.13, v.12, v.2, v.3, v.4, v.5, v.6, v.7, v.8
  mi_function ordinary_load {
      v.11:state, v.12:%RAX = CALL64pcrel32 integer_sink@PLT, 0x1e7ffff0c0000000200000000fc8010ff0000067ffffffffffffe001f80002f9000080003c0000c3 | v:state, v.0:%RDI, v.10:state
      RET64
      > exit: v.13, v.12, v.2, v.3, v.4, v.5, v.6, v.7, v.8
  mi_function ordinary_alloca {
      v.9:state = CALL64pcrel32 touch@PLT, 0x1e7ffff0c0000000200000000fc8010ff0000067ffffffffffffe001f80002f9000080003c0000c3 | v:state, v.8:state
      RET64
      > exit: v.9, v.0, v.1, v.2, v.3, v.4, v.5, v.6
  mi_function ordinary_byval {
      v.10:state = CALL64pcrel32 byval_sink@PLT, 0x1e7ffff0c0000000200000000fc8010ff0000067ffffffffffffe001f80002f9000080003c0000c3 | v:state, v.0:%RDI, v.9:state
      RET64
      > exit: v.10, v.1, v.2, v.3, v.4, v.5, v.6, v.7
  mi_function tail_count {
      RET64
      > exit: v.12, v.1, v.2, v.3, v.4, v.5, v.6, v.7, v.8
      v.16:state, v.17:%RAX = TAILJMPd64 tail_count@RIPREL | v.13:state, v.14:%RDI, v.15:%RSI, v.11:state
      > exit: v.16, v.17, v.2, v.3, v.4, v.5, v.6, v.7, v.8

The argument permutation uses stack slots; frame teardown must precede the
jump. A tail-only forwarding function needs neither a frame nor a return.

  $ cg_test.py -o tailcall.s ${TESTDIR}/tailcall.ll
  $ sed -n '/^tail_integer:/,/^\.Lfunc_end/p; /^tail_swap:/,/^\.Lfunc_end/p' tailcall.s
  tail_integer:
  \tjmp\tinteger_sink@PLT (esc)
  .Lfunc_end1:
  tail_swap:
  \tmovq\t%rdi, %rax (esc)
  \tmovq\t%r9, %rdi (esc)
  \tmovq\t%rsi, %r10 (esc)
  \tmovq\t%r8, %rsi (esc)
  \tmovq\t%rdx, %r11 (esc)
  \tmovq\t%rcx, %rdx (esc)
  \tmovq\t%r11, %rcx (esc)
  \tmovq\t%r10, %r8 (esc)
  \tmovq\t%rax, %r9 (esc)
  \tjmp\trecord@PLT (esc)
  .Lfunc_end4:
