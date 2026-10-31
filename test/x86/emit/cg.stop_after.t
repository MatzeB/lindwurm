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
  // 0 After x86.strength_reduction.x86_strength_reduce
  // 1 After isel.llvm2mir.llvm2mir
  // 2 After x86.isel.call_rewrites.x86_rewrite_libcalls
  // 3 After isel.tail_returns.duplicate_returns_for_tail_calls
  // 4 After x86.isel.call_rewrites.x86_rewrite_memory_calls
  // 5 After x86.isel.vector_legalize.legalize_x86_vectors
  // 6 After isel.unread_loads.remove_unread_loads
  // 7 After isel.cse.cse_constants
  // 8 After x86.isel.lower_switch.lower_x86_switches
  // 9 After x86.isel.lower_generic.lower_x86_mir
  // 10 After isel.generic_rewrite.rewrite_generic_mir
  // 11 After isel.wide_integers.lower_wide_integers
  // 12 After x86.isel.lower_selects.lower_x86_selects
  // 13 After x86.isel.branch_conditions.split_x86_conditions
  // 14 After x86.isel.abi_phases.plan_x86_abi
  // 15 After isel.legalize.legalize_scalar_types
  // 16 After x86.isel.abi_phases.materialize_x86_abi
  // 17 After isel.legalize.legalize_scalar_operations
  // 18 After x86.isel.x86_select_instructions
  // 19 After x86.strength_reduction.x86_strength_reduce
  // 20 After isel.llvm2mir.llvm2mir
  // 21 After x86.isel.call_rewrites.x86_rewrite_libcalls
  // 22 After isel.tail_returns.duplicate_returns_for_tail_calls
  // 23 After x86.isel.call_rewrites.x86_rewrite_memory_calls
  // 24 After x86.isel.vector_legalize.legalize_x86_vectors
  // 25 After isel.unread_loads.remove_unread_loads
  // 26 After isel.cse.cse_constants
  // 27 After x86.isel.lower_switch.lower_x86_switches
  // 28 After x86.isel.lower_generic.lower_x86_mir
  // 29 After isel.generic_rewrite.rewrite_generic_mir
  // 30 After isel.wide_integers.lower_wide_integers
  // 31 After x86.isel.lower_selects.lower_x86_selects
  // 32 After x86.isel.branch_conditions.split_x86_conditions
  // 33 After x86.isel.abi_phases.plan_x86_abi
  // 34 After isel.legalize.legalize_scalar_types
  // 35 After x86.isel.abi_phases.materialize_x86_abi
  // 36 After isel.legalize.legalize_scalar_operations
  // 37 After x86.isel.x86_select_instructions
  // 38 After x86.strength_reduction.x86_strength_reduce
  // 39 After isel.llvm2mir.llvm2mir
  // 40 After x86.isel.call_rewrites.x86_rewrite_libcalls
  // 41 After isel.tail_returns.duplicate_returns_for_tail_calls
  // 42 After x86.isel.call_rewrites.x86_rewrite_memory_calls
  // 43 After x86.isel.vector_legalize.legalize_x86_vectors
  // 44 After isel.unread_loads.remove_unread_loads
  // 45 After isel.cse.cse_constants
  // 46 After x86.isel.lower_switch.lower_x86_switches
  // 47 After x86.isel.lower_generic.lower_x86_mir
  // 48 After isel.generic_rewrite.rewrite_generic_mir
  // 49 After isel.wide_integers.lower_wide_integers
  // 50 After x86.isel.lower_selects.lower_x86_selects
  // 51 After x86.isel.branch_conditions.split_x86_conditions
  // 52 After x86.isel.abi_phases.plan_x86_abi
  // 53 After isel.legalize.legalize_scalar_types
  // 54 After x86.isel.abi_phases.materialize_x86_abi
  // 55 After isel.legalize.legalize_scalar_operations
  // 56 After x86.isel.x86_select_instructions
  // 57 After x86.strength_reduction.x86_strength_reduce
  // 58 After isel.llvm2mir.llvm2mir
  // 59 After x86.isel.call_rewrites.x86_rewrite_libcalls
  // 60 After isel.tail_returns.duplicate_returns_for_tail_calls
  // 61 After x86.isel.call_rewrites.x86_rewrite_memory_calls
  // 62 After x86.isel.vector_legalize.legalize_x86_vectors
  // 63 After isel.unread_loads.remove_unread_loads
  // 64 After isel.cse.cse_constants
  // 65 After x86.isel.lower_switch.lower_x86_switches
  // 66 After x86.isel.lower_generic.lower_x86_mir
  // 67 After isel.generic_rewrite.rewrite_generic_mir
  // 68 After isel.wide_integers.lower_wide_integers
  // 69 After x86.isel.lower_selects.lower_x86_selects
  // 70 After x86.isel.branch_conditions.split_x86_conditions
  // 71 After x86.isel.abi_phases.plan_x86_abi
  // 72 After isel.legalize.legalize_scalar_types
  // 73 After x86.isel.abi_phases.materialize_x86_abi
  // 74 After isel.legalize.legalize_scalar_operations
  // 75 After x86.isel.x86_select_instructions
  // 76 After x86.strength_reduction.x86_strength_reduce
  // 77 After isel.llvm2mir.llvm2mir
  // 78 After x86.isel.call_rewrites.x86_rewrite_libcalls
  // 79 After isel.tail_returns.duplicate_returns_for_tail_calls
  // 80 After x86.isel.call_rewrites.x86_rewrite_memory_calls
  // 81 After x86.isel.vector_legalize.legalize_x86_vectors
  // 82 After isel.unread_loads.remove_unread_loads
  // 83 After isel.cse.cse_constants
  // 84 After x86.isel.lower_switch.lower_x86_switches
  // 85 After x86.isel.lower_generic.lower_x86_mir
  // 86 After isel.generic_rewrite.rewrite_generic_mir
  // 87 After isel.wide_integers.lower_wide_integers
  // 88 After x86.isel.lower_selects.lower_x86_selects
  // 89 After x86.isel.branch_conditions.split_x86_conditions
  // 90 After x86.isel.abi_phases.plan_x86_abi
  // 91 After isel.legalize.legalize_scalar_types
  // 92 After x86.isel.abi_phases.materialize_x86_abi
  // 93 After isel.legalize.legalize_scalar_operations
  // 94 After x86.isel.x86_select_instructions
  // 95 After x86.strength_reduction.x86_strength_reduce
  // 96 After isel.llvm2mir.llvm2mir
  // 97 After x86.isel.call_rewrites.x86_rewrite_libcalls
  // 98 After isel.tail_returns.duplicate_returns_for_tail_calls
  // 99 After x86.isel.call_rewrites.x86_rewrite_memory_calls
  // 100 After x86.isel.vector_legalize.legalize_x86_vectors
  // 101 After isel.unread_loads.remove_unread_loads
  // 102 After isel.cse.cse_constants
  // 103 After x86.isel.lower_switch.lower_x86_switches
  // 104 After x86.isel.lower_generic.lower_x86_mir
  // 105 After isel.generic_rewrite.rewrite_generic_mir
  // 106 After isel.wide_integers.lower_wide_integers
  // 107 After x86.isel.lower_selects.lower_x86_selects
  // 108 After x86.isel.branch_conditions.split_x86_conditions
  // 109 After x86.isel.abi_phases.plan_x86_abi
  // 110 After isel.legalize.legalize_scalar_types
  // 111 After x86.isel.abi_phases.materialize_x86_abi
  // 112 After isel.legalize.legalize_scalar_operations
  // 113 After x86.isel.x86_select_instructions
