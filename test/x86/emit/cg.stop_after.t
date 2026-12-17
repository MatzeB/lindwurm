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
  // 5 After isel.vector_constants.expand_vector_constants
  // 6 After isel.tail_returns.duplicate_returns_for_tail_calls
  // 7 After x86.isel.boundary_values.legalize_boundary_values
  // 8 After isel.aggregates.split_aggregates
  // 9 After x86.isel.call_rewrites.x86_rewrite_memory_calls
  // 10 After x86.isel.vector_legalize.legalize_x86_vectors
  // 11 After isel.unread_loads.remove_unread_loads
  // 12 After isel.cse.cse_constants
  // 13 After x86.isel.lower_switch.lower_x86_switches
  // 14 After x86.isel.lower_generic.lower_x86_mir
  // 15 After isel.wide_integers.lower_wide_integers
  // 16 After x86.isel.lower_selects.lower_x86_selects
  // 17 After x86.isel.branch_conditions.split_x86_conditions
  // 18 After x86.isel.abi_phases.plan_x86_abi
  // 19 After isel.legalize.legalize_scalar_types
  // 20 After x86.isel.abi_phases.materialize_x86_abi
  // 21 After isel.legalize.legalize_scalar_operations
  // 22 After isel.guarded_loads.sink_guarded_loads
  // 23 After isel.generic_simplify.simplify_legalized_mir
  // 24 After x86.isel.x86_select_instructions
  // 25 After isel.debug_records.detach_debug_records
  // 26 After x86.stack_protector.x86_protect_stack
  // 27 After x86.strength_reduction.x86_strength_reduce
  // 28 After isel.llvm2mir.llvm2mir
  // 29 After x86.isel.call_rewrites.x86_rewrite_libcalls
  // 30 After isel.vector_constants.expand_vector_constants
  // 31 After isel.tail_returns.duplicate_returns_for_tail_calls
  // 32 After x86.isel.boundary_values.legalize_boundary_values
  // 33 After isel.aggregates.split_aggregates
  // 34 After x86.isel.call_rewrites.x86_rewrite_memory_calls
  // 35 After x86.isel.vector_legalize.legalize_x86_vectors
  // 36 After isel.unread_loads.remove_unread_loads
  // 37 After isel.cse.cse_constants
  // 38 After x86.isel.lower_switch.lower_x86_switches
  // 39 After x86.isel.lower_generic.lower_x86_mir
  // 40 After isel.wide_integers.lower_wide_integers
  // 41 After x86.isel.lower_selects.lower_x86_selects
  // 42 After x86.isel.branch_conditions.split_x86_conditions
  // 43 After x86.isel.abi_phases.plan_x86_abi
  // 44 After isel.legalize.legalize_scalar_types
  // 45 After x86.isel.abi_phases.materialize_x86_abi
  // 46 After isel.legalize.legalize_scalar_operations
  // 47 After isel.guarded_loads.sink_guarded_loads
  // 48 After isel.generic_simplify.simplify_legalized_mir
  // 49 After x86.isel.x86_select_instructions
  // 50 After isel.debug_records.detach_debug_records
  // 51 After x86.stack_protector.x86_protect_stack
  // 52 After x86.strength_reduction.x86_strength_reduce
  // 53 After isel.llvm2mir.llvm2mir
  // 54 After x86.isel.call_rewrites.x86_rewrite_libcalls
  // 55 After isel.vector_constants.expand_vector_constants
  // 56 After isel.tail_returns.duplicate_returns_for_tail_calls
  // 57 After x86.isel.boundary_values.legalize_boundary_values
  // 58 After isel.aggregates.split_aggregates
  // 59 After x86.isel.call_rewrites.x86_rewrite_memory_calls
  // 60 After x86.isel.vector_legalize.legalize_x86_vectors
  // 61 After isel.unread_loads.remove_unread_loads
  // 62 After isel.cse.cse_constants
  // 63 After x86.isel.lower_switch.lower_x86_switches
  // 64 After x86.isel.lower_generic.lower_x86_mir
  // 65 After isel.wide_integers.lower_wide_integers
  // 66 After x86.isel.lower_selects.lower_x86_selects
  // 67 After x86.isel.branch_conditions.split_x86_conditions
  // 68 After x86.isel.abi_phases.plan_x86_abi
  // 69 After isel.legalize.legalize_scalar_types
  // 70 After x86.isel.abi_phases.materialize_x86_abi
  // 71 After isel.legalize.legalize_scalar_operations
  // 72 After isel.guarded_loads.sink_guarded_loads
  // 73 After isel.generic_simplify.simplify_legalized_mir
  // 74 After x86.isel.x86_select_instructions
  // 75 After isel.debug_records.detach_debug_records
  // 76 After x86.stack_protector.x86_protect_stack
  // 77 After x86.strength_reduction.x86_strength_reduce
  // 78 After isel.llvm2mir.llvm2mir
  // 79 After x86.isel.call_rewrites.x86_rewrite_libcalls
  // 80 After isel.vector_constants.expand_vector_constants
  // 81 After isel.tail_returns.duplicate_returns_for_tail_calls
  // 82 After x86.isel.boundary_values.legalize_boundary_values
  // 83 After isel.aggregates.split_aggregates
  // 84 After x86.isel.call_rewrites.x86_rewrite_memory_calls
  // 85 After x86.isel.vector_legalize.legalize_x86_vectors
  // 86 After isel.unread_loads.remove_unread_loads
  // 87 After isel.cse.cse_constants
  // 88 After x86.isel.lower_switch.lower_x86_switches
  // 89 After x86.isel.lower_generic.lower_x86_mir
  // 90 After isel.wide_integers.lower_wide_integers
  // 91 After x86.isel.lower_selects.lower_x86_selects
  // 92 After x86.isel.branch_conditions.split_x86_conditions
  // 93 After x86.isel.abi_phases.plan_x86_abi
  // 94 After isel.legalize.legalize_scalar_types
  // 95 After x86.isel.abi_phases.materialize_x86_abi
  // 96 After isel.legalize.legalize_scalar_operations
  // 97 After isel.guarded_loads.sink_guarded_loads
  // 98 After isel.generic_simplify.simplify_legalized_mir
  // 99 After x86.isel.x86_select_instructions
  // 100 After isel.debug_records.detach_debug_records
  // 101 After x86.stack_protector.x86_protect_stack
  // 102 After x86.strength_reduction.x86_strength_reduce
  // 103 After isel.llvm2mir.llvm2mir
  // 104 After x86.isel.call_rewrites.x86_rewrite_libcalls
  // 105 After isel.vector_constants.expand_vector_constants
  // 106 After isel.tail_returns.duplicate_returns_for_tail_calls
  // 107 After x86.isel.boundary_values.legalize_boundary_values
  // 108 After isel.aggregates.split_aggregates
  // 109 After x86.isel.call_rewrites.x86_rewrite_memory_calls
  // 110 After x86.isel.vector_legalize.legalize_x86_vectors
  // 111 After isel.unread_loads.remove_unread_loads
  // 112 After isel.cse.cse_constants
  // 113 After x86.isel.lower_switch.lower_x86_switches
  // 114 After x86.isel.lower_generic.lower_x86_mir
  // 115 After isel.wide_integers.lower_wide_integers
  // 116 After x86.isel.lower_selects.lower_x86_selects
  // 117 After x86.isel.branch_conditions.split_x86_conditions
  // 118 After x86.isel.abi_phases.plan_x86_abi
  // 119 After isel.legalize.legalize_scalar_types
  // 120 After x86.isel.abi_phases.materialize_x86_abi
  // 121 After isel.legalize.legalize_scalar_operations
  // 122 After isel.guarded_loads.sink_guarded_loads
  // 123 After isel.generic_simplify.simplify_legalized_mir
  // 124 After x86.isel.x86_select_instructions
  // 125 After isel.debug_records.detach_debug_records
  // 126 After x86.stack_protector.x86_protect_stack
  // 127 After x86.strength_reduction.x86_strength_reduce
  // 128 After isel.llvm2mir.llvm2mir
  // 129 After x86.isel.call_rewrites.x86_rewrite_libcalls
  // 130 After isel.vector_constants.expand_vector_constants
  // 131 After isel.tail_returns.duplicate_returns_for_tail_calls
  // 132 After x86.isel.boundary_values.legalize_boundary_values
  // 133 After isel.aggregates.split_aggregates
  // 134 After x86.isel.call_rewrites.x86_rewrite_memory_calls
  // 135 After x86.isel.vector_legalize.legalize_x86_vectors
  // 136 After isel.unread_loads.remove_unread_loads
  // 137 After isel.cse.cse_constants
  // 138 After x86.isel.lower_switch.lower_x86_switches
  // 139 After x86.isel.lower_generic.lower_x86_mir
  // 140 After isel.wide_integers.lower_wide_integers
  // 141 After x86.isel.lower_selects.lower_x86_selects
  // 142 After x86.isel.branch_conditions.split_x86_conditions
  // 143 After x86.isel.abi_phases.plan_x86_abi
  // 144 After isel.legalize.legalize_scalar_types
  // 145 After x86.isel.abi_phases.materialize_x86_abi
  // 146 After isel.legalize.legalize_scalar_operations
  // 147 After isel.guarded_loads.sink_guarded_loads
  // 148 After isel.generic_simplify.simplify_legalized_mir
  // 149 After x86.isel.x86_select_instructions
