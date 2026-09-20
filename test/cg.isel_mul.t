Multiplication selects `imul`: two registers, a register and memory (on either
side), or the three-address form with an immediate, whose source may be memory
too. A factor of 2, 3, 5 or 9 is an address computation, another power of two a
shift, and a constant multiple used as an index folds into the address.

  $ PATH=${TESTDIR}/..:$PATH

  $ cg_test.py -o mul.s ${TESTDIR}/isel_mul.ll
  $ rg '^(_\w+:|\t(imul|lea|shl|movabs)[lq]\t|\tmovl\t\()' mul.s
  _mul32_reg:
  \timull\t%esi, %eax (esc)
  _mul32_imm:
  \timull\t$1000, %edi, %eax (esc)
  _mul32_imm_negative:
  \timull\t$4294967289, %edi, %eax (esc)
  _mul32_imm_left:
  \timull\t$100, %edi, %eax (esc)
  _mul32_load:
  \timull\t(%rsi), %eax (esc)
  _mul32_load_left:
  \timull\t(%rsi), %eax (esc)
  _mul32_load_imm:
  \timull\t$37, (%rdi), %eax (esc)
  _mul64_reg:
  \timulq\t%rsi, %rax (esc)
  _mul64_imm:
  \timulq\t$-1000, %rdi, %rax (esc)
  _mul64_imm_wide:
  \tmovabsq\t$1311768467463790320, %rax (esc)
  \timulq\t%rax, %rdi (esc)
  _mul64_load:
  \timulq\t(%rsi), %rax (esc)
  _mul64_load_imm:
  \timulq\t$37, (%rdi), %rax (esc)
  _mul32_by2:
  \tleal\t(%rdi,%rdi), %eax (esc)
  _mul32_by3:
  \tleal\t(%rdi,%rdi,2), %eax (esc)
  _mul64_by5:
  \tleaq\t(%rdi,%rdi,4), %rax (esc)
  _mul64_by9:
  \tleaq\t(%rdi,%rdi,8), %rax (esc)
  _mul32_by16:
  \tshll\t$4, %eax (esc)
  _mul64_by1024:
  \tshlq\t$10, %rax (esc)
  _mul_index:
  \tmovl\t(%rdi,%rsi,4), %eax (esc)
  _mul16:
  \timull\t%esi, %eax (esc)
  _mul8_imm:
  \timull\t$23, %edi, %eax (esc)
  _mul_shared:
  \timull\t%esi, %ebx (esc)
  \tleal\t(%rax,%rbx), %eax (esc)

The results agree with the C compiler's for operands that overflow, too.

  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null; then
  >   cc -o mul mul.s ${TESTDIR}/mul.c && ./mul
  > fi
