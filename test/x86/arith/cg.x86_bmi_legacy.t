  $ PATH=${TESTDIR}/../../..:$PATH
  $ export PYTHONPATH=${TESTDIR}/../../..
  $ llvm-as ${TESTDIR}/x86_bmi_legacy.ll -o /dev/null
  $ python -m llvm_parse.parser ${TESTDIR}/x86_bmi_legacy.ll | grep -E 'declare .*llvm\.'
  declare i32 @llvm.pdep.i32(i32, i32)
  declare i32 @llvm.pext.i32(i32, i32)
  declare i64 @llvm.pext.i64(i64, i64)
  declare i64 @llvm.pdep.i64(i64, i64)
  $ cg_test.py --check-regalloc ${TESTDIR}/x86_bmi_legacy.ll -o bmi.s
  $ grep -E 'pdep|pext' bmi.s | sed 's/^[[:space:]]*//'
  pdepl	%esi, %edi, %eax
  pdepq	%rsi, %rdi, %rax
  pextl	%esi, %edi, %eax
  pextq	%rsi, %rdi, %rax
  pdepq	%rsi, %rdi, %rax
