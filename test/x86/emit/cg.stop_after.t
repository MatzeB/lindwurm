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
  // 10 After isel.wide_integers.lower_wide_integers
  // 11 After x86.isel.lower_selects.lower_x86_selects
  // 12 After x86.isel.branch_conditions.split_x86_conditions
  // 13 After x86.isel.abi_phases.plan_x86_abi
  // 14 After isel.legalize.legalize_scalar_types
  // 15 After x86.isel.abi_phases.materialize_x86_abi
  // 16 After isel.legalize.legalize_scalar_operations
  // 17 After x86.isel.x86_select_instructions
  // 18 After x86.strength_reduction.x86_strength_reduce
  // 19 After isel.llvm2mir.llvm2mir
  // 20 After x86.isel.call_rewrites.x86_rewrite_libcalls
  // 21 After isel.tail_returns.duplicate_returns_for_tail_calls
  // 22 After x86.isel.call_rewrites.x86_rewrite_memory_calls
  // 23 After x86.isel.vector_legalize.legalize_x86_vectors
  // 24 After isel.unread_loads.remove_unread_loads
  // 25 After isel.cse.cse_constants
  // 26 After x86.isel.lower_switch.lower_x86_switches
  // 27 After x86.isel.lower_generic.lower_x86_mir
  // 28 After isel.wide_integers.lower_wide_integers
  // 29 After x86.isel.lower_selects.lower_x86_selects
  // 30 After x86.isel.branch_conditions.split_x86_conditions
  // 31 After x86.isel.abi_phases.plan_x86_abi
  // 32 After isel.legalize.legalize_scalar_types
  // 33 After x86.isel.abi_phases.materialize_x86_abi
  // 34 After isel.legalize.legalize_scalar_operations
  // 35 After x86.isel.x86_select_instructions
  // 36 After x86.strength_reduction.x86_strength_reduce
  // 37 After isel.llvm2mir.llvm2mir
  // 38 After x86.isel.call_rewrites.x86_rewrite_libcalls
  // 39 After isel.tail_returns.duplicate_returns_for_tail_calls
  // 40 After x86.isel.call_rewrites.x86_rewrite_memory_calls
  // 41 After x86.isel.vector_legalize.legalize_x86_vectors
  // 42 After isel.unread_loads.remove_unread_loads
  // 43 After isel.cse.cse_constants
  // 44 After x86.isel.lower_switch.lower_x86_switches
  // 45 After x86.isel.lower_generic.lower_x86_mir
  // 46 After isel.wide_integers.lower_wide_integers
  // 47 After x86.isel.lower_selects.lower_x86_selects
  // 48 After x86.isel.branch_conditions.split_x86_conditions
  // 49 After x86.isel.abi_phases.plan_x86_abi
  // 50 After isel.legalize.legalize_scalar_types
  // 51 After x86.isel.abi_phases.materialize_x86_abi
  // 52 After isel.legalize.legalize_scalar_operations
  // 53 After x86.isel.x86_select_instructions
  // 54 After x86.strength_reduction.x86_strength_reduce
  // 55 After isel.llvm2mir.llvm2mir
  // 56 After x86.isel.call_rewrites.x86_rewrite_libcalls
  // 57 After isel.tail_returns.duplicate_returns_for_tail_calls
  // 58 After x86.isel.call_rewrites.x86_rewrite_memory_calls
  // 59 After x86.isel.vector_legalize.legalize_x86_vectors
  // 60 After isel.unread_loads.remove_unread_loads
  // 61 After isel.cse.cse_constants
  // 62 After x86.isel.lower_switch.lower_x86_switches
  // 63 After x86.isel.lower_generic.lower_x86_mir
  // 64 After isel.wide_integers.lower_wide_integers
  // 65 After x86.isel.lower_selects.lower_x86_selects
  // 66 After x86.isel.branch_conditions.split_x86_conditions
  // 67 After x86.isel.abi_phases.plan_x86_abi
  // 68 After isel.legalize.legalize_scalar_types
  // 69 After x86.isel.abi_phases.materialize_x86_abi
  // 70 After isel.legalize.legalize_scalar_operations
  // 71 After x86.isel.x86_select_instructions
  // 72 After x86.strength_reduction.x86_strength_reduce
  // 73 After isel.llvm2mir.llvm2mir
  // 74 After x86.isel.call_rewrites.x86_rewrite_libcalls
  // 75 After isel.tail_returns.duplicate_returns_for_tail_calls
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
  // 89 After x86.isel.x86_select_instructions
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
  // 107 After x86.isel.x86_select_instructions
