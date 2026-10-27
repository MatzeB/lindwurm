Narrow values under register pressure: more i32, i16 and i8 values live
across a call than there are callee-saved registers, spilled to 4-byte
slots and copied with 32-bit moves, then read as zero-extended i64 values
through their whole register (narrow_spill.ll). The checker calls each
function with known results.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/narrow_spill.ll -o spill.s
  $ cg_test.py ${TESTDIR}/narrow_spill_check.ll -o check.s
  $ cc -w check.s spill.s -o check
  $ ./check
