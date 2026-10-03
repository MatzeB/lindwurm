Each endpoint writes verified MIR to the requested output, without emitting
assembly or globals. The MIR reader verifies it again after a roundtrip.

  $ PATH=${TESTDIR}/..:$PATH
  $ for pass in x86.isel.x86_select_instructions x86.combine.x86_combine x86.passes.x86_split_critical_edges x86.passes.x86_place_operations x86.passes.x86_schedule x86.regalloc.x86_allocate_registers x86.frame.x86_layout_frame; do
  >   cg_test.py --stop-after=$pass -o stopped.mir ${TESTDIR}/isel_globals.ll || exit
  >   mir_test.py -o /dev/null stopped.mir || exit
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

  $ cg_test.py --stop-after=x86.isel.x86_select_instructions -v ${TESTDIR}/lea.ll > stopped.mir 2> passes.txt
  $ grep '^mi_function' stopped.mir
  mi_function add_rr {
  mi_function add_imm {
  mi_function sub_imm {
  mi_function add_self {
  mi_function add_keeps_input {
  mi_function sub_flags_shared {
  $ grep '^# [0-9]* After' passes.txt
  # 0 After x86.strength_reduction.x86_strength_reduce
  # 1 After isel.llvm2mir.llvm2mir
  # 2 After isel.lower_memops.lower_memory_intrinsics
  # 3 After isel.masked_memory.expand_masked_memory
  # 4 After x86.isel.vector_legalize.legalize_x86_vectors
  # 5 After x86.isel.lower_switch.lower_x86_switches
  # 6 After x86.isel.lower_generic.lower_x86_mir
  # 7 After isel.generic_rewrite.rewrite_generic_mir
  # 8 After x86.isel.lower_selects.lower_x86_selects
  # 9 After x86.isel.branch_conditions.split_x86_conditions
  # 10 After x86.isel.abi_phases.plan_x86_abi
  # 11 After isel.legalize.legalize_scalar_types
  # 12 After x86.isel.abi_phases.materialize_x86_abi
  # 13 After isel.legalize.legalize_scalar_operations
  # 14 After x86.isel.x86_select_instructions
  # 15 After x86.strength_reduction.x86_strength_reduce
  # 16 After isel.llvm2mir.llvm2mir
  # 17 After isel.lower_memops.lower_memory_intrinsics
  # 18 After isel.masked_memory.expand_masked_memory
  # 19 After x86.isel.vector_legalize.legalize_x86_vectors
  # 20 After x86.isel.lower_switch.lower_x86_switches
  # 21 After x86.isel.lower_generic.lower_x86_mir
  # 22 After isel.generic_rewrite.rewrite_generic_mir
  # 23 After x86.isel.lower_selects.lower_x86_selects
  # 24 After x86.isel.branch_conditions.split_x86_conditions
  # 25 After x86.isel.abi_phases.plan_x86_abi
  # 26 After isel.legalize.legalize_scalar_types
  # 27 After x86.isel.abi_phases.materialize_x86_abi
  # 28 After isel.legalize.legalize_scalar_operations
  # 29 After x86.isel.x86_select_instructions
  # 30 After x86.strength_reduction.x86_strength_reduce
  # 31 After isel.llvm2mir.llvm2mir
  # 32 After isel.lower_memops.lower_memory_intrinsics
  # 33 After isel.masked_memory.expand_masked_memory
  # 34 After x86.isel.vector_legalize.legalize_x86_vectors
  # 35 After x86.isel.lower_switch.lower_x86_switches
  # 36 After x86.isel.lower_generic.lower_x86_mir
  # 37 After isel.generic_rewrite.rewrite_generic_mir
  # 38 After x86.isel.lower_selects.lower_x86_selects
  # 39 After x86.isel.branch_conditions.split_x86_conditions
  # 40 After x86.isel.abi_phases.plan_x86_abi
  # 41 After isel.legalize.legalize_scalar_types
  # 42 After x86.isel.abi_phases.materialize_x86_abi
  # 43 After isel.legalize.legalize_scalar_operations
  # 44 After x86.isel.x86_select_instructions
  # 45 After x86.strength_reduction.x86_strength_reduce
  # 46 After isel.llvm2mir.llvm2mir
  # 47 After isel.lower_memops.lower_memory_intrinsics
  # 48 After isel.masked_memory.expand_masked_memory
  # 49 After x86.isel.vector_legalize.legalize_x86_vectors
  # 50 After x86.isel.lower_switch.lower_x86_switches
  # 51 After x86.isel.lower_generic.lower_x86_mir
  # 52 After isel.generic_rewrite.rewrite_generic_mir
  # 53 After x86.isel.lower_selects.lower_x86_selects
  # 54 After x86.isel.branch_conditions.split_x86_conditions
  # 55 After x86.isel.abi_phases.plan_x86_abi
  # 56 After isel.legalize.legalize_scalar_types
  # 57 After x86.isel.abi_phases.materialize_x86_abi
  # 58 After isel.legalize.legalize_scalar_operations
  # 59 After x86.isel.x86_select_instructions
  # 60 After x86.strength_reduction.x86_strength_reduce
  # 61 After isel.llvm2mir.llvm2mir
  # 62 After isel.lower_memops.lower_memory_intrinsics
  # 63 After isel.masked_memory.expand_masked_memory
  # 64 After x86.isel.vector_legalize.legalize_x86_vectors
  # 65 After x86.isel.lower_switch.lower_x86_switches
  # 66 After x86.isel.lower_generic.lower_x86_mir
  # 67 After isel.generic_rewrite.rewrite_generic_mir
  # 68 After x86.isel.lower_selects.lower_x86_selects
  # 69 After x86.isel.branch_conditions.split_x86_conditions
  # 70 After x86.isel.abi_phases.plan_x86_abi
  # 71 After isel.legalize.legalize_scalar_types
  # 72 After x86.isel.abi_phases.materialize_x86_abi
  # 73 After isel.legalize.legalize_scalar_operations
  # 74 After x86.isel.x86_select_instructions
  # 75 After x86.strength_reduction.x86_strength_reduce
  # 76 After isel.llvm2mir.llvm2mir
  # 77 After isel.lower_memops.lower_memory_intrinsics
  # 78 After isel.masked_memory.expand_masked_memory
  # 79 After x86.isel.vector_legalize.legalize_x86_vectors
  # 80 After x86.isel.lower_switch.lower_x86_switches
  # 81 After x86.isel.lower_generic.lower_x86_mir
  # 82 After isel.generic_rewrite.rewrite_generic_mir
  # 83 After x86.isel.lower_selects.lower_x86_selects
  # 84 After x86.isel.branch_conditions.split_x86_conditions
  # 85 After x86.isel.abi_phases.plan_x86_abi
  # 86 After isel.legalize.legalize_scalar_types
  # 87 After x86.isel.abi_phases.materialize_x86_abi
  # 88 After isel.legalize.legalize_scalar_operations
  # 89 After x86.isel.x86_select_instructions
