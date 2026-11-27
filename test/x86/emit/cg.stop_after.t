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
  // 1 After x86.strength_reduction.x86_strength_reduce
  // 2 After isel.llvm2mir.llvm2mir
  // 3 After x86.isel.call_rewrites.x86_rewrite_libcalls
  // 4 After isel.tail_returns.duplicate_returns_for_tail_calls
  // 5 After x86.isel.call_rewrites.x86_rewrite_memory_calls
  // 6 After x86.isel.vector_legalize.legalize_x86_vectors
  // 7 After isel.unread_loads.remove_unread_loads
  // 8 After isel.cse.cse_constants
  // 9 After x86.isel.lower_switch.lower_x86_switches
  // 10 After x86.isel.lower_generic.lower_x86_mir
  // 11 After isel.wide_integers.lower_wide_integers
  // 12 After x86.isel.lower_selects.lower_x86_selects
  // 13 After x86.isel.branch_conditions.split_x86_conditions
  // 14 After x86.isel.abi_phases.plan_x86_abi
  // 15 After isel.legalize.legalize_scalar_types
  // 16 After x86.isel.abi_phases.materialize_x86_abi
  // 17 After isel.legalize.legalize_scalar_operations
  // 18 After isel.guarded_loads.sink_guarded_loads
  // 19 After isel.generic_simplify.simplify_legalized_mir
  // 20 After x86.isel.x86_select_instructions
  // 21 After isel.debug_records.detach_debug_records
  // 22 After x86.strength_reduction.x86_strength_reduce
  // 23 After isel.llvm2mir.llvm2mir
  // 24 After x86.isel.call_rewrites.x86_rewrite_libcalls
  // 25 After isel.tail_returns.duplicate_returns_for_tail_calls
  // 26 After x86.isel.call_rewrites.x86_rewrite_memory_calls
  // 27 After x86.isel.vector_legalize.legalize_x86_vectors
  // 28 After isel.unread_loads.remove_unread_loads
  // 29 After isel.cse.cse_constants
  // 30 After x86.isel.lower_switch.lower_x86_switches
  // 31 After x86.isel.lower_generic.lower_x86_mir
  // 32 After isel.wide_integers.lower_wide_integers
  // 33 After x86.isel.lower_selects.lower_x86_selects
  // 34 After x86.isel.branch_conditions.split_x86_conditions
  // 35 After x86.isel.abi_phases.plan_x86_abi
  // 36 After isel.legalize.legalize_scalar_types
  // 37 After x86.isel.abi_phases.materialize_x86_abi
  // 38 After isel.legalize.legalize_scalar_operations
  // 39 After isel.guarded_loads.sink_guarded_loads
  // 40 After isel.generic_simplify.simplify_legalized_mir
  // 41 After x86.isel.x86_select_instructions
  // 42 After isel.debug_records.detach_debug_records
  // 43 After x86.strength_reduction.x86_strength_reduce
  // 44 After isel.llvm2mir.llvm2mir
  // 45 After x86.isel.call_rewrites.x86_rewrite_libcalls
  // 46 After isel.tail_returns.duplicate_returns_for_tail_calls
  // 47 After x86.isel.call_rewrites.x86_rewrite_memory_calls
  // 48 After x86.isel.vector_legalize.legalize_x86_vectors
  // 49 After isel.unread_loads.remove_unread_loads
  // 50 After isel.cse.cse_constants
  // 51 After x86.isel.lower_switch.lower_x86_switches
  // 52 After x86.isel.lower_generic.lower_x86_mir
  // 53 After isel.wide_integers.lower_wide_integers
  // 54 After x86.isel.lower_selects.lower_x86_selects
  // 55 After x86.isel.branch_conditions.split_x86_conditions
  // 56 After x86.isel.abi_phases.plan_x86_abi
  // 57 After isel.legalize.legalize_scalar_types
  // 58 After x86.isel.abi_phases.materialize_x86_abi
  // 59 After isel.legalize.legalize_scalar_operations
  // 60 After isel.guarded_loads.sink_guarded_loads
  // 61 After isel.generic_simplify.simplify_legalized_mir
  // 62 After x86.isel.x86_select_instructions
  // 63 After isel.debug_records.detach_debug_records
  // 64 After x86.strength_reduction.x86_strength_reduce
  // 65 After isel.llvm2mir.llvm2mir
  // 66 After x86.isel.call_rewrites.x86_rewrite_libcalls
  // 67 After isel.tail_returns.duplicate_returns_for_tail_calls
  // 68 After x86.isel.call_rewrites.x86_rewrite_memory_calls
  // 69 After x86.isel.vector_legalize.legalize_x86_vectors
  // 70 After isel.unread_loads.remove_unread_loads
  // 71 After isel.cse.cse_constants
  // 72 After x86.isel.lower_switch.lower_x86_switches
  // 73 After x86.isel.lower_generic.lower_x86_mir
  // 74 After isel.wide_integers.lower_wide_integers
  // 75 After x86.isel.lower_selects.lower_x86_selects
  // 76 After x86.isel.branch_conditions.split_x86_conditions
  // 77 After x86.isel.abi_phases.plan_x86_abi
  // 78 After isel.legalize.legalize_scalar_types
  // 79 After x86.isel.abi_phases.materialize_x86_abi
  // 80 After isel.legalize.legalize_scalar_operations
  // 81 After isel.guarded_loads.sink_guarded_loads
  // 82 After isel.generic_simplify.simplify_legalized_mir
  // 83 After x86.isel.x86_select_instructions
  // 84 After isel.debug_records.detach_debug_records
  // 85 After x86.strength_reduction.x86_strength_reduce
  // 86 After isel.llvm2mir.llvm2mir
  // 87 After x86.isel.call_rewrites.x86_rewrite_libcalls
  // 88 After isel.tail_returns.duplicate_returns_for_tail_calls
  // 89 After x86.isel.call_rewrites.x86_rewrite_memory_calls
  // 90 After x86.isel.vector_legalize.legalize_x86_vectors
  // 91 After isel.unread_loads.remove_unread_loads
  // 92 After isel.cse.cse_constants
  // 93 After x86.isel.lower_switch.lower_x86_switches
  // 94 After x86.isel.lower_generic.lower_x86_mir
  // 95 After isel.wide_integers.lower_wide_integers
  // 96 After x86.isel.lower_selects.lower_x86_selects
  // 97 After x86.isel.branch_conditions.split_x86_conditions
  // 98 After x86.isel.abi_phases.plan_x86_abi
  // 99 After isel.legalize.legalize_scalar_types
  // 100 After x86.isel.abi_phases.materialize_x86_abi
  // 101 After isel.legalize.legalize_scalar_operations
  // 102 After isel.guarded_loads.sink_guarded_loads
  // 103 After isel.generic_simplify.simplify_legalized_mir
  // 104 After x86.isel.x86_select_instructions
  // 105 After isel.debug_records.detach_debug_records
  // 106 After x86.strength_reduction.x86_strength_reduce
  // 107 After isel.llvm2mir.llvm2mir
  // 108 After x86.isel.call_rewrites.x86_rewrite_libcalls
  // 109 After isel.tail_returns.duplicate_returns_for_tail_calls
  // 110 After x86.isel.call_rewrites.x86_rewrite_memory_calls
  // 111 After x86.isel.vector_legalize.legalize_x86_vectors
  // 112 After isel.unread_loads.remove_unread_loads
  // 113 After isel.cse.cse_constants
  // 114 After x86.isel.lower_switch.lower_x86_switches
  // 115 After x86.isel.lower_generic.lower_x86_mir
  // 116 After isel.wide_integers.lower_wide_integers
  // 117 After x86.isel.lower_selects.lower_x86_selects
  // 118 After x86.isel.branch_conditions.split_x86_conditions
  // 119 After x86.isel.abi_phases.plan_x86_abi
  // 120 After isel.legalize.legalize_scalar_types
  // 121 After x86.isel.abi_phases.materialize_x86_abi
  // 122 After isel.legalize.legalize_scalar_operations
  // 123 After isel.guarded_loads.sink_guarded_loads
  // 124 After isel.generic_simplify.simplify_legalized_mir
  // 125 After x86.isel.x86_select_instructions
