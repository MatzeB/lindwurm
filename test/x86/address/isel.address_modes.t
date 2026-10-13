Arithmetic and memory operands share one matcher. Reassociation, commutation,
negative displacements, and scaled expressions should all select directly,
without a preceding normalization pass. This also covers GEP's signed indices
and offsets too large for a displacement.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --stop-after=x86.isel.x86_select_instructions -o addresses.mi ${TESTDIR}/address_modes.ll
  $ grep -E '^func @| = x\.(LEA|MOV|SHL|ADD|SUB)' addresses.mi
  func @lea32_left {
      %11:x.gr64<sub_32bit> = x.LEA64_32r [7(#0,#1)] %1:x.gr64, %2:x.gr64
  func @lea32_right {
      %11:x.gr64<sub_32bit> = x.LEA64_32r [7(#0,#1)] %1:x.gr64, %2:x.gr64
  func @lea32_outer {
      %11:x.gr64<sub_32bit> = x.LEA64_32r [7(#0,#1)] %1:x.gr64, %2:x.gr64
  func @lea32_scaled {
      %11:x.gr64<sub_32bit> = x.LEA64_32r [(#0,#1,4)] %2:x.gr64, %1:x.gr64
  func @lea32_scaled_offset {
      %11:x.gr64<sub_32bit> = x.LEA64_32r [12(#0,#1,4)] %1:x.gr64, %2:x.gr64
  func @lea32_negative {
      %11:x.gr64<sub_32bit> = x.LEA64_32r [-7(#0,#1)] %1:x.gr64, %2:x.gr64
  func @lea64_left {
      %11:x.gr64 = x.LEA64r [7(#0,#1)] %1:x.gr64, %2:x.gr64
  func @lea64_right {
      %11:x.gr64 = x.LEA64r [7(#0,#1)] %1:x.gr64, %2:x.gr64
  func @lea64_outer {
      %11:x.gr64 = x.LEA64r [7(#0,#1)] %1:x.gr64, %2:x.gr64
  func @lea64_scaled {
      %11:x.gr64 = x.LEA64r [(#0,#1,4)] %2:x.gr64, %1:x.gr64
  func @lea64_scaled_offset {
      %11:x.gr64 = x.LEA64r [12(#0,#1,4)] %1:x.gr64, %2:x.gr64
  func @lea64_negative {
      %11:x.gr64 = x.LEA64r [-7(#0,#1)] %1:x.gr64, %2:x.gr64
  func @load_left {
      %11:state, %12:x.gr64<sub_32bit> = x.MOV32rm [7(#1,#2)] %0:state, %1:x.gr64, %2:x.gr64
  func @load_right {
      %11:state, %12:x.gr64<sub_32bit> = x.MOV32rm [7(#1,#2)] %0:state, %1:x.gr64, %2:x.gr64
  func @load_outer {
      %11:state, %12:x.gr64<sub_32bit> = x.MOV32rm [7(#1,#2)] %0:state, %1:x.gr64, %2:x.gr64
  func @load_scaled {
      %11:state, %12:x.gr64<sub_32bit> = x.MOV32rm [(#1,#2,4)] %0:state, %2:x.gr64, %1:x.gr64
  func @load_scaled_offset {
      %11:state, %12:x.gr64<sub_32bit> = x.MOV32rm [12(#1,#2,4)] %0:state, %1:x.gr64, %2:x.gr64
  func @load_negative {
      %11:state, %12:x.gr64<sub_32bit> = x.MOV32rm [-7(#1,#2)] %0:state, %1:x.gr64, %2:x.gr64
  func @store_scaled_offset {
      %12:state = x.MOV32mr [12(#2,#3,4)] %0:state, %3:x.gr64<sub_32bit>, %1:x.gr64, %2:x.gr64
  func @gep_negative {
      %10:x.gr64 = x.LEA64r [-4(#0)] %1:x.gr64
  func @gep_large {
      %10:x.gr64 = x.LEA64r [(#0,#1)] %1:x.gr64, %11:x.gr64
      %11:x.gr64<sub_32bit> = x.MOV32ri [2147483648]
  func @lea_min {
      %11:x.gr64 = x.LEA64r [-2147483648(#0,#1)] %1:x.gr64, %2:x.gr64
  func @lea_max {
      %11:x.gr64 = x.LEA64r [2147483647(#0,#1)] %1:x.gr64, %2:x.gr64
  func @lea_too_large {
      %11:x.gr64 = x.LEA64r [(#0,#1)] %12:x.gr64, %2:x.gr64
      %12:x.gr64 = x.LEA64r [(#0,#1)] %1:x.gr64, %13:x.gr64
      %13:x.gr64<sub_32bit> = x.MOV32ri [2147483648]
  func @three_terms {
      %12:x.gr64 = x.LEA64r [(#0,#1)] %13:x.gr64, %3:x.gr64
      %13:x.gr64 = x.LEA64r [(#0,#1)] %1:x.gr64, %2:x.gr64
  func @two_scales {
      %11:x.gr64 = x.LEA64r [(#0,#1,4)] %12:x.gr64, %1:x.gr64
      %12:x.gr64 = x.LEA64r [(,#0,8)] %2:x.gr64
  func @nested_gep {
      %12:state, %13:x.gr64<sub_32bit> = x.MOV32rm [(#1,#2,4)] %0:state, %14:x.gr64, %3:x.gr64
      %14:x.gr64 = x.LEA64r [(#0,#1)] %1:x.gr64, %2:x.gr64
  func @shared_add {
      %11:x.gr64, %12:x.eflags = x.SUB64rr %13:x.gr64, %14:x.gr64
      %13:x.gr64 = x.LEA64r [7(#0,#1)] %1:x.gr64, %2:x.gr64
      %14:x.gr64 = x.LEA64r [7(#0)] %1:x.gr64
  func @shared_gep_index {
      %11:x.gr64, %12:x.eflags = x.SUB64rr %14:x.gr64, %15:x.gr64
      %13:state, %14:x.gr64 = x.MOV64rm [7(#1,#2)] %0:state, %1:x.gr64, %2:x.gr64
      %15:x.gr64 = x.LEA64r [7(#0)] %2:x.gr64
  func @shared_flags {
      %10:x.gr64 = x.LEA64r [(#0,#1)] %13:x.gr64, %2:x.gr64
      %13:x.gr64, %14:x.eflags = x.SUB64ri32 [7] %1:x.gr64
  func @narrow_address {
      %11:state, %12:x.gr64<sub_32bit> = x.MOV32rm [(#1,#2)] %0:state, %1:x.gr64, %13:x.gr64
      %13:x.gr64<sub_32bit> = x.LEA64_32r [7(#0)] %2:x.gr64
  func @narrow_pointer {
      %10:x.gr64<sub_32bit> = x.MOV32rr %1:x.gr64<sub_32bit>

The matcher must retain shared arithmetic for its other uses and flag-producing subtractions
intact, so that CSE can pair the latter with a comparison.

  $ cg_test.py --stop-after=x86.passes.x86_place_operations -o shared.mi ${TESTDIR}/address_modes.ll
  $ sed -n '/^func @shared_flags/,/^func @narrow_address/p' shared.mi
  func @shared_flags {
    ^entry(%0:state, %1:x.rdi, %2:x.rsi, %3:x.rsp, %4:x.rbx, %5:x.rbp, %6:x.r12, %7:x.r13, %8:x.r14, %9:x.r15):
      %10:state = g.any_state
      %11:x.gr64, %12:x.eflags = x.SUB64ri32 [7] %1:x.gr64
      x.JCC_1 [$x.equal] %12:x.eflags
      > ^yes %0
      > ^no %0
    ^yes(%13:state):
      %14:x.gr64 = x.LEA64r [(#0,#1)] %11:x.gr64, %2:x.gr64
      x.RET64
      > ^exit %13, %14, %3, %4, %5, %6, %7, %8, %9
    ^no(%15:state):
      x.RET64
      > ^exit %15, %2, %3, %4, %5, %6, %7, %8, %9
    ^exit(%16:state, %17:x.rax, %18:x.rsp, %19:x.rbx, %20:x.rbp, %21:x.r12, %22:x.r13, %23:x.r14, %24:x.r15):
  }
  func @narrow_address {
