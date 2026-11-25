OptimizeMax drops the maximum of an exit test only where the equality
leaves the loop (lsr_maximum_edge.ll): the first two lose their select,
@wrong_edge keeps it.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --stop-after x86_strength_reduce ${TESTDIR}/lsr_maximum_edge.ll | grep -E '^define|select|icmp|  br i1'
  define i8 @exit_on_eq(i8 %n) {
    %scmp = icmp sge i8 %next, %n
    br i1 %scmp, label %exit, label %loop
  define i8 @stay_on_ne(i8 %n) {
    %scmp = icmp slt i8 %next, %n
    br i1 %scmp, label %loop, label %exit
  define i8 @wrong_edge(i8 %n) {
    %cmp = icmp sgt i8 %n, 1
    %max = select i1 %cmp, i8 %n, i8 1
    %stop = icmp eq i8 %max, %next
    br i1 %stop, label %loop, label %exit
