; Calls every function of vector_ymm.ll on pseudo-random bytes and
; prints a checksum of each output, to compare with llc's build.

@format = private constant [11 x i8] c"%s %016lx\0A\00"
@in = global [256 x i8] zeroinitializer, align 16
@in2 = global [256 x i8] zeroinitializer, align 16
@out = global [256 x i8] zeroinitializer, align 16
declare i32 @printf(ptr, ...)
@calls = global i64 0

; What vector_ymm.ll calls: something that may write memory.
define void @opaque() {
  %n = load i64, ptr @calls
  %m = add i64 %n, 1
  store i64 %m, ptr @calls
  ret void
}

declare void @loop_v8i32(ptr, ptr, ptr)
@name.loop_v8i32 = private constant [11 x i8] c"loop_v8i32\00"
declare void @pressure_v8f32(ptr, ptr, ptr)
@name.pressure_v8f32 = private constant [15 x i8] c"pressure_v8f32\00"
declare void @call_v4i64(ptr, ptr, ptr)
@name.call_v4i64 = private constant [11 x i8] c"call_v4i64\00"
declare void @splat_v8i32(ptr, ptr, ptr)
@name.splat_v8i32 = private constant [12 x i8] c"splat_v8i32\00"
declare void @splat_v4double(ptr, ptr, ptr)
@name.splat_v4double = private constant [15 x i8] c"splat_v4double\00"
declare void @splat_v32i8(ptr, ptr, ptr)
@name.splat_v32i8 = private constant [12 x i8] c"splat_v32i8\00"
declare void @splat_v16i16(ptr, ptr, ptr)
@name.splat_v16i16 = private constant [13 x i8] c"splat_v16i16\00"
declare void @splat_v4i64(ptr, ptr, ptr)
@name.splat_v4i64 = private constant [12 x i8] c"splat_v4i64\00"
declare void @splat_v8float(ptr, ptr, ptr)
@name.splat_v8float = private constant [14 x i8] c"splat_v8float\00"
declare void @reduce_add_v8i32(ptr, ptr, ptr)
@name.reduce_add_v8i32 = private constant [17 x i8] c"reduce_add_v8i32\00"
declare void @reduce_add_v4i64(ptr, ptr, ptr)
@name.reduce_add_v4i64 = private constant [17 x i8] c"reduce_add_v4i64\00"
declare void @reduce_xor_v32i8(ptr, ptr, ptr)
@name.reduce_xor_v32i8 = private constant [17 x i8] c"reduce_xor_v32i8\00"
declare void @reduce_or_v16i16(ptr, ptr, ptr)
@name.reduce_or_v16i16 = private constant [17 x i8] c"reduce_or_v16i16\00"
declare void @reduce_add_v16i32(ptr, ptr, ptr)
@name.reduce_add_v16i32 = private constant [18 x i8] c"reduce_add_v16i32\00"
declare void @reduce_and_v8i32(ptr, ptr, ptr)
@name.reduce_and_v8i32 = private constant [17 x i8] c"reduce_and_v8i32\00"
declare void @sitofp_v8i32(ptr, ptr, ptr)
@name.sitofp_v8i32 = private constant [13 x i8] c"sitofp_v8i32\00"
declare void @uitofp_v8i32(ptr, ptr, ptr)
@name.uitofp_v8i32 = private constant [13 x i8] c"uitofp_v8i32\00"
declare void @fptosi_v8f32(ptr, ptr, ptr)
@name.fptosi_v8f32 = private constant [13 x i8] c"fptosi_v8f32\00"
declare void @zext_v4i32_i64(ptr, ptr, ptr)
@name.zext_v4i32_i64 = private constant [15 x i8] c"zext_v4i32_i64\00"
declare void @sext_v8i16_i32(ptr, ptr, ptr)
@name.sext_v8i16_i32 = private constant [15 x i8] c"sext_v8i16_i32\00"
declare void @zext_v8i8_i32(ptr, ptr, ptr)
@name.zext_v8i8_i32 = private constant [14 x i8] c"zext_v8i8_i32\00"
declare void @zext_v8i32_i64(ptr, ptr, ptr)
@name.zext_v8i32_i64 = private constant [15 x i8] c"zext_v8i32_i64\00"
declare void @trunc_v4i64_i32(ptr, ptr, ptr)
@name.trunc_v4i64_i32 = private constant [16 x i8] c"trunc_v4i64_i32\00"
declare void @trunc_v8i32_i16(ptr, ptr, ptr)
@name.trunc_v8i32_i16 = private constant [16 x i8] c"trunc_v8i32_i16\00"
declare void @trunc_v16i16_i8(ptr, ptr, ptr)
@name.trunc_v16i16_i8 = private constant [16 x i8] c"trunc_v16i16_i8\00"
declare void @trunc_v8i64_i32(ptr, ptr, ptr)
@name.trunc_v8i64_i32 = private constant [16 x i8] c"trunc_v8i64_i32\00"
declare void @trunc_v4i64_i8(ptr, ptr, ptr)
@name.trunc_v4i64_i8 = private constant [15 x i8] c"trunc_v4i64_i8\00"
declare void @fpext_v4f32(ptr, ptr, ptr)
@name.fpext_v4f32 = private constant [12 x i8] c"fpext_v4f32\00"
declare void @fptrunc_v4f64(ptr, ptr, ptr)
@name.fptrunc_v4f64 = private constant [14 x i8] c"fptrunc_v4f64\00"
declare void @sitofp_v4i32_f64(ptr, ptr, ptr)
@name.sitofp_v4i32_f64 = private constant [17 x i8] c"sitofp_v4i32_f64\00"
declare void @fptosi_v4f64_i32(ptr, ptr, ptr)
@name.fptosi_v4f64_i32 = private constant [17 x i8] c"fptosi_v4f64_i32\00"
declare void @zext_v16i16_i64(ptr, ptr, ptr)
@name.zext_v16i16_i64 = private constant [16 x i8] c"zext_v16i16_i64\00"
declare void @trunc_v16i64_i16(ptr, ptr, ptr)
@name.trunc_v16i64_i16 = private constant [17 x i8] c"trunc_v16i64_i16\00"
declare void @splat_lane_v8f32(ptr, ptr, ptr)
@name.splat_lane_v8f32 = private constant [17 x i8] c"splat_lane_v8f32\00"
declare void @extract_v8i32(ptr, ptr, ptr)
@name.extract_v8i32 = private constant [14 x i8] c"extract_v8i32\00"
declare void @extract_v4f64(ptr, ptr, ptr)
@name.extract_v4f64 = private constant [14 x i8] c"extract_v4f64\00"
declare void @build_v4f64(ptr, ptr, ptr)
@name.build_v4f64 = private constant [12 x i8] c"build_v4f64\00"
declare void @build_v8i32(ptr, ptr, ptr)
@name.build_v8i32 = private constant [12 x i8] c"build_v8i32\00"
declare void @extract_v32i8(ptr, ptr, ptr)
@name.extract_v32i8 = private constant [14 x i8] c"extract_v32i8\00"
declare void @splat_pressure(ptr, ptr, ptr)
@name.splat_pressure = private constant [15 x i8] c"splat_pressure\00"

