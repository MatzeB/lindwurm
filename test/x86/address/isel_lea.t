LEAs are selected directly, before CSE or scheduling. The existing arithmetic
examples retain SUB for sub_flags_shared, whose flags the comparison reuses.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --stop-after=x86.isel.x86_select_instructions -o lea.mi ${TESTDIR}/lea.ll
  $ grep -E '^func @| = x\.(LEA|SUB|ADD)' lea.mi
  func @add_rr {
      %11:x.gr64<sub_32bit> = x.LEA64_32r [(#0,#1)] %1:x.gr64, %2:x.gr64
  func @add_imm {
      %10:x.gr64<sub_32bit> = x.LEA64_32r [7(#0)] %1:x.gr64
  func @sub_imm {
      %10:x.gr64<sub_32bit> = x.LEA64_32r [-7(#0)] %1:x.gr64
  func @add_self {
      %10:x.gr64<sub_32bit> = x.LEA64_32r [(#0,#1)] %1:x.gr64, %1:x.gr64
  func @add_keeps_input {
      %11:x.gr64<sub_32bit>, %12:x.eflags = x.SUB32rr %13:x.gr64<sub_32bit>, %1:x.gr64<sub_32bit>
      %15:x.gr64<sub_32bit> = x.LEA64_32r [(#0,#1)] %1:x.gr64, %2:x.gr64
  func @sub_flags_shared {
      %10:x.gr64<sub_32bit>, %11:x.eflags = x.SUB32ri [7] %1:x.gr64<sub_32bit>

64-bit arithmetic also uses LEA. Displacements are signed 32-bit values;
a larger i64 add constant needs a register. Subtracting INT32_MIN stays SUB
for i64; for i32, wrapping allows the equivalent negative displacement.
Memory operands remain folded into ADD/SUB. An ADD with an input comparison,
a SUB with a different comparison, and a comparison in another block must
not prevent LEA selection. Matching local comparisons retain SUB.

  $ cg_test.py --stop-after=x86.isel.x86_select_instructions -o cases.mi ${TESTDIR}/isel_lea.ll
  $ grep -E '^func @| = x\.(LEA|SUB|ADD|MOV32ri)' cases.mi
  func @add64_rr {
      %11:x.gr64 = x.LEA64r [(#0,#1)] %1:x.gr64, %2:x.gr64
  func @add64_imm {
      %10:x.gr64 = x.LEA64r [7(#0)] %1:x.gr64
  func @sub64_imm {
      %10:x.gr64 = x.LEA64r [-7(#0)] %1:x.gr64
  func @add32_unsigned_imm {
      %10:x.gr64<sub_32bit> = x.LEA64_32r [-1(#0)] %1:x.gr64
  func @add64_signed_imm {
      %10:x.gr64 = x.LEA64r [-1(#0)] %1:x.gr64
  func @add32_min {
      %10:x.gr64<sub_32bit> = x.LEA64_32r [-2147483648(#0)] %1:x.gr64
  func @add64_min {
      %10:x.gr64 = x.LEA64r [-2147483648(#0)] %1:x.gr64
  func @add64_large {
      %10:x.gr64 = x.LEA64r [(#0,#1)] %1:x.gr64, %11:x.gr64
      %11:x.gr64<sub_32bit> = x.MOV32ri [2147483648]
  func @sub32_min {
      %10:x.gr64<sub_32bit> = x.LEA64_32r [-2147483648(#0)] %1:x.gr64
  func @sub64_min {
      %10:x.gr64, %11:x.eflags = x.SUB64ri32 [-2147483648] %1:x.gr64
  func @add32_load {
      %11:state, %12:x.gr64<sub_32bit>, %13:x.eflags = x.ADD32rm [(#2)] %0:state, %1:x.gr64<sub_32bit>, %2:x.gr64
  func @add64_load {
      %11:state, %12:x.gr64, %13:x.eflags = x.ADD64rm [(#2)] %0:state, %1:x.gr64, %2:x.gr64
  func @sub32_load {
      %11:state, %12:x.gr64<sub_32bit>, %13:x.eflags = x.SUB32rm [(#2)] %0:state, %1:x.gr64<sub_32bit>, %2:x.gr64
  func @sub64_load {
      %11:state, %12:x.gr64, %13:x.eflags = x.SUB64rm [(#2)] %0:state, %1:x.gr64, %2:x.gr64
  func @add_with_comparison {
      %10:x.gr64<sub_32bit> = x.LEA64_32r [7(#0)] %1:x.gr64
  func @sub_with_unrelated_comparison {
      %10:x.gr64<sub_32bit> = x.LEA64_32r [-7(#0)] %1:x.gr64
  func @sub_with_distant_comparison {
      %10:x.gr64<sub_32bit> = x.LEA64_32r [-7(#0)] %1:x.gr64
  func @sub_compare_first {
      %10:x.gr64<sub_32bit>, %11:x.eflags = x.SUB32ri [7] %1:x.gr64<sub_32bit>
  func @sub64_flags_shared {
      %10:x.gr64, %11:x.eflags = x.SUB64ri32 [7] %1:x.gr64

Placement's CSE pairs the comparison's `cmp` with the arithmetic SUB, so that
the branch uses the SUB's flags (`x86/cse.py`). This works for either LLVM
instruction order, and for equality, unsigned and signed comparisons at both
widths.

  $ cg_test.py --stop-after=x86.passes.x86_place_operations -o shared.mi ${TESTDIR}/lea.ll
  $ sed -n '/^func @sub_flags_shared/,$p' shared.mi
  func @sub_flags_shared {
    ^entry(%0:state, %1:x.rdi, %2:x.rsi, %3:x.rsp, %4:x.rbx, %5:x.rbp, %6:x.r12, %7:x.r13, %8:x.r14, %9:x.r15):
      %10:x.gr64<sub_32bit>, %11:x.eflags = x.SUB32ri [7] %1:x.gr64<sub_32bit>
      %12:state = g.any_state
      x.JCC_1 [$x.equal] %11:x.eflags
      > ^yes %0
      > ^no %0
    ^yes(%13:state):
      x.RET64
      > ^exit %13, %10, %3, %4, %5, %6, %7, %8, %9
    ^no(%14:state):
      x.RET64
      > ^exit %14, %2, %3, %4, %5, %6, %7, %8, %9
    ^exit(%15:state, %16:x.rax, %17:x.rsp, %18:x.rbx, %19:x.rbp, %20:x.r12, %21:x.r13, %22:x.r14, %23:x.r15):
  }
  $ cg_test.py --stop-after=x86.passes.x86_place_operations -o shared64.mi ${TESTDIR}/isel_lea.ll
  $ sed -n '/^func @sub_compare_first/,$p' shared64.mi
  func @sub_compare_first {
    ^entry(%0:state, %1:x.rdi, %2:x.rsi, %3:x.rsp, %4:x.rbx, %5:x.rbp, %6:x.r12, %7:x.r13, %8:x.r14, %9:x.r15):
      %10:x.gr64<sub_32bit>, %11:x.eflags = x.SUB32ri [7] %1:x.gr64<sub_32bit>
      %12:state = g.any_state
      x.JCC_1 [$x.below] %11:x.eflags
      > ^yes %0
      > ^no %0
    ^yes(%13:state):
      x.RET64
      > ^exit %13, %10, %3, %4, %5, %6, %7, %8, %9
    ^no(%14:state):
      x.RET64
      > ^exit %14, %2, %3, %4, %5, %6, %7, %8, %9
    ^exit(%15:state, %16:x.rax, %17:x.rsp, %18:x.rbx, %19:x.rbp, %20:x.r12, %21:x.r13, %22:x.r14, %23:x.r15):
  }
  func @sub64_flags_shared {
    ^entry(%0:state, %1:x.rdi, %2:x.rsi, %3:x.rsp, %4:x.rbx, %5:x.rbp, %6:x.r12, %7:x.r13, %8:x.r14, %9:x.r15):
      %10:x.gr64, %11:x.eflags = x.SUB64ri32 [7] %1:x.gr64
      %12:state = g.any_state
      x.JCC_1 [$x.less] %11:x.eflags
      > ^yes %0
      > ^no %0
    ^yes(%13:state):
      x.RET64
      > ^exit %13, %10, %3, %4, %5, %6, %7, %8, %9
    ^no(%14:state):
      x.RET64
      > ^exit %14, %2, %3, %4, %5, %6, %7, %8, %9
    ^exit(%15:state, %16:x.rax, %17:x.rsp, %18:x.rbx, %19:x.rbp, %20:x.r12, %21:x.r13, %22:x.r14, %23:x.r15):
  }
