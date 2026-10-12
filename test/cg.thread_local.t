  $ PATH=${TESTDIR}/..:$PATH

In an executable, the program's own thread-local variables are at a constant
offset from the thread pointer (local exec), which an access adds as the %fs
segment; the offsets of the others come from the GOT (initial exec). The
variables go to .tdata, or .tbss when all zeros.

  $ cg_test.py -o - ${TESTDIR}/thread_local.ll
  .text
  .globl\tload_le (esc)
  .p2align\t4, 0x90 (esc)
  .type\tload_le,@function (esc)
  load_le:
  \tmovl\t%fs:le@TPOFF, %eax (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\tload_le, .Lfunc_end0-load_le (esc)
  .text
  .globl\tstore_le_element (esc)
  .p2align\t4, 0x90 (esc)
  .type\tstore_le_element,@function (esc)
  store_le_element:
  \tmovq\t%rsi, %fs:le_array@TPOFF(,%rdi,8) (esc)
  \tretq (esc)
  .Lfunc_end1:
  .size\tstore_le_element, .Lfunc_end1-store_le_element (esc)
  .text
  .globl\tload_le_constant_element (esc)
  .p2align\t4, 0x90 (esc)
  .type\tload_le_constant_element,@function (esc)
  load_le_constant_element:
  \tmovq\t%fs:le_array@TPOFF+24, %rax (esc)
  \tretq (esc)
  .Lfunc_end2:
  .size\tload_le_constant_element, .Lfunc_end2-load_le_constant_element (esc)
  .text
  .globl\taddress_le (esc)
  .p2align\t4, 0x90 (esc)
  .type\taddress_le,@function (esc)
  address_le:
  \tmovq\t%fs:0, %rax (esc)
  \tleaq\tle_requested_ld@TPOFF(%rax), %rax (esc)
  \tretq (esc)
  .Lfunc_end3:
  .size\taddress_le, .Lfunc_end3-address_le (esc)
  .text
  .globl\tload_ie (esc)
  .p2align\t4, 0x90 (esc)
  .type\tload_ie,@function (esc)
  load_ie:
  \tmovq\tie@GOTTPOFF(%rip), %rax (esc)
  \tmovl\t%fs:(%rax), %eax (esc)
  \tretq (esc)
  .Lfunc_end4:
  .size\tload_ie, .Lfunc_end4-load_ie (esc)
  .text
  .globl\taddress_ie (esc)
  .p2align\t4, 0x90 (esc)
  .type\taddress_ie,@function (esc)
  address_ie:
  \tmovq\t%fs:0, %rax (esc)
  \taddq\tie_definition@GOTTPOFF(%rip), %rax (esc)
  \tretq (esc)
  .Lfunc_end5:
  .size\taddress_ie, .Lfunc_end5-address_ie (esc)
  .text
  .globl\taddress_extern_weak (esc)
  .p2align\t4, 0x90 (esc)
  .type\taddress_extern_weak,@function (esc)
  address_extern_weak:
  \tmovq\t%fs:0, %rax (esc)
  \taddq\tew@GOTTPOFF(%rip), %rax (esc)
  \tretq (esc)
  .Lfunc_end6:
  .size\taddress_extern_weak, .Lfunc_end6-address_extern_weak (esc)
  .text
  .globl\tsum_ie (esc)
  .p2align\t4, 0x90 (esc)
  .type\tsum_ie,@function (esc)
  sum_ie:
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
  .size\tsum_ie, .Lfunc_end7-sum_ie (esc)
  .text
  .globl\tload_others (esc)
  .p2align\t4, 0x90 (esc)
  .type\tload_others,@function (esc)
  load_others:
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
  .size\tload_others, .Lfunc_end8-load_others (esc)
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

Code for a shared library has a "PIC Level" and no "PIE Level": an exported
variable needs __tls_get_addr with general dynamic, the 16-byte sequence the
linker can relax; the library's own share one call for the module's block
(local dynamic), hoisted out of a loop or left on the rare path that needs
it. run.thread_local.t runs this library.

  $ cg_test.py -o - ${TESTDIR}/thread_local_lib.ll
  .text
  .globl\tlib_bump (esc)
  .p2align\t4, 0x90 (esc)
  .type\tlib_bump,@function (esc)
  lib_bump:
  \tpushq\t%rbx (esc)
  \tsubq\t$16, %rsp (esc)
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
  \tpopq\t%rbx (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\tlib_bump, .Lfunc_end0-lib_bump (esc)
  .text
  .globl\tlib_ld_zero_sum (esc)
  .p2align\t4, 0x90 (esc)
  .type\tlib_ld_zero_sum,@function (esc)
  lib_ld_zero_sum:
  \tsubq\t$8, %rsp (esc)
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
  \taddq\t$8, %rsp (esc)
  \tretq (esc)
  .Lfunc_end1:
  .size\tlib_ld_zero_sum, .Lfunc_end1-lib_ld_zero_sum (esc)
  .text
  .globl\tlib_gd_address (esc)
  .p2align\t4, 0x90 (esc)
  .type\tlib_gd_address,@function (esc)
  lib_gd_address:
  \tsubq\t$8, %rsp (esc)
  \tdata16 (esc)
  \tleaq\tlib_gd@TLSGD(%rip), %rdi (esc)
  \tdata16 (esc)
  \tdata16 (esc)
  \trex64 (esc)
  \tcallq\t__tls_get_addr@PLT (esc)
  \taddq\t$8, %rsp (esc)
  \tretq (esc)
  .Lfunc_end2:
  .size\tlib_gd_address, .Lfunc_end2-lib_gd_address (esc)
  .text
  .globl\tlib_ie_address (esc)
  .p2align\t4, 0x90 (esc)
  .type\tlib_ie_address,@function (esc)
  lib_ie_address:
  \tmovq\t%fs:0, %rax (esc)
  \taddq\tlib_ie@GOTTPOFF(%rip), %rax (esc)
  \tretq (esc)
  .Lfunc_end3:
  .size\tlib_ie_address, .Lfunc_end3-lib_ie_address (esc)
  .text
  .globl\tlib_ld_value (esc)
  .p2align\t4, 0x90 (esc)
  .type\tlib_ld_value,@function (esc)
  lib_ld_value:
  \tsubq\t$8, %rsp (esc)
  \tleaq\tlib_ld@TLSLD(%rip), %rdi (esc)
  \tcallq\t__tls_get_addr@PLT (esc)
  \tmovq\tlib_ld@DTPOFF(%rax), %rax (esc)
  \taddq\t$8, %rsp (esc)
  \tretq (esc)
  .Lfunc_end4:
  .size\tlib_ld_value, .Lfunc_end4-lib_ld_value (esc)
  .text
  .globl\tlib_cold (esc)
  .p2align\t4, 0x90 (esc)
  .type\tlib_cold,@function (esc)
  lib_cold:
  \ttestb\t$1, %dil (esc)
  \tjne\t.LBB5_2 (esc)
  \txorl\t%eax, %eax (esc)
  \tretq (esc)
  .LBB5_2:
  \tsubq\t$8, %rsp (esc)
  \tleaq\tlib_ld@TLSLD(%rip), %rdi (esc)
  \tcallq\t__tls_get_addr@PLT (esc)
  \tmovq\tlib_ld@DTPOFF(%rax), %rax (esc)
  \tmovq\tlib_ie@GOTTPOFF(%rip), %rcx (esc)
  \taddl\t%fs:(%rcx), %eax (esc)
  \taddq\t$8, %rsp (esc)
  \tretq (esc)
  .Lfunc_end5:
  .size\tlib_cold, .Lfunc_end5-lib_cold (esc)
  .text
  .globl\tlib_identity (esc)
  .p2align\t4, 0x90 (esc)
  .type\tlib_identity,@function (esc)
  lib_identity:
  \tmovq\t%rdi, %rax (esc)
  \tretq (esc)
  .Lfunc_end6:
  .size\tlib_identity, .Lfunc_end6-lib_identity (esc)
  .text
  .globl\tlib_tail (esc)
  .p2align\t4, 0x90 (esc)
  .type\tlib_tail,@function (esc)
  lib_tail:
  \tsubq\t$8, %rsp (esc)
  \tdata16 (esc)
  \tleaq\tlib_gd@TLSGD(%rip), %rdi (esc)
  \tdata16 (esc)
  \tdata16 (esc)
  \trex64 (esc)
  \tcallq\t__tls_get_addr@PLT (esc)
  \tmovq\t%rax, %rdi (esc)
  \taddq\t$8, %rsp (esc)
  \tjmp\tlib_identity@PLT (esc)
  .Lfunc_end7:
  .size\tlib_tail, .Lfunc_end7-lib_tail (esc)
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

Darwin calls through each variable's descriptor, which keeps RCX across.

  $ cg_test.py -o - ${TESTDIR}/thread_local_darwin.ll
  .text
  .globl\t_bump (esc)
  .p2align\t4, 0x90 (esc)
  _bump:
  \tsubq\t$8, %rsp (esc)
  \tmovq\t%rdi, %rcx (esc)
  \tmovq\t_counter@TLVP(%rip), %rdi (esc)
  \tcallq\t*(%rdi) (esc)
  \taddl\t(%rax), %ecx (esc)
  \tmovl\t%ecx, (%rax) (esc)
  \tmovq\t%rcx, %rax (esc)
  \taddq\t$8, %rsp (esc)
  \tretq (esc)
  Lfunc_end0:
  .text
  .globl\t_element (esc)
  .p2align\t4, 0x90 (esc)
  _element:
  \tsubq\t$8, %rsp (esc)
  \tmovq\t%rdi, %rcx (esc)
  \tmovq\t_zero@TLVP(%rip), %rdi (esc)
  \tcallq\t*(%rdi) (esc)
  \taddq\t(%rax,%rcx,8), %rsi (esc)
  \tmovq\t%rsi, %rax (esc)
  \taddq\t$8, %rsp (esc)
  \tretq (esc)
  Lfunc_end1:
  .text
  .globl\t_address (esc)
  .p2align\t4, 0x90 (esc)
  _address:
  \tsubq\t$8, %rsp (esc)
  \tmovq\t_counter@TLVP(%rip), %rdi (esc)
  \tcallq\t*(%rdi) (esc)
  \taddq\t$8, %rsp (esc)
  \tretq (esc)
  Lfunc_end2:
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

The %fs segment and the TLS relocations survive a MIR roundtrip.

  $ for pass in x86.isel.x86_select_instructions x86.passes.x86_place_operations x86.regalloc.x86_allocate_registers; do
  >   cg_test.py --stop-after=$pass -o stopped.mir ${TESTDIR}/thread_local.ll || exit
  >   mir_test.py -o /dev/null stopped.mir || exit
  >   cg_test.py --stop-after=$pass -o stopped.mir ${TESTDIR}/thread_local_lib.ll || exit
  >   mir_test.py -o /dev/null stopped.mir || exit
  >   echo "$pass: verified"
  > done
  x86.isel.x86_select_instructions: verified
  x86.passes.x86_place_operations: verified
  x86.regalloc.x86_allocate_registers: verified
  $ cg_test.py --stop-after=x86.isel.x86_select_instructions --function=store_le_element --function=address_ie -o - ${TESTDIR}/thread_local.ll
  mi_function store_le_element {
    entry(v:state, v.0:%RDI, v.1:%RSI, v.2:%RSP, v.3:%RBX, v.4:%RBP, v.5:%R12, v.6:%R13, v.7:%R14, v.8:%R15) {
      v.9:state = AnyState
      v.10:state = MOV64mr %fs:le_array@TPOFF(,#2,8) | v:state, v.1:GR64, v.0:GR64
      RET64
      > exit: v.10, v.2, v.3, v.4, v.5, v.6, v.7, v.8
    }
    exit(v.11:state, v.12:%RSP, v.13:%RBX, v.14:%RBP, v.15:%R12, v.16:%R13, v.17:%R14, v.18:%R15) {
    }
  }
  mi_function address_ie {
    entry(v:state, v.0:%RSP, v.1:%RBX, v.2:%RBP, v.3:%R12, v.4:%R13, v.5:%R14, v.6:%R15) {
      v.7:state = AnyState
      v.8:state, v.9:GR64, v.10:%EFLAGS = ADD64rm ie_definition@GOTTPOFF | v.11:state, v.12:GR64
      v.11:state = ARBITRARY state
      v.13:state, v.12:GR64 = MOV64rm %fs:0 | v.11:state
      RET64
      > exit: v, v.9, v.0, v.1, v.2, v.3, v.4, v.5, v.6
    }
    exit(v.14:state, v.15:%RAX, v.16:%RSP, v.17:%RBX, v.18:%RBP, v.19:%R12, v.20:%R13, v.21:%R14, v.22:%R15) {
    }
  }
