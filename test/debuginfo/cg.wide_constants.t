Enumerators of 128-bit types are 16-byte blocks, and a negative
DW_OP_consts operand, printed by LLVM as an unsigned number, is negative.

  $ export PATH="${TESTDIR}/../..:$PATH"
  $ cg_test.py --dwarf-dump "${TESTDIR}/wide_constants.ll"
  unit DWARF 5, 8-byte addresses
  line table files: "/src/wide.cpp"
  DW_TAG_compile_unit
    DW_AT_producer "clang (lindwurm 0.1.0)"
    DW_AT_language DW_LANG_C_plus_plus_14
    DW_AT_name "wide.cpp"
    DW_AT_stmt_list <line table>
    DW_AT_comp_dir "/src"
    DW_TAG_enumeration_type
      DW_AT_type -> DW_TAG_base_type "__int128"
      DW_AT_enum_class true
      DW_AT_name "Signed"
      DW_AT_byte_size 16
      DW_AT_decl_file "/src/wide.cpp"
      DW_AT_decl_line 1
      DW_TAG_enumerator
        DW_AT_name "one"
        DW_AT_const_value <01 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00>
      DW_TAG_enumerator
        DW_AT_name "minus_one"
        DW_AT_const_value <ff ff ff ff ff ff ff ff ff ff ff ff ff ff ff ff>
      DW_TAG_enumerator
        DW_AT_name "zetta"
        DW_AT_const_value <00 00 00 00 00 00 00 00 40 00 00 00 00 00 00 00>
      DW_TAG_enumerator
        DW_AT_name "minus_zetta"
        DW_AT_const_value <00 00 00 00 00 00 00 00 c0 ff ff ff ff ff ff ff>
    DW_TAG_base_type
      DW_AT_name "__int128"
      DW_AT_encoding DW_ATE_signed
      DW_AT_byte_size 16
    DW_TAG_enumeration_type
      DW_AT_type -> DW_TAG_base_type "unsigned __int128"
      DW_AT_enum_class true
      DW_AT_name "Unsigned"
      DW_AT_byte_size 16
      DW_AT_decl_file "/src/wide.cpp"
      DW_AT_decl_line 2
      DW_TAG_enumerator
        DW_AT_name "uone"
        DW_AT_const_value <01 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00>
      DW_TAG_enumerator
        DW_AT_name "uzetta"
        DW_AT_const_value <00 00 00 00 00 00 00 00 40 00 00 00 00 00 00 00>
      DW_TAG_enumerator
        DW_AT_name "umax"
        DW_AT_const_value <ff ff ff ff ff ff ff ff ff ff ff ff ff ff ff ff>
    DW_TAG_base_type
      DW_AT_name "unsigned __int128"
      DW_AT_encoding DW_ATE_unsigned
      DW_AT_byte_size 16
    DW_TAG_enumeration_type
      DW_AT_type -> DW_TAG_base_type "unsigned long"
      DW_AT_enum_class true
      DW_AT_name "Long"
      DW_AT_byte_size 8
      DW_AT_decl_file "/src/wide.cpp"
      DW_AT_decl_line 3
      DW_TAG_enumerator
        DW_AT_name "lmax"
        DW_AT_const_value 18446744073709551615
    DW_TAG_base_type
      DW_AT_name "unsigned long"
      DW_AT_encoding DW_ATE_unsigned
      DW_AT_byte_size 8
    DW_TAG_variable
      DW_AT_name "u"
      DW_AT_type -> DW_TAG_enumeration_type "Signed"
      DW_AT_external true
      DW_AT_decl_file "/src/wide.cpp"
      DW_AT_decl_line 2
      DW_AT_location (DW_OP_addr u)
    DW_TAG_variable
      DW_AT_name "minus_seven"
      DW_AT_type -> DW_TAG_base_type "long"
      DW_AT_decl_file "/src/wide.cpp"
      DW_AT_decl_line 4
      DW_AT_const_value -7
    DW_TAG_base_type
      DW_AT_name "long"
      DW_AT_encoding DW_ATE_signed
      DW_AT_byte_size 8
    DW_TAG_variable
      DW_AT_name "min"
      DW_AT_type -> DW_TAG_base_type "long"
      DW_AT_decl_file "/src/wide.cpp"
      DW_AT_decl_line 5
      DW_AT_const_value -9223372036854775808
    DW_TAG_variable
      DW_AT_name "unsigned_operand"
      DW_AT_type -> DW_TAG_base_type "short"
      DW_AT_decl_file "/src/wide.cpp"
      DW_AT_decl_line 6
      DW_AT_const_value 18446744073709551609
    DW_TAG_base_type
      DW_AT_name "short"
      DW_AT_encoding DW_ATE_signed
      DW_AT_byte_size 2

Clang's assembler takes the same assembly and makes the same bytes of it as
GNU as.

  $ cg_test.py "${TESTDIR}/wide_constants.ll" -o wide.s
  $ llvm-mc -triple=x86_64-linux-gnu -filetype=obj wide.s -o mc.o
  $ as --nocompress-debug-sections wide.s -o gas.o
  $ for tool in mc gas; do objcopy --dump-section ".debug_info=$tool.info" "$tool.o"; done
  $ test -s mc.info && cmp mc.info gas.info
