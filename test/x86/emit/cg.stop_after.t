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
  // 3 After isel.lower_memops.lower_memory_intrinsics
  // 4 After isel.masked_memory.expand_masked_memory
  // 5 After x86.isel.vector_legalize.legalize_x86_vectors
  // 6 After isel.cse.cse_constants
  // 7 After x86.isel.lower_switch.lower_x86_switches
  // 8 After x86.isel.lower_generic.lower_x86_mir
  // 9 After isel.generic_rewrite.rewrite_generic_mir
  // 10 After x86.isel.lower_selects.lower_x86_selects
  // 11 After x86.isel.branch_conditions.split_x86_conditions
  // 12 After x86.isel.abi_phases.plan_x86_abi
  // 13 After isel.legalize.legalize_scalar_types
  // 14 After x86.isel.abi_phases.materialize_x86_abi
  // 15 After isel.legalize.legalize_scalar_operations
  // 16 After x86.isel.x86_select_instructions
  // 17 After x86.strength_reduction.x86_strength_reduce
  // 18 After isel.llvm2mir.llvm2mir
  // 19 After isel.infinite_loops.end_infinite_loops
  // 20 After isel.lower_memops.lower_memory_intrinsics
  // 21 After isel.masked_memory.expand_masked_memory
  // 22 After x86.isel.vector_legalize.legalize_x86_vectors
  // 23 After isel.cse.cse_constants
  // 24 After x86.isel.lower_switch.lower_x86_switches
  // 25 After x86.isel.lower_generic.lower_x86_mir
  // 26 After isel.generic_rewrite.rewrite_generic_mir
  // 27 After x86.isel.lower_selects.lower_x86_selects
  // 28 After x86.isel.branch_conditions.split_x86_conditions
  // 29 After x86.isel.abi_phases.plan_x86_abi
  // 30 After isel.legalize.legalize_scalar_types
  // 31 After x86.isel.abi_phases.materialize_x86_abi
  // 32 After isel.legalize.legalize_scalar_operations
  // 33 After x86.isel.x86_select_instructions
  // 34 After x86.strength_reduction.x86_strength_reduce
  // 35 After isel.llvm2mir.llvm2mir
  // 36 After isel.infinite_loops.end_infinite_loops
  // 37 After isel.lower_memops.lower_memory_intrinsics
  // 38 After isel.masked_memory.expand_masked_memory
  // 39 After x86.isel.vector_legalize.legalize_x86_vectors
  // 40 After isel.cse.cse_constants
  // 41 After x86.isel.lower_switch.lower_x86_switches
  // 42 After x86.isel.lower_generic.lower_x86_mir
  // 43 After isel.generic_rewrite.rewrite_generic_mir
  // 44 After x86.isel.lower_selects.lower_x86_selects
  // 45 After x86.isel.branch_conditions.split_x86_conditions
  // 46 After x86.isel.abi_phases.plan_x86_abi
  // 47 After isel.legalize.legalize_scalar_types
  // 48 After x86.isel.abi_phases.materialize_x86_abi
  // 49 After isel.legalize.legalize_scalar_operations
  // 50 After x86.isel.x86_select_instructions
  // 51 After x86.strength_reduction.x86_strength_reduce
  // 52 After isel.llvm2mir.llvm2mir
  // 53 After isel.infinite_loops.end_infinite_loops
  // 54 After isel.lower_memops.lower_memory_intrinsics
  // 55 After isel.masked_memory.expand_masked_memory
  // 56 After x86.isel.vector_legalize.legalize_x86_vectors
  // 57 After isel.cse.cse_constants
  // 58 After x86.isel.lower_switch.lower_x86_switches
  // 59 After x86.isel.lower_generic.lower_x86_mir
  // 60 After isel.generic_rewrite.rewrite_generic_mir
  // 61 After x86.isel.lower_selects.lower_x86_selects
  // 62 After x86.isel.branch_conditions.split_x86_conditions
  // 63 After x86.isel.abi_phases.plan_x86_abi
  // 64 After isel.legalize.legalize_scalar_types
  // 65 After x86.isel.abi_phases.materialize_x86_abi
  // 66 After isel.legalize.legalize_scalar_operations
  // 67 After x86.isel.x86_select_instructions
  // 68 After x86.strength_reduction.x86_strength_reduce
  // 69 After isel.llvm2mir.llvm2mir
  // 70 After isel.infinite_loops.end_infinite_loops
  // 71 After isel.lower_memops.lower_memory_intrinsics
  // 72 After isel.masked_memory.expand_masked_memory
  // 73 After x86.isel.vector_legalize.legalize_x86_vectors
  // 74 After isel.cse.cse_constants
  // 75 After x86.isel.lower_switch.lower_x86_switches
  // 76 After x86.isel.lower_generic.lower_x86_mir
  // 77 After isel.generic_rewrite.rewrite_generic_mir
  // 78 After x86.isel.lower_selects.lower_x86_selects
  // 79 After x86.isel.branch_conditions.split_x86_conditions
  // 80 After x86.isel.abi_phases.plan_x86_abi
  // 81 After isel.legalize.legalize_scalar_types
  // 82 After x86.isel.abi_phases.materialize_x86_abi
  // 83 After isel.legalize.legalize_scalar_operations
  // 84 After x86.isel.x86_select_instructions
  // 85 After x86.strength_reduction.x86_strength_reduce
  // 86 After isel.llvm2mir.llvm2mir
  // 87 After isel.infinite_loops.end_infinite_loops
  // 88 After isel.lower_memops.lower_memory_intrinsics
  // 89 After isel.masked_memory.expand_masked_memory
  // 90 After x86.isel.vector_legalize.legalize_x86_vectors
  // 91 After isel.cse.cse_constants
  // 92 After x86.isel.lower_switch.lower_x86_switches
  // 93 After x86.isel.lower_generic.lower_x86_mir
  // 94 After isel.generic_rewrite.rewrite_generic_mir
  // 95 After x86.isel.lower_selects.lower_x86_selects
  // 96 After x86.isel.branch_conditions.split_x86_conditions
  // 97 After x86.isel.abi_phases.plan_x86_abi
  // 98 After isel.legalize.legalize_scalar_types
  // 99 After x86.isel.abi_phases.materialize_x86_abi
  // 100 After isel.legalize.legalize_scalar_operations
  // 101 After x86.isel.x86_select_instructions
