A scalable bitcast must reach the target's refusal without asking for a
fixed size while folding the constant.

  $ PATH="${TESTDIR}/../../..:$PATH"
  $ cat > scalable.ll <<'IR'
  > target triple = "x86_64-unknown-linux-gnu"
  > define <vscale x 2 x i64> @cast() {
  >   %v = bitcast <vscale x 4 x i32> zeroinitializer to <vscale x 2 x i64>
  >   ret <vscale x 2 x i64> %v
  > }
  > IR
  $ cg_test.py scalable.ll
  error: x86 does not support scalable vector arguments or results
  [1]
