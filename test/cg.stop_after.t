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
  # 3 After x86.isel.vector_legalize.legalize_x86_vectors
  # 4 After x86.isel.lower_switch.lower_x86_switches
  # 5 After x86.isel.lower_generic.lower_x86_mir
  # 6 After isel.generic_rewrite.rewrite_generic_mir
  # 7 After x86.isel.lower_selects.lower_x86_selects
  # 8 After x86.isel.branch_conditions.split_x86_conditions
  # 9 After x86.isel.abi_phases.plan_x86_abi
  # 10 After isel.legalize.legalize_scalar_types
  # 11 After x86.isel.abi_phases.materialize_x86_abi
  # 12 After isel.legalize.legalize_scalar_operations
  # 13 After x86.isel.x86_select_instructions
  # 14 After x86.strength_reduction.x86_strength_reduce
  # 15 After isel.llvm2mir.llvm2mir
  # 16 After isel.lower_memops.lower_memory_intrinsics
  # 17 After x86.isel.vector_legalize.legalize_x86_vectors
  # 18 After x86.isel.lower_switch.lower_x86_switches
  # 19 After x86.isel.lower_generic.lower_x86_mir
  # 20 After isel.generic_rewrite.rewrite_generic_mir
  # 21 After x86.isel.lower_selects.lower_x86_selects
  # 22 After x86.isel.branch_conditions.split_x86_conditions
  # 23 After x86.isel.abi_phases.plan_x86_abi
  # 24 After isel.legalize.legalize_scalar_types
  # 25 After x86.isel.abi_phases.materialize_x86_abi
  # 26 After isel.legalize.legalize_scalar_operations
  # 27 After x86.isel.x86_select_instructions
  # 28 After x86.strength_reduction.x86_strength_reduce
  # 29 After isel.llvm2mir.llvm2mir
  # 30 After isel.lower_memops.lower_memory_intrinsics
  # 31 After x86.isel.vector_legalize.legalize_x86_vectors
  # 32 After x86.isel.lower_switch.lower_x86_switches
  # 33 After x86.isel.lower_generic.lower_x86_mir
  # 34 After isel.generic_rewrite.rewrite_generic_mir
  # 35 After x86.isel.lower_selects.lower_x86_selects
  # 36 After x86.isel.branch_conditions.split_x86_conditions
  # 37 After x86.isel.abi_phases.plan_x86_abi
  # 38 After isel.legalize.legalize_scalar_types
  # 39 After x86.isel.abi_phases.materialize_x86_abi
  # 40 After isel.legalize.legalize_scalar_operations
  # 41 After x86.isel.x86_select_instructions
  # 42 After x86.strength_reduction.x86_strength_reduce
  # 43 After isel.llvm2mir.llvm2mir
  # 44 After isel.lower_memops.lower_memory_intrinsics
  # 45 After x86.isel.vector_legalize.legalize_x86_vectors
  # 46 After x86.isel.lower_switch.lower_x86_switches
  # 47 After x86.isel.lower_generic.lower_x86_mir
  # 48 After isel.generic_rewrite.rewrite_generic_mir
  # 49 After x86.isel.lower_selects.lower_x86_selects
  # 50 After x86.isel.branch_conditions.split_x86_conditions
  # 51 After x86.isel.abi_phases.plan_x86_abi
  # 52 After isel.legalize.legalize_scalar_types
  # 53 After x86.isel.abi_phases.materialize_x86_abi
  # 54 After isel.legalize.legalize_scalar_operations
  # 55 After x86.isel.x86_select_instructions
  # 56 After x86.strength_reduction.x86_strength_reduce
  # 57 After isel.llvm2mir.llvm2mir
  # 58 After isel.lower_memops.lower_memory_intrinsics
  # 59 After x86.isel.vector_legalize.legalize_x86_vectors
  # 60 After x86.isel.lower_switch.lower_x86_switches
  # 61 After x86.isel.lower_generic.lower_x86_mir
  # 62 After isel.generic_rewrite.rewrite_generic_mir
  # 63 After x86.isel.lower_selects.lower_x86_selects
  # 64 After x86.isel.branch_conditions.split_x86_conditions
  # 65 After x86.isel.abi_phases.plan_x86_abi
  # 66 After isel.legalize.legalize_scalar_types
  # 67 After x86.isel.abi_phases.materialize_x86_abi
  # 68 After isel.legalize.legalize_scalar_operations
  # 69 After x86.isel.x86_select_instructions
  # 70 After x86.strength_reduction.x86_strength_reduce
  # 71 After isel.llvm2mir.llvm2mir
  # 72 After isel.lower_memops.lower_memory_intrinsics
  # 73 After x86.isel.vector_legalize.legalize_x86_vectors
  # 74 After x86.isel.lower_switch.lower_x86_switches
  # 75 After x86.isel.lower_generic.lower_x86_mir
  # 76 After isel.generic_rewrite.rewrite_generic_mir
  # 77 After x86.isel.lower_selects.lower_x86_selects
  # 78 After x86.isel.branch_conditions.split_x86_conditions
  # 79 After x86.isel.abi_phases.plan_x86_abi
  # 80 After isel.legalize.legalize_scalar_types
  # 81 After x86.isel.abi_phases.materialize_x86_abi
  # 82 After isel.legalize.legalize_scalar_operations
  # 83 After x86.isel.x86_select_instructions
