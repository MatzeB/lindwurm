  $ PATH=${TESTDIR}/..:$PATH

  $ for i in $(ls ${TESTDIR}/*.ll | sort); do
  >     name="$(basename "$i" .ll)"
  >     parser_test.py $i > ${name}_parse1.ll
  >     parser_test.py ${name}_parse1.ll > ${name}_parse2.ll
  >     diff --report-identical-files -u ${name}_parse1.ll ${name}_parse2.ll
  > done
  Files abs_parse1.ll and abs_parse2.ll are identical
  Files ack_parse1.ll and ack_parse2.ll are identical
  Files address_modes_parse1.ll and address_modes_parse2.ll are identical
  Files address_spaces_parse1.ll and address_spaces_parse2.ll are identical
  Files alloca_parse1.ll and alloca_parse2.ll are identical
  Files binarytrees_parse1.ll and binarytrees_parse2.ll are identical
  Files call_parse1.ll and call_parse2.ll are identical
  Files calls_parse1.ll and calls_parse2.ll are identical
  Files cmp_parse1.ll and cmp_parse2.ll are identical
  Files cse_parse1.ll and cse_parse2.ll are identical
  Files debug_records_parse1.ll and debug_records_parse2.ll are identical
  Files emit_cost_parse1.ll and emit_cost_parse2.ll are identical
  Files euclid_parse1.ll and euclid_parse2.ll are identical
  Files exceptions_parse1.ll and exceptions_parse2.ll are identical
  Files fannkuch_parse1.ll and fannkuch_parse2.ll are identical
  Files fib_parse1.ll and fib_parse2.ll are identical
  Files function_headers_parse1.ll and function_headers_parse2.ll are identical
  Files gep_parse1.ll and gep_parse2.ll are identical
  Files globals_parse1.ll and globals_parse2.ll are identical
  Files heapsort_parse1.ll and heapsort_parse2.ll are identical
  Files i_parse1.ll and i_parse2.ll are identical
  Files induction_parse1.ll and induction_parse2.ll are identical
  Files instruction_flags_parse1.ll and instruction_flags_parse2.ll are identical
  Files instruction_types_parse1.ll and instruction_types_parse2.ll are identical
  Files isel_parse1.ll and isel_parse2.ll are identical
  Files isel_address_parse1.ll and isel_address_parse2.ll are identical
  Files isel_alloca_parse1.ll and isel_alloca_parse2.ll are identical
  Files isel_bitwise_parse1.ll and isel_bitwise_parse2.ll are identical
  Files isel_call_parse1.ll and isel_call_parse2.ll are identical
  Files isel_compare_parse1.ll and isel_compare_parse2.ll are identical
  Files isel_funnel_shift_parse1.ll and isel_funnel_shift_parse2.ll are identical
  Files isel_gep_parse1.ll and isel_gep_parse2.ll are identical
  Files isel_globals_parse1.ll and isel_globals_parse2.ll are identical
  Files isel_indirect_call_parse1.ll and isel_indirect_call_parse2.ll are identical
  Files isel_lea_parse1.ll and isel_lea_parse2.ll are identical
  Files isel_load_parse1.ll and isel_load_parse2.ll are identical
  Files isel_load_narrow_parse1.ll and isel_load_narrow_parse2.ll are identical
  Files isel_memory_intrinsics_parse1.ll and isel_memory_intrinsics_parse2.ll are identical
  Files isel_mul_parse1.ll and isel_mul_parse2.ll are identical
  Files isel_narrow_ops_parse1.ll and isel_narrow_ops_parse2.ll are identical
  Files isel_poison_parse1.ll and isel_poison_parse2.ll are identical
  Files isel_sext_parse1.ll and isel_sext_parse2.ll are identical
  Files isel_shift_parse1.ll and isel_shift_parse2.ll are identical
  Files isel_srem_state_parse1.ll and isel_srem_state_parse2.ll are identical
  Files isel_store_parse1.ll and isel_store_parse2.ll are identical
  Files isel_trunc_parse1.ll and isel_trunc_parse2.ll are identical
  Files isel_zext_parse1.ll and isel_zext_parse2.ll are identical
  Files jump_parse1.ll and jump_parse2.ll are identical
  Files lea_parse1.ll and lea_parse2.ll are identical
  Files llvm.abs_parse1.ll and llvm.abs_parse2.ll are identical
  Files memory_ops_parse1.ll and memory_ops_parse2.ll are identical
  Files minimal_parse1.ll and minimal_parse2.ll are identical
  Files minimal2_parse1.ll and minimal2_parse2.ll are identical
  Files miprint_parse1.ll and miprint_parse2.ll are identical
  Files misc_instructions_parse1.ll and misc_instructions_parse2.ll are identical
  Files narrow_arith_parse1.ll and narrow_arith_parse2.ll are identical
  Files nsieve_parse1.ll and nsieve_parse2.ll are identical
  Files numbering_parse1.ll and numbering_parse2.ll are identical
  Files placement_parse1.ll and placement_parse2.ll are identical
  Files q2_parse1.ll and q2_parse2.ll are identical
  Files queens_parse1.ll and queens_parse2.ll are identical
  Files rematerialize_parse1.ll and rematerialize_parse2.ll are identical
  Files simple_parse1.ll and simple_parse2.ll are identical
  Files simple_sub_parse1.ll and simple_sub_parse2.ll are identical
  Files spill_parse1.ll and spill_parse2.ll are identical
  Files spill_branch_parse1.ll and spill_branch_parse2.ll are identical
  Files tailcall_parse1.ll and tailcall_parse2.ll are identical
  Files tak_parse1.ll and tak_parse2.ll are identical
  Files unreachable_parse1.ll and unreachable_parse2.ll are identical
  Files vector_ops_parse1.ll and vector_ops_parse2.ll are identical
