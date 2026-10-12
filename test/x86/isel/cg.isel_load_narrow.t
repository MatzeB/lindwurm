Loads of i8, i16 and i1 are zero-extending moves into the whole register: what
a narrow value holds above its own bits does not matter, and writing all of the
register keeps it independent of what was there before. A single extension
still takes the load over; where a load is extended both ways, its own zero
extension serves the `zext`. Comparisons of narrow values are as narrow as they
are, since those upper bits are garbage in general.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py -o narrow.s ${TESTDIR}/isel_load_narrow.ll
  $ sed -n '/^_.*:/,/^\.Lfunc_end/p' narrow.s
  _load8:
  \tmovzbl\t(%rdi), %eax (esc)
  \tretq (esc)
  .Lfunc_end0:
  _load16:
  \tmovzwl\t(%rdi), %eax (esc)
  \tretq (esc)
  .Lfunc_end1:
  _load1:
  \tmovzbl\t(%rdi), %eax (esc)
  \tretq (esc)
  .Lfunc_end2:
  _load8_both:
  \tmovzbl\t(%rdi), %eax (esc)
  \tmovsbl\t%al, %ecx (esc)
  \tsubl\t%ecx, %eax (esc)
  \tretq (esc)
  .Lfunc_end3:
  _load16_both:
  \tmovzwl\t(%rdi), %eax (esc)
  \tmovswl\t%ax, %ecx (esc)
  \tsubl\t%ecx, %eax (esc)
  \tretq (esc)
  .Lfunc_end4:
  _load8_sext64:
  \tmovsbq\t(%rdi), %rax (esc)
  \tretq (esc)
  .Lfunc_end5:
  _load8_index:
  \tmovzbl\t(%rdi,%rsi), %eax (esc)
  \tretq (esc)
  .Lfunc_end6:
  _load16_index:
  \tmovswl\t(%rdi,%rsi,2), %eax (esc)
  \tretq (esc)
  .Lfunc_end7:
  _copy8:
  \tmovzbl\t(%rsi), %esi (esc)
  \tmovb\t%sil, (%rdi) (esc)
  \tretq (esc)
  .Lfunc_end8:
  _copy16:
  \tmovzwl\t(%rsi), %esi (esc)
  \tmovw\t%si, (%rdi) (esc)
  \tretq (esc)
  .Lfunc_end9:
  _load8_compare:
  \txorl\t%eax, %eax (esc)
  \tcmpb\t$0, (%rdi) (esc)
  \tsetns\t%al (esc)
  \tincl\t%eax (esc)
  \tretq (esc)
  .Lfunc_end10:
  _load16_equal:
  \txorl\t%eax, %eax (esc)
  \tcmpw\t%si, (%rdi) (esc)
  \tsete\t%al (esc)
  \tretq (esc)
  .Lfunc_end11:
  _load16_compare_imm:
  \txorl\t%eax, %eax (esc)
  \tcmpw\t$40000, (%rdi) (esc)
  \tseta\t%al (esc)
  \tretq (esc)
  .Lfunc_end12:
  _load8_compare_imm:
  \txorl\t%eax, %eax (esc)
  \tcmpb\t$253, (%rdi) (esc)
  \tsete\t%al (esc)
  \tretq (esc)
  .Lfunc_end13:
  _load8_mul:
  \tmovzbl\t(%rdi), %eax (esc)
  \timull\t%esi, %eax (esc)
  \tretq (esc)
  .Lfunc_end14:
  _strlen:
  \txorl\t%eax, %eax (esc)
  \tjmp\t.LBB15_2 (esc)
  \t.p2align\t4 (esc)
  .LBB15_1:
  \tincl\t%eax (esc)
  .LBB15_2:
  \tcmpb\t$0, (%rdi,%rax) (esc)
  \tjne\t.LBB15_1 (esc)
  \tleal\t(%rax), %eax (esc)
  \tretq (esc)
  .Lfunc_end15:
