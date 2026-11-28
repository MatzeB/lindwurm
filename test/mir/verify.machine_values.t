Machine values before allocation: an operand's value must be in a register
of the operand's class, an edge cannot pass a value of another register
bank, and once scheduled, a value of an unspillable register (the flags)
must not be overwritten while it is still read (doc/mir_verify.md,
"Constraints and locations").

  $ PATH=${TESTDIR}/../..:$PATH
  $ cat > values.mi <<'MIR'
  > target triple = "x86_64-unknown-linux-gnu"
  > target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
  > x = import x86
  > func @flags scheduled {
  >   ^entry(%s:state, %a:x.rdi, %b:x.rsi):
  >     %f:x.eflags = x.CMP64rr %a:x.gr64, %b:x.gr64
  >     %g:x.eflags = x.CMP64rr %b:x.gr64, %a:x.gr64
  >     x.JCC_1 [$x.equal] %g:x.eflags
  >     > ^yes %s, %a
  >     > ^no %s, %b
  >   ^yes(%ys:state, %y:x.gr64):
  >     x.RET64
  >     > ^exit %ys, %y
  >   ^no(%ns:state, %n:x.gr64):
  >     x.RET64
  >     > ^exit %ns, %n
  >   ^exit(%xs:state, %xr:x.rax):
  > }
  > func @lanes {
  >   ^entry(%s:state, %a:x.ymm0):
  >     %w:x.vr256 = x.VPADDDYrr %a:x.vr256, %a:x.vr256
  >     %v:x.vr256 = x.VPADDDYrr %w:x.vr256, %w:x.vr256
  >     x.RET64
  >     > ^exit %s, %v
  >   ^exit(%xs:state, %xr:x.ymm0):
  > }
  > MIR
  $ cg_test.py -o checked.mi values.mi

  $ check() { sed "$1" values.mi > bad.mi; cg_test.py -o out.mi bad.mi; }

A YMM value has no XMM register, though they share units.

  $ check 's/%v:x.vr256 = x.VPADDDYrr %w:x.vr256, %w:x.vr256/%v:x.vr128 = x.VPADDDrr %w:x.vr128, %w:x.vr128/'
  Function check failed:
    after parsing: Block ^entry: Operation x.VPADDDrr: OpOperand 0: value of x.vr256 read by an operand of x.vr128
    after parsing: Block ^entry: Operation x.VPADDDrr: OpOperand 1: value of x.vr256 read by an operand of x.vr128
  [1]
  $ check 's/%w:x.vr256 = x.VPADDDYrr %a:x.vr256, %a:x.vr256/%w:x.vr128 = x.VPADDDrr %a:x.vr128, %a:x.vr128/'
  Function check failed:
    after parsing: Block ^entry: Operation x.VPADDDrr: OpOperand 0: value in YMM0 read by an operand of x.vr128
    after parsing: Block ^entry: Operation x.VPADDDrr: OpOperand 1: value in YMM0 read by an operand of x.vr128
    after parsing: Block ^entry: Operation x.VPADDDYrr: OpOperand 0: value of x.vr128 read by an operand of x.vr256
    after parsing: Block ^entry: Operation x.VPADDDYrr: OpOperand 1: value of x.vr128 read by an operand of x.vr256
  [1]
  $ check 's/%b:x.rsi):/%b:x.rsi, %z:x.ymm1):/; s/> ^yes %s, %a/> ^yes %s, %z/'
  Function check failed:
    after parsing: Block ^yes: BlockEdge operand 1: A value in YMM1 cannot be copied to a block argument in x.gr64
  [1]

The second comparison overwrites the flags the branch reads.

  $ check 's/x.JCC_1 \[$x.equal\] %g:x.eflags/x.JCC_1 [$x.equal] %f:x.eflags/'
  Function check failed:
    after parsing: Block ^entry: Operation x.CMP64rr: Overwrites %f, which cannot be copied and is still read
  [1]
