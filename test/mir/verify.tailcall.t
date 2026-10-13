A forwarded tail-call result exists on the exit edge, after the instruction's
inputs have been consumed. In particular, the variadic AL input may alias the
RAX output. Reparse and verify allocated MIR without any allocator state.

  $ PATH=${TESTDIR}/../..:$PATH
  $ cat > tail.mi <<'MIR'
  > target triple = "x86_64-unknown-linux-gnu"
  > target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
  > x = import x86
  > func @tail registers_assigned {
  >   ^entry(%s:state, %count:x.al):
  >     %out:state, %result:x.rax = x.TAILJMPd64 @target@PLT | %s:state, %count:x.al
  >     > ^exit %out, %result
  >   ^exit(%exit_state:state, %exit_result:x.rax):
  > }
  > MIR
  $ cg_test.py -o checked.mi tail.mi

Forwarding does not exempt other inputs or outputs from overlap checks.

  $ sed 's/%count:x.al)/%count:x.al, %other:x.rax)/; s/| %s:state, %count:x.al$/| %s:state, %count:x.al, %other:x.rax/' tail.mi > bad-input.mi
  $ cg_test.py -o bad.mi bad-input.mi
  Function check failed:
    after parsing: Block ^entry: Operation x.TAILJMPd64: Register overlap at inputs: %count ($AL) and %other ($RAX)
    after parsing: Block ^entry: Register overlap at block entry: %count ($AL) and %other ($RAX)
  [1]

  $ sed 's/%result:x.rax =/%result:x.rax, %extra:x.al =/' tail.mi > bad-output.mi
  $ cg_test.py -o bad.mi bad-output.mi
  Function check failed:
    after parsing: Block ^entry: Operation x.TAILJMPd64: Register overlap at outputs: %result ($RAX) and %extra ($AL)
  [1]
