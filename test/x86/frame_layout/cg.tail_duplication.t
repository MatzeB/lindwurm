A block that returns, small enough, goes in place of the jumps to it
(scheduler/tail_duplication.py, doc/tail_duplication.md). Before register
allocation joins of values are copied, so that each path computes its result
where it returns, without copies for the join; after allocation any such
block, its epilogue counted.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py -o tail.s ${TESTDIR}/tail_duplication.ll
  $ grep -cP '^\tjmp\t\.L' tail.s
  1
  $ show() { sed -n "/^$1:/,/^\.Lfunc_end/p" tail.s; }
  $ show varint
  varint:
  \tmovzbl\t(%rdi), %eax (esc)
  \ttestb\t%al, %al (esc)
  \tjns\t.LBB0_3 (esc)
  \tandl\t$127, %eax (esc)
  \tshll\t$7, %eax (esc)
  \tmovzbl\t1(%rdi), %ecx (esc)
  \ttestb\t%cl, %cl (esc)
  \tjns\t.LBB0_4 (esc)
  \tandl\t$127, %ecx (esc)
  \torl\t%eax, %ecx (esc)
  \tshll\t$7, %ecx (esc)
  \tmovzbl\t2(%rdi), %edi (esc)
  \torl\t%edi, %ecx (esc)
  \tmovq\t%rcx, (%rsi) (esc)
  \tmovl\t$3, %eax (esc)
  \tretq (esc)
  .LBB0_3:
  \tmovq\t%rax, (%rsi) (esc)
  \tmovl\t$1, %eax (esc)
  \tretq (esc)
  .LBB0_4:
  \torl\t%ecx, %eax (esc)
  \tmovq\t%rax, (%rsi) (esc)
  \tmovl\t$2, %eax (esc)
  \tretq (esc)
  .Lfunc_end0:
  $ show serial_get
  serial_get:
  \tcmpl\t$3, %esi (esc)
  \tjl\t.LBB1_4 (esc)
  \tcmpl\t$4, %esi (esc)
  \tjl\t.LBB1_6 (esc)
  \tcmpl\t$4, %esi (esc)
  \tjne\t.LBB1_8 (esc)
  \tmovq\t(%rdi), %rdi (esc)
  \tmovq\t%rdi, (%rdx) (esc)
  \tmovl\t$8, %eax (esc)
  \tretq (esc)
  .LBB1_4:
  \tcmpl\t$2, %esi (esc)
  \tjl\t.LBB1_7 (esc)
  \tmovswq\t(%rdi), %rdi (esc)
  \tmovq\t%rdi, (%rdx) (esc)
  \tmovl\t$2, %eax (esc)
  \tretq (esc)
  .LBB1_6:
  \tmovslq\t(%rdi), %rdi (esc)
  \tmovq\t%rdi, (%rdx) (esc)
  \tmovl\t$4, %eax (esc)
  \tretq (esc)
  .LBB1_7:
  \tcmpl\t$1, %esi (esc)
  \tje\t.LBB1_9 (esc)
  .LBB1_8:
  \tmovq\t$0, (%rdx) (esc)
  \txorl\t%eax, %eax (esc)
  \tretq (esc)
  .LBB1_9:
  \tmovsbq\t(%rdi), %rdi (esc)
  \tmovq\t%rdi, (%rdx) (esc)
  \tmovl\t$1, %eax (esc)
  \tretq (esc)
  .Lfunc_end1:
  $ show frame
  frame:
  \tsubq\t$24, %rsp (esc)
  \tmovq\t%rdx, (%rsp) (esc)
  \tmovq\t%rsi, 8(%rsp) (esc)
  \tcallq\tg@PLT (esc)
  \tmovq\t8(%rsp), %rdi (esc)
  \tmovq\t%rax, 8(%rsp) (esc)
  \tcallq\tg@PLT (esc)
  \tmovq\t8(%rsp), %rcx (esc)
  \tcmpq\t%rax, %rcx (esc)
  \tje\t.LBB2_2 (esc)
  \tmovq\t(%rsp), %rdi (esc)
  \tmovq\t%rax, (%rsp) (esc)
  \tcallq\tg@PLT (esc)
  \timulq\t(%rsp), %rax (esc)
  \taddq\t$24, %rsp (esc)
  \tretq (esc)
  .LBB2_2:
  \tmovq\t(%rsp), %rax (esc)
  \taddq\t%rcx, %rax (esc)
  \taddq\t$24, %rsp (esc)
  \tretq (esc)
  .Lfunc_end2:
  $ show tail_call_join
  tail_call_join:
  \ttestb\t$1, %dil (esc)
  \tjne\t.LBB3_2 (esc)
  \tleaq\t(%rdx,%rdx,2), %rdi (esc)
  \tjmp\tuse@PLT (esc)
  .LBB3_2:
  \tleaq\t1(%rsi), %rdi (esc)
  \tjmp\tuse@PLT (esc)
  .Lfunc_end3:
  $ show join_with_call
  join_with_call:
  \tpushq\t%rbx (esc)
  \ttestb\t$1, %dil (esc)
  \tje\t.LBB4_2 (esc)
  \tleaq\t1(%rsi), %rbx (esc)
  \tjmp\t.LBB4_3 (esc)
  .LBB4_2:
  \tleaq\t(%rdx,%rdx,2), %rbx (esc)
  .LBB4_3:
  \tmovq\t%rbx, %rdi (esc)
  \tcallq\tg@PLT (esc)
  \taddq\t%rbx, %rax (esc)
  \tpopq\t%rbx (esc)
  \tretq (esc)
  .Lfunc_end4:

