  $ export PYTHONPATH=${TESTDIR}/../..

  $ python -m llvm_parse.parser ${TESTDIR}/simple.ll | sed -Ee 's/id=[0-9]+/id=XXX/g'
  define i32 @add_two(i32 %a0, i32 %a1) {
  0:
    %res = add i32 %a0, %a1
    ret i32 %res
  }

