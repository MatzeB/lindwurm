An exit test joined with another by `or` or `and` reads the incremented
counter, which the exit blocks read as well; `skip_equal`'s compare of the
counter before its increment stays one.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --stop-after x86_strength_reduce ${TESTDIR}/lsr_joined_exit.ll | grep -E 'lsr\.iv\.next|%(end|more|stop|go|index|r|inside|keep) ='
    %lsr.iv = phi i64 [%lsr.iv.next, %loop], [-4, %entry]
    %lsr.iv.next = add i64 %lsr.iv, 4
    %end = icmp eq i64 %lsr.iv.next, 60
    %stop = or i1 %any, %end
    %index = add i64 %lsr.iv.next, %lane
    %r = phi i64 [%index, %found], [-1, %exit]
    %end = icmp eq i64 %i.next, 64
    %stop = or i1 %any, %end
    %r = phi double [%value, %found], [-1.000000e+00, %exit]
    %lsr.iv = phi i64 [%lsr.iv.next, %loop], [-1, %entry]
    %lsr.iv.next = add i64 %lsr.iv, 1
    %more = icmp ne i64 %lsr.iv.next, 63
    %go = and i1 %below, %more
    %r = select i1 %below, i64 -1, i64 %lsr.iv.next
    %inside = icmp slt i64 %i, %to
    %keep = and i1 %inside, %same
    %lsr.iv = phi i64 [%lsr.iv.next, %search], [0, %fill.loopexit]
    %lsr.iv.next = add i64 %lsr.iv, 1
    %searched = icmp eq i64 %lsr.iv.next, 66
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null && grep -qw avx2 /proc/cpuinfo; then
  >   cg_test.py -o joined.s ${TESTDIR}/lsr_joined_exit.ll &&
  >   cc -w -o joined joined.s 2> /dev/null &&
  >   ./joined
  > fi
