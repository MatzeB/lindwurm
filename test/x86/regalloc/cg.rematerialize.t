  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py -o - ${TESTDIR}/rematerialize.ll
  .text
  .globl\trematerialize (esc)
  .p2align\t4, 0x90 (esc)
  .type\trematerialize,@function (esc)
  rematerialize:
  \tpushq\t%rax (esc)
  \tleaq\t.Lmessage(%rip), %rdi (esc)
  \tcallq\tconsume@PLT (esc)
  \tleaq\t.Lmessage(%rip), %rdi (esc)
  \tcallq\tconsume@PLT (esc)
  \tleaq\t.Lmessage(%rip), %rax (esc)
  \tpopq\t%rcx (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\trematerialize, .Lfunc_end0-rematerialize (esc)
  .section\t.rodata (esc)
  .type\t.Lmessage,@object (esc)
  .Lmessage:
  \t.asciz\t"hello" (esc)
  .size\t.Lmessage, 6 (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
