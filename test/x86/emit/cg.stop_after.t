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
  // 2 After isel.lower_memops.lower_memory_intrinsics
  // 3 After isel.masked_memory.expand_masked_memory
  // 4 After x86.isel.vector_legalize.legalize_x86_vectors
  // 5 After isel.cse.cse_constants
  // 6 After x86.isel.lower_switch.lower_x86_switches
  // 7 After x86.isel.lower_generic.lower_x86_mir
  // 8 After isel.generic_rewrite.rewrite_generic_mir
  // 9 After x86.isel.lower_selects.lower_x86_selects
  // 10 After x86.isel.branch_conditions.split_x86_conditions
  // 11 After x86.isel.abi_phases.plan_x86_abi
  // 12 After isel.legalize.legalize_scalar_types
  // 13 After x86.isel.abi_phases.materialize_x86_abi
  // 14 After isel.legalize.legalize_scalar_operations
  // 15 After x86.isel.x86_select_instructions
  // 16 After x86.strength_reduction.x86_strength_reduce
  // 17 After isel.llvm2mir.llvm2mir
  // 18 After isel.lower_memops.lower_memory_intrinsics
  // 19 After isel.masked_memory.expand_masked_memory
  // 20 After x86.isel.vector_legalize.legalize_x86_vectors
  // 21 After isel.cse.cse_constants
  // 22 After x86.isel.lower_switch.lower_x86_switches
  // 23 After x86.isel.lower_generic.lower_x86_mir
  // 24 After isel.generic_rewrite.rewrite_generic_mir
  // 25 After x86.isel.lower_selects.lower_x86_selects
  // 26 After x86.isel.branch_conditions.split_x86_conditions
  // 27 After x86.isel.abi_phases.plan_x86_abi
  // 28 After isel.legalize.legalize_scalar_types
  // 29 After x86.isel.abi_phases.materialize_x86_abi
  // 30 After isel.legalize.legalize_scalar_operations
  // 31 After x86.isel.x86_select_instructions
  // 32 After x86.strength_reduction.x86_strength_reduce
  // 33 After isel.llvm2mir.llvm2mir
  // 34 After isel.lower_memops.lower_memory_intrinsics
  // 35 After isel.masked_memory.expand_masked_memory
  // 36 After x86.isel.vector_legalize.legalize_x86_vectors
  // 37 After isel.cse.cse_constants
  // 38 After x86.isel.lower_switch.lower_x86_switches
  // 39 After x86.isel.lower_generic.lower_x86_mir
  // 40 After isel.generic_rewrite.rewrite_generic_mir
  // 41 After x86.isel.lower_selects.lower_x86_selects
  // 42 After x86.isel.branch_conditions.split_x86_conditions
  // 43 After x86.isel.abi_phases.plan_x86_abi
  // 44 After isel.legalize.legalize_scalar_types
  // 45 After x86.isel.abi_phases.materialize_x86_abi
  // 46 After isel.legalize.legalize_scalar_operations
  // 47 After x86.isel.x86_select_instructions
  // 48 After x86.strength_reduction.x86_strength_reduce
  // 49 After isel.llvm2mir.llvm2mir
  // 50 After isel.lower_memops.lower_memory_intrinsics
  // 51 After isel.masked_memory.expand_masked_memory
  // 52 After x86.isel.vector_legalize.legalize_x86_vectors
  // 53 After isel.cse.cse_constants
  // 54 After x86.isel.lower_switch.lower_x86_switches
  // 55 After x86.isel.lower_generic.lower_x86_mir
  // 56 After isel.generic_rewrite.rewrite_generic_mir
  // 57 After x86.isel.lower_selects.lower_x86_selects
  // 58 After x86.isel.branch_conditions.split_x86_conditions
  // 59 After x86.isel.abi_phases.plan_x86_abi
  // 60 After isel.legalize.legalize_scalar_types
  // 61 After x86.isel.abi_phases.materialize_x86_abi
  // 62 After isel.legalize.legalize_scalar_operations
  // 63 After x86.isel.x86_select_instructions
  // 64 After x86.strength_reduction.x86_strength_reduce
  // 65 After isel.llvm2mir.llvm2mir
  // 66 After isel.lower_memops.lower_memory_intrinsics
  // 67 After isel.masked_memory.expand_masked_memory
  // 68 After x86.isel.vector_legalize.legalize_x86_vectors
  // 69 After isel.cse.cse_constants
  // 70 After x86.isel.lower_switch.lower_x86_switches
  // 71 After x86.isel.lower_generic.lower_x86_mir
  // 72 After isel.generic_rewrite.rewrite_generic_mir
  // 73 After x86.isel.lower_selects.lower_x86_selects
  // 74 After x86.isel.branch_conditions.split_x86_conditions
  // 75 After x86.isel.abi_phases.plan_x86_abi
  // 76 After isel.legalize.legalize_scalar_types
  // 77 After x86.isel.abi_phases.materialize_x86_abi
  // 78 After isel.legalize.legalize_scalar_operations
  // 79 After x86.isel.x86_select_instructions
  // 80 After x86.strength_reduction.x86_strength_reduce
  // 81 After isel.llvm2mir.llvm2mir
  // 82 After isel.lower_memops.lower_memory_intrinsics
  // 83 After isel.masked_memory.expand_masked_memory
  // 84 After x86.isel.vector_legalize.legalize_x86_vectors
  // 85 After isel.cse.cse_constants
  // 86 After x86.isel.lower_switch.lower_x86_switches
  // 87 After x86.isel.lower_generic.lower_x86_mir
  // 88 After isel.generic_rewrite.rewrite_generic_mir
  // 89 After x86.isel.lower_selects.lower_x86_selects
  // 90 After x86.isel.branch_conditions.split_x86_conditions
  // 91 After x86.isel.abi_phases.plan_x86_abi
  // 92 After isel.legalize.legalize_scalar_types
  // 93 After x86.isel.abi_phases.materialize_x86_abi
  // 94 After isel.legalize.legalize_scalar_operations
  // 95 After x86.isel.x86_select_instructions