define i64 @fill(i64 %seed) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %s = phi i64 [ %seed, %entry ], [ %s3, %loop ]
  %x1 = shl i64 %s, 13
  %s1 = xor i64 %s, %x1
  %x2 = lshr i64 %s1, 7
  %s2 = xor i64 %s1, %x2
  %x3 = shl i64 %s2, 17
  %s3 = xor i64 %s2, %x3
  %p = getelementptr i64, ptr @in, i64 %i
  store i64 %s3, ptr %p
  %q = getelementptr i64, ptr @in2, i64 %i
  %t = mul i64 %s3, 2862933555777941757
  store i64 %t, ptr %q
  %o = getelementptr i64, ptr @out, i64 %i
  store i64 0, ptr %o
  %i.next = add i64 %i, 1
  %more = icmp ult i64 %i.next, 32
  br i1 %more, label %loop, label %done
done:
  ret i64 %s3
}

define i64 @hash(i64 %h0) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %h = phi i64 [ %h0, %entry ], [ %h2, %loop ]
  %p = getelementptr i64, ptr @out, i64 %i
  %v = load i64, ptr %p
  %h1 = xor i64 %h, %v
  %h2 = mul i64 %h1, 1099511628211
  %i.next = add i64 %i, 1
  %more = icmp ult i64 %i.next, 32
  br i1 %more, label %loop, label %done
done:
  ret i64 %h2
}

