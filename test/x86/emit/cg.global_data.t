Keep: emitted data bytes, padding, relocations, visibility and constructors.

Record the data bytes, padding, relocation addends, symbol visibility and
constructor array directly. Pointer fields must name their actual symbols;
embedded zero bytes use length-preserving directives, not string truncation.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py -o global_data.s ${TESTDIR}/global_data.ll
  $ cat global_data.s
  .text
  .globl\tanswer (esc)
  .p2align\t4, 0x90 (esc)
  .type\tanswer,@function (esc)
  answer:
  \t.cfi_startproc (esc)
  \tmovl\t$42, %eax (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\tanswer, .Lfunc_end0-answer (esc)
  \t.cfi_endproc (esc)
  .text
  .p2align\t4, 0x90 (esc)
  .type\tconstruct,@function (esc)
  construct:
  \t.cfi_startproc (esc)
  \tmovq\tconstructed@GOTPCREL(%rip), %rax (esc)
  \tmovl\t$99, (%rax) (esc)
  \tretq (esc)
  .Lfunc_end1:
  .size\tconstruct, .Lfunc_end1-construct (esc)
  \t.cfi_endproc (esc)
  .data
  .globl\ti8v (esc)
  .type\ti8v,@object (esc)
  i8v:
  \t.byte\t251 (esc)
  .size\ti8v, 1 (esc)
  .data
  .p2align\t1 (esc)
  .globl\ti16v (esc)
  .type\ti16v,@object (esc)
  i16v:
  \t.short\t65236 (esc)
  .size\ti16v, 2 (esc)
  .data
  .p2align\t3 (esc)
  .globl\ti64v (esc)
  .type\ti64v,@object (esc)
  i64v:
  \t.quad\t18446742839141661493 (esc)
  .size\ti64v, 8 (esc)
  .data
  .p2align\t4 (esc)
  .globl\ti128v (esc)
  .type\ti128v,@object (esc)
  i128v:
  \t.quad\t18446744073709551615 (esc)
  \t.quad\t9223372036854775807 (esc)
  .size\ti128v, 16 (esc)
  .data
  .p2align\t2 (esc)
  .globl\tf32v (esc)
  .type\tf32v,@object (esc)
  f32v:
  \t.long\t1069547520 (esc)
  .size\tf32v, 4 (esc)
  .data
  .p2align\t3 (esc)
  .globl\tf64v (esc)
  .type\tf64v,@object (esc)
  f64v:
  \t.quad\t13835621005235585024 (esc)
  .size\tf64v, 8 (esc)
  .data
  .p2align\t4 (esc)
  .globl\tf80v (esc)
  .type\tf80v,@object (esc)
  f80v:
  \t.quad\t13835058055282163712 (esc)
  \t.short\t16384 (esc)
  \t.zero\t6 (esc)
  .size\tf80v, 16 (esc)
  .bss
  .p2align\t3 (esc)
  .globl\tnullv (esc)
  .type\tnullv,@object (esc)
  nullv:
  \t.zero\t8 (esc)
  .size\tnullv, 8 (esc)
  .bss
  .p2align\t2 (esc)
  .globl\tundefv (esc)
  .type\tundefv,@object (esc)
  undefv:
  \t.zero\t4 (esc)
  .size\tundefv, 4 (esc)
  .bss
  .p2align\t2 (esc)
  .globl\tzerov (esc)
  .type\tzerov,@object (esc)
  zerov:
  \t.zero\t400 (esc)
  .size\tzerov, 400 (esc)
  .section\t.rodata (esc)
  .p2align\t3 (esc)
  .globl\tdoubles (esc)
  .type\tdoubles,@object (esc)
  doubles:
  \t.quad\t4607182418800017408 (esc)
  \t.quad\t4612811918334230528 (esc)
  \t.quad\t9223372036854775808 (esc)
  \t.quad\t9218868437227405312 (esc)
  .size\tdoubles, 32 (esc)
  .data
  .p2align\t2 (esc)
  .globl\tints (esc)
  .type\tints,@object (esc)
  ints:
  \t.long\t1 (esc)
  \t.long\t4294967294 (esc)
  \t.zero\t4 (esc)
  \t.long\t2147483647 (esc)
  \t.long\t7 (esc)
  .size\tints, 20 (esc)
  .data
  .p2align\t3 (esc)
  .globl\tpadded (esc)
  .type\tpadded,@object (esc)
  padded:
  \t.byte\t1 (esc)
  \t.zero\t3 (esc)
  \t.long\t2 (esc)
  \t.quad\t4613937818241073152 (esc)
  \t.short\t4 (esc)
  \t.zero\t6 (esc)
  .size\tpadded, 24 (esc)
  .section\t.data.rel.ro,"aw",@progbits (esc)
  .p2align\t3 (esc)
  .globl\tnested (esc)
  .type\tnested,@object (esc)
  nested:
  \t.short\t10 (esc)
  \t.short\t20 (esc)
  \t.short\t30 (esc)
  \t.zero\t2 (esc)
  \t.byte\t5 (esc)
  \t.zero\t3 (esc)
  \t.long\t6 (esc)
  \t.quad\t4619567317775286272 (esc)
  \t.short\t8 (esc)
  \t.zero\t6 (esc)
  \t.quad\tints+8 (esc)
  .size\tnested, 40 (esc)
  .data
  .globl\tpacked (esc)
  .type\tpacked,@object (esc)
  packed:
  \t.byte\t9 (esc)
  \t.long\t10 (esc)
  .size\tpacked, 5 (esc)
  .data
  .p2align\t4 (esc)
  .globl\tvector (esc)
  .type\tvector,@object (esc)
  vector:
  \t.long\t11 (esc)
  \t.long\t12 (esc)
  \t.long\t13 (esc)
  \t.long\t14 (esc)
  .size\tvector, 16 (esc)
  .data
  .p2align\t3 (esc)
  .globl\tto_global (esc)
  .type\tto_global,@object (esc)
  to_global:
  \t.quad\tpadded (esc)
  .size\tto_global, 8 (esc)
  .data
  .p2align\t3 (esc)
  .globl\tto_field (esc)
  .type\tto_field,@object (esc)
  to_field:
  \t.quad\tpadded+8 (esc)
  .size\tto_field, 8 (esc)
  .section\t.data.rel.ro,"aw",@progbits (esc)
  .p2align\t3 (esc)
  .globl\tto_function (esc)
  .type\tto_function,@object (esc)
  to_function:
  \t.quad\tanswer (esc)
  .size\tto_function, 8 (esc)
  .data
  .p2align\t3 (esc)
  .globl\tto_element (esc)
  .type\tto_element,@object (esc)
  to_element:
  \t.quad\tints+12 (esc)
  .size\tto_element, 8 (esc)
  .section\t.rodata (esc)
  .type\t.Lstring,@object (esc)
  .Lstring:
  \t.asciz\t"hello" (esc)
  .size\t.Lstring, 6 (esc)
  .data
  .p2align\t3 (esc)
  .globl\tto_string (esc)
  .type\tto_string,@object (esc)
  to_string:
  \t.quad\t.Lstring (esc)
  .size\tto_string, 8 (esc)
  .data
  .p2align\t2 (esc)
  .weak\tweak (esc)
  .type\tweak,@object (esc)
  weak:
  \t.long\t42 (esc)
  .size\tweak, 4 (esc)
  .data
  .p2align\t2 (esc)
  .globl\thidden (esc)
  .hidden\thidden (esc)
  .type\thidden,@object (esc)
  hidden:
  \t.long\t43 (esc)
  .size\thidden, 4 (esc)
  .comm\tcommon,8,8 (esc)
  .bss
  .p2align\t2 (esc)
  .globl\tconstructed (esc)
  .type\tconstructed,@object (esc)
  constructed:
  \t.zero\t4 (esc)
  .size\tconstructed, 4 (esc)
  .section\t.mydata,"aw",@progbits (esc)
  .p2align\t2 (esc)
  .globl\tin_section (esc)
  .type\tin_section,@object (esc)
  in_section:
  \t.long\t44 (esc)
  .size\tin_section, 4 (esc)
  .section\t.data,"awG",@progbits,grp,comdat (esc)
  .p2align\t2 (esc)
  .weak\tin_comdat (esc)
  .type\tin_comdat,@object (esc)
  in_comdat:
  \t.long\t45 (esc)
  .size\tin_comdat, 4 (esc)
  .data
  .p2align\t2 (esc)
  .globl\t"quoted name" (esc)
  .type\t"quoted name",@object (esc)
  "quoted name":
  \t.long\t46 (esc)
  .size\t"quoted name", 4 (esc)
  .data
  .p2align\t2 (esc)
  .globl\t__unnamed_1 (esc)
  .type\t__unnamed_1,@object (esc)
  __unnamed_1:
  \t.long\t47 (esc)
  .size\t__unnamed_1, 4 (esc)
  .data
  .p2align\t3 (esc)
  .globl\tto_unnamed (esc)
  .type\tto_unnamed,@object (esc)
  to_unnamed:
  \t.quad\t__unnamed_1 (esc)
  .size\tto_unnamed, 8 (esc)
  .section\t.rodata (esc)
  .p2align\t2 (esc)
  .globl\trelative (esc)
  .type\trelative,@object (esc)
  relative:
  \t.long\tints-relative (esc)
  .size\trelative, 4 (esc)
  .data
  .p2align\t2 (esc)
  .globl\tfloat_bits (esc)
  .type\tfloat_bits,@object (esc)
  float_bits:
  \t.long\t1065353216 (esc)
  .size\tfloat_bits, 4 (esc)
  .data
  .p2align\t2 (esc)
  .globl\textracted (esc)
  .type\textracted,@object (esc)
  extracted:
  \t.long\t49 (esc)
  .size\textracted, 4 (esc)
  .section\t.init_array,"aw",@init_array (esc)
  .p2align\t3 (esc)
  \t.quad\tconstruct (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
