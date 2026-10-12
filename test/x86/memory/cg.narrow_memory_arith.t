  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py --check-regalloc -o narrow.s ${TESTDIR}/narrow_memory_arith.ll
  $ rg '^\t(add|sub|and|or|xor)[bw]\t|^\tmovz[bw]l\t' narrow.s
  \taddb\t(%rsi), %dil (esc)
  \tmovzbl\t%dil, %eax (esc)
  \taddw\t(%rsi), %di (esc)
  \tmovzwl\t%di, %eax (esc)
  \tsubb\t(%rsi), %dil (esc)
  \tmovzbl\t%dil, %eax (esc)
  \tsubw\t(%rsi), %di (esc)
  \tmovzwl\t%di, %eax (esc)
  \tandb\t(%rsi), %dil (esc)
  \tmovzbl\t%dil, %eax (esc)
  \tandw\t(%rsi), %di (esc)
  \tmovzwl\t%di, %eax (esc)
  \torb\t(%rsi), %dil (esc)
  \tmovzbl\t%dil, %eax (esc)
  \torw\t(%rsi), %di (esc)
  \tmovzwl\t%di, %eax (esc)
  \txorb\t(%rsi), %dil (esc)
  \tmovzbl\t%dil, %eax (esc)
  \txorw\t(%rsi), %di (esc)
  \tmovzwl\t%di, %eax (esc)
