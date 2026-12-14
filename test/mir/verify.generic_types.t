Generic operations relate their types as the LLVM instructions they stand
for do (isel/generic_type_verify.py, doc/mir_verify.md "Generic types"),
and a block argument takes values of its own type.

  $ PATH=${TESTDIR}/../..:$PATH
  $ cat > types.mi <<'MIR'
  > target triple = "x86_64-unknown-linux-gnu"
  > target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
  > data {
  > declare i32 @f(i32, i32, <4 x i32>, i64, i1, { i32, i8 })
  > }
  > g = import generic
  > func @f {
  >   ^entry(%0:state, %a:llvm<i32>, %b:llvm<i32>, %v:llvm<<4 x i32>>, %i:llvm<i64>, %c:llvm<i1>, %s:llvm<{ i32, i8 }>):
  >     %1:llvm<i64> = g.iconst [0]
  >     %e:llvm<i32> = g.extract_element %v, %i
  >     %w:llvm<<4 x i32>> = g.insert_element %v, %e, %i
  >     %z:llvm<i32> = g.extract_element %w, %1
  >     %t:llvm<i8> = g.trunc %z
  >     %u:llvm<i32> = g.zext %t
  >     %m:llvm<i8> = g.extract_value [indices=(1)] %s
  >     %n:llvm<i32> = g.zext %m
  >     %r:llvm<{ i32, i8 }> = g.insert_value [indices=(1)] %s, %t
  >     %q:llvm<i1> = g.icmp [pred=$g.ult] %u, %n
  >     %x:llvm<i32> = g.add %a, %b
  >     %y:llvm<i32> = g.select %c, %x, %b
  >     g.br [probabilities=(0x40000000, 0x40000000)] %q
  >     > ^then %0
  >     > ^done %0, %y
  >   ^then(%2:state):
  >     g.br
  >     > ^done %2, %u
  >   ^done(%3:state, %p:llvm<i32>):
  >     g.return
  >     > ^exit %3, %p
  >   ^exit(%4:state, %5:llvm<i32>):
  > }
  > MIR
  $ cg_test.py -o checked.mi types.mi

  $ check() { sed "$1" types.mi > bad.mi; cg_test.py -o out.mi bad.mi; }
  $ check 's/%x:llvm<i32> = g.add %a, %b/%x:llvm<i32> = g.add %a, %i/'
  Function check failed:
    after parsing: Block ^entry: Operation g.add: Operands and result need one type, got i32, i64 -> i32
  [1]
  $ check 's/%y:llvm<i32> = g.select %c, %x, %b/%y:llvm<i32> = g.select %q, %x, %i/'
  Function check failed:
    after parsing: Block ^entry: Operation g.select: Both choices and the result need one type, got i32, i64 -> i32
  [1]
  $ check 's/%y:llvm<i32> = g.select %c, %x, %b/%y:llvm<i32> = g.select %a, %x, %b/'
  Function check failed:
    after parsing: Block ^entry: Operation g.select: Expected an i1 condition or one lane each, got i32
  [1]
  $ check 's/%q:llvm<i1> = g.icmp \[pred=$g.ult\] %u, %n/%q:llvm<i1> = g.icmp [pred=$g.ult] %u, %i/'
  Function check failed:
    after parsing: Block ^entry: Operation g.icmp: Operands need one type, got i32, i64
  [1]
  $ check 's/%q:llvm<i1> = g.icmp/%q:llvm<i32> = g.icmp/'
  Function check failed:
    after parsing: Block ^entry: Operation g.br: Expected an i1 condition, got i32
    after parsing: Block ^entry: Operation g.icmp: Expected i1 or a vector of i1 as long as the operands, got i32
  [1]
  $ check 's/%t:llvm<i8> = g.trunc %z/%t:llvm<i8> = g.trunc %m/'
  Function check failed:
    after parsing: Block ^entry: Operation g.trunc: Expected a narrower result, got i8 -> i8
  [1]
  $ check 's/%u:llvm<i32> = g.zext %t/%u:llvm<i32> = g.zext %z/'
  Function check failed:
    after parsing: Block ^entry: Operation g.zext: Expected a wider result, got i32 -> i32
  [1]
  $ check 's/%z:llvm<i32> = g.extract_element %w, %1/%z:llvm<i32> = g.extract_element %w, %v/'
  Function check failed:
    after parsing: Block ^entry: Operation g.extract_element: Expected an integer lane index, got <4 x i32>
  [1]
  $ check 's/%w:llvm<<4 x i32>> = g.insert_element %v, %e, %i/%w:llvm<<4 x i32>> = g.insert_element %v, %i, %i/'
  Function check failed:
    after parsing: Block ^entry: Operation g.insert_element: Expected a lane of the vector and the vector, got <4 x i32>, i64 -> <4 x i32>
  [1]
  $ check 's/%m:llvm<i8> = g.extract_value \[indices=(1)\]/%m:llvm<i8> = g.extract_value [indices=(0)]/'
  Function check failed:
    after parsing: Block ^entry: Operation g.extract_value: Member [0] of { i32, i8 } is not i8
  [1]
  $ check 's/g.insert_value \[indices=(1)\] %s, %t/g.insert_value [indices=(1)] %s, %u/'
  Function check failed:
    after parsing: Block ^entry: Operation g.insert_value: Expected { i32, i8 } and its member [1], got i32 -> { i32, i8 }
  [1]
  $ check 's/> ^done %2, %u/> ^done %2, %i/'
  Function check failed:
    after parsing: Block ^done: BlockEdge operand 1: Block argument of type i32 is passed i64
  [1]

