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

  $ cg_test.py --stop-after=x86.isel.x86_select_instructions ${TESTDIR}/../../inputs/unreachable.ll | sed -n '/^mi_function never/,/^}/p; /^  dead(/,/^  }/p'
    dead(v.11:state) {
      v.12:state = CALL64pcrel32 abort@PLT, 0x1e7ffff0c0000000200000000fc8010ff0000067ffffffffffffe001f80002f9000080003c0000c3 | v.11:state, v.8:state
      v.13:state = TRAP v.12:state
    }
  mi_function never {
    entry(v:state, v.0:%RSP, v.1:%RBX, v.2:%RBP, v.3:%R12, v.4:%R13, v.5:%R14, v.6:%R15) {
      v.7:state = TRAP v:state
    }
    exit(v.8:state, v.9:%RSP, v.10:%RBX, v.11:%RBP, v.12:%R12, v.13:%R13, v.14:%R14, v.15:%R15) {
    }
  }
    dead(v.15:state) {
      v.16:state = CALL64pcrel32 abort@PLT, 0x1e7ffff0c0000000200000000fc8010ff0000067ffffffffffffe001f80002f9000080003c0000c3 | v.15:state, v.13:state
      v.17:state = TRAP v.16:state
    }
