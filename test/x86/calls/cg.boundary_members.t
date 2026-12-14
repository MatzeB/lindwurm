Vectors and struct members in another form at calls and returns, and with
their own bytes only in results returned in memory: our callers and callees
interoperate with llc's both ways. The last round has AVX and 512-bit vectors
where this machine does.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ link() {
  >   for pair in "caller callee" "caller llc_callee" "llc_caller callee"; do
  >     set -- $pair
  >     cc -w -o members $1.s $2.s && ./members || echo "$pair: $? failed"
  >   done
  > }
  $ modules() {
  >   for part in callee:boundary_members caller:boundary_members_check; do
  >     sed "s/^define .*[^{]/&#0 /; \$aattributes #0 = { \"target-cpu\"=\"$1\" }" ${TESTDIR}/${part#*:}.ll > in.ll
  >     cg_test.py --check-regalloc -o ${part%:*}.s in.ll
  >     llc -relocation-model=pic -o llc_${part%:*}.s in.ll
  >   done
  > }
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v llc > /dev/null; then
  >   modules x86-64 && link
  >   if grep -qw avx2 /proc/cpuinfo; then modules haswell && link; fi
  >   if grep -qw avx512vbmi /proc/cpuinfo; then modules znver4 && link; fi
  > fi
