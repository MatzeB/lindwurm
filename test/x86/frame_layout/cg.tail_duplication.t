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
  func @varint {
    entry(v:state, v.0:%RDI, v.1:%RSI, v.2:%RSP, v.3:%RBX, v.4:%RBP, v.5:%R12, v.6:%R13, v.7:%R14, v.8:%R15) {
      v.9:%EFLAGS = TEST8rr v.10:GR64@sub_8bit, v.10:GR64@sub_8bit
      v.11:state = AnyState
      v.12:state, v.10:GR64@sub_32bit = MOVZX32rm8 (#1) | v:state, v.0:GR64
      v.13:GR64@sub_32bit = MOV32ri 1
      v.14:GR64@sub_32bit = MOV32ri 2
      v.15:GR64@sub_32bit = MOV32ri 3
      JCC_1 %CC.NOT_SIGN | v.9:%EFLAGS
      > one v.12
      > more v.12
    }
    one(v.16:state) {
      v.17:state = MOV64mr (#2) | v.16:state, v.10:GR64, v.1:GR64
      RET64
      > exit v.17, v.13, v.2, v.3, v.4, v.5, v.6, v.7, v.8
    }
    two(v.18:state) {
      v.19:GR64@sub_32bit, v.20:%EFLAGS = OR32rr v.21:GR64@sub_32bit, v.22:GR64@sub_32bit
      v.23:state = MOV64mr (#2) | v.18:state, v.19:GR64, v.1:GR64
      RET64
      > exit v.23, v.14, v.2, v.3, v.4, v.5, v.6, v.7, v.8
    }
    three(v.24:state) {
      v.25:GR64@sub_32bit, v.26:%EFLAGS = OR32rr v.27:GR64@sub_32bit, v.28:GR64@sub_32bit
      v.27:GR64@sub_32bit, v.29:%EFLAGS = SHL32ri 7 | v.30:GR64@sub_32bit
      v.31:state, v.28:GR64@sub_32bit = MOVZX32rm8 2(#1) | v.24:state, v.0:GR64
      v.30:GR64@sub_32bit, v.32:%EFLAGS = OR32rr v.33:GR64@sub_32bit, v.21:GR64@sub_32bit
      v.33:GR64@sub_32bit, v.34:%EFLAGS = AND32ri 127 | v.22:GR64@sub_32bit
      v.35:state = MOV64mr (#2) | v.31:state, v.25:GR64, v.1:GR64
      RET64
      > exit v.35, v.15, v.2, v.3, v.4, v.5, v.6, v.7, v.8
    }
    more(v.36:state) {
      v.37:%EFLAGS = TEST8rr v.22:GR64@sub_8bit, v.22:GR64@sub_8bit
      v.38:state, v.22:GR64@sub_32bit = MOVZX32rm8 1(#1) | v.36:state, v.0:GR64
      v.21:GR64@sub_32bit, v.39:%EFLAGS = SHL32ri 7 | v.40:GR64@sub_32bit
      v.40:GR64@sub_32bit, v.41:%EFLAGS = AND32ri 127 | v.10:GR64@sub_32bit
      JCC_1 %CC.NOT_SIGN | v.37:%EFLAGS
      > two v.38
      > three v.38
    }
    exit(v.42:state, v.43:%RAX, v.44:%RSP, v.45:%RBX, v.46:%RBP, v.47:%R12, v.48:%R13, v.49:%R14, v.50:%R15) {
    }
  }
