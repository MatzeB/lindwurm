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
