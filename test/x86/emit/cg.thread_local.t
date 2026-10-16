Keep: TLS relocation/section spelling, resolver calls and MIR roundtrips.

  $ PATH=${TESTDIR}/../../..:$PATH

Each sequence below was compared by hand with llc 21 (-O2, and
-relocation-model=pic for the shared library): they agree but for the
prologue and register choice, and where noted.

An executable (no "PIC Level"): its own variables, dso_local, are at a
constant offset from the thread pointer (local exec). A load adds it as a
displacement to the %fs segment, here with an index.

  $ cg_test.py -o exe.s ${TESTDIR}/thread_local.ll
  $ sed -n '/^load_le:/,/^\.Lfunc_end/p' exe.s
  load_le:
  \t.cfi_startproc (esc)
  \tmovl\t%fs:le@TPOFF, %eax (esc)
  \tretq (esc)
  .Lfunc_end0:
  $ sed -n '/^store_le_element:/,/^\.Lfunc_end/p' exe.s
  store_le_element:
  \t.cfi_startproc (esc)
  \tmovq\t%rsi, %fs:le_array@TPOFF(,%rdi,8) (esc)
  \tretq (esc)
  .Lfunc_end1:
  $ sed -n '/^load_le_constant_element:/,/^\.Lfunc_end/p' exe.s
  load_le_constant_element:
  \t.cfi_startproc (esc)
  \tmovq\t%fs:le_array@TPOFF+24, %rax (esc)
  \tretq (esc)
  .Lfunc_end2:

A LEA ignores segments, so the address itself loads the thread pointer from
%fs:0; local exec wins over the local dynamic the IR asks for.

  $ sed -n '/^address_le:/,/^\.Lfunc_end/p' exe.s
  address_le:
  \t.cfi_startproc (esc)
  \tmovq\t%fs:0, %rax (esc)
  \tleaq\tle_requested_ld@TPOFF(%rax), %rax (esc)
  \tretq (esc)
  .Lfunc_end3:

Other variables, such as a shared library's, are at an offset the dynamic
linker writes into the GOT (initial exec): an access goes through %fs with
that offset as base, an address adds it to %fs:0. llvm.threadlocal.address
is the variable's address; an extern_weak variable is no different.

  $ sed -n '/^load_ie:/,/^\.Lfunc_end/p' exe.s
  load_ie:
  \t.cfi_startproc (esc)
  \tmovq\tie@GOTTPOFF(%rip), %rax (esc)
  \tmovl\t%fs:(%rax), %eax (esc)
  \tretq (esc)
  .Lfunc_end4:
  $ sed -n '/^address_ie:/,/^\.Lfunc_end/p' exe.s
  address_ie:
  \t.cfi_startproc (esc)
  \tmovq\t%fs:0, %rax (esc)
  \taddq\tie_definition@GOTTPOFF(%rip), %rax (esc)
  \tretq (esc)
  .Lfunc_end5:
  $ sed -n '/^address_extern_weak:/,/^\.Lfunc_end/p' exe.s
  address_extern_weak:
  \t.cfi_startproc (esc)
  \tmovq\t%fs:0, %rax (esc)
  \taddq\tew@GOTTPOFF(%rip), %rax (esc)
  \tretq (esc)
  .Lfunc_end6:

The GOT load is invariant and goes in front of the loop; llc also folds the
volatile load into the add.

  $ sed -n '/^sum_ie:/,/^\.Lfunc_end/p' exe.s
  sum_ie:
  \t.cfi_startproc (esc)
  \txorl\t%eax, %eax (esc)
  \tmovq\tie@GOTTPOFF(%rip), %rcx (esc)
  \t.p2align\t4 (esc)
  .LBB7_1:
  \tmovl\t%fs:(%rcx), %edx (esc)
  \taddl\t%edx, %eax (esc)
  \tdecl\t%edi (esc)
  \tjne\t.LBB7_1 (esc)
  \tretq (esc)
  .Lfunc_end7:

