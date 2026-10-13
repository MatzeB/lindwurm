Select tail calls from LLVM's call/return relationship, before scheduling. An
unchanged result is defined on the ABI exit edge, not read before the jump.
Dead pure instructions may intervene; observable or trapping operations,
modified results, allocas, and frame-dependent argument conventions prevent
selection. The latter conventions are not yet fully lowered by this backend.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --stop-after=x86.isel.x86_select_instructions -o tailcall.mir ${TESTDIR}/tailcall.ll
  $ grep -E '^func @| = (TAILJMP|CALL)|^    RET|^    > \^exit ' tailcall.mir
  func @tail_void {
      %11:state = TAILJMPd64 @record@PLT | %0:state, %1:$RDI, %1:$RSI, %1:$RDX, %1:$RCX, %1:$R8, %1:$R9, %10:state
      > ^exit %11, %2, %3, %4, %5, %6, %7, %8
  func @tail_integer {
      %11:state, %12:$RAX = TAILJMPd64 @integer_sink@PLT | %0:state, %1:$RDI, %10:state
      > ^exit %11, %12, %2, %3, %4, %5, %6, %7, %8
  func @tail_byte {
      %11:state, %12:$RAX = TAILJMPd64 @byte_sink@PLT | %0:state, %1:$RDI, %10:state
      > ^exit %11, %12, %2, %3, %4, %5, %6, %7, %8
  func @tail_pointer {
      %11:state, %12:$RAX = TAILJMPd64 @pointer_sink@PLT | %0:state, %1:$RDI, %10:state
      > ^exit %11, %12, %2, %3, %4, %5, %6, %7, %8
  func @tail_swap {
      %16:state = TAILJMPd64 @record@PLT | %0:state, %6:$RDI, %5:$RSI, %4:$RDX, %3:$RCX, %2:$R8, %1:$R9, %15:state
      > ^exit %16, %7, %8, %9, %10, %11, %12, %13
  func @tail_variadic {
      %13:state, %14:$RAX = TAILJMPd64 @variadic_sink@PLT | %0:state, %2:$RDI, %1:$RSI, %12:$RAX:sub_8bit, %11:state
      > ^exit %13, %14, %3, %4, %5, %6, %7, %8, %9
  func @tail_after_call {
      %22:state = CALL64pcrel32 @touch@PLT, 0x1e7ffff0c0000000200000000fc8010ff0000067ffffffffffffe001f80002f9000080003c0000c3 | %0:state, %15:state
      %23:state, %24:$RAX = TAILJMPd64 @variadic_sink@PLT | %22:state, %17:$RDI, %1:$RSI, %16:$RAX:sub_8bit, %15:state
      > ^exit %23, %24, %7, %8, %9, %10, %11, %12, %13
  func @ordinary_modified {
      %12:state, %13:$RAX = CALL64pcrel32 @integer_sink@PLT, 0x1e7ffff0c0000000200000000fc8010ff0000067ffffffffffffe001f80002f9000080003c0000c3 | %0:state, %1:$RDI, %10:state
      RET64
      > ^exit %12, %11, %2, %3, %4, %5, %6, %7, %8
  func @ordinary_different {
      %12:state, %13:$RAX = CALL64pcrel32 @integer_sink@PLT, 0x1e7ffff0c0000000200000000fc8010ff0000067ffffffffffffe001f80002f9000080003c0000c3 | %0:state, %1:$RDI, %10:state
      RET64
      > ^exit %12, %11, %2, %3, %4, %5, %6, %7, %8
  func @ordinary_store {
      %12:state, %13:$RAX = CALL64pcrel32 @integer_sink@PLT, 0x1e7ffff0c0000000200000000fc8010ff0000067ffffffffffffe001f80002f9000080003c0000c3 | %0:state, %1:$RDI, %11:state
      RET64
      > ^exit %14, %13, %3, %4, %5, %6, %7, %8, %9
  func @ordinary_load {
      %12:state, %13:$RAX = CALL64pcrel32 @integer_sink@PLT, 0x1e7ffff0c0000000200000000fc8010ff0000067ffffffffffffe001f80002f9000080003c0000c3 | %0:state, %1:$RDI, %11:state
      RET64
      > ^exit %14, %13, %3, %4, %5, %6, %7, %8, %9
  func @ordinary_alloca {
      %10:state = CALL64pcrel32 @touch@PLT, 0x1e7ffff0c0000000200000000fc8010ff0000067ffffffffffffe001f80002f9000080003c0000c3 | %0:state, %9:state
      RET64
      > ^exit %10, %1, %2, %3, %4, %5, %6, %7
  func @ordinary_byval {
      %11:state = CALL64pcrel32 @byval_sink@PLT, 0x1e7ffff0c0000000200000000fc8010ff0000067ffffffffffffe001f80002f9000080003c0000c3 | %0:state, %1:$RDI, %10:state
      RET64
      > ^exit %11, %2, %3, %4, %5, %6, %7, %8
  func @tail_count {
      RET64
      > ^exit %13, %2, %3, %4, %5, %6, %7, %8, %9
      %17:state, %18:$RAX = TAILJMPd64 @tail_count@RIPREL | %14:state, %15:$RDI, %16:$RSI, %12:state
      > ^exit %17, %18, %3, %4, %5, %6, %7, %8, %9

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
