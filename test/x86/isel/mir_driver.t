Explicit starts override the run list in the file header.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --start-before=x86.isel.x86_select_instructions --stop-after=x86.isel.x86_select_instructions ${TESTDIR}/pass_abs.mir > selected.mir
  $ diff -u ${TESTDIR}/pass_abs.expected selected.mir
  $ cg_test.py --start-after=isel.legalize.legalize_scalar_operations --stop-after=x86.isel.x86_select_instructions ${TESTDIR}/pass_abs.mir > selected.mir
  $ diff -u ${TESTDIR}/pass_abs.expected selected.mir

Reprinting a capture runs no passes when the explicit list is empty.

  $ cg_test.py --run-pass= ${TESTDIR}/pass_call_extend.mir > reprinted.mir
  $ tail -n +2 ${TESTDIR}/pass_call_extend.mir > input.mir
  $ diff -u input.mir reprinted.mir

Updates are produced by the driver; comparisons detect changes literally.

  $ cp ${TESTDIR}/pass_abs.mir update.mir
  $ cg_test.py --update update.mir
  $ diff -u ${TESTDIR}/pass_abs.expected update.expected
  $ cg_test.py --check update.mir
  $ echo extra >> update.expected
  $ cg_test.py --check update.mir >/dev/null; echo $?
  1

Capturing supplies a single-pass RUN header, even with a non-MIR extension.

  $ cg_test.py --capture --stop-before=x86.isel.x86_select_instructions ${TESTDIR}/pass_abs.ll > captured.data
  $ head -n 1 captured.data
  // RUN: --run-pass=x86.isel.x86_select_instructions
  $ cg_test.py captured.data > selected.mir
  $ diff -u ${TESTDIR}/pass_abs.expected selected.mir
  $ grep -E 'start_before|start_occurrence' captured.data || :

Explicit pass lists override start options in headers, and starts override
other header starts.

  $ sed '1c// RUN: --start-before=x86.isel.x86_select_instructions' captured.data > start.mir
  $ cg_test.py --run-pass=x86.isel.x86_select_instructions start.mir > selected.mir
  $ diff -u ${TESTDIR}/pass_abs.expected selected.mir
  $ sed '1c// RUN: --start-after=isel.legalize.legalize_scalar_operations' captured.data > start.mir
  $ cg_test.py --start-before=x86.isel.x86_select_instructions --stop-after=x86.isel.x86_select_instructions start.mir > selected.mir
  $ diff -u ${TESTDIR}/pass_abs.expected selected.mir