define void @run(ptr %f, ptr %name) {
entry:
  br label %loop
loop:
  %n = phi i32 [ 0, %entry ], [ %n.next, %loop ]
  %seed = phi i64 [ 88172645463325252, %entry ], [ %seed.next, %loop ]
  %h = phi i64 [ -3750763034362895579, %entry ], [ %h.next, %loop ]
  %seed.next = call i64 @fill(i64 %seed)
  call void %f(ptr @in, ptr @in2, ptr @out)
  %h.next = call i64 @hash(i64 %h)
  %n.next = add i32 %n, 1
  %more = icmp ult i32 %n.next, 200
  br i1 %more, label %loop, label %done
done:
  %r = call i32 (ptr, ...) @printf(ptr @format, ptr %name, i64 %h.next)
  ret void
}

define i32 @main() {
  call void @run(ptr @loop_v8i32, ptr @name.loop_v8i32)
  call void @run(ptr @pressure_v8f32, ptr @name.pressure_v8f32)
  call void @run(ptr @call_v4i64, ptr @name.call_v4i64)
  call void @run(ptr @splat_v8i32, ptr @name.splat_v8i32)
  call void @run(ptr @splat_v4double, ptr @name.splat_v4double)
  call void @run(ptr @splat_v32i8, ptr @name.splat_v32i8)
  call void @run(ptr @splat_v16i16, ptr @name.splat_v16i16)
  call void @run(ptr @splat_v4i64, ptr @name.splat_v4i64)
  call void @run(ptr @splat_v8float, ptr @name.splat_v8float)
  call void @run(ptr @reduce_add_v8i32, ptr @name.reduce_add_v8i32)
  call void @run(ptr @reduce_add_v4i64, ptr @name.reduce_add_v4i64)
  call void @run(ptr @reduce_xor_v32i8, ptr @name.reduce_xor_v32i8)
  call void @run(ptr @reduce_or_v16i16, ptr @name.reduce_or_v16i16)
  call void @run(ptr @reduce_add_v16i32, ptr @name.reduce_add_v16i32)
  call void @run(ptr @reduce_and_v8i32, ptr @name.reduce_and_v8i32)
  call void @run(ptr @sitofp_v8i32, ptr @name.sitofp_v8i32)
  call void @run(ptr @uitofp_v8i32, ptr @name.uitofp_v8i32)
  call void @run(ptr @fptosi_v8f32, ptr @name.fptosi_v8f32)
  call void @run(ptr @zext_v4i32_i64, ptr @name.zext_v4i32_i64)
  call void @run(ptr @sext_v8i16_i32, ptr @name.sext_v8i16_i32)
  call void @run(ptr @zext_v8i8_i32, ptr @name.zext_v8i8_i32)
  call void @run(ptr @zext_v8i32_i64, ptr @name.zext_v8i32_i64)
  call void @run(ptr @trunc_v4i64_i32, ptr @name.trunc_v4i64_i32)
  call void @run(ptr @trunc_v8i32_i16, ptr @name.trunc_v8i32_i16)
  call void @run(ptr @trunc_v16i16_i8, ptr @name.trunc_v16i16_i8)
  call void @run(ptr @trunc_v8i64_i32, ptr @name.trunc_v8i64_i32)
  call void @run(ptr @trunc_v4i64_i8, ptr @name.trunc_v4i64_i8)
  call void @run(ptr @fpext_v4f32, ptr @name.fpext_v4f32)
  call void @run(ptr @fptrunc_v4f64, ptr @name.fptrunc_v4f64)
  call void @run(ptr @sitofp_v4i32_f64, ptr @name.sitofp_v4i32_f64)
  call void @run(ptr @fptosi_v4f64_i32, ptr @name.fptosi_v4f64_i32)
  call void @run(ptr @zext_v16i16_i64, ptr @name.zext_v16i16_i64)
  call void @run(ptr @trunc_v16i64_i16, ptr @name.trunc_v16i64_i16)
  call void @run(ptr @splat_lane_v8f32, ptr @name.splat_lane_v8f32)
  call void @run(ptr @extract_v8i32, ptr @name.extract_v8i32)
  call void @run(ptr @extract_v4f64, ptr @name.extract_v4f64)
  call void @run(ptr @build_v4f64, ptr @name.build_v4f64)
  call void @run(ptr @build_v8i32, ptr @name.build_v8i32)
  call void @run(ptr @extract_v32i8, ptr @name.extract_v32i8)
  call void @run(ptr @splat_pressure, ptr @name.splat_pressure)
  ret i32 0
}
