Keep the number of elements, the alignment that survives the stride, and
the volatile flag. Both new branches get weights in a profiled function.

  $ PATH=${TESTDIR}/../..:$PATH
  $ input=${TESTDIR}/../unit/aarch64_run/pattern.ll
  $ cg_test.py --stop-after=expand_memset_pattern "$input" > pattern.ll
  $ grep -E 'store volatile|branch_weights' pattern.ll
    br i1 %empty, label %bb.end, label %pattern, !prof !{!"branch_weights", i32 12, i32 20}
    store volatile i16 %x, ptr %dst, align 2
    br i1 %again, label %pattern, label %bb.end, !prof !{!"branch_weights", i32 124, i32 4}

A positive constant count enters the loop directly.

  $ sed 's/i64 %n, i1 true/i64 5, i1 true/' "$input" > five.ll
  $ cg_test.py --stop-after=expand_memset_pattern five.ll | grep -m1 '  br '
    br label %pattern
