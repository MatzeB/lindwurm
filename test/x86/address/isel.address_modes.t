Arithmetic and memory operands share one matcher. Reassociation, commutation,
negative displacements, and scaled expressions should all select directly,
without a preceding normalization pass. This also covers GEP's signed indices
and offsets too large for a displacement.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --stop-after=x86.isel.x86_select_instructions -o addresses.mir ${TESTDIR}/address_modes.ll
  $ grep -E '^func @| = (LEA|MOV|SHL|ADD|SUB)' addresses.mir
  func @lea32_left {
      %11:GR64:sub_32bit = LEA64_32r 7(#0,#1) | %1:GR64, %2:GR64
  func @lea32_right {
      %11:GR64:sub_32bit = LEA64_32r 7(#0,#1) | %1:GR64, %2:GR64
  func @lea32_outer {
      %11:GR64:sub_32bit = LEA64_32r 7(#0,#1) | %1:GR64, %2:GR64
  func @lea32_scaled {
      %11:GR64:sub_32bit = LEA64_32r (#0,#1,4) | %2:GR64, %1:GR64
  func @lea32_scaled_offset {
      %11:GR64:sub_32bit = LEA64_32r 12(#0,#1,4) | %1:GR64, %2:GR64
  func @lea32_negative {
      %11:GR64:sub_32bit = LEA64_32r -7(#0,#1) | %1:GR64, %2:GR64
  func @lea64_left {
      %11:GR64 = LEA64r 7(#0,#1) | %1:GR64, %2:GR64
  func @lea64_right {
      %11:GR64 = LEA64r 7(#0,#1) | %1:GR64, %2:GR64
  func @lea64_outer {
      %11:GR64 = LEA64r 7(#0,#1) | %1:GR64, %2:GR64
  func @lea64_scaled {
      %11:GR64 = LEA64r (#0,#1,4) | %2:GR64, %1:GR64
  func @lea64_scaled_offset {
      %11:GR64 = LEA64r 12(#0,#1,4) | %1:GR64, %2:GR64
  func @lea64_negative {
      %11:GR64 = LEA64r -7(#0,#1) | %1:GR64, %2:GR64
  func @load_left {
      %11:state, %12:GR64:sub_32bit = MOV32rm 7(#1,#2) | %0:state, %1:GR64, %2:GR64
  func @load_right {
      %11:state, %12:GR64:sub_32bit = MOV32rm 7(#1,#2) | %0:state, %1:GR64, %2:GR64
  func @load_outer {
      %11:state, %12:GR64:sub_32bit = MOV32rm 7(#1,#2) | %0:state, %1:GR64, %2:GR64
  func @load_scaled {
      %11:state, %12:GR64:sub_32bit = MOV32rm (#1,#2,4) | %0:state, %2:GR64, %1:GR64
  func @load_scaled_offset {
      %11:state, %12:GR64:sub_32bit = MOV32rm 12(#1,#2,4) | %0:state, %1:GR64, %2:GR64
  func @load_negative {
      %11:state, %12:GR64:sub_32bit = MOV32rm -7(#1,#2) | %0:state, %1:GR64, %2:GR64
  func @store_scaled_offset {
      %12:state = MOV32mr 12(#2,#3,4) | %0:state, %3:GR64:sub_32bit, %1:GR64, %2:GR64
  func @gep_negative {
      %10:GR64 = LEA64r -4(#0) | %1:GR64
  func @gep_large {
      %10:GR64 = LEA64r (#0,#1) | %1:GR64, %11:GR64
      %11:GR64:sub_32bit = MOV32ri 2147483648
  func @lea_min {
      %11:GR64 = LEA64r -2147483648(#0,#1) | %1:GR64, %2:GR64
  func @lea_max {
      %11:GR64 = LEA64r 2147483647(#0,#1) | %1:GR64, %2:GR64
  func @lea_too_large {
      %11:GR64 = LEA64r (#0,#1) | %12:GR64, %2:GR64
      %12:GR64 = LEA64r (#0,#1) | %1:GR64, %13:GR64
      %13:GR64:sub_32bit = MOV32ri 2147483648
  func @three_terms {
      %12:GR64 = LEA64r (#0,#1) | %13:GR64, %3:GR64
      %13:GR64 = LEA64r (#0,#1) | %1:GR64, %2:GR64
  func @two_scales {
      %11:GR64 = LEA64r (#0,#1,4) | %12:GR64, %1:GR64
      %12:GR64 = LEA64r (,#0,8) | %2:GR64
  func @nested_gep {
      %12:state, %13:GR64:sub_32bit = MOV32rm (#1,#2,4) | %0:state, %14:GR64, %3:GR64
      %14:GR64 = LEA64r (#0,#1) | %1:GR64, %2:GR64
  func @shared_add {
      %11:GR64, %12:$EFLAGS = SUB64rr %13:GR64, %14:GR64
      %13:GR64 = LEA64r 7(#0,#1) | %1:GR64, %2:GR64
      %14:GR64 = LEA64r 7(#0) | %1:GR64
  func @shared_gep_index {
      %11:GR64, %12:$EFLAGS = SUB64rr %14:GR64, %15:GR64
      %13:state, %14:GR64 = MOV64rm 7(#1,#2) | %0:state, %1:GR64, %2:GR64
      %15:GR64 = LEA64r 7(#0) | %2:GR64
  func @shared_flags {
      %10:GR64 = LEA64r (#0,#1) | %13:GR64, %2:GR64
      %13:GR64, %14:$EFLAGS = SUB64ri32 7 | %1:GR64
  func @narrow_address {
      %11:state, %12:GR64:sub_32bit = MOV32rm (#1,#2) | %0:state, %1:GR64, %13:GR64
      %13:GR64:sub_32bit = LEA64_32r 7(#0) | %2:GR64
  func @narrow_pointer {
      %10:GR64:sub_32bit = MOV32rr %1:GR64:sub_32bit

The matcher must retain shared arithmetic for its other uses and flag-producing subtractions
intact, so that CSE can pair the latter with a comparison.

  $ cg_test.py --stop-after=x86.passes.x86_place_operations -o shared.mir ${TESTDIR}/address_modes.ll
  $ sed -n '/^func @shared_flags/,/^func @narrow_address/p' shared.mir
  func @shared_flags {
    entry(%0:state, %1:$RDI, %2:$RSI, %3:$RSP, %4:$RBX, %5:$RBP, %6:$R12, %7:$R13, %8:$R14, %9:$R15) {
      %10:state = AnyState
      %11:GR64, %12:$EFLAGS = SUB64ri32 7 | %1:GR64
      JCC_1 $CC.EQUAL | %12:$EFLAGS
      > yes %0
      > no %0
    }
    yes(%13:state) {
      %14:GR64 = LEA64r (#0,#1) | %11:GR64, %2:GR64
      RET64
      > exit %13, %14, %3, %4, %5, %6, %7, %8, %9
    }
    no(%15:state) {
      RET64
      > exit %15, %2, %3, %4, %5, %6, %7, %8, %9
    }
    exit(%16:state, %17:$RAX, %18:$RSP, %19:$RBX, %20:$RBP, %21:$R12, %22:$R13, %23:$R14, %24:$R15) {
    }
  }
  func @narrow_address {