Definitions that are not dso_local, a constant, a common, a comdat and an
explicitly placed variable, are initial exec; the hidden weak and the
private variable are local exec.

  $ sed -n '/^load_others:/,/^\.Lfunc_end/p' exe.s
  load_others:
  \t.cfi_startproc (esc)
  \tmovq\tcommon@GOTTPOFF(%rip), %rax (esc)
  \tmovq\t%fs:(%rax), %rax (esc)
  \tmovq\tconstant@GOTTPOFF(%rip), %rcx (esc)
  \taddl\t%fs:(%rcx), %eax (esc)
  \tmovq\tgroup@GOTTPOFF(%rip), %rcx (esc)
  \taddl\t%fs:(%rcx), %eax (esc)
  \tmovswl\t%fs:weak@TPOFF, %ecx (esc)
  \taddl\t%ecx, %eax (esc)
  \tmovsbl\t%fs:.Lprivate@TPOFF, %ecx (esc)
  \taddl\t%ecx, %eax (esc)
  \tmovq\town_section@GOTTPOFF(%rip), %rcx (esc)
  \taddl\t%fs:(%rcx), %eax (esc)
  \tretq (esc)
  .Lfunc_end8:

The images: .tdata, .tbss when all zeros and neither constant nor in a
section of their own, comdat in its group, common as a weak definition.

  $ sed -n '/^\.section.*awT/,$p' exe.s
  .section\t.tdata,"awT",@progbits (esc)
  .p2align\t2 (esc)
  .globl\tle (esc)
  .type\tle,@object (esc)
  le:
  \t.long\t1 (esc)
  .size\tle, 4 (esc)
  .section\t.tbss,"awT",@nobits (esc)
  .p2align\t4 (esc)
  .type\tle_array,@object (esc)
  le_array:
  \t.zero\t64 (esc)
  .size\tle_array, 64 (esc)
  .section\t.tdata,"awT",@progbits (esc)
  .p2align\t2 (esc)
  .globl\tle_requested_ld (esc)
  .type\tle_requested_ld,@object (esc)
  le_requested_ld:
  \t.long\t2 (esc)
  .size\tle_requested_ld, 4 (esc)
  .section\t.tdata,"awT",@progbits (esc)
  .p2align\t2 (esc)
  .globl\tie_definition (esc)
  .type\tie_definition,@object (esc)
  ie_definition:
  \t.long\t3 (esc)
  .size\tie_definition, 4 (esc)
  .weak\tew (esc)
  .section\t.tdata,"awT",@progbits (esc)
  .p2align\t2 (esc)
  .globl\tconstant (esc)
  .type\tconstant,@object (esc)
  constant:
  \t.zero\t4 (esc)
  .size\tconstant, 4 (esc)
  .section\t.tbss,"awT",@nobits (esc)
  .p2align\t3 (esc)
  .weak\tcommon (esc)
  .type\tcommon,@object (esc)
  common:
  \t.zero\t8 (esc)
  .size\tcommon, 8 (esc)
  .section\t.tbss,"awTG",@nobits,group,comdat (esc)
  .p2align\t2 (esc)
  .weak\tgroup (esc)
  .type\tgroup,@object (esc)
  group:
  \t.zero\t4 (esc)
  .size\tgroup, 4 (esc)
  .section\t.tdata,"awT",@progbits (esc)
  .p2align\t1 (esc)
  .weak\tweak (esc)
  .hidden\tweak (esc)
  .type\tweak,@object (esc)
  weak:
  \t.short\t4 (esc)
  .size\tweak, 2 (esc)
  .section\t.tdata,"awT",@progbits (esc)
  .type\t.Lprivate,@object (esc)
  .Lprivate:
  \t.byte\t5 (esc)
  .size\t.Lprivate, 1 (esc)
  .section\tmy_tls,"awT",@progbits (esc)
  .p2align\t2 (esc)
  .globl\town_section (esc)
  .type\town_section,@object (esc)
  own_section:
  \t.zero\t4 (esc)
  .size\town_section, 4 (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)

