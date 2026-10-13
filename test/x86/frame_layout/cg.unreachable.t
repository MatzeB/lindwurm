`unreachable` becomes `ud2`, a terminator without an outgoing edge. Nothing is
live behind it: the trapping path restores no callee-saved register, keeps no
value across the call in front of it and does not tear down the frame.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py ${TESTDIR}/../../inputs/unreachable.ll
  .text
  .globl\tchecked (esc)
  .p2align\t4, 0x90 (esc)
  .type\tchecked,@function (esc)
  checked:
  \ttestl\t%edi, %edi (esc)
  \tjs\t.LBB0_2 (esc)
  \tmovq\t%rdi, %rax (esc)
  \tretq (esc)
  .LBB0_2:
  \tsubq\t$8, %rsp (esc)
  \tcallq\tabort@PLT (esc)
  \tud2 (esc)
  .Lfunc_end0:
  .size\tchecked, .Lfunc_end0-checked (esc)
  .text
  .globl\tnever (esc)
  .p2align\t4, 0x90 (esc)
  .type\tnever,@function (esc)
  never:
  \tud2 (esc)
  .Lfunc_end1:
  .size\tnever, .Lfunc_end1-never (esc)
  .text
  .globl\tpressure (esc)
  .p2align\t4, 0x90 (esc)
  .type\tpressure,@function (esc)
  pressure:
  \tsubq\t$40, %rsp (esc)
  \tmovq\t%rdx, (%rsp) (esc)
  \tmovq\t%rsi, 8(%rsp) (esc)
  \tcallq\tnext@PLT (esc)
  \ttestl\t%eax, %eax (esc)
  \tje\t.LBB2_4 (esc)
  \tmovq\t%r15, 24(%rsp) (esc)
  \tmovq\t%r14, 16(%rsp) (esc)
  \tmovq\t%rax, %rdi (esc)
  \tmovq\t8(%rsp), %r15 (esc)
  \tmovq\t(%rsp), %r14 (esc)
  \t.p2align\t4 (esc)
  .LBB2_2:
  \tcallq\tnext@PLT (esc)
  \tleal\t(%rax,%r15), %ecx (esc)
  \tmovq\t%rax, %rdi (esc)
  \tcmpl\t%r14d, %ecx (esc)
  \tjne\t.LBB2_2 (esc)
  \tmovq\t%rcx, %rax (esc)
  \tmovq\t16(%rsp), %r14 (esc)
  \tmovq\t24(%rsp), %r15 (esc)
  \taddq\t$40, %rsp (esc)
  \tretq (esc)
  .LBB2_4:
  \tcallq\tabort@PLT (esc)
  \tud2 (esc)
  .Lfunc_end2:
  .size\tpressure, .Lfunc_end2-pressure (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)

The block has no edge in MIR either, and TRAP still threads the state, which
keeps it behind the call.

  $ cg_test.py --stop-after=x86.isel.x86_select_instructions ${TESTDIR}/../../inputs/unreachable.ll | sed -n '/^func @never/,/^}/p; /^  dead(/,/^  }/p'
    dead(%12:state) {
      %13:state = CALL64pcrel32 @abort@PLT, 0x1e7ffff0c0000000200000000fc8010ff0000067ffffffffffffe001f80002f9000080003c0000c3 | %12:state, %9:state
      %14:state = TRAP %13:state
    }
  func @never {
    entry(%0:state, %1:$RSP, %2:$RBX, %3:$RBP, %4:$R12, %5:$R13, %6:$R14, %7:$R15) {
      %8:state = TRAP %0:state
    }
    exit(%9:state, %10:$RSP, %11:$RBX, %12:$RBP, %13:$R12, %14:$R13, %15:$R14, %16:$R15) {
    }
  }
    dead(%16:state) {
      %17:state = CALL64pcrel32 @abort@PLT, 0x1e7ffff0c0000000200000000fc8010ff0000067ffffffffffffe001f80002f9000080003c0000c3 | %16:state, %13:state
      %18:state = TRAP %17:state
    }
