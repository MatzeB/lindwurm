; Runs @series of constant_pool.ll for ten steps and @scale once and compares
; them with values computed with the same double and float operations.
; @clobber is the call in front of the loop, which leaves the XMM registers
; to the callee.

@ok = private constant [19 x i8] c"constant pool: OK\0A\00"
@failed = private constant [23 x i8] c"constant pool: failed\0A\00"

declare i32 @printf(ptr, ...)
declare double @series(i64)
declare float @scale(float)

define void @clobber() {
  ret void
}

define i32 @main() {
  %series = call double @series(i64 10)
  %series.ok = fcmp oeq double %series, 0x401F542AAAAAAAAB
  %scale = call float @scale(float 5.0)
  %scale.ok = fcmp oeq float %scale, 5.5
  %ok = and i1 %series.ok, %scale.ok
  br i1 %ok, label %pass, label %fail

pass:
  %p = call i32 (ptr, ...) @printf(ptr @ok)
  ret i32 0

fail:
  %f = call i32 (ptr, ...) @printf(ptr @failed)
  ret i32 1
}