A shared library ("PIC Level", no "PIE Level"). lib_bump reaches the
exported @lib_gd with general dynamic, the 16-byte data16/rex64 sequence
the linker relaxes in place; @lib_ld and @lib_ld_zero are the library's own
and share one local dynamic __tls_get_addr for the module's block, each at
its @DTPOFF in it; @lib_ie asks for initial exec.

  $ cg_test.py -o lib.s ${TESTDIR}/thread_local_lib.ll
  $ sed -n '/^lib_bump:/,/^\.Lfunc_end/p' lib.s
  lib_bump:
  \t.cfi_startproc (esc)
  \tpushq\t%rbx (esc)
  \t.cfi_def_cfa_offset 16 (esc)
  \t.cfi_offset %rbx, -16 (esc)
  \tsubq\t$16, %rsp (esc)
  \t.cfi_def_cfa_offset 32 (esc)
  \tmovq\t%rdi, (%rsp) (esc)
  \tdata16 (esc)
  \tleaq\tlib_gd@TLSGD(%rip), %rdi (esc)
  \tdata16 (esc)
  \tdata16 (esc)
  \trex64 (esc)
  \tcallq\t__tls_get_addr@PLT (esc)
  \tmovq\t(%rsp), %rbx (esc)
  \taddl\t(%rax), %ebx (esc)
  \tmovl\t%ebx, (%rax) (esc)
  \tleaq\tlib_ld_zero@TLSLD(%rip), %rdi (esc)
  \tcallq\t__tls_get_addr@PLT (esc)
  \tmovslq\t%ebx, %rbx (esc)
  \tmovq\t(%rsp), %rcx (esc)
  \tmovslq\t%ecx, %rdx (esc)
  \tmovq\t%rdx, %rsi (esc)
  \taddq\tlib_ld@DTPOFF(%rax), %rsi (esc)
  \taddq\t%rsi, %rbx (esc)
  \tmovq\t%rsi, lib_ld@DTPOFF(%rax) (esc)
  \tandq\t$3, %rdx (esc)
  \tmovq\t%rcx, %rsi (esc)
  \taddl\tlib_ld_zero@DTPOFF(%rax,%rdx,4), %esi (esc)
  \tmovl\t%esi, lib_ld_zero@DTPOFF(%rax,%rdx,4) (esc)
  \tmovslq\t%esi, %rsi (esc)
  \taddq\t%rsi, %rbx (esc)
  \tmovq\tlib_ie@GOTTPOFF(%rip), %rax (esc)
  \taddl\t%fs:(%rax), %ecx (esc)
  \tmovl\t%ecx, %fs:(%rax) (esc)
  \tmovslq\t%ecx, %rcx (esc)
  \tleaq\t(%rbx,%rcx), %rax (esc)
  \taddq\t$16, %rsp (esc)
  \t.cfi_def_cfa_offset 16 (esc)
  \tpopq\t%rbx (esc)
  \t.cfi_def_cfa_offset 8 (esc)
  \t.cfi_restore %rbx (esc)
  \tretq (esc)
  .Lfunc_end0:

The module's block is invariant: its call goes in front of the loop, where
llc calls __tls_get_addr in every iteration.

  $ sed -n '/^lib_ld_zero_sum:/,/^\.Lfunc_end/p' lib.s
  lib_ld_zero_sum:
  \t.cfi_startproc (esc)
  \tpushq\t%rax (esc)
  \t.cfi_def_cfa_offset 16 (esc)
  \tleaq\tlib_ld_zero@TLSLD(%rip), %rdi (esc)
  \tcallq\t__tls_get_addr@PLT (esc)
  \tleaq\tlib_ld_zero@DTPOFF(%rax), %rax (esc)
  \tmovl\t$4, %ecx (esc)
  \tmovq\t%rax, %rsi (esc)
  \txorl\t%eax, %eax (esc)
  \tmovq\t%rsi, %rdx (esc)
  \t.p2align\t4 (esc)
  .LBB1_1:
  \taddl\t(%rdx), %eax (esc)
  \taddq\t$4, %rdx (esc)
  \tdecq\t%rcx (esc)
  \tjne\t.LBB1_1 (esc)
  \tpopq\t%rcx (esc)
  \t.cfi_def_cfa_offset 8 (esc)
  \tretq (esc)
  .Lfunc_end1:

