Each endpoint writes verified MIR to the requested output, without emitting
assembly or globals. The MIR reader verifies it again after a roundtrip.

  $ PATH=${TESTDIR}/..:$PATH
  $ for pass in isel combine placement schedule critical-edges regalloc frame; do
  >   cg_test.py --stop-after=$pass -o stopped.mir ${TESTDIR}/isel_globals.ll || exit
  >   mir_test.py -o /dev/null stopped.mir || exit
  >   echo "$pass: verified"
  > done
  isel: verified
  combine: verified
  placement: verified
  schedule: verified
  critical-edges: verified
  regalloc: verified
  frame: verified

Without -o, the selected MIR goes to stdout. No later pass dumps appear even
with verbose mode enabled.

  $ cg_test.py --stop-after=isel -v ${TESTDIR}/lea.ll > stopped.mir 2> passes.txt
  $ grep '^mi_function' stopped.mir
  mi_function add_rr {
  mi_function add_imm {
  mi_function sub_imm {
  mi_function add_self {
  mi_function add_keeps_input {
  mi_function sub_flags_shared {
  $ grep '^# After' passes.txt
  # After instruction selection:
  # After instruction selection:
  # After instruction selection:
  # After instruction selection:
  # After instruction selection:
  # After instruction selection:
