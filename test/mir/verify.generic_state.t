Generic operations take the state their opcode declares and no other
(doc/mir_verify.md, "State"). A call, an invoke and inline assembly have it
last among operands and results, unless the call's attributes leave nothing
to order; an alloca may have none; a division that reads the arbitrary
state writes none; a terminator without edges reads one and writes none;
anything else is pure.

  $ PATH=${TESTDIR}/../..:$PATH
  $ cat > state.mi <<'MIR'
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
  $ cg_test.py -o checked.mi state.mi

A call needs its state, as the last operand.

  $ sed 's/%g, %q, %2$/%g, %q/' state.mi > bad.mi
  $ cg_test.py -o out.mi bad.mi
  Function check failed:
    after parsing: Block ^entry: Operation g.call: Its attributes leave the call ordered: expected a state operand
  [1]
  $ sed 's/%g, %q, %2$/%g, %2, %q/' state.mi > bad.mi
  $ cg_test.py -o out.mi bad.mi
  Function check failed:
    after parsing: Block ^entry: Operation g.call: Expected exactly one state operand, the last
  [1]

A call whose attributes and callee's leave nothing to order (@h is
speculatable, willreturn, nounwind and memory(none)) may read the arbitrary
state, or have none at all; any other call may do neither.

  $ sed 's/%k:llvm<i32>, %9:state = g.call \(.*\) %h, %d, %7$/%k:llvm<i32> = g.call \1 %h, %d/' state.mi > pure.mi
  $ cg_test.py -o out.mi pure.mi
  $ sed 's/%h, %d, %7$/%g, %d, %7/' state.mi > bad.mi
  $ cg_test.py -o out.mi bad.mi
  Function check failed:
    after parsing: Block ^entry: Operation g.call: Its attributes leave the call ordered: it reads the arbitrary state
  [1]

A division that may trap writes the state it reads; one that reads the
arbitrary state need not.

  $ sed 's/%d:llvm<i32>, %2:state = g.udiv %a, %b, %1/%d:llvm<i32> = g.udiv %a, %b, %1/; s/%g, %q, %2$/%g, %q, %1/' state.mi > bad.mi
  $ cg_test.py -o out.mi bad.mi
  Function check failed:
    after parsing: Block ^entry: Operation g.udiv: Expected exactly one state result, the last
  [1]

An alloca without state writes none, and a pure operation takes none.

  $ sed 's/%p:llvm<ptr> = g.alloca/%p:llvm<ptr>, %99:state = g.alloca/' state.mi > bad.mi
  $ cg_test.py -o out.mi bad.mi
  Function check failed:
    after parsing: Block ^entry: Operation g.alloca: A state result needs a state operand
  [1]
  $ sed 's/g.icmp \[pred=$g.eq\] %e, %k$/g.icmp [pred=$g.eq] %e, %k, %16/' state.mi > bad.mi
  $ cg_test.py -o out.mi bad.mi
  Function check failed:
    after parsing: Block ^y: Operation g.icmp: The opcode reads no state
  [1]

A terminator without edges reads its state last and writes none; an invoke
needs one.

  $ sed 's/g.resume %14, %15/g.resume %15, %14/' state.mi > bad.mi
  $ cg_test.py -o out.mi bad.mi
  Function check failed:
    after parsing: Block ^lp: Operation g.resume: Expected exactly one state operand, the last
  [1]
  $ sed 's/%g, %p, %10$/%g, %p/' state.mi > bad.mi
  $ cg_test.py -o out.mi bad.mi
  Function check failed:
    after parsing: Block ^x: Operation g.invoke: Its attributes leave the call ordered: expected a state operand
  [1]
