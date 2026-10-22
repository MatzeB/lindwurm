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
  // 2 After isel.infinite_loops.end_infinite_loops
  // 3 After isel.partial_libcalls.partially_inline_libcalls
  // 4 After isel.memcmp.expand_memcmp
  // 5 After isel.tail_returns.duplicate_returns_for_tail_calls
  // 6 After isel.lower_memops.lower_memory_intrinsics
  // 7 After isel.masked_memory.expand_masked_memory
  // 8 After x86.isel.vector_legalize.legalize_x86_vectors
  // 9 After isel.unread_loads.remove_unread_loads
  // 10 After isel.cse.cse_constants
  // 11 After x86.isel.lower_switch.lower_x86_switches
  // 12 After x86.isel.lower_generic.lower_x86_mir
  // 13 After isel.generic_rewrite.rewrite_generic_mir
  // 14 After isel.wide_integers.lower_wide_integers
  // 15 After x86.isel.lower_selects.lower_x86_selects
  // 16 After x86.isel.branch_conditions.split_x86_conditions
  // 17 After x86.isel.abi_phases.plan_x86_abi
  // 18 After isel.legalize.legalize_scalar_types
  // 19 After x86.isel.abi_phases.materialize_x86_abi
  // 20 After isel.legalize.legalize_scalar_operations
  // 21 After x86.isel.x86_select_instructions
  // 22 After x86.strength_reduction.x86_strength_reduce
  // 23 After isel.llvm2mir.llvm2mir
  // 24 After isel.infinite_loops.end_infinite_loops
  // 25 After isel.partial_libcalls.partially_inline_libcalls
  // 26 After isel.memcmp.expand_memcmp
  // 27 After isel.tail_returns.duplicate_returns_for_tail_calls
  // 28 After isel.lower_memops.lower_memory_intrinsics
  // 29 After isel.masked_memory.expand_masked_memory
  // 30 After x86.isel.vector_legalize.legalize_x86_vectors
  // 31 After isel.unread_loads.remove_unread_loads
  // 32 After isel.cse.cse_constants
  // 33 After x86.isel.lower_switch.lower_x86_switches
  // 34 After x86.isel.lower_generic.lower_x86_mir
  // 35 After isel.generic_rewrite.rewrite_generic_mir
  // 36 After isel.wide_integers.lower_wide_integers
  // 37 After x86.isel.lower_selects.lower_x86_selects
  // 38 After x86.isel.branch_conditions.split_x86_conditions
  // 39 After x86.isel.abi_phases.plan_x86_abi
  // 40 After isel.legalize.legalize_scalar_types
  // 41 After x86.isel.abi_phases.materialize_x86_abi
  // 42 After isel.legalize.legalize_scalar_operations
  // 43 After x86.isel.x86_select_instructions
  // 44 After x86.strength_reduction.x86_strength_reduce
  // 45 After isel.llvm2mir.llvm2mir
  // 46 After isel.infinite_loops.end_infinite_loops
  // 47 After isel.partial_libcalls.partially_inline_libcalls
  // 48 After isel.memcmp.expand_memcmp
  // 49 After isel.tail_returns.duplicate_returns_for_tail_calls
  // 50 After isel.lower_memops.lower_memory_intrinsics
  // 51 After isel.masked_memory.expand_masked_memory
  // 52 After x86.isel.vector_legalize.legalize_x86_vectors
  // 53 After isel.unread_loads.remove_unread_loads
  // 54 After isel.cse.cse_constants
  // 55 After x86.isel.lower_switch.lower_x86_switches
  // 56 After x86.isel.lower_generic.lower_x86_mir
  // 57 After isel.generic_rewrite.rewrite_generic_mir
  // 58 After isel.wide_integers.lower_wide_integers
  // 59 After x86.isel.lower_selects.lower_x86_selects
  // 60 After x86.isel.branch_conditions.split_x86_conditions
  // 61 After x86.isel.abi_phases.plan_x86_abi
  // 62 After isel.legalize.legalize_scalar_types
  // 63 After x86.isel.abi_phases.materialize_x86_abi
  // 64 After isel.legalize.legalize_scalar_operations
  // 65 After x86.isel.x86_select_instructions
  // 66 After x86.strength_reduction.x86_strength_reduce
  // 67 After isel.llvm2mir.llvm2mir
  // 68 After isel.infinite_loops.end_infinite_loops
  // 69 After isel.partial_libcalls.partially_inline_libcalls
  // 70 After isel.memcmp.expand_memcmp
  // 71 After isel.tail_returns.duplicate_returns_for_tail_calls
  // 72 After isel.lower_memops.lower_memory_intrinsics
  // 73 After isel.masked_memory.expand_masked_memory
  // 74 After x86.isel.vector_legalize.legalize_x86_vectors
  // 75 After isel.unread_loads.remove_unread_loads
  // 76 After isel.cse.cse_constants
  // 77 After x86.isel.lower_switch.lower_x86_switches
  // 78 After x86.isel.lower_generic.lower_x86_mir
  // 79 After isel.generic_rewrite.rewrite_generic_mir
  // 80 After isel.wide_integers.lower_wide_integers
  // 81 After x86.isel.lower_selects.lower_x86_selects
  // 82 After x86.isel.branch_conditions.split_x86_conditions
  // 83 After x86.isel.abi_phases.plan_x86_abi
  // 84 After isel.legalize.legalize_scalar_types
  // 85 After x86.isel.abi_phases.materialize_x86_abi
  // 86 After isel.legalize.legalize_scalar_operations
  // 87 After x86.isel.x86_select_instructions
  // 88 After x86.strength_reduction.x86_strength_reduce
  // 89 After isel.llvm2mir.llvm2mir
  // 90 After isel.infinite_loops.end_infinite_loops
  // 91 After isel.partial_libcalls.partially_inline_libcalls
  // 92 After isel.memcmp.expand_memcmp
  // 93 After isel.tail_returns.duplicate_returns_for_tail_calls
  // 94 After isel.lower_memops.lower_memory_intrinsics
  // 95 After isel.masked_memory.expand_masked_memory
  // 96 After x86.isel.vector_legalize.legalize_x86_vectors
  // 97 After isel.unread_loads.remove_unread_loads
  // 98 After isel.cse.cse_constants
  // 99 After x86.isel.lower_switch.lower_x86_switches
  // 100 After x86.isel.lower_generic.lower_x86_mir
  // 101 After isel.generic_rewrite.rewrite_generic_mir
  // 102 After isel.wide_integers.lower_wide_integers
  // 103 After x86.isel.lower_selects.lower_x86_selects
  // 104 After x86.isel.branch_conditions.split_x86_conditions
  // 105 After x86.isel.abi_phases.plan_x86_abi
  // 106 After isel.legalize.legalize_scalar_types
  // 107 After x86.isel.abi_phases.materialize_x86_abi
  // 108 After isel.legalize.legalize_scalar_operations
  // 109 After x86.isel.x86_select_instructions
  // 110 After x86.strength_reduction.x86_strength_reduce
  // 111 After isel.llvm2mir.llvm2mir
  // 112 After isel.infinite_loops.end_infinite_loops
  // 113 After isel.partial_libcalls.partially_inline_libcalls
  // 114 After isel.memcmp.expand_memcmp
  // 115 After isel.tail_returns.duplicate_returns_for_tail_calls
  // 116 After isel.lower_memops.lower_memory_intrinsics
  // 117 After isel.masked_memory.expand_masked_memory
  // 118 After x86.isel.vector_legalize.legalize_x86_vectors
  // 119 After isel.unread_loads.remove_unread_loads
  // 120 After isel.cse.cse_constants
  // 121 After x86.isel.lower_switch.lower_x86_switches
  // 122 After x86.isel.lower_generic.lower_x86_mir
  // 123 After isel.generic_rewrite.rewrite_generic_mir
  // 124 After isel.wide_integers.lower_wide_integers
  // 125 After x86.isel.lower_selects.lower_x86_selects
  // 126 After x86.isel.branch_conditions.split_x86_conditions
  // 127 After x86.isel.abi_phases.plan_x86_abi
  // 128 After isel.legalize.legalize_scalar_types
  // 129 After x86.isel.abi_phases.materialize_x86_abi
  // 130 After isel.legalize.legalize_scalar_operations
  // 131 After x86.isel.x86_select_instructions
