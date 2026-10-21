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
  // 9 After isel.cse.cse_constants
  // 10 After x86.isel.lower_switch.lower_x86_switches
  // 11 After x86.isel.lower_generic.lower_x86_mir
  // 12 After isel.generic_rewrite.rewrite_generic_mir
  // 13 After isel.wide_integers.lower_wide_integers
  // 14 After x86.isel.lower_selects.lower_x86_selects
  // 15 After x86.isel.branch_conditions.split_x86_conditions
  // 16 After x86.isel.abi_phases.plan_x86_abi
  // 17 After isel.legalize.legalize_scalar_types
  // 18 After x86.isel.abi_phases.materialize_x86_abi
  // 19 After isel.legalize.legalize_scalar_operations
  // 20 After x86.isel.x86_select_instructions
  // 21 After x86.strength_reduction.x86_strength_reduce
  // 22 After isel.llvm2mir.llvm2mir
  // 23 After isel.infinite_loops.end_infinite_loops
  // 24 After isel.partial_libcalls.partially_inline_libcalls
  // 25 After isel.memcmp.expand_memcmp
  // 26 After isel.tail_returns.duplicate_returns_for_tail_calls
  // 27 After isel.lower_memops.lower_memory_intrinsics
  // 28 After isel.masked_memory.expand_masked_memory
  // 29 After x86.isel.vector_legalize.legalize_x86_vectors
  // 30 After isel.cse.cse_constants
  // 31 After x86.isel.lower_switch.lower_x86_switches
  // 32 After x86.isel.lower_generic.lower_x86_mir
  // 33 After isel.generic_rewrite.rewrite_generic_mir
  // 34 After isel.wide_integers.lower_wide_integers
  // 35 After x86.isel.lower_selects.lower_x86_selects
  // 36 After x86.isel.branch_conditions.split_x86_conditions
  // 37 After x86.isel.abi_phases.plan_x86_abi
  // 38 After isel.legalize.legalize_scalar_types
  // 39 After x86.isel.abi_phases.materialize_x86_abi
  // 40 After isel.legalize.legalize_scalar_operations
  // 41 After x86.isel.x86_select_instructions
  // 42 After x86.strength_reduction.x86_strength_reduce
  // 43 After isel.llvm2mir.llvm2mir
  // 44 After isel.infinite_loops.end_infinite_loops
  // 45 After isel.partial_libcalls.partially_inline_libcalls
  // 46 After isel.memcmp.expand_memcmp
  // 47 After isel.tail_returns.duplicate_returns_for_tail_calls
  // 48 After isel.lower_memops.lower_memory_intrinsics
  // 49 After isel.masked_memory.expand_masked_memory
  // 50 After x86.isel.vector_legalize.legalize_x86_vectors
  // 51 After isel.cse.cse_constants
  // 52 After x86.isel.lower_switch.lower_x86_switches
  // 53 After x86.isel.lower_generic.lower_x86_mir
  // 54 After isel.generic_rewrite.rewrite_generic_mir
  // 55 After isel.wide_integers.lower_wide_integers
  // 56 After x86.isel.lower_selects.lower_x86_selects
  // 57 After x86.isel.branch_conditions.split_x86_conditions
  // 58 After x86.isel.abi_phases.plan_x86_abi
  // 59 After isel.legalize.legalize_scalar_types
  // 60 After x86.isel.abi_phases.materialize_x86_abi
  // 61 After isel.legalize.legalize_scalar_operations
  // 62 After x86.isel.x86_select_instructions
  // 63 After x86.strength_reduction.x86_strength_reduce
  // 64 After isel.llvm2mir.llvm2mir
  // 65 After isel.infinite_loops.end_infinite_loops
  // 66 After isel.partial_libcalls.partially_inline_libcalls
  // 67 After isel.memcmp.expand_memcmp
  // 68 After isel.tail_returns.duplicate_returns_for_tail_calls
  // 69 After isel.lower_memops.lower_memory_intrinsics
  // 70 After isel.masked_memory.expand_masked_memory
  // 71 After x86.isel.vector_legalize.legalize_x86_vectors
  // 72 After isel.cse.cse_constants
  // 73 After x86.isel.lower_switch.lower_x86_switches
  // 74 After x86.isel.lower_generic.lower_x86_mir
  // 75 After isel.generic_rewrite.rewrite_generic_mir
  // 76 After isel.wide_integers.lower_wide_integers
  // 77 After x86.isel.lower_selects.lower_x86_selects
  // 78 After x86.isel.branch_conditions.split_x86_conditions
  // 79 After x86.isel.abi_phases.plan_x86_abi
  // 80 After isel.legalize.legalize_scalar_types
  // 81 After x86.isel.abi_phases.materialize_x86_abi
  // 82 After isel.legalize.legalize_scalar_operations
  // 83 After x86.isel.x86_select_instructions
  // 84 After x86.strength_reduction.x86_strength_reduce
  // 85 After isel.llvm2mir.llvm2mir
  // 86 After isel.infinite_loops.end_infinite_loops
  // 87 After isel.partial_libcalls.partially_inline_libcalls
  // 88 After isel.memcmp.expand_memcmp
  // 89 After isel.tail_returns.duplicate_returns_for_tail_calls
  // 90 After isel.lower_memops.lower_memory_intrinsics
  // 91 After isel.masked_memory.expand_masked_memory
  // 92 After x86.isel.vector_legalize.legalize_x86_vectors
  // 93 After isel.cse.cse_constants
  // 94 After x86.isel.lower_switch.lower_x86_switches
  // 95 After x86.isel.lower_generic.lower_x86_mir
  // 96 After isel.generic_rewrite.rewrite_generic_mir
  // 97 After isel.wide_integers.lower_wide_integers
  // 98 After x86.isel.lower_selects.lower_x86_selects
  // 99 After x86.isel.branch_conditions.split_x86_conditions
  // 100 After x86.isel.abi_phases.plan_x86_abi
  // 101 After isel.legalize.legalize_scalar_types
  // 102 After x86.isel.abi_phases.materialize_x86_abi
  // 103 After isel.legalize.legalize_scalar_operations
  // 104 After x86.isel.x86_select_instructions
  // 105 After x86.strength_reduction.x86_strength_reduce
  // 106 After isel.llvm2mir.llvm2mir
  // 107 After isel.infinite_loops.end_infinite_loops
  // 108 After isel.partial_libcalls.partially_inline_libcalls
  // 109 After isel.memcmp.expand_memcmp
  // 110 After isel.tail_returns.duplicate_returns_for_tail_calls
  // 111 After isel.lower_memops.lower_memory_intrinsics
  // 112 After isel.masked_memory.expand_masked_memory
  // 113 After x86.isel.vector_legalize.legalize_x86_vectors
  // 114 After isel.cse.cse_constants
  // 115 After x86.isel.lower_switch.lower_x86_switches
  // 116 After x86.isel.lower_generic.lower_x86_mir
  // 117 After isel.generic_rewrite.rewrite_generic_mir
  // 118 After isel.wide_integers.lower_wide_integers
  // 119 After x86.isel.lower_selects.lower_x86_selects
  // 120 After x86.isel.branch_conditions.split_x86_conditions
  // 121 After x86.isel.abi_phases.plan_x86_abi
  // 122 After isel.legalize.legalize_scalar_types
  // 123 After x86.isel.abi_phases.materialize_x86_abi
  // 124 After isel.legalize.legalize_scalar_operations
  // 125 After x86.isel.x86_select_instructions
