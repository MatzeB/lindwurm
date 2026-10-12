Baseline SSE2 integer casts, shifts, multiplication and reductions.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ export PYTHON_COLORS=0
  $ cg_test.py -o integers.s ${TESTDIR}/vector_integers.ll
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null; then
  >   cc -w -o integers integers.s && ./integers
  > fi
  $ grep -q pmuludq integers.s && echo 'SSE2 multiplication'
  SSE2 multiplication
  $ sed 's/+sse2/-sse2/' ${TESTDIR}/vector_integers.ll > disabled.ll
  $ cg_test.py disabled.ll 2>&1 | tail -1
  ValueError: @trunc64_32: X86 vector selection requires SSE2 (and SSE)

Variable divisors and per-lane shifts use scalar legalization.

  $ cat > variable.ll <<'IR'
  > define void @variable(ptr %a, ptr %b) {
  >   %v = load <4 x i32>, ptr %a, align 1
  >   %d = load <4 x i32>, ptr %b, align 1
  >   %r = urem <4 x i32> %v, %d
  >   store <4 x i32> %r, ptr %a, align 1
  >   ret void
  > }
  > IR
  $ cg_test.py variable.ll -o variable.s
  $ cat > variable.c <<'C'
  > #include <stdint.h>
  > extern void variable(uint32_t *, const uint32_t *);
  > int main(void) {
  >   uint32_t a[] = {0xffffffffu, 0x80000000u, 19, 0};
  >   const uint32_t b[] = {17, 3, 7, 1};
  >   uint32_t expected[4];
  >   for (int i = 0; i < 4; ++i) expected[i] = a[i] % b[i];
  >   variable(a, b);
  >   for (int i = 0; i < 4; ++i) if (a[i] != expected[i]) return 1;
  >   return 0;
  > }
  > C
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null; then
  >   cc -o variable variable.s variable.c && ./variable
  > fi
  $ sed 's/urem/shl/' variable.ll > shift.ll
  $ cg_test.py shift.ll -o shift.s
