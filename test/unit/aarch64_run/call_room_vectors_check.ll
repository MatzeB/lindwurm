target triple = "aarch64-unknown-linux-gnu"

; Called in the loop of @rounds (call_room_vectors.ll): overwrite the upper
; halves of V8 to V15, as AAPCS64 permits.
define void @clobber() {
  call void asm sideeffect "mov v8.d[1], xzr\0Amov v9.d[1], xzr\0Amov v10.d[1], xzr\0Amov v11.d[1], xzr\0Amov v12.d[1], xzr\0Amov v13.d[1], xzr\0Amov v14.d[1], xzr\0Amov v15.d[1], xzr", ""()
  ret void
}

declare void @rounds(ptr, ptr, ptr, double, double, double, i32)
declare i32 @puts(ptr)

@low = private constant [11 x i8] c"low lane: \00"
@high = private constant [11 x i8] c"high lane \00"

define i32 @check(i1 %ok, ptr %name) {
  br i1 %ok, label %pass, label %fail
fail:
  call i32 @puts(ptr %name)
  ret i32 1
pass:
  ret i32 0
}

define i32 @main() {
  ; Three rounds: p = v + 3w = <7, 14>, q = w * v^3 = <2, 32>,
  ; s = 1.5, t = 8, u = 8, x = 1.5, y = 4 + 2 + 4 + 8 = 18, d = 100;
  ; l = s + t + u + x = 19, h = y + d + l = 137.
  %out = alloca <2 x double>
  %v = alloca <2 x double>
  %w = alloca <2 x double>
  store <2 x double> <double 1.0, double 2.0>, ptr %v
  store <2 x double> <double 2.0, double 4.0>, ptr %w
  call void @rounds(ptr %out, ptr %v, ptr %w, double 0.5, double 2.0, double 100.0, i32 3)
  %r = load <2 x double>, ptr %out
  %r0 = extractelement <2 x double> %r, i64 0
  %r1 = extractelement <2 x double> %r, i64 1
  %ok0 = fcmp oeq double %r0, 28.0
  %ok1 = fcmp oeq double %r1, 183.0
  %f0 = call i32 @check(i1 %ok0, ptr @low)
  %f1 = call i32 @check(i1 %ok1, ptr @high)
  %f = add i32 %f0, %f1
  ret i32 %f
}
