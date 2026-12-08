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
  // 6 After x86.isel.call_rewrites.x86_rewrite_memory_calls
  // 7 After x86.isel.vector_legalize.legalize_x86_vectors
  // 8 After isel.unread_loads.remove_unread_loads
  // 9 After isel.cse.cse_constants
  // 10 After x86.isel.lower_switch.lower_x86_switches
  // 11 After x86.isel.lower_generic.lower_x86_mir
  // 12 After isel.wide_integers.lower_wide_integers
  // 13 After x86.isel.lower_selects.lower_x86_selects
  // 14 After x86.isel.branch_conditions.split_x86_conditions
  // 15 After x86.isel.abi_phases.plan_x86_abi
  // 16 After isel.legalize.legalize_scalar_types
  // 17 After x86.isel.abi_phases.materialize_x86_abi
  // 18 After isel.legalize.legalize_scalar_operations
  // 19 After isel.guarded_loads.sink_guarded_loads
  // 20 After isel.generic_simplify.simplify_legalized_mir
  // 21 After x86.isel.x86_select_instructions
  // 22 After isel.debug_records.detach_debug_records
  // 23 After x86.stack_protector.x86_protect_stack
  // 24 After x86.strength_reduction.x86_strength_reduce
  // 25 After isel.llvm2mir.llvm2mir
  // 26 After x86.isel.call_rewrites.x86_rewrite_libcalls
  // 27 After isel.tail_returns.duplicate_returns_for_tail_calls
  // 28 After x86.isel.call_rewrites.x86_rewrite_memory_calls
  // 29 After x86.isel.vector_legalize.legalize_x86_vectors
  // 30 After isel.unread_loads.remove_unread_loads
  // 31 After isel.cse.cse_constants
  // 32 After x86.isel.lower_switch.lower_x86_switches
  // 33 After x86.isel.lower_generic.lower_x86_mir
  // 34 After isel.wide_integers.lower_wide_integers
  // 35 After x86.isel.lower_selects.lower_x86_selects
  // 36 After x86.isel.branch_conditions.split_x86_conditions
  // 37 After x86.isel.abi_phases.plan_x86_abi
  // 38 After isel.legalize.legalize_scalar_types
  // 39 After x86.isel.abi_phases.materialize_x86_abi
  // 40 After isel.legalize.legalize_scalar_operations
  // 41 After isel.guarded_loads.sink_guarded_loads
  // 42 After isel.generic_simplify.simplify_legalized_mir
  // 43 After x86.isel.x86_select_instructions
  // 44 After isel.debug_records.detach_debug_records
  // 45 After x86.stack_protector.x86_protect_stack
  // 46 After x86.strength_reduction.x86_strength_reduce
  // 47 After isel.llvm2mir.llvm2mir
  // 48 After x86.isel.call_rewrites.x86_rewrite_libcalls
  // 49 After isel.tail_returns.duplicate_returns_for_tail_calls
  // 50 After x86.isel.call_rewrites.x86_rewrite_memory_calls
  // 51 After x86.isel.vector_legalize.legalize_x86_vectors
  // 52 After isel.unread_loads.remove_unread_loads
  // 53 After isel.cse.cse_constants
  // 54 After x86.isel.lower_switch.lower_x86_switches
  // 55 After x86.isel.lower_generic.lower_x86_mir
  // 56 After isel.wide_integers.lower_wide_integers
  // 57 After x86.isel.lower_selects.lower_x86_selects
  // 58 After x86.isel.branch_conditions.split_x86_conditions
  // 59 After x86.isel.abi_phases.plan_x86_abi
  // 60 After isel.legalize.legalize_scalar_types
  // 61 After x86.isel.abi_phases.materialize_x86_abi
  // 62 After isel.legalize.legalize_scalar_operations
  // 63 After isel.guarded_loads.sink_guarded_loads
  // 64 After isel.generic_simplify.simplify_legalized_mir
  // 65 After x86.isel.x86_select_instructions
  // 66 After isel.debug_records.detach_debug_records
  // 67 After x86.stack_protector.x86_protect_stack
  // 68 After x86.strength_reduction.x86_strength_reduce
  // 69 After isel.llvm2mir.llvm2mir
  // 70 After x86.isel.call_rewrites.x86_rewrite_libcalls
  // 71 After isel.tail_returns.duplicate_returns_for_tail_calls
  // 72 After x86.isel.call_rewrites.x86_rewrite_memory_calls
  // 73 After x86.isel.vector_legalize.legalize_x86_vectors
  // 74 After isel.unread_loads.remove_unread_loads
  // 75 After isel.cse.cse_constants
  // 76 After x86.isel.lower_switch.lower_x86_switches
  // 77 After x86.isel.lower_generic.lower_x86_mir
  // 78 After isel.wide_integers.lower_wide_integers
  // 79 After x86.isel.lower_selects.lower_x86_selects
  // 80 After x86.isel.branch_conditions.split_x86_conditions
  // 81 After x86.isel.abi_phases.plan_x86_abi
  // 82 After isel.legalize.legalize_scalar_types
  // 83 After x86.isel.abi_phases.materialize_x86_abi
  // 84 After isel.legalize.legalize_scalar_operations
  // 85 After isel.guarded_loads.sink_guarded_loads
  // 86 After isel.generic_simplify.simplify_legalized_mir
  // 87 After x86.isel.x86_select_instructions
  // 88 After isel.debug_records.detach_debug_records
  // 89 After x86.stack_protector.x86_protect_stack
  // 90 After x86.strength_reduction.x86_strength_reduce
  // 91 After isel.llvm2mir.llvm2mir
  // 92 After x86.isel.call_rewrites.x86_rewrite_libcalls
  // 93 After isel.tail_returns.duplicate_returns_for_tail_calls
  // 94 After x86.isel.call_rewrites.x86_rewrite_memory_calls
  // 95 After x86.isel.vector_legalize.legalize_x86_vectors
  // 96 After isel.unread_loads.remove_unread_loads
  // 97 After isel.cse.cse_constants
  // 98 After x86.isel.lower_switch.lower_x86_switches
  // 99 After x86.isel.lower_generic.lower_x86_mir
  // 100 After isel.wide_integers.lower_wide_integers
  // 101 After x86.isel.lower_selects.lower_x86_selects
  // 102 After x86.isel.branch_conditions.split_x86_conditions
  // 103 After x86.isel.abi_phases.plan_x86_abi
  // 104 After isel.legalize.legalize_scalar_types
  // 105 After x86.isel.abi_phases.materialize_x86_abi
  // 106 After isel.legalize.legalize_scalar_operations
  // 107 After isel.guarded_loads.sink_guarded_loads
  // 108 After isel.generic_simplify.simplify_legalized_mir
  // 109 After x86.isel.x86_select_instructions
  // 110 After isel.debug_records.detach_debug_records
  // 111 After x86.stack_protector.x86_protect_stack
  // 112 After x86.strength_reduction.x86_strength_reduce
  // 113 After isel.llvm2mir.llvm2mir
  // 114 After x86.isel.call_rewrites.x86_rewrite_libcalls
  // 115 After isel.tail_returns.duplicate_returns_for_tail_calls
  // 116 After x86.isel.call_rewrites.x86_rewrite_memory_calls
  // 117 After x86.isel.vector_legalize.legalize_x86_vectors
  // 118 After isel.unread_loads.remove_unread_loads
  // 119 After isel.cse.cse_constants
  // 120 After x86.isel.lower_switch.lower_x86_switches
  // 121 After x86.isel.lower_generic.lower_x86_mir
  // 122 After isel.wide_integers.lower_wide_integers
  // 123 After x86.isel.lower_selects.lower_x86_selects
  // 124 After x86.isel.branch_conditions.split_x86_conditions
  // 125 After x86.isel.abi_phases.plan_x86_abi
  // 126 After isel.legalize.legalize_scalar_types
  // 127 After x86.isel.abi_phases.materialize_x86_abi
  // 128 After isel.legalize.legalize_scalar_operations
  // 129 After isel.guarded_loads.sink_guarded_loads
  // 130 After isel.generic_simplify.simplify_legalized_mir
  // 131 After x86.isel.x86_select_instructions
