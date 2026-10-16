  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --run-pass=x86.combine.x86_combine,x86.passes.x86_place_operations --function=lea32_compare_first ${TESTDIR}/combine_compared_lea.mi
  target triple = "x86_64-unknown-linux-gnu"
  target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
  x = import x86
  func @lea32_compare_first {
    ^entry(%s:state, %a:x.rdi, %b:x.rsi):
      %z:x.gr64<sub_8bit> = x.SETCCr [$x.below] %1:x.eflags
      %0:x.gr64<sub_32bit>, %1:x.eflags = x.SUB32ri [24] %a:x.gr64<sub_32bit>
      x.RET64
      > ^exit %s, %0, %z
    ^exit(%end:state, %out:x.gr64, %condition:x.gr64):
  }
  $ cg_test.py --run-pass=x86.combine.x86_combine,x86.passes.x86_place_operations --function=lea64_first ${TESTDIR}/combine_compared_lea.mi
  target triple = "x86_64-unknown-linux-gnu"
  target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
  x = import x86
  func @lea64_first {
    ^entry(%s:state, %a:x.rdi, %b:x.rsi):
      %z:x.gr64<sub_8bit> = x.SETCCr [$x.below] %1:x.eflags
      %0:x.gr64, %1:x.eflags = x.SUB64ri32 [24] %a:x.gr64
      x.RET64
      > ^exit %s, %0, %z
    ^exit(%end:state, %out:x.gr64, %condition:x.gr64):
  }
  $ cg_test.py -o - ${TESTDIR}/compared_lea.ll
  .text
  .globl\tcompared_lea32 (esc)
  .p2align\t4, 0x90 (esc)
  .type\tcompared_lea32,@function (esc)
  compared_lea32:
  \t.cfi_startproc (esc)
  \tmovq\t%rdi, %rax (esc)
  \txorl\t%ecx, %ecx (esc)
  \tsubl\t$24, %eax (esc)
  \tcmovbl\t%ecx, %eax (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\tcompared_lea32, .Lfunc_end0-compared_lea32 (esc)
  \t.cfi_endproc (esc)
  .text
  .globl\tcompared_lea64 (esc)
  .p2align\t4, 0x90 (esc)
  .type\tcompared_lea64,@function (esc)
  compared_lea64:
  \t.cfi_startproc (esc)
  \tmovq\t%rdi, %rax (esc)
  \txorl\t%ecx, %ecx (esc)
  \tsubq\t$24, %rax (esc)
  \tcmovbq\t%rcx, %rax (esc)
  \tretq (esc)
  .Lfunc_end1:
  .size\tcompared_lea64, .Lfunc_end1-compared_lea64 (esc)
  \t.cfi_endproc (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
