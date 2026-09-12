LEAs are selected directly, before CSE or scheduling. The existing arithmetic
examples retain SUB for sub_flags_shared so CSE can reuse its flags.

  $ PATH=${TESTDIR}/..:$PATH
  $ cg_test.py --stop-after=isel -o lea.mir ${TESTDIR}/lea.ll
  $ grep -E '^mi_function| = (LEA|SUB|ADD)' lea.mir
  mi_function add_rr {
      v.10:GR64@sub_32bit = LEA64_32r (#0,#1) | v.0:GR64, v.1:GR64
  mi_function add_imm {
      v.9:GR64@sub_32bit = LEA64_32r 7(#0) | v.0:GR64
  mi_function sub_imm {
      v.9:GR64@sub_32bit = LEA64_32r -7(#0) | v.0:GR64
  mi_function add_self {
      v.9:GR64@sub_32bit = LEA64_32r (#0,#1) | v.0:GR64, v.0:GR64
  mi_function add_keeps_input {
      v.10:GR64@sub_32bit, v.11:%EFLAGS = SUB32rr v.12:GR64@sub_32bit, v.0:GR64@sub_32bit
      v.14:GR64@sub_32bit = LEA64_32r (#0,#1) | v.0:GR64, v.1:GR64
  mi_function sub_flags_shared {
      v.9:GR64@sub_32bit, v.10:%EFLAGS = SUB32ri 7 | v.0:GR64@sub_32bit
      v.11:GR64@sub_32bit, v.12:%EFLAGS = SUB32ri 7 | v.0:GR64@sub_32bit

64-bit arithmetic also uses LEA. Displacements are signed 32-bit values;
a larger i64 add constant needs a register, and subtracting INT32_MIN stays
SUB when negating the immediate would exceed the displacement range.
Memory operands remain folded into ADD/SUB. An ADD with an input comparison,
a SUB with a different comparison, and a comparison in another block must
not prevent LEA selection. Matching local comparisons retain SUB.

  $ cg_test.py --stop-after=isel -o cases.mir ${TESTDIR}/isel_lea.ll
  $ grep -E '^mi_function| = (LEA|SUB|ADD|MOV32ri)' cases.mir
  mi_function add64_rr {
      v.10:GR64 = LEA64r (#0,#1) | v.0:GR64, v.1:GR64
  mi_function add64_imm {
      v.9:GR64 = LEA64r 7(#0) | v.0:GR64
  mi_function sub64_imm {
      v.9:GR64 = LEA64r -7(#0) | v.0:GR64
  mi_function add32_unsigned_imm {
      v.9:GR64@sub_32bit = LEA64_32r -1(#0) | v.0:GR64
  mi_function add64_signed_imm {
      v.9:GR64 = LEA64r -1(#0) | v.0:GR64
  mi_function add32_min {
      v.9:GR64@sub_32bit = LEA64_32r -2147483648(#0) | v.0:GR64
  mi_function add64_min {
      v.9:GR64 = LEA64r -2147483648(#0) | v.0:GR64
  mi_function add64_large {
      v.9:GR64 = LEA64r (#0,#1) | v.0:GR64, v.10:GR64
      v.10:GR64@sub_32bit = MOV32ri 2147483648
  mi_function sub32_min {
      v.9:GR64@sub_32bit, v.10:%EFLAGS = SUB32ri 2147483648 | v.0:GR64@sub_32bit
  mi_function sub64_min {
      v.9:GR64, v.10:%EFLAGS = SUB64ri32 -2147483648 | v.0:GR64
  mi_function add32_load {
      v.10:state, v.11:GR64@sub_32bit, v.12:%EFLAGS = ADD32rm (#2) | v:state, v.0:GR64@sub_32bit, v.1:GR64
  mi_function add64_load {
      v.10:state, v.11:GR64, v.12:%EFLAGS = ADD64rm (#2) | v:state, v.0:GR64, v.1:GR64
  mi_function sub32_load {
      v.10:state, v.11:GR64@sub_32bit, v.12:%EFLAGS = SUB32rm (#2) | v:state, v.0:GR64@sub_32bit, v.1:GR64
  mi_function sub64_load {
      v.10:state, v.11:GR64, v.12:%EFLAGS = SUB64rm (#2) | v:state, v.0:GR64, v.1:GR64
  mi_function add_with_comparison {
      v.9:GR64@sub_32bit = LEA64_32r 7(#0) | v.0:GR64
      v.10:GR64@sub_32bit, v.11:%EFLAGS = SUB32ri 7 | v.0:GR64@sub_32bit
  mi_function sub_with_unrelated_comparison {
      v.9:GR64@sub_32bit = LEA64_32r -7(#0) | v.0:GR64
      v.10:GR64@sub_32bit, v.11:%EFLAGS = SUB32ri 8 | v.0:GR64@sub_32bit
  mi_function sub_with_distant_comparison {
      v.9:GR64@sub_32bit = LEA64_32r -7(#0) | v.0:GR64
      v.14:GR64@sub_32bit, v.15:%EFLAGS = SUB32ri 7 | v.0:GR64@sub_32bit
  mi_function sub_compare_first {
      v.9:GR64@sub_32bit, v.10:%EFLAGS = SUB32ri 7 | v.0:GR64@sub_32bit
      v.11:GR64@sub_32bit, v.12:%EFLAGS = SUB32ri 7 | v.0:GR64@sub_32bit
  mi_function sub64_flags_shared {
      v.9:GR64, v.10:%EFLAGS = SUB64ri32 7 | v.0:GR64
      v.11:GR64, v.12:%EFLAGS = SUB64ri32 7 | v.0:GR64

CSE merges the arithmetic and comparison SUBs: both the value and the branch
use the same operation. This works for either LLVM instruction order, and
for equality, unsigned and signed comparisons at both widths.

  $ cg_test.py --stop-after=cse -o shared.mir ${TESTDIR}/lea.ll
  $ sed -n '/^mi_function sub_flags_shared/,$p' shared.mir
  mi_function sub_flags_shared {
    entry(v:state, v.0:%RDI, v.1:%RSI, v.2:%RSP, v.3:%RBX, v.4:%RBP, v.5:%R12, v.6:%R13, v.7:%R14, v.8:%R15) {
      v.9:GR64@sub_32bit, v.10:%EFLAGS = SUB32ri 7 | v.0:GR64@sub_32bit
      v.11:state = AnyState
      JCC_1 EQUAL | v.10:%EFLAGS, yes(v:state), no(v:state)
    }
    yes(v.12:state) {
      RET64 exit(v.12:state, v.9:%RAX, v.2:%RSP, v.3:%RBX, v.4:%RBP, v.5:%R12, v.6:%R13, v.7:%R14, v.8:%R15)
    }
    no(v.13:state) {
      RET64 exit(v.13:state, v.1:%RAX, v.2:%RSP, v.3:%RBX, v.4:%RBP, v.5:%R12, v.6:%R13, v.7:%R14, v.8:%R15)
    }
    exit(v.14:state, v.15:%RAX, v.16:%RSP, v.17:%RBX, v.18:%RBP, v.19:%R12, v.20:%R13, v.21:%R14, v.22:%R15) {
    }
  }
  $ cg_test.py --stop-after=cse -o shared64.mir ${TESTDIR}/isel_lea.ll
  $ sed -n '/^mi_function sub_compare_first/,$p' shared64.mir
  mi_function sub_compare_first {
    entry(v:state, v.0:%RDI, v.1:%RSI, v.2:%RSP, v.3:%RBX, v.4:%RBP, v.5:%R12, v.6:%R13, v.7:%R14, v.8:%R15) {
      v.9:GR64@sub_32bit, v.10:%EFLAGS = SUB32ri 7 | v.0:GR64@sub_32bit
      v.11:state = AnyState
      JCC_1 BELOW | v.10:%EFLAGS, yes(v:state), no(v:state)
    }
    yes(v.12:state) {
      RET64 exit(v.12:state, v.9:%RAX, v.2:%RSP, v.3:%RBX, v.4:%RBP, v.5:%R12, v.6:%R13, v.7:%R14, v.8:%R15)
    }
    no(v.13:state) {
      RET64 exit(v.13:state, v.1:%RAX, v.2:%RSP, v.3:%RBX, v.4:%RBP, v.5:%R12, v.6:%R13, v.7:%R14, v.8:%R15)
    }
    exit(v.14:state, v.15:%RAX, v.16:%RSP, v.17:%RBX, v.18:%RBP, v.19:%R12, v.20:%R13, v.21:%R14, v.22:%R15) {
    }
  }
  mi_function sub64_flags_shared {
    entry(v:state, v.0:%RDI, v.1:%RSI, v.2:%RSP, v.3:%RBX, v.4:%RBP, v.5:%R12, v.6:%R13, v.7:%R14, v.8:%R15) {
      v.9:GR64, v.10:%EFLAGS = SUB64ri32 7 | v.0:GR64
      v.11:state = AnyState
      JCC_1 LESS | v.10:%EFLAGS, yes(v:state), no(v:state)
    }
    yes(v.12:state) {
      RET64 exit(v.12:state, v.9:%RAX, v.2:%RSP, v.3:%RBX, v.4:%RBP, v.5:%R12, v.6:%R13, v.7:%R14, v.8:%R15)
    }
    no(v.13:state) {
      RET64 exit(v.13:state, v.1:%RAX, v.2:%RSP, v.3:%RBX, v.4:%RBP, v.5:%R12, v.6:%R13, v.7:%R14, v.8:%R15)
    }
    exit(v.14:state, v.15:%RAX, v.16:%RSP, v.17:%RBX, v.18:%RBP, v.19:%R12, v.20:%R13, v.21:%R14, v.22:%R15) {
    }
  }