The address of a general dynamic variable is the call's result; an initial
exec address adds the GOT entry to %fs:0.

  $ sed -n '/^lib_gd_address:/,/^\.Lfunc_end/p' lib.s
  lib_gd_address:
  \t.cfi_startproc (esc)
  \tpushq\t%rax (esc)
  \t.cfi_def_cfa_offset 16 (esc)
  \tdata16 (esc)
  \tleaq\tlib_gd@TLSGD(%rip), %rdi (esc)
  \tdata16 (esc)
  \tdata16 (esc)
  \trex64 (esc)
  \tcallq\t__tls_get_addr@PLT (esc)
  \tpopq\t%rcx (esc)
  \t.cfi_def_cfa_offset 8 (esc)
  \tretq (esc)
  .Lfunc_end2:
  $ sed -n '/^lib_ie_address:/,/^\.Lfunc_end/p' lib.s
  lib_ie_address:
  \t.cfi_startproc (esc)
  \tmovq\t%fs:0, %rax (esc)
  \taddq\tlib_ie@GOTTPOFF(%rip), %rax (esc)
  \tretq (esc)
  .Lfunc_end3:

Only the rare path needs the call, and only it gets a frame.

  $ sed -n '/^lib_cold:/,/^\.Lfunc_end/p' lib.s
  lib_cold:
  \t.cfi_startproc (esc)
  \ttestb\t$1, %dil (esc)
  \tjne\t.LBB5_2 (esc)
  \txorl\t%eax, %eax (esc)
  \tretq (esc)
  .LBB5_2:
  \tpushq\t%rax (esc)
  \t.cfi_def_cfa_offset 16 (esc)
  \tleaq\tlib_ld@TLSLD(%rip), %rdi (esc)
  \tcallq\t__tls_get_addr@PLT (esc)
  \tmovq\tlib_ld@DTPOFF(%rax), %rax (esc)
  \tmovq\tlib_ie@GOTTPOFF(%rip), %rcx (esc)
  \taddl\t%fs:(%rcx), %eax (esc)
  \tpopq\t%rcx (esc)
  \t.cfi_def_cfa_offset 8 (esc)
  \tretq (esc)
  .Lfunc_end5:

The call comes before the epilogue and the tail call it feeds.

  $ sed -n '/^lib_tail:/,/^\.Lfunc_end/p' lib.s
  lib_tail:
  \t.cfi_startproc (esc)
  \tpushq\t%rax (esc)
  \t.cfi_def_cfa_offset 16 (esc)
  \tdata16 (esc)
  \tleaq\tlib_gd@TLSGD(%rip), %rdi (esc)
  \tdata16 (esc)
  \tdata16 (esc)
  \trex64 (esc)
  \tcallq\t__tls_get_addr@PLT (esc)
  \tmovq\t%rax, %rdi (esc)
  \tpopq\t%rax (esc)
  \t.cfi_def_cfa_offset 8 (esc)
  \tjmp\tlib_identity@PLT (esc)
  .Lfunc_end7:

  $ sed -n '/^\.section.*awT/,$p' lib.s
  .section\t.tdata,"awT",@progbits (esc)
  .p2align\t2 (esc)
  .globl\tlib_gd (esc)
  .type\tlib_gd,@object (esc)
  lib_gd:
  \t.long\t5 (esc)
  .size\tlib_gd, 4 (esc)
  .section\t.tdata,"awT",@progbits (esc)
  .p2align\t3 (esc)
  .type\tlib_ld,@object (esc)
  lib_ld:
  \t.quad\t100 (esc)
  .size\tlib_ld, 8 (esc)
  .section\t.tbss,"awT",@nobits (esc)
  .p2align\t4 (esc)
  .type\tlib_ld_zero,@object (esc)
  lib_ld_zero:
  \t.zero\t16 (esc)
  .size\tlib_ld_zero, 16 (esc)
  .section\t.tdata,"awT",@progbits (esc)
  .p2align\t2 (esc)
  .globl\tlib_ie (esc)
  .type\tlib_ie,@object (esc)
  lib_ie:
  \t.long\t7 (esc)
  .size\tlib_ie, 4 (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)

