Every operand needs exactly one incoming use entry with the correct index.
Audit the complete parser corpus, including global initializers, and exercise
constructors with one-shot iterables and repeated operands directly.

  $ PYTHONPATH=${TESTDIR}/../..:$PYTHONPATH
  $ export PYTHONPATH
  $ python3 ${TESTDIR}/check_llvm_uses.py $(find ${TESTDIR}/.. -path '*/unit' -prune -o -name '*.ll' -print | sort)
  Operand uses: OK

GEP uses must also be registered before forward references are resolved.
Here the defining block comes later in the file but dominates the GEP.

  $ cat > forward.ll <<'EOF'
  > define ptr @forward(ptr %base, i64 %index) {
  > entry:
  >   br label %define
  > use:
  >   %p = getelementptr i8, ptr %base, i64 %n
  >   ret ptr %p
  > define:
  >   %n = add i64 %index, 1
  >   br label %use
  > }
  > EOF
  $ python3 ${TESTDIR}/check_llvm_uses.py forward.ll
  Operand uses: OK

The printed reference must point to the resolved definition, not a dangling
placeholder. Reparse the printout and audit it again.

  $ export PYTHONPATH=${TESTDIR}/../..
  $ python -m llvm_parse.parser forward.ll > printed.ll
  $ grep getelementptr printed.ll
    %p = getelementptr i8, ptr %base, i64 %n
  $ python3 ${TESTDIR}/check_llvm_uses.py printed.ll
  Operand uses: OK
