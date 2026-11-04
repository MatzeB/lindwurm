Addresses at constant offsets into one global share the global as their
base. @strided keeps its counter and compares it as it is: every address is
@data plus the scaled counter, plus 8192 for b.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --stop-after x86_strength_reduce ${TESTDIR}/lsr_global_offsets.ll | sed -n '/^define void @strided/,/^}/p' | sed -n '/^loop:/,/^loop.loopexit:/p'
  loop:
    %i = phi i64 [%start, %preheader], [%i.next, %loop]
    %lsr.shl2 = shl i64 %i, 3
    %scevgep2 = getelementptr i8, ptr @data, i64 %lsr.shl2
    %scevgep3 = getelementptr i8, ptr %scevgep2, i64 8192
    %b = load double, ptr %scevgep3, align 8
    %lsr.shl1 = shl i64 %i, 3
    %scevgep1 = getelementptr i8, ptr @data, i64 %lsr.shl1
    %a = load double, ptr %scevgep1, align 8
    %sum = fadd double %a, %b
    %lsr.shl = shl i64 %i, 3
    %scevgep = getelementptr i8, ptr @data, i64 %lsr.shl
    store double %sum, ptr %scevgep, align 8
    %i.next = add i64 %i, %step
    %more = icmp slt i64 %i.next, 1024
    br i1 %more, label %loop, label %loop.loopexit
  
  loop.loopexit:

The kernels compute what a model of them does (lsr_global_offsets_check.ll).

  $ if [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null; then
  >   cg_test.py --check-regalloc -o kernels.s ${TESTDIR}/lsr_global_offsets.ll &&
  >   cg_test.py --check-regalloc -o check.s ${TESTDIR}/lsr_global_offsets_check.ll &&
  >   cc -w -o check kernels.s check.s &&
  >   ./check || echo "$? failed"
  > fi
