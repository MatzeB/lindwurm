Keep: a module the parser rejects ends with the first of its errors.

The parser carries on after an error to report more, and what follows from
the first is often all a caller that keeps only the last line would see:
here an unknown function property, then the rest of its header.

  $ export PATH=${TESTDIR}/../../..:$PATH
  $ printf 'define void @f() align 32 unknown(32) {\n  ret void\n}\n' > bad.ll
  $ cg_test.py bad.ll -o out.s
  line 1: Expected '{', got 'unknown'
  line 1: Expected global, got '('
  2 errors, the first: line 1: Expected '{', got 'unknown'
  [1]

A single error is not repeated.

  $ printf 'define void @f() align 3 {\n  ret void\n}\n' > one.ll
  $ cg_test.py one.ll -o out.s
  line 1: Alignment is not a power of two
  [1]
