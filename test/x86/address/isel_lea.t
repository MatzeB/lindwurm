LEAs are selected directly, before CSE or scheduling. The existing arithmetic
examples retain SUB for sub_flags_shared, whose flags the comparison reuses.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --stop-after=x86.isel.x86_select_instructions -o lea.mir ${TESTDIR}/lea.ll
  $ grep -E '^func @| = (LEA|SUB|ADD)' lea.mir
  func @add_rr {
      %11:GR64:sub_32bit = LEA64_32r (#0,#1) | %1:GR64, %2:GR64
  func @add_imm {
      %10:GR64:sub_32bit = LEA64_32r 7(#0) | %1:GR64
  func @sub_imm {
      %10:GR64:sub_32bit = LEA64_32r -7(#0) | %1:GR64
  func @add_self {
      %10:GR64:sub_32bit = LEA64_32r (#0,#1) | %1:GR64, %1:GR64
  func @add_keeps_input {
      %11:GR64:sub_32bit, %12:$EFLAGS = SUB32rr %13:GR64:sub_32bit, %1:GR64:sub_32bit
      %15:GR64:sub_32bit = LEA64_32r (#0,#1) | %1:GR64, %2:GR64
  func @sub_flags_shared {
      %10:GR64:sub_32bit, %11:$EFLAGS = SUB32ri 7 | %1:GR64:sub_32bit

64-bit arithmetic also uses LEA. Displacements are signed 32-bit values;
a larger i64 add constant needs a register. Subtracting INT32_MIN stays SUB
for i64; for i32, wrapping allows the equivalent negative displacement.
Memory operands remain folded into ADD/SUB. An ADD with an input comparison,
a SUB with a different comparison, and a comparison in another block must
not prevent LEA selection. Matching local comparisons retain SUB.

  $ cg_test.py --stop-after=x86.isel.x86_select_instructions -o cases.mir ${TESTDIR}/isel_lea.ll
  $ grep -E '^func @| = (LEA|SUB|ADD|MOV32ri)' cases.mir
  func @add64_rr {
      %11:GR64 = LEA64r (#0,#1) | %1:GR64, %2:GR64
  func @add64_imm {
      %10:GR64 = LEA64r 7(#0) | %1:GR64
  func @sub64_imm {
      %10:GR64 = LEA64r -7(#0) | %1:GR64
  func @add32_unsigned_imm {
      %10:GR64:sub_32bit = LEA64_32r -1(#0) | %1:GR64
  func @add64_signed_imm {
      %10:GR64 = LEA64r -1(#0) | %1:GR64
  func @add32_min {
      %10:GR64:sub_32bit = LEA64_32r -2147483648(#0) | %1:GR64
  func @add64_min {
      %10:GR64 = LEA64r -2147483648(#0) | %1:GR64
  func @add64_large {
      %10:GR64 = LEA64r (#0,#1) | %1:GR64, %11:GR64
      %11:GR64:sub_32bit = MOV32ri 2147483648
  func @sub32_min {
      %10:GR64:sub_32bit = LEA64_32r -2147483648(#0) | %1:GR64
  func @sub64_min {
      %10:GR64, %11:$EFLAGS = SUB64ri32 -2147483648 | %1:GR64
  func @add32_load {
      %11:state, %12:GR64:sub_32bit, %13:$EFLAGS = ADD32rm (#2) | %0:state, %1:GR64:sub_32bit, %2:GR64
  func @add64_load {
      %11:state, %12:GR64, %13:$EFLAGS = ADD64rm (#2) | %0:state, %1:GR64, %2:GR64
  func @sub32_load {
      %11:state, %12:GR64:sub_32bit, %13:$EFLAGS = SUB32rm (#2) | %0:state, %1:GR64:sub_32bit, %2:GR64
  func @sub64_load {
      %11:state, %12:GR64, %13:$EFLAGS = SUB64rm (#2) | %0:state, %1:GR64, %2:GR64
  func @add_with_comparison {
      %10:GR64:sub_32bit = LEA64_32r 7(#0) | %1:GR64
  func @sub_with_unrelated_comparison {
      %10:GR64:sub_32bit = LEA64_32r -7(#0) | %1:GR64
  func @sub_with_distant_comparison {
      %10:GR64:sub_32bit = LEA64_32r -7(#0) | %1:GR64
  func @sub_compare_first {
      %10:GR64:sub_32bit, %11:$EFLAGS = SUB32ri 7 | %1:GR64:sub_32bit
  func @sub64_flags_shared {
      %10:GR64, %11:$EFLAGS = SUB64ri32 7 | %1:GR64

Placement's CSE pairs the comparison's `cmp` with the arithmetic SUB, so that
the branch uses the SUB's flags (`x86/cse.py`). This works for either LLVM
instruction order, and for equality, unsigned and signed comparisons at both
widths.

  $ cg_test.py --stop-after=x86.passes.x86_place_operations -o shared.mir ${TESTDIR}/lea.ll
  $ sed -n '/^func @sub_flags_shared/,$p' shared.mir
  func @sub_flags_shared {
    entry(%0:state, %1:$RDI, %2:$RSI, %3:$RSP, %4:$RBX, %5:$RBP, %6:$R12, %7:$R13, %8:$R14, %9:$R15) {
      %10:GR64:sub_32bit, %11:$EFLAGS = SUB32ri 7 | %1:GR64:sub_32bit
      %12:state = AnyState
      JCC_1 $CC.EQUAL | %11:$EFLAGS
      > yes %0
      > no %0
    }
    yes(%13:state) {
      RET64
      > exit %13, %10, %3, %4, %5, %6, %7, %8, %9
    }
    no(%14:state) {
      RET64
      > exit %14, %2, %3, %4, %5, %6, %7, %8, %9
    }
    exit(%15:state, %16:$RAX, %17:$RSP, %18:$RBX, %19:$RBP, %20:$R12, %21:$R13, %22:$R14, %23:$R15) {
    }
  }
  $ cg_test.py --stop-after=x86.passes.x86_place_operations -o shared64.mir ${TESTDIR}/isel_lea.ll
  $ sed -n '/^func @sub_compare_first/,$p' shared64.mir
  func @sub_compare_first {
    entry(%0:state, %1:$RDI, %2:$RSI, %3:$RSP, %4:$RBX, %5:$RBP, %6:$R12, %7:$R13, %8:$R14, %9:$R15) {
      %10:GR64:sub_32bit, %11:$EFLAGS = SUB32ri 7 | %1:GR64:sub_32bit
      %12:state = AnyState
      JCC_1 $CC.BELOW | %11:$EFLAGS
      > yes %0
      > no %0
    }
    yes(%13:state) {
      RET64
      > exit %13, %10, %3, %4, %5, %6, %7, %8, %9
    }
    no(%14:state) {
      RET64
      > exit %14, %2, %3, %4, %5, %6, %7, %8, %9
    }
    exit(%15:state, %16:$RAX, %17:$RSP, %18:$RBX, %19:$RBP, %20:$R12, %21:$R13, %22:$R14, %23:$R15) {
    }
  }
  func @sub64_flags_shared {
    entry(%0:state, %1:$RDI, %2:$RSI, %3:$RSP, %4:$RBX, %5:$RBP, %6:$R12, %7:$R13, %8:$R14, %9:$R15) {
      %10:GR64, %11:$EFLAGS = SUB64ri32 7 | %1:GR64
      %12:state = AnyState
      JCC_1 $CC.LESS | %11:$EFLAGS
      > yes %0
      > no %0
    }
    yes(%13:state) {
      RET64
      > exit %13, %10, %3, %4, %5, %6, %7, %8, %9
    }
    no(%14:state) {
      RET64
      > exit %14, %2, %3, %4, %5, %6, %7, %8, %9
    }
    exit(%15:state, %16:$RAX, %17:$RSP, %18:$RBX, %19:$RBP, %20:$R12, %21:$R13, %22:$R14, %23:$R15) {
    }
  }