Once legalization has given an operation carriers, they agree instead and
hold the width it computes in.

  $ cat > legal.mi <<'MIR'
  > target triple = "x86_64-unknown-linux-gnu"
  > target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
  > data {
  > declare i1 @h(i8, i8, i64)
  > }
  > g = import generic
  > x = import x86
  > func @h {
  >   ^entry(%0:state, %a:i32<i8>[x.rdi], %b:i32<i8>[x.rsi], %c:i64[x.rdx]):
  >     %s:i32<i8> = g.add [bits=32] %a, %b
  >     %t:i32<i8> = g.trunc %c
  >     %q:i32<i1> = g.icmp [pred=$g.ult] %s, %t
  >     g.return
  >     > ^exit %0, %q
  >   ^exit(%1:state, %2:i32<i1>[x.rax]):
  > }
  > MIR
  $ cg_test.py -o checked.mi legal.mi
  $ sed 's/g.add \[bits=32\] %a, %b/g.add [bits=32] %a, %c/' legal.mi > bad.mi
  $ cg_test.py -o out.mi bad.mi
  Function check failed:
    after parsing: Block ^entry: Operation g.add: Operands and result of a 32-bit operation need one carrier of at least 32 bits, got i32, i64, i32
  [1]
  $ sed 's/g.add \[bits=32\] %a, %b/g.add [bits=64] %a, %b/' legal.mi > bad.mi
  $ cg_test.py -o out.mi bad.mi
  Function check failed:
    after parsing: Block ^entry: Operation g.add: Operands and result of a 64-bit operation need one carrier of at least 64 bits, got i32, i32, i32
  [1]

Their source widths agree as well, as simplification reads values at them.

  $ sed 's/= g.trunc %c/= g.iconst [3]/; s/%t:i32<i8>/%t:i32<i7>/' legal.mi > bad.mi
  $ cg_test.py -o out.mi bad.mi
  Function check failed:
    after parsing: Block ^entry: Operation g.icmp: Integers of different widths: i8, i7 -> i1
  [1]
  $ sed 's/%b:i32<i8>/%b:i32<i7>/' legal.mi > bad.mi
  $ cg_test.py -o out.mi bad.mi
  Function check failed:
    after parsing: Block ^entry: Operation g.add: Integers of different widths: i8, i7 -> i8
  [1]
