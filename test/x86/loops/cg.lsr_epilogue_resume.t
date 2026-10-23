The vector epilogue counts on from the index its main loop stopped at, %j,
and addresses the column through the outer loop's pointer %lsr.iv2: nothing
is set up on entering it.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --stop-after x86_strength_reduce ${TESTDIR}/lsr_epilogue_resume.ll | sed -n '/^xmm:/,/^xmm.loopexit:/p'
  xmm:
    %j = phi i64 [%s, %xmm.ph], [%j.next, %xmm]
    %lsr.shl4 = shl i64 %j, 2
    %scevgep7 = getelementptr i8, ptr %lsr.iv2, i64 %lsr.shl4
    %wy = load <4 x float>, ptr %scevgep7, align 4
    %lsr.shl2 = shl i64 %j, 2
    %scevgep5 = getelementptr i8, ptr %colk, i64 %lsr.shl2
    %wx = load <4 x float>, ptr %scevgep5, align 4
    %mm = fmul <4 x float> %sp, %wx
    %rr = fadd <4 x float> %wy, %mm
    %lsr.shl3 = shl i64 %j, 2
    %scevgep6 = getelementptr i8, ptr %lsr.iv2, i64 %lsr.shl3
    store <4 x float> %rr, ptr %scevgep6, align 4
    %j.next = add i64 %j, 4
    %f = icmp eq i64 %lsr.shl1, %j.next
    br i1 %f, label %xmm.loopexit, label %xmm
  
  xmm.loopexit:
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null && grep -qw avx2 /proc/cpuinfo; then
  >   cg_test.py -o resume.s ${TESTDIR}/lsr_epilogue_resume.ll &&
  >   cc -w -o resume resume.s 2> /dev/null &&
  >   ./resume
  > fi
