A forwarded tail-call result exists on the exit edge, after the instruction's
inputs have been consumed. In particular, the variadic AL input may alias the
RAX output. Reparse and verify allocated MIR without any allocator state.

  $ PATH=${TESTDIR}/../..:$PATH
  $ cat > tail.mir <<'MIR'
  > target triple = "x86_64-unknown-linux-gnu"
  > target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
  > func @tail registers_assigned {
  >   entry(%s:state, %count:$AL) {
  >     %out:state, %result:$RAX = TAILJMPd64 @target@PLT | %s:state, %count:$AL
  >     > exit %out, %result
  >   }
  >   exit(%exit_state:state, %exit_result:$RAX) {
  >   }
  > }
  > MIR
  $ cg_test.py -o checked.mir tail.mir

Forwarding does not exempt other inputs or outputs from overlap checks.

  $ sed 's/%count:$AL)/%count:$AL, %other:$RAX)/; s/| %s:state, %count:$AL$/| %s:state, %count:$AL, %other:$RAX/' tail.mir > bad-input.mir
  $ cg_test.py -o bad.mir bad-input.mir
  Function check failed:
    after parsing: Block entry: Operation TAILJMPd64: Register overlap at inputs: %count ($AL) and %other ($RAX)
    after parsing: Block entry: Register overlap at block entry: %count ($AL) and %other ($RAX)
  [1]

  $ sed 's/%result:$RAX =/%result:$RAX, %extra:$AL =/' tail.mir > bad-output.mir
  $ cg_test.py -o bad.mir bad-output.mir
  Function check failed:
    after parsing: Block entry: Operation TAILJMPd64: Register overlap at outputs: %result ($RAX) and %extra ($AL)
  [1]