Darwin calls through each variable's descriptor, whatever the model; the
call keeps RCX, which holds %d across it. The images are <symbol>$tlv$init,
the symbols the descriptors.

  $ cg_test.py -o - ${TESTDIR}/thread_local_darwin.ll
  .text
  .globl\t_bump (esc)
  .p2align\t4, 0x90 (esc)
  _bump:
  \t.cfi_startproc (esc)
  \tpushq\t%rax (esc)
  \t.cfi_def_cfa_offset 16 (esc)
  \tmovq\t%rdi, %rcx (esc)
  \tmovq\t_counter@TLVP(%rip), %rdi (esc)
  \tcallq\t*(%rdi) (esc)
  \taddl\t(%rax), %ecx (esc)
  \tmovl\t%ecx, (%rax) (esc)
  \tmovq\t%rcx, %rax (esc)
  \tpopq\t%rcx (esc)
  \t.cfi_def_cfa_offset 8 (esc)
  \tretq (esc)
  Lfunc_end0:
  \t.cfi_endproc (esc)
  .text
  .globl\t_element (esc)
  .p2align\t4, 0x90 (esc)
  _element:
  \t.cfi_startproc (esc)
  \tpushq\t%rax (esc)
  \t.cfi_def_cfa_offset 16 (esc)
  \tmovq\t%rdi, %rcx (esc)
  \tmovq\t_zero@TLVP(%rip), %rdi (esc)
  \tcallq\t*(%rdi) (esc)
  \taddq\t(%rax,%rcx,8), %rsi (esc)
  \tmovq\t%rsi, %rax (esc)
  \tpopq\t%rcx (esc)
  \t.cfi_def_cfa_offset 8 (esc)
  \tretq (esc)
  Lfunc_end1:
  \t.cfi_endproc (esc)
  .text
  .globl\t_address (esc)
  .p2align\t4, 0x90 (esc)
  _address:
  \t.cfi_startproc (esc)
  \tpushq\t%rax (esc)
  \t.cfi_def_cfa_offset 16 (esc)
  \tmovq\t_counter@TLVP(%rip), %rdi (esc)
  \tcallq\t*(%rdi) (esc)
  \tpopq\t%rcx (esc)
  \t.cfi_def_cfa_offset 8 (esc)
  \tretq (esc)
  Lfunc_end2:
  \t.cfi_endproc (esc)
  .section\t__DATA,__thread_data,thread_local_regular (esc)
  .p2align\t2 (esc)
  _counter$tlv$init:
  \t.long\t1 (esc)
  .section\t__DATA,__thread_vars,thread_local_variables (esc)
  .p2align\t3 (esc)
  .globl\t_counter (esc)
  _counter:
  \t.quad\t__tlv_bootstrap (esc)
  \t.quad\t0 (esc)
  \t.quad\t_counter$tlv$init (esc)
  .tbss\t_zero$tlv$init, 32, 4 (esc)
  .section\t__DATA,__thread_vars,thread_local_variables (esc)
  .p2align\t3 (esc)
  _zero:
  \t.quad\t__tlv_bootstrap (esc)
  \t.quad\t0 (esc)
  \t.quad\t_zero$tlv$init (esc)
  .subsections_via_symbols

