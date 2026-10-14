Keep: target-independent stub-register reconciliation has no MIR driver entry.

Register allocation decides where every value is at each block boundary, and
reconcile_edge() emits the moves that get from one such state to the other.
That part is target independent, so it runs on made up registers with the
spill/reload/copy hooks stubbed out -- see regalloc_test.py.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ regalloc_test.py
  == nothing to do
    source: %a:$r0 %b:$r1
    target: %a:$r0 %b:$r1
    transfer: %a
    transfer: %b
    emits: nothing
  == store one, load the other
    source: %a:$r0 %b:mem
    target: %b:$r1 %a:mem
    transfer: %a
    transfer: %b
    emits: store slot2, %a:$r0
    emits: load %l4, slot.b
  == already in its slot
    source: %a:$r0
    target: %a:mem
    transfer: %a
    emits: nothing
  == block argument changes register
    source: %out:$r0
    target: %arg:$r1
    transfer: %out -> %arg (operand)
    emits: mov %c1, %out:$r0
    operand now: %arg <- %c1:$r1
  == block argument demoted to memory
    source: %out:$r0
    target: %arg:mem
    transfer: %out -> %arg
    emits: store slot1, %out:$r0
  == two block arguments swap registers
    source: %a:$r0 %b:$r1
    target: %arg.a:$r1 %arg.b:$r0
    transfer: %a -> %arg.a (operand)
    transfer: %b -> %arg.b (operand)
    emits: mov %c1, %a:$r0
    emits: mov %c2, %b:$r1
    emits: mov %c3, %c1:$r2
    operand now: %arg.a <- %c3:$r1
    operand now: %arg.b <- %c2:$r0
  == a swap with no free register
    source: %a:$r0 %b:$r1 %c:$r2 %d:$r3
    target: %arg.a:$r1 %arg.b:$r0 %c:$r2 %d:$r3
    transfer: %a -> %arg.a (operand)
    transfer: %b -> %arg.b (operand)
    transfer: %c
    transfer: %d
    emits: swap %x1 %x2, %a:$r0 %b:$r1
    operand now: %arg.a <- %x1:$r1
    operand now: %arg.b <- %x2:$r0
  == a swap with no free register, no swap instruction
    source: %a:$r0 %b:$r1 %c:$r2 %d:$r3
    target: %arg.a:$r1 %arg.b:$r0 %c:$r2 %d:$r3
    transfer: %a -> %arg.a (operand)
    transfer: %b -> %arg.b (operand)
    transfer: %c
    transfer: %d
    emits: store slot1, %a:$r0
    emits: mov %c3, %b:$r1
    emits: load %l4, slot1
    operand now: %arg.a <- %l4:$r1
    operand now: %arg.b <- %c3:$r0
  == a chain and a cycle
    source: %a:$r0 %b:$r1 %c:$r2
    target: %arg.a:$r3 %arg.b:$r2 %arg.c:$r1
    transfer: %a -> %arg.a (operand)
    transfer: %b -> %arg.b (operand)
    transfer: %c -> %arg.c (operand)
    emits: mov %c1, %a:$r0
    emits: mov %c2, %b:$r1
    emits: mov %c3, %c:$r2
    emits: mov %c4, %c2:$r0
    operand now: %arg.a <- %c1:$r3
    operand now: %arg.b <- %c4:$r2
    operand now: %arg.c <- %c3:$r1
  == memory to memory
    source: %a:$r0 %out:mem
    target: %a:$r0 %arg:mem
    transfer: %a
    transfer: %out -> %arg
    emits: load %l3, slot.out
    emits: store slot2, %l3:$r1
  == rematerialize into a block argument
    source: (empty)
    target: %arg:$r1
    transfer: %constant -> %arg (operand)
    emits: remat %r1, %constant
    operand now: %arg <- %r1:$r1
  == memory to memory with no free register
    source: %v0:$r0 %v1:$r1 %v2:$r2 %v3:$r3 %out:mem
    target: %t0:$r1 %t1:$r2 %t2:$r3 %t3:$r0 %arg:mem
    transfer: %out -> %arg
    transfer: %v0 -> %t0 (operand)
    transfer: %v1 -> %t1 (operand)
    transfer: %v2 -> %t2 (operand)
    transfer: %v3 -> %t3 (operand)
    emits: store slot3, %v0:$r0
    emits: load %l5, slot.out
    emits: store slot2, %l5:$r0
    emits: mov %c7, %v3:$r3
    emits: mov %c8, %v2:$r2
    emits: mov %c9, %v1:$r1
    emits: load %l10, slot3
    operand now: %t0 <- %l10:$r1
    operand now: %t1 <- %c9:$r2
    operand now: %t2 <- %c8:$r3
    operand now: %t3 <- %c7:$r0
  == memory to memory with a reserved register
    source: %out:mem
    target: %arg:mem
    transfer: %out -> %arg
    emits: load %l3, slot.out
    emits: store slot2, %l3:$r1
