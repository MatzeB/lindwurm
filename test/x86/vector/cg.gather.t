Keep: runs the AVX2 gathers of gather.ll; the selection guards are
gather_masked_memory.mi and gather_asm.mi. The fingerprints are those of
llc's code for the same modules. Building and running need Linux, x86-64,
cc and AVX2.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cat > gather.expected <<'EXPECTED'
  > column 854ef9daed13e446
  > lookup 60242696f59aa30d
  > strided 43e5a53f0a804296
  > floats 59d24de7fd4f4335
  > doubles 41ca2e5477245350
  > two_floats 8952b318d370c6fb
  > two_floats_dword 177316bd00020db3
  > qwords 09148158b3daa244
  > masked 4e7d4a8324fbdd91
  > pointers ee5813a41fc78a59
  > expanded 3921b298ebe2dc18
  > variable_mask a8d54a950e4892ed
  > lookup_where aeb2d14b49640186
  > floats_where dd52e84578a5c44e
  > two_floats_where 2081dc8fa09b6c3d
  > strided_where a94bc298afd24c21
  > EXPECTED
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null && grep -qw avx2 /proc/cpuinfo; then
  >   cg_test.py -o gather.s ${TESTDIR}/gather.ll &&
  >   cg_test.py -o check.s ${TESTDIR}/gather_check.ll &&
  >   cc -w -o gather gather.s check.s 2> /dev/null &&
  >   ./gather > gather.actual &&
  >   diff -u gather.expected gather.actual
  > fi
