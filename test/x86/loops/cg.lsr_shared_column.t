The main loop and the epilogue address column k through the phi
%lsr.iv1 that the search loop left the outer loop, at offsets 4 and 36:
the outer loop carries one pointer for column k, not a second one past
the main loop's halves.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --stop-after x86_strength_reduce ${TESTDIR}/lsr_shared_column.ll > lsr.ll
  $ sed -n '/^define void @dgefa/,/^}/p' lsr.ll | sed -n '/^outer:/,/^ *%k = /p' | grep phi
    %lsr.iv6 = phi ptr [%scevgep16, %outer.latch], [%scevgep15, %entry]
    %lsr.iv4 = phi ptr [%scevgep7, %outer.latch], [%scevgep6, %entry]
    %lsr.iv2 = phi i64 [%lsr.iv.next1, %outer.latch], [99, %entry]
    %lsr.iv1 = phi ptr [%scevgep, %outer.latch], [@a, %entry]
    %k = phi i64 [0, %entry], [%k.next, %outer.latch]
  $ sed -n '/^ymm:/,/^ymm.done:/p;/^xmm:/,/^xmm.loopexit:/p' lsr.ll
  ymm:
    %lsr.iv3 = phi i64 [%lsr.iv.next2, %ymm], [0, %ymm.preheader]
    %scevgep11 = getelementptr i8, ptr %lsr.iv5, i64 %lsr.iv3
    %scevgep12 = getelementptr i8, ptr %scevgep11, i64 -32
    %vy = load <8 x float>, ptr %scevgep12, align 4
    %vy2 = load <8 x float>, ptr %scevgep11, align 4
    %scevgep3 = getelementptr i8, ptr %lsr.iv1, i64 %lsr.iv3
    %scevgep4 = getelementptr i8, ptr %scevgep3, i64 4
    %vx = load <8 x float>, ptr %scevgep4, align 4
    %scevgep5 = getelementptr i8, ptr %scevgep3, i64 36
    %vx2 = load <8 x float>, ptr %scevgep5, align 4
    %mx = fmul <8 x float> %sp, %vx
    %mx2 = fmul <8 x float> %sp, %vx2
    %r = fadd <8 x float> %vy, %mx
    %r2 = fadd <8 x float> %vy2, %mx2
    %scevgep9 = getelementptr i8, ptr %lsr.iv5, i64 %lsr.iv3
    %scevgep10 = getelementptr i8, ptr %scevgep9, i64 -32
    store <8 x float> %r, ptr %scevgep10, align 4
    store <8 x float> %r2, ptr %scevgep9, align 4
    %lsr.iv.next2 = add i64 %lsr.iv3, 64
    %e = icmp eq i64 %lsr.shl1, %lsr.iv.next2
    br i1 %e, label %ymm.done, label %ymm
  
  ymm.done:
  xmm:
    %l = phi i64 [%s, %xmm.ph], [%l.next, %xmm]
    %lsr.shl4 = shl i64 %l, 2
    %scevgep19 = getelementptr i8, ptr %lsr.iv7, i64 %lsr.shl4
    %wy = load <4 x float>, ptr %scevgep19, align 4
    %lsr.shl3 = shl i64 %l, 2
    %scevgep13 = getelementptr i8, ptr %lsr.iv1, i64 %lsr.shl3
    %scevgep14 = getelementptr i8, ptr %scevgep13, i64 4
    %wx = load <4 x float>, ptr %scevgep14, align 4
    %mm = fmul <4 x float> %sp4, %wx
    %rr = fadd <4 x float> %wy, %mm
    %scevgep18 = getelementptr i8, ptr %lsr.iv7, i64 %lsr.shl3
    store <4 x float> %rr, ptr %scevgep18, align 4
    %l.next = add i64 %l, 4
    %f = icmp eq i64 %lsr.shl2, %l.next
    br i1 %f, label %xmm.loopexit, label %xmm
  
  xmm.loopexit:
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null && grep -qw avx2 /proc/cpuinfo; then
  >   cg_test.py -o column.s ${TESTDIR}/lsr_shared_column.ll &&
  >   cc -w -o column column.s 2> /dev/null &&
  >   ./column
  > fi
