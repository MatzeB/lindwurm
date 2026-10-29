Saturating arithmetic without an instruction of its own, dword and qword
lanes, expanded into vector operations; the compare/select and min/max
spellings of `psubus` and `paddus`; and zlib's truncated saturating
difference of extended words, narrowed to `psubusw`. Each feature level the
CPU has runs the generated checker (gen_saturation_lanes.py).

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py "${TESTDIR}/saturation_lanes_check.ll" > check.s
  $ for features in '+sse2' '+sse4.1' '+sse4.2' '+avx2'; do
  >   case "$features" in
  >     +sse4.1) grep -qw sse4_1 /proc/cpuinfo || continue ;;
  >     +sse4.2) grep -qw sse4_2 /proc/cpuinfo || continue ;;
  >     +avx2) grep -qw avx2 /proc/cpuinfo || continue ;;
  >   esac
  >   sed "s/\"+sse2\"/\"$features\"/" "${TESTDIR}/saturation_lanes.ll" > input.ll
  >   cg_test.py --check-regalloc input.ll > lanes.s || exit 1
  >   cc -w check.s lanes.s -o check || exit 1
  >   ./check || exit 1
  > done
