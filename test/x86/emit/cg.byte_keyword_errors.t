Malformed keyword bytes produce diagnostics; templates remain opaque bytes.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ check() {
  >   cg_test.py "$1" -o out.s 2> error && return 1
  >   grep -E "$2" error
  > }
  $ cat > asm.ll <<'IR'
  > define void @normal() {
  >   call void asm sideeffect "", "\FF"()
  >   ret void
  > }
  > define void @bare() naked {
  >   call void asm sideeffect "", "\FF"()
  >   ret void
  > }
  > IR
  $ cg_test.py --function normal asm.ll -o out.s
  error: invalid inline asm constraint string: expected UTF-8
  [1]
  $ cg_test.py --function bare asm.ll -o out.s
  error: invalid inline asm constraint string: expected UTF-8
  [1]

  $ cat > rounding.ll <<'IR'
  > declare double @llvm.experimental.constrained.fadd.f64(double, double, metadata, metadata)
  > define double @rounding(double %a) {
  >   %r = call double @llvm.experimental.constrained.fadd.f64(double %a, double 1.0, metadata !"round.\FF", metadata !"fpexcept.ignore")
  >   ret double %r
  > }
  > IR
  $ cg_test.py rounding.ll -o out.s
  error: invalid constrained FP rounding mode: expected UTF-8
  [1]
  $ sed 's/round.\\FF/round.tonearest/; s/fpexcept.ignore/fpexcept.\\FF/' rounding.ll > exceptions.ll
  $ cg_test.py exceptions.ll -o out.s
  error: invalid constrained FP exception behavior: expected UTF-8
  [1]

  $ printf '%s\n' 'target triple = "x86_64-\FF-linux-gnu"' 'define void @f() { ret void }' > triple.ll
  $ check triple.ll 'invalid target triple: expected UTF-8'
  invalid target triple: expected UTF-8
  $ printf '%s\n' 'target datalayout = "e-\FF"' 'define void @f() { ret void }' > layout.ll
  $ check layout.ll 'Data layout must be ASCII'
  Data layout must be ASCII
  $ printf '%s\n' '@f = global i32 0, code_model "\FF"' > model.ll
  $ check model.ll 'Invalid code model'
  line 1: Invalid code model "\FF"

  $ cat > guard.ll <<'IR'
  > define void @f() { ret void }
  > !llvm.module.flags = !{!0}
  > !0 = !{i32 1, !"stack-protector-guard\FF", i32 1}
  > IR
  $ cg_test.py guard.ll -o out.s 2>&1 | tail -1
  ValueError: Unsupported module flag b'stack-protector-guard\xff'
