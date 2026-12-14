Keep: driver stop/output/verbose behavior at multiple pipeline boundaries.

Each endpoint writes verified MIR to the requested output, without emitting
assembly or globals. The MIR reader verifies it again after a roundtrip.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ for pass in x86.isel.x86_select_instructions x86.combine.x86_combine x86.passes.x86_split_critical_edges x86.passes.x86_place_operations x86.passes.x86_schedule x86.regalloc.x86_allocate_registers x86.frame.x86_layout_frame; do
  >   cg_test.py --stop-after=$pass -o stopped.mi ${TESTDIR}/../../inputs/isel_globals.ll || exit
  >   cg_test.py -o /dev/null stopped.mi || exit
  >   echo "$pass: verified"
  > done
  x86.isel.x86_select_instructions: verified
  x86.combine.x86_combine: verified
  x86.passes.x86_split_critical_edges: verified
  x86.passes.x86_place_operations: verified
  x86.passes.x86_schedule: verified
  x86.regalloc.x86_allocate_registers: verified
  x86.frame.x86_layout_frame: verified

Without -o, the selected MIR goes to stdout. No later pass dumps appear even
with verbose mode enabled.

  $ cg_test.py --stop-after=x86.isel.x86_select_instructions -v ${TESTDIR}/../address/lea.ll > stopped.mi 2> passes.txt
  $ grep '^func @' stopped.mi
  func @add_rr {
  func @add_imm {
  func @sub_imm {
  func @add_self {
  func @add_keeps_input {
  func @sub_flags_shared {
  $ grep '^// [0-9]* After' passes.txt
  // 0 After isel.debug_records.detach_debug_records
  // 1 After x86.stack_protector.x86_protect_stack
  // 2 After x86.strength_reduction.x86_strength_reduce
  // 3 After isel.llvm2mir.llvm2mir
  // 4 After x86.isel.call_rewrites.x86_rewrite_libcalls
  // 5 After isel.tail_returns.duplicate_returns_for_tail_calls
  // 6 After isel.aggregates.split_aggregates
  // 7 After x86.isel.call_rewrites.x86_rewrite_memory_calls
  // 8 After x86.isel.vector_legalize.legalize_x86_vectors
  // 9 After isel.unread_loads.remove_unread_loads
  // 10 After isel.cse.cse_constants
  // 11 After x86.isel.lower_switch.lower_x86_switches
  // 12 After x86.isel.lower_generic.lower_x86_mir
  // 13 After isel.wide_integers.lower_wide_integers
  // 14 After x86.isel.lower_selects.lower_x86_selects
  // 15 After x86.isel.branch_conditions.split_x86_conditions
  // 16 After x86.isel.abi_phases.plan_x86_abi
  // 17 After isel.legalize.legalize_scalar_types
  // 18 After x86.isel.abi_phases.materialize_x86_abi
  // 19 After isel.legalize.legalize_scalar_operations
  // 20 After isel.guarded_loads.sink_guarded_loads
  // 21 After isel.generic_simplify.simplify_legalized_mir
  // 22 After x86.isel.x86_select_instructions
  // 23 After isel.debug_records.detach_debug_records
  // 24 After x86.stack_protector.x86_protect_stack
  // 25 After x86.strength_reduction.x86_strength_reduce
  // 26 After isel.llvm2mir.llvm2mir
  // 27 After x86.isel.call_rewrites.x86_rewrite_libcalls
  // 28 After isel.tail_returns.duplicate_returns_for_tail_calls
  // 29 After isel.aggregates.split_aggregates
  // 30 After x86.isel.call_rewrites.x86_rewrite_memory_calls
  // 31 After x86.isel.vector_legalize.legalize_x86_vectors
  // 32 After isel.unread_loads.remove_unread_loads
  // 33 After isel.cse.cse_constants
  // 34 After x86.isel.lower_switch.lower_x86_switches
  // 35 After x86.isel.lower_generic.lower_x86_mir
  // 36 After isel.wide_integers.lower_wide_integers
  // 37 After x86.isel.lower_selects.lower_x86_selects
  // 38 After x86.isel.branch_conditions.split_x86_conditions
  // 39 After x86.isel.abi_phases.plan_x86_abi
  // 40 After isel.legalize.legalize_scalar_types
  // 41 After x86.isel.abi_phases.materialize_x86_abi
  // 42 After isel.legalize.legalize_scalar_operations
  // 43 After isel.guarded_loads.sink_guarded_loads
  // 44 After isel.generic_simplify.simplify_legalized_mir
  // 45 After x86.isel.x86_select_instructions
  // 46 After isel.debug_records.detach_debug_records
  // 47 After x86.stack_protector.x86_protect_stack
  // 48 After x86.strength_reduction.x86_strength_reduce
  // 49 After isel.llvm2mir.llvm2mir
  // 50 After x86.isel.call_rewrites.x86_rewrite_libcalls
  // 51 After isel.tail_returns.duplicate_returns_for_tail_calls
  // 52 After isel.aggregates.split_aggregates
  // 53 After x86.isel.call_rewrites.x86_rewrite_memory_calls
  // 54 After x86.isel.vector_legalize.legalize_x86_vectors
  // 55 After isel.unread_loads.remove_unread_loads
  // 56 After isel.cse.cse_constants
  // 57 After x86.isel.lower_switch.lower_x86_switches
  // 58 After x86.isel.lower_generic.lower_x86_mir
  // 59 After isel.wide_integers.lower_wide_integers
  // 60 After x86.isel.lower_selects.lower_x86_selects
  // 61 After x86.isel.branch_conditions.split_x86_conditions
  // 62 After x86.isel.abi_phases.plan_x86_abi
  // 63 After isel.legalize.legalize_scalar_types
  // 64 After x86.isel.abi_phases.materialize_x86_abi
  // 65 After isel.legalize.legalize_scalar_operations
  // 66 After isel.guarded_loads.sink_guarded_loads
  // 67 After isel.generic_simplify.simplify_legalized_mir
  // 68 After x86.isel.x86_select_instructions
  // 69 After isel.debug_records.detach_debug_records
  // 70 After x86.stack_protector.x86_protect_stack
  // 71 After x86.strength_reduction.x86_strength_reduce
  // 72 After isel.llvm2mir.llvm2mir
  // 73 After x86.isel.call_rewrites.x86_rewrite_libcalls
  // 74 After isel.tail_returns.duplicate_returns_for_tail_calls
  // 75 After isel.aggregates.split_aggregates
  // 76 After x86.isel.call_rewrites.x86_rewrite_memory_calls
  // 77 After x86.isel.vector_legalize.legalize_x86_vectors
  // 78 After isel.unread_loads.remove_unread_loads
  // 79 After isel.cse.cse_constants
  // 80 After x86.isel.lower_switch.lower_x86_switches
  // 81 After x86.isel.lower_generic.lower_x86_mir
  // 82 After isel.wide_integers.lower_wide_integers
  // 83 After x86.isel.lower_selects.lower_x86_selects
  // 84 After x86.isel.branch_conditions.split_x86_conditions
  // 85 After x86.isel.abi_phases.plan_x86_abi
  // 86 After isel.legalize.legalize_scalar_types
  // 87 After x86.isel.abi_phases.materialize_x86_abi
  // 88 After isel.legalize.legalize_scalar_operations
  // 89 After isel.guarded_loads.sink_guarded_loads
  // 90 After isel.generic_simplify.simplify_legalized_mir
  // 91 After x86.isel.x86_select_instructions
  // 92 After isel.debug_records.detach_debug_records
  // 93 After x86.stack_protector.x86_protect_stack
  // 94 After x86.strength_reduction.x86_strength_reduce
  // 95 After isel.llvm2mir.llvm2mir
  // 96 After x86.isel.call_rewrites.x86_rewrite_libcalls
  // 97 After isel.tail_returns.duplicate_returns_for_tail_calls
  // 98 After isel.aggregates.split_aggregates
  // 99 After x86.isel.call_rewrites.x86_rewrite_memory_calls
  // 100 After x86.isel.vector_legalize.legalize_x86_vectors
  // 101 After isel.unread_loads.remove_unread_loads
  // 102 After isel.cse.cse_constants
  // 103 After x86.isel.lower_switch.lower_x86_switches
  // 104 After x86.isel.lower_generic.lower_x86_mir
  // 105 After isel.wide_integers.lower_wide_integers
  // 106 After x86.isel.lower_selects.lower_x86_selects
  // 107 After x86.isel.branch_conditions.split_x86_conditions
  // 108 After x86.isel.abi_phases.plan_x86_abi
  // 109 After isel.legalize.legalize_scalar_types
  // 110 After x86.isel.abi_phases.materialize_x86_abi
  // 111 After isel.legalize.legalize_scalar_operations
  // 112 After isel.guarded_loads.sink_guarded_loads
  // 113 After isel.generic_simplify.simplify_legalized_mir
  // 114 After x86.isel.x86_select_instructions
  // 115 After isel.debug_records.detach_debug_records
  // 116 After x86.stack_protector.x86_protect_stack
  // 117 After x86.strength_reduction.x86_strength_reduce
  // 118 After isel.llvm2mir.llvm2mir
  // 119 After x86.isel.call_rewrites.x86_rewrite_libcalls
  // 120 After isel.tail_returns.duplicate_returns_for_tail_calls
  // 121 After isel.aggregates.split_aggregates
  // 122 After x86.isel.call_rewrites.x86_rewrite_memory_calls
  // 123 After x86.isel.vector_legalize.legalize_x86_vectors
  // 124 After isel.unread_loads.remove_unread_loads
  // 125 After isel.cse.cse_constants
  // 126 After x86.isel.lower_switch.lower_x86_switches
  // 127 After x86.isel.lower_generic.lower_x86_mir
  // 128 After isel.wide_integers.lower_wide_integers
  // 129 After x86.isel.lower_selects.lower_x86_selects
  // 130 After x86.isel.branch_conditions.split_x86_conditions
  // 131 After x86.isel.abi_phases.plan_x86_abi
  // 132 After isel.legalize.legalize_scalar_types
  // 133 After x86.isel.abi_phases.materialize_x86_abi
  // 134 After isel.legalize.legalize_scalar_operations
  // 135 After isel.guarded_loads.sink_guarded_loads
  // 136 After isel.generic_simplify.simplify_legalized_mir
  // 137 After x86.isel.x86_select_instructions