Without it every path jumps to the shared return:

  $ cg_test.py --early-tail-duplication 0 --tail-duplication 0 -o - ${TESTDIR}/tail_duplication.ll | sed -n '/^varint:/,/^\.Lfunc_end/p' | grep -cP '^\tjmp'
  1

After allocation alone, the jumps go but the join's copies stay:

  $ cg_test.py --early-tail-duplication 0 -o - ${TESTDIR}/tail_duplication.ll | sed -n '/^varint:/,/^\.Lfunc_end/p'
  varint:
  \tmovzbl\t(%rdi), %eax (esc)
  \tmovl\t$1, %ecx (esc)
  \ttestb\t%al, %al (esc)
  \tjns\t.LBB0_3 (esc)
  \tandl\t$127, %eax (esc)
  \tshll\t$7, %eax (esc)
  \tmovzbl\t1(%rdi), %ecx (esc)
  \ttestb\t%cl, %cl (esc)
  \tjns\t.LBB0_4 (esc)
  \tandl\t$127, %ecx (esc)
  \torl\t%eax, %ecx (esc)
  \tshll\t$7, %ecx (esc)
  \tmovzbl\t2(%rdi), %edi (esc)
  \torl\t%edi, %ecx (esc)
  \tmovq\t%rcx, %rdx (esc)
  \tmovl\t$3, %ecx (esc)
  \tmovq\t%rdx, %rax (esc)
  .LBB0_3:
  \tmovq\t%rax, (%rsi) (esc)
  \tmovq\t%rcx, %rax (esc)
  \tretq (esc)
  .LBB0_4:
  \torl\t%eax, %ecx (esc)
  \tmovq\t%rcx, %rdx (esc)
  \tmovl\t$2, %ecx (esc)
  \tmovq\t%rdx, %rax (esc)
  \tjmp\t.LBB0_3 (esc)
  .Lfunc_end0:

The duplicated MIR, before allocation: the store and the return in each
predecessor, which passes its own values to the exit.

  $ cg_test.py --function varint --stop-after=x86.passes.x86_duplicate_return_blocks ${TESTDIR}/tail_duplication.ll
  target triple = "x86_64-unknown-linux-gnu"
  target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
  x = import x86
  func @varint {
    ^entry(%0:state, %1:x.rdi, %2:x.rsi, %3:x.rsp, %4:x.rbx, %5:x.rbp, %6:x.r12, %7:x.r13, %8:x.r14, %9:x.r15):
      %10:x.eflags = x.TEST8rr %12:x.gr64<sub_8bit>, %12:x.gr64<sub_8bit>
      %11:state, %12:x.gr64<sub_32bit> = x.MOVZX32rm8 [(#1)] %0:state, %1:x.gr64
      %13:x.gr64<sub_32bit> = x.MOV32ri [1]
      %14:x.gr64<sub_32bit> = x.MOV32ri [2]
      %15:x.gr64<sub_32bit> = x.MOV32ri [3]
      x.JCC_1 [$x.not_sign] %10:x.eflags
      > ^one %11
      > ^more %11
    ^one(%16:state):
      %17:state = x.MOV64mr [(#2)] %16:state, %12:x.gr64, %2:x.gr64
      x.RET64
      > ^exit %17, %13, %3, %4, %5, %6, %7, %8, %9
    ^two(%18:state):
      %19:x.gr64<sub_32bit>, %20:x.eflags = x.OR32rr %38:x.gr64<sub_32bit>, %37:x.gr64<sub_32bit>
      %21:state = x.MOV64mr [(#2)] %18:state, %19:x.gr64, %2:x.gr64
      x.RET64
      > ^exit %21, %14, %3, %4, %5, %6, %7, %8, %9
    ^three(%22:state):
      %23:x.gr64<sub_32bit>, %24:x.eflags = x.OR32rr %25:x.gr64<sub_32bit>, %28:x.gr64<sub_32bit>
      %25:x.gr64<sub_32bit>, %26:x.eflags = x.SHL32ri [7] %29:x.gr64<sub_32bit>
      %27:state, %28:x.gr64<sub_32bit> = x.MOVZX32rm8 [2(#1)] %22:state, %1:x.gr64
      %29:x.gr64<sub_32bit>, %30:x.eflags = x.OR32rr %31:x.gr64<sub_32bit>, %38:x.gr64<sub_32bit>
      %31:x.gr64<sub_32bit>, %32:x.eflags = x.AND32ri [127] %37:x.gr64<sub_32bit>
      %33:state = x.MOV64mr [(#2)] %27:state, %23:x.gr64, %2:x.gr64
      x.RET64
      > ^exit %33, %15, %3, %4, %5, %6, %7, %8, %9
    ^more(%34:state):
      %35:x.eflags = x.TEST8rr %37:x.gr64<sub_8bit>, %37:x.gr64<sub_8bit>
      %36:state, %37:x.gr64<sub_32bit> = x.MOVZX32rm8 [1(#1)] %34:state, %1:x.gr64
      %38:x.gr64<sub_32bit>, %39:x.eflags = x.SHL32ri [7] %40:x.gr64<sub_32bit>
      %40:x.gr64<sub_32bit>, %41:x.eflags = x.AND32ri [127] %12:x.gr64<sub_32bit>
      x.JCC_1 [$x.not_sign] %35:x.eflags
      > ^two %36
      > ^three %36
    ^exit(%42:state, %43:x.rax, %44:x.rsp, %45:x.rbx, %46:x.rbp, %47:x.r12, %48:x.r13, %49:x.r14, %50:x.r15):
  }
