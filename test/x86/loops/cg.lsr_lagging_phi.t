A phi one iteration behind another, with debug records on both: the
records keep nothing alive, so the lagging phi goes with the address uses
it fed and the code is that of the module without them. The LLVM IR
verifier after strength reduction accepts the result.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --stop-after x86_strength_reduce ${TESTDIR}/lsr_lagging_phi.ll | sed -n '/^loop:/,/^$/p'
  loop:
    %lsr.iv = phi i64 [%lsr.iv.next, %loop], [0, %entry]
    %acc = phi <2 x i64> [zeroinitializer, %entry], [%acc.next, %loop]
    %last = phi <2 x i64> [zeroinitializer, %entry], [%v, %loop]
    %scevgep1 = getelementptr i8, ptr %src, i64 %lsr.iv
    %v = load <2 x i64>, ptr %scevgep1, align 1
    %mixed = xor <2 x i64> %acc, %last
    %acc.next = xor <2 x i64> %mixed, %v
    %scevgep = getelementptr i8, ptr %dst, i64 %lsr.iv
    store <2 x i64> %acc.next, ptr %scevgep, align 1
    %lsr.iv.next = add i64 %lsr.iv, 32
    %lsr.add = add i64 %lsr.iv.next, 32
    %done = icmp ugt i64 %lsr.add, %n
    br i1 %done, label %exit, label %loop
  
