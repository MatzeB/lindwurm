Explicit starts override the run list in the file header, whose output is
the reference here.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py ${TESTDIR}/pass_abs.mi > expected.mi
  $ cg_test.py --start-before=x86.isel.x86_select_instructions --stop-after=x86.isel.x86_select_instructions ${TESTDIR}/pass_abs.mi > selected.mi
  $ diff -u expected.mi selected.mi
  $ cg_test.py --start-after=isel.legalize.legalize_scalar_operations --stop-after=x86.isel.x86_select_instructions ${TESTDIR}/pass_abs.mi > selected.mi
  $ diff -u expected.mi selected.mi

Reprinting a capture runs no passes when the explicit list is empty.

  $ cg_test.py --run-pass= ${TESTDIR}/pass_call_extend.mi > reprinted.mi
  $ grep -v '^//' ${TESTDIR}/pass_call_extend.mi > input.mi
  $ diff -u input.mi reprinted.mi

Updates are produced by the driver: they insert the output block after each
function and leave every other line alone. Comparisons detect changes
literally, and a failed check leaves the file an update would write.

  $ sed '/^\/\/ ```output$/,/^\/\/ ```$/d' ${TESTDIR}/pass_abs.mi > update.mi
  $ cg_test.py --check update.mi; echo $?
  update.mi:18: @abs has no output block; use --update
  update.mi: output differs; see update.mi.err or use --update
  1
  $ cg_test.py --update update.mi
  update.mi:19: @abs: block added
  update.mi: updated
  $ cmp ${TESTDIR}/pass_abs.mi update.mi
  $ cg_test.py --update update.mi
  $ sed 's/^\/\/     x.RET64$/\/\/     x.RET32/' update.mi > changed.mi
  $ cg_test.py --check changed.mi; echo $?
  --- changed.mi:19-29 @abs expected
  +++ changed.mi.err:19-29 @abs actual
  @@ -22,7 +22,7 @@
   //     %9:x.eflags = x.TEST32rr %1:x.gr64<sub_32bit>, %1:x.gr64<sub_32bit>
   //     %10:x.gr64<sub_32bit>, %11:x.eflags = x.NEG32r %1:x.gr64<sub_32bit>
   //     %12:x.gr64<sub_32bit> = x.CMOV32rr [$x.sign, probabilities=(0x30000000, 0x50000000)] %9:x.eflags, %1:x.gr64<sub_32bit>, %10:x.gr64<sub_32bit>
  -//     x.RET32
  +//     x.RET64
   //     > ^exit %0, %12, %2, %3, %4, %5, %6, %7, %8
   //   ^exit(%13:state, %14:x.rax, %15:x.rsp, %16:x.rbx, %17:x.rbp, %18:x.r12, %19:x.r13, %20:x.r14, %21:x.r15):
   // }
  changed.mi: output differs; see changed.mi.err or use --update
  1
  $ cmp ${TESTDIR}/pass_abs.mi changed.mi.err
  $ cg_test.py --check changed.mi.err

The preamble and postamble are tracked only on request, and from then on
because their blocks are there.

  $ cg_test.py --update --preamble update.mi
  update.mi:9: preamble: block added
  update.mi: updated
  $ sed -n '/```preamble/,/^\/\/ ```$/p' update.mi
  // ```preamble
  // target triple = "x86_64-unknown-linux-gnu"
  // target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
  // data {
  // declare i32 @abs(i32)
  // }
  // x = import x86
  // ```
  $ cg_test.py --check update.mi
  $ cg_test.py --preamble update.mi 2>&1 | tail -n 1
  cg_test.py: error: --preamble/--postamble require --check or --update

Capturing to a `.mi` path produces a directly runnable input file.

  $ cg_test.py --capture --stop-before=x86.isel.x86_select_instructions ${TESTDIR}/pass_abs.ll > captured.mi
  $ head -n 1 captured.mi
  // RUN: --run-pass=x86.isel.x86_select_instructions
  $ cg_test.py captured.mi > selected.mi
  $ diff -u expected.mi selected.mi
  $ grep -E 'start_before|start_occurrence' captured.mi || :

Explicit pass lists override start options in headers, and starts override
other header starts.

  $ sed '1c// RUN: --start-before=x86.isel.x86_select_instructions' captured.mi > start.mi
  $ cg_test.py --run-pass=x86.isel.x86_select_instructions start.mi > selected.mi
  $ diff -u expected.mi selected.mi
  $ sed '1c// RUN: --start-after=isel.legalize.legalize_scalar_operations' captured.mi > start.mi
  $ cg_test.py --start-before=x86.isel.x86_select_instructions --stop-after=x86.isel.x86_select_instructions start.mi > selected.mi
  $ diff -u expected.mi selected.mi

The old extension is rejected explicitly instead of being treated as LLVM IR.

  $ cp ${TESTDIR}/pass_abs.mi old.mir
  $ cg_test.py old.mir 2>&1 | tail -n 1; echo ${PIPESTATUS[0]}
  cg_test.py: error: old.mir: .mir is reserved for LLVM MIR; rename llparse MIR text files to .mi
  2
