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
  // 6 After x86.isel.boundary_values.legalize_boundary_values
  // 7 After isel.aggregates.split_aggregates
  // 8 After x86.isel.call_rewrites.x86_rewrite_memory_calls
  // 9 After x86.isel.vector_legalize.legalize_x86_vectors
  // 10 After isel.unread_loads.remove_unread_loads
  // 11 After isel.cse.cse_constants
  // 12 After x86.isel.lower_switch.lower_x86_switches
  // 13 After x86.isel.lower_generic.lower_x86_mir
  // 14 After isel.wide_integers.lower_wide_integers
  // 15 After x86.isel.lower_selects.lower_x86_selects
  // 16 After x86.isel.branch_conditions.split_x86_conditions
  // 17 After x86.isel.abi_phases.plan_x86_abi
  // 18 After isel.legalize.legalize_scalar_types
  // 19 After x86.isel.abi_phases.materialize_x86_abi
  // 20 After isel.legalize.legalize_scalar_operations
  // 21 After isel.guarded_loads.sink_guarded_loads
  // 22 After isel.generic_simplify.simplify_legalized_mir
  // 23 After x86.isel.x86_select_instructions
  // 24 After isel.debug_records.detach_debug_records
  // 25 After x86.stack_protector.x86_protect_stack
  // 26 After x86.strength_reduction.x86_strength_reduce
  // 27 After isel.llvm2mir.llvm2mir
  // 28 After x86.isel.call_rewrites.x86_rewrite_libcalls
  // 29 After isel.tail_returns.duplicate_returns_for_tail_calls
  // 30 After x86.isel.boundary_values.legalize_boundary_values
  // 31 After isel.aggregates.split_aggregates
  // 32 After x86.isel.call_rewrites.x86_rewrite_memory_calls
  // 33 After x86.isel.vector_legalize.legalize_x86_vectors
  // 34 After isel.unread_loads.remove_unread_loads
  // 35 After isel.cse.cse_constants
  // 36 After x86.isel.lower_switch.lower_x86_switches
  // 37 After x86.isel.lower_generic.lower_x86_mir
  // 38 After isel.wide_integers.lower_wide_integers
  // 39 After x86.isel.lower_selects.lower_x86_selects
  // 40 After x86.isel.branch_conditions.split_x86_conditions
  // 41 After x86.isel.abi_phases.plan_x86_abi
  // 42 After isel.legalize.legalize_scalar_types
  // 43 After x86.isel.abi_phases.materialize_x86_abi
  // 44 After isel.legalize.legalize_scalar_operations
  // 45 After isel.guarded_loads.sink_guarded_loads
  // 46 After isel.generic_simplify.simplify_legalized_mir
  // 47 After x86.isel.x86_select_instructions
  // 48 After isel.debug_records.detach_debug_records
  // 49 After x86.stack_protector.x86_protect_stack
  // 50 After x86.strength_reduction.x86_strength_reduce
  // 51 After isel.llvm2mir.llvm2mir
  // 52 After x86.isel.call_rewrites.x86_rewrite_libcalls
  // 53 After isel.tail_returns.duplicate_returns_for_tail_calls
  // 54 After x86.isel.boundary_values.legalize_boundary_values
  // 55 After isel.aggregates.split_aggregates
  // 56 After x86.isel.call_rewrites.x86_rewrite_memory_calls
  // 57 After x86.isel.vector_legalize.legalize_x86_vectors
  // 58 After isel.unread_loads.remove_unread_loads
  // 59 After isel.cse.cse_constants
  // 60 After x86.isel.lower_switch.lower_x86_switches
  // 61 After x86.isel.lower_generic.lower_x86_mir
  // 62 After isel.wide_integers.lower_wide_integers
  // 63 After x86.isel.lower_selects.lower_x86_selects
  // 64 After x86.isel.branch_conditions.split_x86_conditions
  // 65 After x86.isel.abi_phases.plan_x86_abi
  // 66 After isel.legalize.legalize_scalar_types
  // 67 After x86.isel.abi_phases.materialize_x86_abi
  // 68 After isel.legalize.legalize_scalar_operations
  // 69 After isel.guarded_loads.sink_guarded_loads
  // 70 After isel.generic_simplify.simplify_legalized_mir
  // 71 After x86.isel.x86_select_instructions
  // 72 After isel.debug_records.detach_debug_records
  // 73 After x86.stack_protector.x86_protect_stack
  // 74 After x86.strength_reduction.x86_strength_reduce
  // 75 After isel.llvm2mir.llvm2mir
  // 76 After x86.isel.call_rewrites.x86_rewrite_libcalls
  // 77 After isel.tail_returns.duplicate_returns_for_tail_calls
  // 78 After x86.isel.boundary_values.legalize_boundary_values
  // 79 After isel.aggregates.split_aggregates
  // 80 After x86.isel.call_rewrites.x86_rewrite_memory_calls
  // 81 After x86.isel.vector_legalize.legalize_x86_vectors
  // 82 After isel.unread_loads.remove_unread_loads
  // 83 After isel.cse.cse_constants
  // 84 After x86.isel.lower_switch.lower_x86_switches
  // 85 After x86.isel.lower_generic.lower_x86_mir
  // 86 After isel.wide_integers.lower_wide_integers
  // 87 After x86.isel.lower_selects.lower_x86_selects
  // 88 After x86.isel.branch_conditions.split_x86_conditions
  // 89 After x86.isel.abi_phases.plan_x86_abi
  // 90 After isel.legalize.legalize_scalar_types
  // 91 After x86.isel.abi_phases.materialize_x86_abi
  // 92 After isel.legalize.legalize_scalar_operations
  // 93 After isel.guarded_loads.sink_guarded_loads
  // 94 After isel.generic_simplify.simplify_legalized_mir
  // 95 After x86.isel.x86_select_instructions
  // 96 After isel.debug_records.detach_debug_records
  // 97 After x86.stack_protector.x86_protect_stack
  // 98 After x86.strength_reduction.x86_strength_reduce
  // 99 After isel.llvm2mir.llvm2mir
  // 100 After x86.isel.call_rewrites.x86_rewrite_libcalls
  // 101 After isel.tail_returns.duplicate_returns_for_tail_calls
  // 102 After x86.isel.boundary_values.legalize_boundary_values
  // 103 After isel.aggregates.split_aggregates
  // 104 After x86.isel.call_rewrites.x86_rewrite_memory_calls
  // 105 After x86.isel.vector_legalize.legalize_x86_vectors
  // 106 After isel.unread_loads.remove_unread_loads
  // 107 After isel.cse.cse_constants
  // 108 After x86.isel.lower_switch.lower_x86_switches
  // 109 After x86.isel.lower_generic.lower_x86_mir
  // 110 After isel.wide_integers.lower_wide_integers
  // 111 After x86.isel.lower_selects.lower_x86_selects
  // 112 After x86.isel.branch_conditions.split_x86_conditions
  // 113 After x86.isel.abi_phases.plan_x86_abi
  // 114 After isel.legalize.legalize_scalar_types
  // 115 After x86.isel.abi_phases.materialize_x86_abi
  // 116 After isel.legalize.legalize_scalar_operations
  // 117 After isel.guarded_loads.sink_guarded_loads
  // 118 After isel.generic_simplify.simplify_legalized_mir
  // 119 After x86.isel.x86_select_instructions
  // 120 After isel.debug_records.detach_debug_records
  // 121 After x86.stack_protector.x86_protect_stack
  // 122 After x86.strength_reduction.x86_strength_reduce
  // 123 After isel.llvm2mir.llvm2mir
  // 124 After x86.isel.call_rewrites.x86_rewrite_libcalls
  // 125 After isel.tail_returns.duplicate_returns_for_tail_calls
  // 126 After x86.isel.boundary_values.legalize_boundary_values
  // 127 After isel.aggregates.split_aggregates
  // 128 After x86.isel.call_rewrites.x86_rewrite_memory_calls
  // 129 After x86.isel.vector_legalize.legalize_x86_vectors
  // 130 After isel.unread_loads.remove_unread_loads
  // 131 After isel.cse.cse_constants
  // 132 After x86.isel.lower_switch.lower_x86_switches
  // 133 After x86.isel.lower_generic.lower_x86_mir
  // 134 After isel.wide_integers.lower_wide_integers
  // 135 After x86.isel.lower_selects.lower_x86_selects
  // 136 After x86.isel.branch_conditions.split_x86_conditions
  // 137 After x86.isel.abi_phases.plan_x86_abi
  // 138 After isel.legalize.legalize_scalar_types
  // 139 After x86.isel.abi_phases.materialize_x86_abi
  // 140 After isel.legalize.legalize_scalar_operations
  // 141 After isel.guarded_loads.sink_guarded_loads
  // 142 After isel.generic_simplify.simplify_legalized_mir
  // 143 After x86.isel.x86_select_instructions
