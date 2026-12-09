Integers of 128 to 1000 bits in i64 limbs: every case of wide_limbs.ll,
generated with its expected results by gen_wide_limbs.py, and the calls it
makes to wide_limbs_abi.ll with wide arguments and results.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/wide_limbs.ll" > wide.s
  $ cg_test.py --check-regalloc "${TESTDIR}/wide_limbs_abi.ll" > abi.s
  $ cg_test.py "${TESTDIR}/wide_limbs_check.ll" > check.s
  $ cc -w wide.s abi.s check.s -o check
  $ ./check

What wide integers do not support yet is diagnosed.

  $ wide() {
  >   printf 'declare i192 @llvm.fshl.i192(i192, i192, i192)\n' > "$1.ll"
  >   printf 'define void @f(ptr %%r, ptr %%a, ptr %%b) {\n' >> "$1.ll"
  >   printf '  %%x = load %s, ptr %%a\n  %%y = load %s, ptr %%b\n' "$2" "$2" >> "$1.ll"
  >   printf '  %s\n  ret void\n}\n' "$3" >> "$1.ll"
  >   cg_test.py "$1.ll" 2>&1 | tail -1
  > }
  $ wide mul i256 '%z = mul i256 %x, %y
  >   store i256 %z, ptr %r'
  ValueError: Unsupported i256 multiplication: wide integers multiply only up to 128 bits (TODO.md, wide integers)
  $ wide udiv i256 '%z = udiv i256 %x, %y
  >   store i256 %z, ptr %r'
  ValueError: Unsupported wide integer operation udiv on i256 (TODO.md, wide integers)
  $ wide fshl i192 '%z = call i192 @llvm.fshl.i192(i192 %x, i192 %y, i192 %y)
  >   store i192 %z, ptr %r'
  ValueError: Unsupported intrinsic @llvm.fshl.i192: intrinsics on integers wider than 128 bits are not expanded (TODO.md, wide integers)
  $ wide huge i8192 '%z = add i8192 %x, %y
  >   store i8192 %z, ptr %r'
  ValueError: Unsupported i8192 value: wide integers are lowered up to i4096 (isel/wide_integers.py:MAX_WIDE_BITS)