TLS descriptors, Fuchsia's default and --enable-tlsdesc elsewhere, as llc's
-enable-tlsdesc: `leaq x@tlsdesc(%rip), %rax` and `callq *x@tlscall(%rax)`,
which the linker may rewrite together, return the variable's offset from
the thread pointer; local dynamic asks the descriptor of _TLS_MODULE_BASE_
for the block's. The call keeps every register but RAX and the flags.

  $ cg_test.py -o desc.s ${TESTDIR}/thread_local_descriptor.ll
  $ sed -n '/^gd_load:/,/^\.Lfunc_end/p' desc.s
  gd_load:
  \t.cfi_startproc (esc)
  \tpushq\t%rax (esc)
  \t.cfi_def_cfa_offset 16 (esc)
  \tleaq\tgd@tlsdesc(%rip), %rax (esc)
  \tcallq\t*gd@tlscall(%rax) (esc)
  \tmovl\t%fs:(%rax), %eax (esc)
  \tpopq\t%rcx (esc)
  \t.cfi_def_cfa_offset 8 (esc)
  \tretq (esc)
  .Lfunc_end0:
  $ sed -n '/^gd_address:/,/^\.Lfunc_end/p' desc.s
  gd_address:
  \t.cfi_startproc (esc)
  \tpushq\t%rax (esc)
  \t.cfi_def_cfa_offset 16 (esc)
  \tleaq\tgd@tlsdesc(%rip), %rax (esc)
  \tcallq\t*gd@tlscall(%rax) (esc)
  \taddq\t%fs:0, %rax (esc)
  \tpopq\t%rcx (esc)
  \t.cfi_def_cfa_offset 8 (esc)
  \tretq (esc)
  .Lfunc_end1:
  $ sed -n '/^ld_sum:/,/^\.Lfunc_end/p' desc.s
  ld_sum:
  \t.cfi_startproc (esc)
  \tpushq\t%rax (esc)
  \t.cfi_def_cfa_offset 16 (esc)
  \tandq\t$3, %rdi (esc)
  \tleaq\t_TLS_MODULE_BASE_@tlsdesc(%rip), %rax (esc)
  \tcallq\t*_TLS_MODULE_BASE_@tlscall(%rax) (esc)
  \tmovslq\t%fs:ld_array@DTPOFF(%rax,%rdi,4), %rdi (esc)
  \taddq\t%fs:ld@DTPOFF(%rax), %rdi (esc)
  \tmovq\t%rdi, %rax (esc)
  \tpopq\t%rcx (esc)
  \t.cfi_def_cfa_offset 8 (esc)
  \tretq (esc)
  .Lfunc_end2:
  $ sed -n '/^ld_address:/,/^\.Lfunc_end/p' desc.s
  ld_address:
  \t.cfi_startproc (esc)
  \tpushq\t%rax (esc)
  \t.cfi_def_cfa_offset 16 (esc)
  \tleaq\t_TLS_MODULE_BASE_@tlsdesc(%rip), %rax (esc)
  \tcallq\t*_TLS_MODULE_BASE_@tlscall(%rax) (esc)
  \tmovq\t%fs:0, %rcx (esc)
  \tleaq\tld_array@DTPOFF(%rcx,%rax), %rax (esc)
  \tpopq\t%rcx (esc)
  \t.cfi_def_cfa_offset 8 (esc)
  \tretq (esc)
  .Lfunc_end4:

