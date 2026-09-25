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
  # 0 After x86.isel.x86_select_instructions
  # 1 After x86.isel.x86_select_instructions
  # 2 After x86.isel.x86_select_instructions
  # 3 After x86.isel.x86_select_instructions
  # 4 After x86.isel.x86_select_instructions
  # 5 After x86.isel.x86_select_instructions
