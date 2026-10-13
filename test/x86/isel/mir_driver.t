Explicit starts override the run list in the file header.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --start-before=x86.isel.x86_select_instructions --stop-after=x86.isel.x86_select_instructions ${TESTDIR}/pass_abs.mi > selected.mi
  $ diff -u ${TESTDIR}/pass_abs.expected selected.mi
  $ cg_test.py --start-after=isel.legalize.legalize_scalar_operations --stop-after=x86.isel.x86_select_instructions ${TESTDIR}/pass_abs.mi > selected.mi
  $ diff -u ${TESTDIR}/pass_abs.expected selected.mi

Reprinting a capture runs no passes when the explicit list is empty.

  $ cg_test.py --run-pass= ${TESTDIR}/pass_call_extend.mi > reprinted.mi
  $ tail -n +2 ${TESTDIR}/pass_call_extend.mi > input.mi
  $ diff -u input.mi reprinted.mi

Updates are produced by the driver; comparisons detect changes literally.

  $ cp ${TESTDIR}/pass_abs.mi update.mi
  $ cg_test.py --update update.mi
  $ diff -u ${TESTDIR}/pass_abs.expected update.expected
  $ cg_test.py --check update.mi
  $ echo extra >> update.expected
  $ cg_test.py --check update.mi >/dev/null; echo $?
  1

Capturing to a `.mi` path produces a directly runnable input file.

  $ cg_test.py --capture --stop-before=x86.isel.x86_select_instructions ${TESTDIR}/pass_abs.ll > captured.mi
  $ head -n 1 captured.mi
  // RUN: --run-pass=x86.isel.x86_select_instructions
  $ cg_test.py captured.mi > selected.mi
  $ diff -u ${TESTDIR}/pass_abs.expected selected.mi
  $ grep -E 'start_before|start_occurrence' captured.mi || :

Explicit pass lists override start options in headers, and starts override
other header starts.

  $ sed '1c// RUN: --start-before=x86.isel.x86_select_instructions' captured.mi > start.mi
  $ cg_test.py --run-pass=x86.isel.x86_select_instructions start.mi > selected.mi
  $ diff -u ${TESTDIR}/pass_abs.expected selected.mi
  $ sed '1c// RUN: --start-after=isel.legalize.legalize_scalar_operations' captured.mi > start.mi
  $ cg_test.py --start-before=x86.isel.x86_select_instructions --stop-after=x86.isel.x86_select_instructions start.mi > selected.mi
  $ diff -u ${TESTDIR}/pass_abs.expected selected.mi

The old extension is rejected explicitly instead of being treated as LLVM IR.

  $ cp ${TESTDIR}/pass_abs.mi old.mir
  $ cg_test.py old.mir 2>&1 | tail -n 1; echo ${PIPESTATUS[0]}
  cg_test.py: error: old.mir: .mir is reserved for LLVM MIR; rename llparse MIR text files to .mi
  2
