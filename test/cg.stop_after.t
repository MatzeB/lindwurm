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
  # 8 After x86.isel.abi_phases.plan_x86_abi
  # 9 After isel.legalize.legalize_scalar_types
  # 10 After x86.isel.abi_phases.materialize_x86_abi
  # 11 After isel.legalize.legalize_scalar_operations
  # 12 After x86.isel.x86_select_instructions
  # 13 After x86.strength_reduction.x86_strength_reduce
  # 14 After isel.llvm2mir.llvm2mir
  # 15 After isel.lower_memops.lower_memory_intrinsics
  # 16 After x86.isel.vector_legalize.legalize_x86_vectors
  # 17 After x86.isel.lower_switch.lower_x86_switches
  # 18 After x86.isel.lower_generic.lower_x86_mir
  # 19 After isel.generic_rewrite.rewrite_generic_mir
  # 20 After x86.isel.lower_selects.lower_x86_selects
  # 21 After x86.isel.abi_phases.plan_x86_abi
  # 22 After isel.legalize.legalize_scalar_types
  # 23 After x86.isel.abi_phases.materialize_x86_abi
  # 24 After isel.legalize.legalize_scalar_operations
  # 25 After x86.isel.x86_select_instructions
  # 26 After x86.strength_reduction.x86_strength_reduce
  # 27 After isel.llvm2mir.llvm2mir
  # 28 After isel.lower_memops.lower_memory_intrinsics
  # 29 After x86.isel.vector_legalize.legalize_x86_vectors
  # 30 After x86.isel.lower_switch.lower_x86_switches
  # 31 After x86.isel.lower_generic.lower_x86_mir
  # 32 After isel.generic_rewrite.rewrite_generic_mir
  # 33 After x86.isel.lower_selects.lower_x86_selects
  # 34 After x86.isel.abi_phases.plan_x86_abi
  # 35 After isel.legalize.legalize_scalar_types
  # 36 After x86.isel.abi_phases.materialize_x86_abi
  # 37 After isel.legalize.legalize_scalar_operations
  # 38 After x86.isel.x86_select_instructions
  # 39 After x86.strength_reduction.x86_strength_reduce
  # 40 After isel.llvm2mir.llvm2mir
  # 41 After isel.lower_memops.lower_memory_intrinsics
  # 42 After x86.isel.vector_legalize.legalize_x86_vectors
  # 43 After x86.isel.lower_switch.lower_x86_switches
  # 44 After x86.isel.lower_generic.lower_x86_mir
  # 45 After isel.generic_rewrite.rewrite_generic_mir
  # 46 After x86.isel.lower_selects.lower_x86_selects
  # 47 After x86.isel.abi_phases.plan_x86_abi
  # 48 After isel.legalize.legalize_scalar_types
  # 49 After x86.isel.abi_phases.materialize_x86_abi
  # 50 After isel.legalize.legalize_scalar_operations
  # 51 After x86.isel.x86_select_instructions
  # 52 After x86.strength_reduction.x86_strength_reduce
  # 53 After isel.llvm2mir.llvm2mir
  # 54 After isel.lower_memops.lower_memory_intrinsics
  # 55 After x86.isel.vector_legalize.legalize_x86_vectors
  # 56 After x86.isel.lower_switch.lower_x86_switches
  # 57 After x86.isel.lower_generic.lower_x86_mir
  # 58 After isel.generic_rewrite.rewrite_generic_mir
  # 59 After x86.isel.lower_selects.lower_x86_selects
  # 60 After x86.isel.abi_phases.plan_x86_abi
  # 61 After isel.legalize.legalize_scalar_types
  # 62 After x86.isel.abi_phases.materialize_x86_abi
  # 63 After isel.legalize.legalize_scalar_operations
  # 64 After x86.isel.x86_select_instructions
  # 65 After x86.strength_reduction.x86_strength_reduce
  # 66 After isel.llvm2mir.llvm2mir
  # 67 After isel.lower_memops.lower_memory_intrinsics
  # 68 After x86.isel.vector_legalize.legalize_x86_vectors
  # 69 After x86.isel.lower_switch.lower_x86_switches
  # 70 After x86.isel.lower_generic.lower_x86_mir
  # 71 After isel.generic_rewrite.rewrite_generic_mir
  # 72 After x86.isel.lower_selects.lower_x86_selects
  # 73 After x86.isel.abi_phases.plan_x86_abi
  # 74 After isel.legalize.legalize_scalar_types
  # 75 After x86.isel.abi_phases.materialize_x86_abi
  # 76 After isel.legalize.legalize_scalar_operations
  # 77 After x86.isel.x86_select_instructions
