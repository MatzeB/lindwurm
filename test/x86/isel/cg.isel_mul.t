Multiplication selects `imul`: two registers, a register and memory (on either
side), or the three-address form with an immediate, whose source may be memory
too. A factor of 2, 3, 5 or 9 is an address computation, another power of two a
shift, and a constant multiple used as an index folds into the address.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py -o mul.s ${TESTDIR}/isel_mul.ll
  $ sed -n '/^_.*:/,/^\.Lfunc_end/p' mul.s
  _mul32_reg:
  \tmovq\t%rdi, %rax (esc)
  \timull\t%esi, %eax (esc)
  \tretq (esc)
  .Lfunc_end0:
  _mul32_imm:
  \timull\t$1000, %edi, %eax (esc)
  \tretq (esc)
  .Lfunc_end1:
  _mul32_imm_negative:
  \timull\t$4294967289, %edi, %eax (esc)
  \tretq (esc)
  .Lfunc_end2:
  _mul32_imm_left:
  \timull\t$100, %edi, %eax (esc)
  \tretq (esc)
  .Lfunc_end3:
  _mul32_load:
  \tmovq\t%rdi, %rax (esc)
  \timull\t(%rsi), %eax (esc)
  \tretq (esc)
  .Lfunc_end4:
  _mul32_load_left:
  \tmovq\t%rdi, %rax (esc)
  \timull\t(%rsi), %eax (esc)
  \tretq (esc)
  .Lfunc_end5:
  _mul32_load_imm:
  \timull\t$37, (%rdi), %eax (esc)
  \tretq (esc)
  .Lfunc_end6:
  _mul64_reg:
  \tmovq\t%rdi, %rax (esc)
  \timulq\t%rsi, %rax (esc)
  \tretq (esc)
  .Lfunc_end7:
  _mul64_imm:
  \timulq\t$-1000, %rdi, %rax (esc)
  \tretq (esc)
  .Lfunc_end8:
  _mul64_imm_wide:
  \tmovabsq\t$1311768467463790320, %rax (esc)
  \timulq\t%rdi, %rax (esc)
  \tretq (esc)
  .Lfunc_end9:
  _mul64_load:
  \tmovq\t%rdi, %rax (esc)
  \timulq\t(%rsi), %rax (esc)
  \tretq (esc)
  .Lfunc_end10:
  _mul64_load_imm:
  \timulq\t$37, (%rdi), %rax (esc)
  \tretq (esc)
  .Lfunc_end11:
  _mul32_by2:
  \tleal\t(%rdi,%rdi), %eax (esc)
  \tretq (esc)
  .Lfunc_end12:
  _mul32_by3:
  \tleal\t(%rdi,%rdi,2), %eax (esc)
  \tretq (esc)
  .Lfunc_end13:
  _mul64_by5:
  \tleaq\t(%rdi,%rdi,4), %rax (esc)
  \tretq (esc)
  .Lfunc_end14:
  _mul64_by9:
  \tleaq\t(%rdi,%rdi,8), %rax (esc)
  \tretq (esc)
  .Lfunc_end15:
  _mul32_by16:
  \tmovq\t%rdi, %rax (esc)
  \tshll\t$4, %eax (esc)
  \tretq (esc)
  .Lfunc_end16:
  _mul64_by1024:
  \tmovq\t%rdi, %rax (esc)
  \tshlq\t$10, %rax (esc)
  \tretq (esc)
  .Lfunc_end17:
  _mul_index:
  \tmovl\t(%rdi,%rsi,4), %eax (esc)
  \tretq (esc)
  .Lfunc_end18:
  _mul16:
  \tmovq\t%rdi, %rax (esc)
  \timull\t%esi, %eax (esc)
  \tretq (esc)
  .Lfunc_end19:
  _mul8_imm:
  \timull\t$23, %edi, %eax (esc)
  \tretq (esc)
  .Lfunc_end20:
  _mul_shared:
  \tpushq\t%rbx (esc)
  \tmovq\t%rdi, %rbx (esc)
  \timull\t%esi, %ebx (esc)
  \tmovq\t%rbx, %rdi (esc)
  \tcallq\t_identity@PLT (esc)
  \taddl\t%ebx, %eax (esc)
  \tpopq\t%rbx (esc)
  \tretq (esc)
  .Lfunc_end21:
