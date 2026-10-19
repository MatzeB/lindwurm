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
  // 4 After isel.tail_returns.duplicate_returns_for_tail_calls
  // 5 After isel.lower_memops.lower_memory_intrinsics
  // 6 After isel.masked_memory.expand_masked_memory
  // 7 After x86.isel.vector_legalize.legalize_x86_vectors
  // 8 After isel.cse.cse_constants
  // 9 After x86.isel.lower_switch.lower_x86_switches
  // 10 After x86.isel.lower_generic.lower_x86_mir
  // 11 After isel.generic_rewrite.rewrite_generic_mir
  // 12 After isel.wide_integers.lower_wide_integers
  // 13 After x86.isel.lower_selects.lower_x86_selects
  // 14 After x86.isel.branch_conditions.split_x86_conditions
  // 15 After x86.isel.abi_phases.plan_x86_abi
  // 16 After isel.legalize.legalize_scalar_types
  // 17 After x86.isel.abi_phases.materialize_x86_abi
  // 18 After isel.legalize.legalize_scalar_operations
  // 19 After x86.isel.x86_select_instructions
  // 20 After x86.strength_reduction.x86_strength_reduce
  // 21 After isel.llvm2mir.llvm2mir
  // 22 After isel.infinite_loops.end_infinite_loops
  // 23 After isel.partial_libcalls.partially_inline_libcalls
  // 24 After isel.tail_returns.duplicate_returns_for_tail_calls
  // 25 After isel.lower_memops.lower_memory_intrinsics
  // 26 After isel.masked_memory.expand_masked_memory
  // 27 After x86.isel.vector_legalize.legalize_x86_vectors
  // 28 After isel.cse.cse_constants
  // 29 After x86.isel.lower_switch.lower_x86_switches
  // 30 After x86.isel.lower_generic.lower_x86_mir
  // 31 After isel.generic_rewrite.rewrite_generic_mir
  // 32 After isel.wide_integers.lower_wide_integers
  // 33 After x86.isel.lower_selects.lower_x86_selects
  // 34 After x86.isel.branch_conditions.split_x86_conditions
  // 35 After x86.isel.abi_phases.plan_x86_abi
  // 36 After isel.legalize.legalize_scalar_types
  // 37 After x86.isel.abi_phases.materialize_x86_abi
  // 38 After isel.legalize.legalize_scalar_operations
  // 39 After x86.isel.x86_select_instructions
  // 40 After x86.strength_reduction.x86_strength_reduce
  // 41 After isel.llvm2mir.llvm2mir
  // 42 After isel.infinite_loops.end_infinite_loops
  // 43 After isel.partial_libcalls.partially_inline_libcalls
  // 44 After isel.tail_returns.duplicate_returns_for_tail_calls
  // 45 After isel.lower_memops.lower_memory_intrinsics
  // 46 After isel.masked_memory.expand_masked_memory
  // 47 After x86.isel.vector_legalize.legalize_x86_vectors
  // 48 After isel.cse.cse_constants
  // 49 After x86.isel.lower_switch.lower_x86_switches
  // 50 After x86.isel.lower_generic.lower_x86_mir
  // 51 After isel.generic_rewrite.rewrite_generic_mir
  // 52 After isel.wide_integers.lower_wide_integers
  // 53 After x86.isel.lower_selects.lower_x86_selects
  // 54 After x86.isel.branch_conditions.split_x86_conditions
  // 55 After x86.isel.abi_phases.plan_x86_abi
  // 56 After isel.legalize.legalize_scalar_types
  // 57 After x86.isel.abi_phases.materialize_x86_abi
  // 58 After isel.legalize.legalize_scalar_operations
  // 59 After x86.isel.x86_select_instructions
  // 60 After x86.strength_reduction.x86_strength_reduce
  // 61 After isel.llvm2mir.llvm2mir
  // 62 After isel.infinite_loops.end_infinite_loops
  // 63 After isel.partial_libcalls.partially_inline_libcalls
  // 64 After isel.tail_returns.duplicate_returns_for_tail_calls
  // 65 After isel.lower_memops.lower_memory_intrinsics
  // 66 After isel.masked_memory.expand_masked_memory
  // 67 After x86.isel.vector_legalize.legalize_x86_vectors
  // 68 After isel.cse.cse_constants
  // 69 After x86.isel.lower_switch.lower_x86_switches
  // 70 After x86.isel.lower_generic.lower_x86_mir
  // 71 After isel.generic_rewrite.rewrite_generic_mir
  // 72 After isel.wide_integers.lower_wide_integers
  // 73 After x86.isel.lower_selects.lower_x86_selects
  // 74 After x86.isel.branch_conditions.split_x86_conditions
  // 75 After x86.isel.abi_phases.plan_x86_abi
  // 76 After isel.legalize.legalize_scalar_types
  // 77 After x86.isel.abi_phases.materialize_x86_abi
  // 78 After isel.legalize.legalize_scalar_operations
  // 79 After x86.isel.x86_select_instructions
  // 80 After x86.strength_reduction.x86_strength_reduce
  // 81 After isel.llvm2mir.llvm2mir
  // 82 After isel.infinite_loops.end_infinite_loops
  // 83 After isel.partial_libcalls.partially_inline_libcalls
  // 84 After isel.tail_returns.duplicate_returns_for_tail_calls
  // 85 After isel.lower_memops.lower_memory_intrinsics
  // 86 After isel.masked_memory.expand_masked_memory
  // 87 After x86.isel.vector_legalize.legalize_x86_vectors
  // 88 After isel.cse.cse_constants
  // 89 After x86.isel.lower_switch.lower_x86_switches
  // 90 After x86.isel.lower_generic.lower_x86_mir
  // 91 After isel.generic_rewrite.rewrite_generic_mir
  // 92 After isel.wide_integers.lower_wide_integers
  // 93 After x86.isel.lower_selects.lower_x86_selects
  // 94 After x86.isel.branch_conditions.split_x86_conditions
  // 95 After x86.isel.abi_phases.plan_x86_abi
  // 96 After isel.legalize.legalize_scalar_types
  // 97 After x86.isel.abi_phases.materialize_x86_abi
  // 98 After isel.legalize.legalize_scalar_operations
  // 99 After x86.isel.x86_select_instructions
  // 100 After x86.strength_reduction.x86_strength_reduce
  // 101 After isel.llvm2mir.llvm2mir
  // 102 After isel.infinite_loops.end_infinite_loops
  // 103 After isel.partial_libcalls.partially_inline_libcalls
  // 104 After isel.tail_returns.duplicate_returns_for_tail_calls
  // 105 After isel.lower_memops.lower_memory_intrinsics
  // 106 After isel.masked_memory.expand_masked_memory
  // 107 After x86.isel.vector_legalize.legalize_x86_vectors
  // 108 After isel.cse.cse_constants
  // 109 After x86.isel.lower_switch.lower_x86_switches
  // 110 After x86.isel.lower_generic.lower_x86_mir
  // 111 After isel.generic_rewrite.rewrite_generic_mir
  // 112 After isel.wide_integers.lower_wide_integers
  // 113 After x86.isel.lower_selects.lower_x86_selects
  // 114 After x86.isel.branch_conditions.split_x86_conditions
  // 115 After x86.isel.abi_phases.plan_x86_abi
  // 116 After isel.legalize.legalize_scalar_types
  // 117 After x86.isel.abi_phases.materialize_x86_abi
  // 118 After isel.legalize.legalize_scalar_operations
  // 119 After x86.isel.x86_select_instructions
