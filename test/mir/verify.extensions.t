What a legalized carrier holds above its source bits (doc/mir_verify.md,
"Extensions"): a value's type declares it (`[zeroext=32]`), a constant's
value implies it. What reads the carrier above the source bits needs it: a
comparison wider than an operand, a store wider than its value, and a block
argument that declares one.

  $ PATH=${TESTDIR}/../..:$PATH
  $ cat > extend.mi <<'MIR'
  > target triple = "x86_64-unknown-linux-gnu"
  > target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
  > data {
  > declare i1 @h(i8, i8, ptr)
  > }
  > g = import generic
  > x = import x86
  > func @h {
  >   ^entry(%0:state, %a:i32<i8>[x.rdi], %b:i32<i8>[x.rsi], %p:i64<ptr>[x.rdx]):
  >     %s:i32<i8> = g.add [bits=32] %a, %b
  >     %m:i32 = g.iconst [255]
  >     %z:i32<i8>[zeroext=32] = g.and [bits=32] %s, %m
  >     %c:i32<i8> = g.iconst [7]
  >     %q:i32<i1> = g.icmp [bits=32, pred=$g.ult] %z, %c
  >     %1:state = g.store [memory_bits=32] %z, %p, %0
  >     g.br %q
  >     > ^yes %1, %z
  >     > ^no %1, %z
  >   ^yes(%2:state, %y:i32<i8>[zeroext=32]):
  >     g.return
  >     > ^exit %2, %q
  >   ^no(%3:state, %n:i32<i8>):
  >     g.return
  >     > ^exit %3, %q
  >   ^exit(%4:state, %5:i32<i1>[x.rax]):
  > }
  > MIR
  $ cg_test.py -o checked.mi extend.mi

  $ check() { sed "$1" extend.mi > bad.mi; cg_test.py -o out.mi bad.mi; }

The sum of two i8 in a 32-bit carrier is unspecified above 8 bits; a
signed comparison needs a sign extension, which the mask is not.

  $ check 's/pred=$g.ult\] %z, %c/pred=$g.ult] %s, %c/'
  Function check failed:
    after parsing: Block ^entry: Operation g.icmp: A 32-bit comparison reads its operands above their source bits, where they are not zero- or sign-extended alike
  [1]
  $ check 's/pred=$g.ult\] %z, %c/pred=$g.slt] %z, %c/'
  Function check failed:
    after parsing: Block ^entry: Operation g.icmp: A 32-bit comparison reads its operands above their source bits, where they are not all sign-extended
  [1]
  $ check 's/g.store \[memory_bits=32\] %z, %p/g.store [memory_bits=32] %s, %p/'
  Function check failed:
    after parsing: Block ^entry: Operation g.store: A 32-bit store writes its value's carrier above its source bits, which hold no zero extension of it
  [1]
  $ check 's/> ^yes %1, %z/> ^yes %1, %s/'
  Function check failed:
    after parsing: Block ^yes: BlockEdge operand 1: Block argument zero-extended to 32 bits is passed a value without that extension
  [1]
