Loads of i8, i16 and i1 are zero-extending moves into the whole register: what
a narrow value holds above its own bits does not matter, and writing all of the
register keeps it independent of what was there before. A single extension
still takes the load over; where a load is extended both ways, its own zero
extension serves the `zext`. Comparisons of narrow values are as narrow as they
are, since those upper bits are garbage in general.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py -o narrow.s ${TESTDIR}/isel_load_narrow.ll
  $ rg '^(_\w+:|\t(mov[sz][bw][lq]|mov[bw]|cmp[bw]|test[bw])\t)' narrow.s
  _load8:
  \tmovzbl\t(%rdi), %eax (esc)
  _load16:
  \tmovzwl\t(%rdi), %eax (esc)
  _load1:
  \tmovzbl\t(%rdi), %eax (esc)
  _load8_both:
  \tmovzbl\t(%rdi), %eax (esc)
  \tmovsbl\t%al, %ecx (esc)
  _load16_both:
  \tmovzwl\t(%rdi), %eax (esc)
  \tmovswl\t%ax, %ecx (esc)
  _load8_sext64:
  \tmovsbq\t(%rdi), %rax (esc)
  _load8_index:
  \tmovzbl\t(%rdi,%rsi), %eax (esc)
  _load16_index:
  \tmovswl\t(%rdi,%rsi,2), %eax (esc)
  _copy8:
  \tmovzbl\t(%rsi), %esi (esc)
  \tmovb\t%sil, (%rdi) (esc)
  _copy16:
  \tmovzwl\t(%rsi), %esi (esc)
  \tmovw\t%si, (%rdi) (esc)
  _load8_compare:
  \tcmpb\t$0, (%rdi) (esc)
  _load16_equal:
  \tcmpw\t%si, (%rdi) (esc)
  _load16_compare_imm:
  \tcmpw\t$40000, (%rdi) (esc)
  _load8_compare_imm:
  \tcmpb\t$253, (%rdi) (esc)
  _load8_mul:
  \tmovzbl\t(%rdi), %eax (esc)
  _strlen:
  \tcmpb\t$0, (%rdi,%rax) (esc)

The results agree with the C compiler's, including for bytes with the high bit
set and for the memory next to what is stored.

  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null; then
  >   cc -o narrow narrow.s ${TESTDIR}/load_narrow.c && ./narrow
  > fi
