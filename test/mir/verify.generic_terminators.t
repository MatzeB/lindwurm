Generic terminators have the edges their opcode declares
(doc/mir_verify.md, "Control flow"): `return` one to the exit block,
`unreachable` and `resume` none, `invoke` a normal edge and then a landing
pad. A `br` and a `switch` have as many as their operands say.

  $ PATH=${TESTDIR}/../..:$PATH
  $ cat > flow.mi <<'MIR'
  > target triple = "x86_64-unknown-linux-gnu"
  > target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
  > data {
  > declare void @g(ptr)
  > declare i32 @h(i32) nounwind willreturn speculatable memory(none)
  > declare i32 @f(i32, i32, i64)
  > }
  > g = import generic
  > func @f {
  >   personality ptr null
  >   ^entry(%0:state, %a:llvm<i32>, %b:llvm<i32>, %n:llvm<i64>):
  >     %q:llvm<ptr>, %1:state = g.alloca [allocated_type=llvm<i8>] %n, %0
  >     %d:llvm<i32>, %2:state = g.udiv %a, %b, %1
  >     %g:llvm<ptr> = g.global [@g]
  >     %3:state = g.call [function_type=llvm<"void (ptr)">] %g, %q, %2
  >     %4:state = g.inline_asm_call [asm_string=bytes("6e6f70"), constraints=bytes(""), function_type=llvm<"void ()">, side_effects=true] %3
  >     %5:llvm<i32> = g.iconst [1]
  >     %6:llvm<i32> = g.iconst [2]
  >     %p:llvm<ptr> = g.alloca [allocated_type=llvm<i32>] %5
  >     %7:state = g.arbitrary_state
  >     %8:llvm<i32> = g.iconst [7]
  >     %e:llvm<i32> = g.udiv %a, %8, %7
  >     %h:llvm<ptr> = g.global [@h]
  >     %k:llvm<i32>, %9:state = g.call [function_type=llvm<"i32 (i32)">] %h, %d, %7
  >     g.switch [probabilities=(0x2aaaaaab, 0x2aaaaaab, 0x2aaaaaab)] %a, %5, %6
  >     > ^x %4
  >     > ^y %4
  >     > ^z %4
  >   ^x(%10:state):
  >     %11:llvm<{ ptr, i32 }> = g.arbitrary [state]
  >     %12:state = g.invoke [function_type=llvm<"void (ptr)">, probabilities=(0x7ffff800, 0x00000800)] %g, %p, %10
  >     > ^y %12
  >     > ^lp.pad %12, %11
  >   ^lp.pad(%13:state, %14:llvm<{ ptr, i32 }>) landing_pad(cleanup):
  >     g.br
  >     > ^lp %13
  >   ^lp(%15:state):
  >     g.resume %14, %15
  >   ^y(%16:state):
  >     %c:llvm<i1> = g.icmp [pred=$g.eq] %e, %k
  >     g.br [probabilities=(0x04000000, 0x7c000000)] %c
  >     > ^z %16
  >     > ^x %16
  >   ^z(%17:state):
  >     g.return
  >     > ^exit %17, %e
  >   ^exit(%18:state, %19:llvm<i32>):
  > }
  > MIR
  $ cg_test.py -o checked.mi flow.mi

  $ check() { sed "$1" flow.mi > bad.mi; cg_test.py -o out.mi bad.mi; }
  $ check 's/\] %a, %5, %6$/] %a, %5/'
  Function check failed:
    after parsing: Block ^entry: Operation g.switch: A switch needs a selector and one case per edge past the default: 2 operands for 3 edges
  [1]
  $ check 's/\] %a, %5, %6$/] %a, %5, %n/'
  Function check failed:
    after parsing: Block ^entry: Operation g.switch: Cases need the selector's type, got i32, i32, i64
  [1]
  $ check 's/0x7c000000)\] %c$/0x7c000000)] %e/'
  Function check failed:
    after parsing: Block ^y: Operation g.br: Expected an i1 condition, got i32
  [1]
  $ check 's/0x7c000000)\] %c$/0x7c000000)]/'
  Function check failed:
    after parsing: Block ^y: Operation g.br: An unconditional branch needs 1 edge, got 2
  [1]
  $ check 's/^    g.resume %14, %15$/    g.resume %14, %15\n    > ^lp %15/'
  Function check failed:
    after parsing: Block ^lp: Operation g.resume: NORETURN requires 0 outgoing edges, got 1
  [1]
  $ check '/^    > ^y %12$/{N;s/\(.*\)\n\(.*\)/\2\n\1/}'
  Function check failed:
    after parsing: Block ^x: Operation g.invoke: INVOKE needs a normal successor, then a landing pad
    after parsing: Block ^lp.pad: A landing pad is entered by the second edge of its invoke
  [1]
