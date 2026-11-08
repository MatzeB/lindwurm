  $ export PYTHONPATH=${TESTDIR}/../..

  $ python -m llvm_parse.parser ${TESTDIR}/../inputs/minimal.ll
  define i64 @foobar() {
  0:
    ret i64 42
  }

