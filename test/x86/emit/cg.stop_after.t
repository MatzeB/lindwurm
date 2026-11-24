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
  // 19 After x86.isel.x86_select_instructions
  // 20 After isel.debug_records.detach_debug_records
  // 21 After x86.strength_reduction.x86_strength_reduce
  // 22 After isel.llvm2mir.llvm2mir
  // 23 After x86.isel.call_rewrites.x86_rewrite_libcalls
  // 24 After isel.tail_returns.duplicate_returns_for_tail_calls
  // 25 After x86.isel.call_rewrites.x86_rewrite_memory_calls
  // 26 After x86.isel.vector_legalize.legalize_x86_vectors
  // 27 After isel.unread_loads.remove_unread_loads
  // 28 After isel.cse.cse_constants
  // 29 After x86.isel.lower_switch.lower_x86_switches
  // 30 After x86.isel.lower_generic.lower_x86_mir
  // 31 After isel.wide_integers.lower_wide_integers
  // 32 After x86.isel.lower_selects.lower_x86_selects
  // 33 After x86.isel.branch_conditions.split_x86_conditions
  // 34 After x86.isel.abi_phases.plan_x86_abi
  // 35 After isel.legalize.legalize_scalar_types
  // 36 After x86.isel.abi_phases.materialize_x86_abi
  // 37 After isel.legalize.legalize_scalar_operations
  // 38 After isel.guarded_loads.sink_guarded_loads
  // 39 After x86.isel.x86_select_instructions
  // 40 After isel.debug_records.detach_debug_records
  // 41 After x86.strength_reduction.x86_strength_reduce
  // 42 After isel.llvm2mir.llvm2mir
  // 43 After x86.isel.call_rewrites.x86_rewrite_libcalls
  // 44 After isel.tail_returns.duplicate_returns_for_tail_calls
  // 45 After x86.isel.call_rewrites.x86_rewrite_memory_calls
  // 46 After x86.isel.vector_legalize.legalize_x86_vectors
  // 47 After isel.unread_loads.remove_unread_loads
  // 48 After isel.cse.cse_constants
  // 49 After x86.isel.lower_switch.lower_x86_switches
  // 50 After x86.isel.lower_generic.lower_x86_mir
  // 51 After isel.wide_integers.lower_wide_integers
  // 52 After x86.isel.lower_selects.lower_x86_selects
  // 53 After x86.isel.branch_conditions.split_x86_conditions
  // 54 After x86.isel.abi_phases.plan_x86_abi
  // 55 After isel.legalize.legalize_scalar_types
  // 56 After x86.isel.abi_phases.materialize_x86_abi
  // 57 After isel.legalize.legalize_scalar_operations
  // 58 After isel.guarded_loads.sink_guarded_loads
  // 59 After x86.isel.x86_select_instructions
  // 60 After isel.debug_records.detach_debug_records
  // 61 After x86.strength_reduction.x86_strength_reduce
  // 62 After isel.llvm2mir.llvm2mir
  // 63 After x86.isel.call_rewrites.x86_rewrite_libcalls
  // 64 After isel.tail_returns.duplicate_returns_for_tail_calls
  // 65 After x86.isel.call_rewrites.x86_rewrite_memory_calls
  // 66 After x86.isel.vector_legalize.legalize_x86_vectors
  // 67 After isel.unread_loads.remove_unread_loads
  // 68 After isel.cse.cse_constants
  // 69 After x86.isel.lower_switch.lower_x86_switches
  // 70 After x86.isel.lower_generic.lower_x86_mir
  // 71 After isel.wide_integers.lower_wide_integers
  // 72 After x86.isel.lower_selects.lower_x86_selects
  // 73 After x86.isel.branch_conditions.split_x86_conditions
  // 74 After x86.isel.abi_phases.plan_x86_abi
  // 75 After isel.legalize.legalize_scalar_types
  // 76 After x86.isel.abi_phases.materialize_x86_abi
  // 77 After isel.legalize.legalize_scalar_operations
  // 78 After isel.guarded_loads.sink_guarded_loads
  // 79 After x86.isel.x86_select_instructions
  // 80 After isel.debug_records.detach_debug_records
  // 81 After x86.strength_reduction.x86_strength_reduce
  // 82 After isel.llvm2mir.llvm2mir
  // 83 After x86.isel.call_rewrites.x86_rewrite_libcalls
  // 84 After isel.tail_returns.duplicate_returns_for_tail_calls
  // 85 After x86.isel.call_rewrites.x86_rewrite_memory_calls
  // 86 After x86.isel.vector_legalize.legalize_x86_vectors
  // 87 After isel.unread_loads.remove_unread_loads
  // 88 After isel.cse.cse_constants
  // 89 After x86.isel.lower_switch.lower_x86_switches
  // 90 After x86.isel.lower_generic.lower_x86_mir
  // 91 After isel.wide_integers.lower_wide_integers
  // 92 After x86.isel.lower_selects.lower_x86_selects
  // 93 After x86.isel.branch_conditions.split_x86_conditions
  // 94 After x86.isel.abi_phases.plan_x86_abi
  // 95 After isel.legalize.legalize_scalar_types
  // 96 After x86.isel.abi_phases.materialize_x86_abi
  // 97 After isel.legalize.legalize_scalar_operations
  // 98 After isel.guarded_loads.sink_guarded_loads
  // 99 After x86.isel.x86_select_instructions
  // 100 After isel.debug_records.detach_debug_records
  // 101 After x86.strength_reduction.x86_strength_reduce
  // 102 After isel.llvm2mir.llvm2mir
  // 103 After x86.isel.call_rewrites.x86_rewrite_libcalls
  // 104 After isel.tail_returns.duplicate_returns_for_tail_calls
  // 105 After x86.isel.call_rewrites.x86_rewrite_memory_calls
  // 106 After x86.isel.vector_legalize.legalize_x86_vectors
  // 107 After isel.unread_loads.remove_unread_loads
  // 108 After isel.cse.cse_constants
  // 109 After x86.isel.lower_switch.lower_x86_switches
  // 110 After x86.isel.lower_generic.lower_x86_mir
  // 111 After isel.wide_integers.lower_wide_integers
  // 112 After x86.isel.lower_selects.lower_x86_selects
  // 113 After x86.isel.branch_conditions.split_x86_conditions
  // 114 After x86.isel.abi_phases.plan_x86_abi
  // 115 After isel.legalize.legalize_scalar_types
  // 116 After x86.isel.abi_phases.materialize_x86_abi
  // 117 After isel.legalize.legalize_scalar_operations
  // 118 After isel.guarded_loads.sink_guarded_loads
  // 119 After x86.isel.x86_select_instructions
