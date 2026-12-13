Check masking, saturation, rounding and out-of-range shift counts with
both backends. The assembly capture also covers the FP16 opcodes.

  $ PATH="${TESTDIR}/../../..:$PATH"
  $ if grep -qw avx512_vnni /proc/cpuinfo; then
  >   input="${TESTDIR}/evex_intrinsics.ll"
  >   cg_test.py --check-regalloc "$input" -o candidate.s &&
  >   llc -O3 -relocation-model=pic "$input" -o reference.s &&
  >   cg_test.py "${TESTDIR}/evex_intrinsics_check.ll" -o check.s &&
  >   cc -w check.s candidate.s -o candidate &&
  >   cc -w check.s reference.s -o reference &&
  >   ./candidate && ./reference
  > fi
