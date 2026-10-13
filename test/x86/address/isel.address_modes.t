Arithmetic and memory operands share one matcher. Reassociation, commutation,
negative displacements, and scaled expressions should all select directly,
without a preceding normalization pass. This also covers GEP's signed indices
and offsets too large for a displacement.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --stop-after=x86.isel.x86_select_instructions -o addresses.mir ${TESTDIR}/address_modes.ll
  $ grep -E '^func @| = (LEA|MOV|SHL|ADD|SUB)' addresses.mir
  func @lea32_left {
      v.10:GR64@sub_32bit = LEA64_32r 7(#0,#1) | v.0:GR64, v.1:GR64
  func @lea32_right {
      v.10:GR64@sub_32bit = LEA64_32r 7(#0,#1) | v.0:GR64, v.1:GR64
  func @lea32_outer {
      v.10:GR64@sub_32bit = LEA64_32r 7(#0,#1) | v.0:GR64, v.1:GR64
  func @lea32_scaled {
      v.10:GR64@sub_32bit = LEA64_32r (#0,#1,4) | v.1:GR64, v.0:GR64
  func @lea32_scaled_offset {
      v.10:GR64@sub_32bit = LEA64_32r 12(#0,#1,4) | v.0:GR64, v.1:GR64
  func @lea32_negative {
      v.10:GR64@sub_32bit = LEA64_32r -7(#0,#1) | v.0:GR64, v.1:GR64
  func @lea64_left {
      v.10:GR64 = LEA64r 7(#0,#1) | v.0:GR64, v.1:GR64
  func @lea64_right {
      v.10:GR64 = LEA64r 7(#0,#1) | v.0:GR64, v.1:GR64
  func @lea64_outer {
      v.10:GR64 = LEA64r 7(#0,#1) | v.0:GR64, v.1:GR64
  func @lea64_scaled {
      v.10:GR64 = LEA64r (#0,#1,4) | v.1:GR64, v.0:GR64
  func @lea64_scaled_offset {
      v.10:GR64 = LEA64r 12(#0,#1,4) | v.0:GR64, v.1:GR64
  func @lea64_negative {
      v.10:GR64 = LEA64r -7(#0,#1) | v.0:GR64, v.1:GR64
  func @load_left {
      v.10:state, v.11:GR64@sub_32bit = MOV32rm 7(#1,#2) | v:state, v.0:GR64, v.1:GR64
  func @load_right {
      v.10:state, v.11:GR64@sub_32bit = MOV32rm 7(#1,#2) | v:state, v.0:GR64, v.1:GR64
  func @load_outer {
      v.10:state, v.11:GR64@sub_32bit = MOV32rm 7(#1,#2) | v:state, v.0:GR64, v.1:GR64
  func @load_scaled {
      v.10:state, v.11:GR64@sub_32bit = MOV32rm (#1,#2,4) | v:state, v.1:GR64, v.0:GR64
  func @load_scaled_offset {
      v.10:state, v.11:GR64@sub_32bit = MOV32rm 12(#1,#2,4) | v:state, v.0:GR64, v.1:GR64
  func @load_negative {
      v.10:state, v.11:GR64@sub_32bit = MOV32rm -7(#1,#2) | v:state, v.0:GR64, v.1:GR64
  func @store_scaled_offset {
      v.11:state = MOV32mr 12(#2,#3,4) | v:state, v.2:GR64@sub_32bit, v.0:GR64, v.1:GR64
  func @gep_negative {
      v.9:GR64 = LEA64r -4(#0) | v.0:GR64
  func @gep_large {
      v.9:GR64 = LEA64r (#0,#1) | v.0:GR64, v.10:GR64
      v.10:GR64@sub_32bit = MOV32ri 2147483648
  func @lea_min {
      v.10:GR64 = LEA64r -2147483648(#0,#1) | v.0:GR64, v.1:GR64
  func @lea_max {
      v.10:GR64 = LEA64r 2147483647(#0,#1) | v.0:GR64, v.1:GR64
  func @lea_too_large {
      v.10:GR64 = LEA64r (#0,#1) | v.11:GR64, v.1:GR64
      v.11:GR64 = LEA64r (#0,#1) | v.0:GR64, v.12:GR64
      v.12:GR64@sub_32bit = MOV32ri 2147483648
  func @three_terms {
      v.11:GR64 = LEA64r (#0,#1) | v.12:GR64, v.2:GR64
      v.12:GR64 = LEA64r (#0,#1) | v.0:GR64, v.1:GR64
  func @two_scales {
      v.10:GR64 = LEA64r (#0,#1,4) | v.11:GR64, v.0:GR64
      v.11:GR64 = LEA64r (,#0,8) | v.1:GR64
  func @nested_gep {
      v.11:state, v.12:GR64@sub_32bit = MOV32rm (#1,#2,4) | v:state, v.13:GR64, v.2:GR64
      v.13:GR64 = LEA64r (#0,#1) | v.0:GR64, v.1:GR64
  func @shared_add {
      v.10:GR64, v.11:%EFLAGS = SUB64rr v.12:GR64, v.13:GR64
      v.12:GR64 = LEA64r 7(#0,#1) | v.0:GR64, v.1:GR64
      v.13:GR64 = LEA64r 7(#0) | v.0:GR64
  func @shared_gep_index {
      v.10:GR64, v.11:%EFLAGS = SUB64rr v.12:GR64, v.13:GR64
      v.14:state, v.12:GR64 = MOV64rm 7(#1,#2) | v:state, v.0:GR64, v.1:GR64
      v.13:GR64 = LEA64r 7(#0) | v.1:GR64
  func @shared_flags {
      v.9:GR64 = LEA64r (#0,#1) | v.10:GR64, v.1:GR64
      v.10:GR64, v.13:%EFLAGS = SUB64ri32 7 | v.0:GR64
  func @narrow_address {
      v.10:state, v.11:GR64@sub_32bit = MOV32rm (#1,#2) | v:state, v.0:GR64, v.12:GR64
      v.12:GR64@sub_32bit = LEA64_32r 7(#0) | v.1:GR64
  func @narrow_pointer {
      v.9:GR64@sub_32bit = MOV32rr v.0:GR64@sub_32bit

The matcher must retain shared arithmetic for its other uses and flag-producing subtractions
intact, so that CSE can pair the latter with a comparison.

  $ cg_test.py --stop-after=x86.passes.x86_place_operations -o shared.mir ${TESTDIR}/address_modes.ll
  $ sed -n '/^func @shared_flags/,/^func @narrow_address/p' shared.mir
  func @shared_flags {
    entry(v:state, v.0:%RDI, v.1:%RSI, v.2:%RSP, v.3:%RBX, v.4:%RBP, v.5:%R12, v.6:%R13, v.7:%R14, v.8:%R15) {
      v.9:state = AnyState
      v.10:GR64, v.11:%EFLAGS = SUB64ri32 7 | v.0:GR64
      JCC_1 %CC.EQUAL | v.11:%EFLAGS
      > yes v
      > no v
    }
    yes(v.12:state) {
      v.13:GR64 = LEA64r (#0,#1) | v.10:GR64, v.1:GR64
      RET64
      > exit v.12, v.13, v.2, v.3, v.4, v.5, v.6, v.7, v.8
    }
    no(v.14:state) {
      RET64
      > exit v.14, v.1, v.2, v.3, v.4, v.5, v.6, v.7, v.8
    }
    exit(v.15:state, v.16:%RAX, v.17:%RSP, v.18:%RBX, v.19:%RBP, v.20:%R12, v.21:%R13, v.22:%R14, v.23:%R15) {
    }
  }
  func @narrow_address {