With descriptors, lib_bump keeps %d (RDI) and its sums in registers across
the calls, where __tls_get_addr made it spill.

  $ cg_test.py --enable-tlsdesc --function=lib_bump -o - ${TESTDIR}/thread_local_lib.ll | sed -n '/^lib_bump:/,/^\.Lfunc_end/p'
  lib_bump:
  \t.cfi_startproc (esc)
  \tpushq\t%rax (esc)
  \t.cfi_def_cfa_offset 16 (esc)
  \tleaq\tlib_gd@tlsdesc(%rip), %rax (esc)
  \tcallq\t*lib_gd@tlscall(%rax) (esc)
  \tmovq\t%rdi, %rcx (esc)
  \taddl\t%fs:(%rax), %ecx (esc)
  \tmovl\t%ecx, %fs:(%rax) (esc)
  \tmovslq\t%ecx, %rcx (esc)
  \tmovslq\t%edi, %rdx (esc)
  \tleaq\t_TLS_MODULE_BASE_@tlsdesc(%rip), %rax (esc)
  \tcallq\t*_TLS_MODULE_BASE_@tlscall(%rax) (esc)
  \tmovq\t%rdx, %rsi (esc)
  \taddq\t%fs:lib_ld@DTPOFF(%rax), %rsi (esc)
  \taddq\t%rsi, %rcx (esc)
  \tmovq\t%rsi, %fs:lib_ld@DTPOFF(%rax) (esc)
  \tandq\t$3, %rdx (esc)
  \tmovq\t%rdi, %rsi (esc)
  \taddl\t%fs:lib_ld_zero@DTPOFF(%rax,%rdx,4), %esi (esc)
  \tmovl\t%esi, %fs:lib_ld_zero@DTPOFF(%rax,%rdx,4) (esc)
  \tmovslq\t%esi, %rsi (esc)
  \taddq\t%rsi, %rcx (esc)
  \tmovq\tlib_ie@GOTTPOFF(%rip), %rax (esc)
  \taddl\t%fs:(%rax), %edi (esc)
  \tmovl\t%edi, %fs:(%rax) (esc)
  \tmovslq\t%edi, %rdi (esc)
  \tleaq\t(%rcx,%rdi), %rax (esc)
  \tpopq\t%rcx (esc)
  \t.cfi_def_cfa_offset 8 (esc)
  \tretq (esc)
  .Lfunc_end0:

With "RtLibUseGOT" (-fno-plt), __tls_get_addr is called through its GOT
entry. That call is two bytes longer than the one through the PLT, so the
general dynamic sequence drops a data16 to stay at 16 bytes.

  $ cg_test.py -o - ${TESTDIR}/thread_local_got.ll | sed -n '/^sum:/,/^\.Lfunc_end/p'
  sum:
  \t.cfi_startproc (esc)
  \tpushq\t%rbx (esc)
  \t.cfi_def_cfa_offset 16 (esc)
  \t.cfi_offset %rbx, -16 (esc)
  \tdata16 (esc)
  \tleaq\tgd@TLSGD(%rip), %rdi (esc)
  \tdata16 (esc)
  \trex64 (esc)
  \tcallq\t*__tls_get_addr@GOTPCREL(%rip) (esc)
  \tmovl\t(%rax), %ebx (esc)
  \tleaq\tld@TLSLD(%rip), %rdi (esc)
  \tcallq\t*__tls_get_addr@GOTPCREL(%rip) (esc)
  \taddl\tld@DTPOFF(%rax), %ebx (esc)
  \tmovq\t%rbx, %rax (esc)
  \tpopq\t%rbx (esc)
  \t.cfi_def_cfa_offset 8 (esc)
  \t.cfi_restore %rbx (esc)
  \tretq (esc)
  .Lfunc_end0:

The %fs segment and the TLS relocations survive a MIR roundtrip.

  $ for pass in x86.isel.x86_select_instructions x86.passes.x86_place_operations x86.regalloc.x86_allocate_registers; do
  >   cg_test.py --stop-after=$pass -o stopped.mi ${TESTDIR}/thread_local.ll || exit
  >   cg_test.py -o /dev/null stopped.mi || exit
  >   cg_test.py --stop-after=$pass -o stopped.mi ${TESTDIR}/thread_local_lib.ll || exit
  >   cg_test.py -o /dev/null stopped.mi || exit
  >   echo "$pass: verified"
  > done
  x86.isel.x86_select_instructions: verified
  x86.passes.x86_place_operations: verified
  x86.regalloc.x86_allocate_registers: verified
