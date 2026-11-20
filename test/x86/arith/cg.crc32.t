Check CRC32 of crc32.ll against CRC-32C("123456789") = 0xE3069283 and a
bit-by-bit reference: each width, folded loads, a fold before a store to its
bytes, and the 64-bit form with a dirty upper half.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null && grep -qw sse4_2 /proc/cpuinfo; then
  >   cg_test.py --check-regalloc -o crc.s ${TESTDIR}/crc32.ll &&
  >   cg_test.py --check-regalloc -o check.s ${TESTDIR}/crc32_check.ll &&
  >   cc -w -o check crc.s check.s &&
  >   ./check || echo "$? failed"
  > fi

Without the crc32 feature there is no CRC32, as in LLVM.

  $ printf 'declare i32 @llvm.x86.sse42.crc32.32.8(i32, i8)\n' > plain.ll
  $ printf 'define i32 @f(i32 %%c, i8 %%v) {\n' >> plain.ll
  $ printf '  %%r = call i32 @llvm.x86.sse42.crc32.32.8(i32 %%c, i8 %%v)\n' >> plain.ll
  $ printf '  ret i32 %%r\n}\n' >> plain.ll
  $ cg_test.py plain.ll 2>&1 | tail -1
  ValueError: llvm.x86.sse42.crc32.32.8 requires the crc32 target feature
