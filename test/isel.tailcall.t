Select tail calls from LLVM's call/return relationship, before scheduling. An
unchanged result is defined on the ABI exit edge, not read before the jump.
Dead pure instructions may intervene; observable or trapping operations,
modified results, allocas, and frame-dependent argument conventions prevent
selection. The latter conventions are not yet fully lowered by this backend.

  $ PATH=${TESTDIR}/..:$PATH
  $ cg_test.py --stop-after=x86.isel.x86_select_instructions -o tailcall.mir ${TESTDIR}/tailcall.ll
  $ grep -E '^mi_function| = (TAILJMP|CALL)|^    RET|^  exit:' tailcall.mir
  mi_function tail_void {
      v.9:state = TAILJMPd64 record@PLT | v:state, v.0:%RDI, v.0:%RSI, v.0:%RDX, v.0:%RCX, v.0:%R8, v.0:%R9
    exit: v.9, v.1, v.2, v.3, v.4, v.5, v.6, v.7
  mi_function tail_integer {
      v.9:state, v.10:%RAX = TAILJMPd64 integer_sink@PLT | v:state, v.0:%RDI
    exit: v.9, v.10, v.1, v.2, v.3, v.4, v.5, v.6, v.7
  mi_function tail_byte {
      v.9:state, v.10:%RAX = TAILJMPd64 byte_sink@PLT | v:state, v.0:%RDI
    exit: v.9, v.10, v.1, v.2, v.3, v.4, v.5, v.6, v.7
  mi_function tail_pointer {
      v.9:state, v.10:%RAX = TAILJMPd64 pointer_sink@PLT | v:state, v.0:%RDI
    exit: v.9, v.10, v.1, v.2, v.3, v.4, v.5, v.6, v.7
  mi_function tail_swap {
      v.14:state = TAILJMPd64 record@PLT | v:state, v.5:%RDI, v.4:%RSI, v.3:%RDX, v.2:%RCX, v.1:%R8, v.0:%R9
    exit: v.14, v.6, v.7, v.8, v.9, v.10, v.11, v.12
  mi_function tail_variadic {
      v.11:state, v.12:%RAX = TAILJMPd64 variadic_sink@PLT | v:state, v.1:%RDI, v.0:%RSI, v.10:%RAX@sub_8bit
    exit: v.11, v.12, v.2, v.3, v.4, v.5, v.6, v.7, v.8
  mi_function tail_after_call {
      v.20:state = CALL64pcrel32 touch@PLT, 0x1e7ffff0c0000000200000000fc8010ff0000067ffffffffffffe001f80002f9000080003c0000c3 | v:state
      v.21:state, v.22:%RAX = TAILJMPd64 variadic_sink@PLT | v.20:state, v.15:%RDI, v.0:%RSI, v.14:%RAX@sub_8bit
    exit: v.21, v.22, v.6, v.7, v.8, v.9, v.10, v.11, v.12
  mi_function ordinary_modified {
      v.11:state, v.10:%RAX = CALL64pcrel32 integer_sink@PLT, 0x1e7ffff0c0000000200000000fc8010ff0000067ffffffffffffe001f80002f9000080003c0000c3 | v:state, v.0:%RDI
      RET64
    exit: v.11, v.9, v.1, v.2, v.3, v.4, v.5, v.6, v.7
  mi_function ordinary_different {
      v.10:state, v.11:%RAX = CALL64pcrel32 integer_sink@PLT, 0x1e7ffff0c0000000200000000fc8010ff0000067ffffffffffffe001f80002f9000080003c0000c3 | v:state, v.0:%RDI
      RET64
    exit: v.10, v.9, v.1, v.2, v.3, v.4, v.5, v.6, v.7
  mi_function ordinary_store {
      v.10:state, v.11:%RAX = CALL64pcrel32 integer_sink@PLT, 0x1e7ffff0c0000000200000000fc8010ff0000067ffffffffffffe001f80002f9000080003c0000c3 | v:state, v.0:%RDI
      RET64
    exit: v.12, v.11, v.2, v.3, v.4, v.5, v.6, v.7, v.8
  mi_function ordinary_load {
      v.10:state, v.11:%RAX = CALL64pcrel32 integer_sink@PLT, 0x1e7ffff0c0000000200000000fc8010ff0000067ffffffffffffe001f80002f9000080003c0000c3 | v:state, v.0:%RDI
      RET64
    exit: v.12, v.11, v.2, v.3, v.4, v.5, v.6, v.7, v.8
  mi_function ordinary_alloca {
      v.8:state = CALL64pcrel32 touch@PLT, 0x1e7ffff0c0000000200000000fc8010ff0000067ffffffffffffe001f80002f9000080003c0000c3 | v:state
      RET64
    exit: v.8, v.0, v.1, v.2, v.3, v.4, v.5, v.6
  mi_function ordinary_byval {
      v.9:state = CALL64pcrel32 byval_sink@PLT, 0x1e7ffff0c0000000200000000fc8010ff0000067ffffffffffffe001f80002f9000080003c0000c3 | v:state, v.0:%RDI
      RET64
    exit: v.9, v.1, v.2, v.3, v.4, v.5, v.6, v.7
  mi_function tail_count {
      RET64
    exit: v.11, v.1, v.2, v.3, v.4, v.5, v.6, v.7, v.8
      v.15:state, v.16:%RAX = TAILJMPd64 tail_count@RIPREL | v.12:state, v.13:%RDI, v.14:%RSI
    exit: v.15, v.16, v.2, v.3, v.4, v.5, v.6, v.7, v.8

The argument permutation uses stack slots; frame teardown must precede the
jump. A tail-only forwarding function needs neither a frame nor a return.

  $ cg_test.py -o tailcall.s ${TESTDIR}/tailcall.ll
  $ sed -n '/^tail_integer:/,/^\.Lfunc_end/p; /^tail_swap:/,/^\.Lfunc_end/p' tailcall.s
  tail_integer:
  \tjmp\tinteger_sink@PLT (esc)
  .Lfunc_end1:
  tail_swap:
  \tsubq\t$24, %rsp (esc)
  \tmovq\t%rdi, (%rsp) (esc)
  \tmovq\t%r9, %rdi (esc)
  \tmovq\t%rsi, 8(%rsp) (esc)
  \tmovq\t%r8, %rsi (esc)
  \tmovq\t%rdx, 16(%rsp) (esc)
  \tmovq\t%rcx, %rdx (esc)
  \tmovq\t16(%rsp), %rcx (esc)
  \tmovq\t8(%rsp), %r8 (esc)
  \tmovq\t(%rsp), %r9 (esc)
  \taddq\t$24, %rsp (esc)
  \tjmp\trecord@PLT (esc)
  .Lfunc_end4:
