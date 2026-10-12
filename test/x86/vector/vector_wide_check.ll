; Calls every function of vector_wide.ll on pseudo-random bytes and
; prints a checksum of each output, to compare with llc's build.

@format = private constant [11 x i8] c"%s %016lx\0A\00"
@in = global [256 x i8] zeroinitializer, align 16
@in2 = global [256 x i8] zeroinitializer, align 16
@out = global [256 x i8] zeroinitializer, align 16
declare i32 @printf(ptr, ...)
declare void @add_v8i32(ptr, ptr, ptr)
@name.add_v8i32 = private constant [10 x i8] c"add_v8i32\00"
declare void @sub_v8i32(ptr, ptr, ptr)
@name.sub_v8i32 = private constant [10 x i8] c"sub_v8i32\00"
declare void @and_v8i32(ptr, ptr, ptr)
@name.and_v8i32 = private constant [10 x i8] c"and_v8i32\00"
declare void @or_v8i32(ptr, ptr, ptr)
@name.or_v8i32 = private constant [9 x i8] c"or_v8i32\00"
declare void @xor_v8i32(ptr, ptr, ptr)
@name.xor_v8i32 = private constant [10 x i8] c"xor_v8i32\00"
declare void @mul_v8i32(ptr, ptr, ptr)
@name.mul_v8i32 = private constant [10 x i8] c"mul_v8i32\00"
declare void @add_v16i16(ptr, ptr, ptr)
@name.add_v16i16 = private constant [11 x i8] c"add_v16i16\00"
declare void @sub_v16i16(ptr, ptr, ptr)
@name.sub_v16i16 = private constant [11 x i8] c"sub_v16i16\00"
declare void @and_v16i16(ptr, ptr, ptr)
@name.and_v16i16 = private constant [11 x i8] c"and_v16i16\00"
declare void @or_v16i16(ptr, ptr, ptr)
@name.or_v16i16 = private constant [10 x i8] c"or_v16i16\00"
declare void @xor_v16i16(ptr, ptr, ptr)
@name.xor_v16i16 = private constant [11 x i8] c"xor_v16i16\00"
declare void @mul_v16i16(ptr, ptr, ptr)
@name.mul_v16i16 = private constant [11 x i8] c"mul_v16i16\00"
declare void @add_v4i64(ptr, ptr, ptr)
@name.add_v4i64 = private constant [10 x i8] c"add_v4i64\00"
declare void @sub_v4i64(ptr, ptr, ptr)
@name.sub_v4i64 = private constant [10 x i8] c"sub_v4i64\00"
declare void @and_v4i64(ptr, ptr, ptr)
@name.and_v4i64 = private constant [10 x i8] c"and_v4i64\00"
declare void @or_v4i64(ptr, ptr, ptr)
@name.or_v4i64 = private constant [9 x i8] c"or_v4i64\00"
declare void @xor_v4i64(ptr, ptr, ptr)
@name.xor_v4i64 = private constant [10 x i8] c"xor_v4i64\00"
declare void @mul_v4i64(ptr, ptr, ptr)
@name.mul_v4i64 = private constant [10 x i8] c"mul_v4i64\00"
declare void @add_v16i32(ptr, ptr, ptr)
@name.add_v16i32 = private constant [11 x i8] c"add_v16i32\00"
declare void @sub_v16i32(ptr, ptr, ptr)
@name.sub_v16i32 = private constant [11 x i8] c"sub_v16i32\00"
declare void @and_v16i32(ptr, ptr, ptr)
@name.and_v16i32 = private constant [11 x i8] c"and_v16i32\00"
declare void @or_v16i32(ptr, ptr, ptr)
@name.or_v16i32 = private constant [10 x i8] c"or_v16i32\00"
declare void @xor_v16i32(ptr, ptr, ptr)
@name.xor_v16i32 = private constant [11 x i8] c"xor_v16i32\00"
declare void @mul_v16i32(ptr, ptr, ptr)
@name.mul_v16i32 = private constant [11 x i8] c"mul_v16i32\00"
declare void @add_v32i8(ptr, ptr, ptr)
@name.add_v32i8 = private constant [10 x i8] c"add_v32i8\00"
declare void @sub_v32i8(ptr, ptr, ptr)
@name.sub_v32i8 = private constant [10 x i8] c"sub_v32i8\00"
declare void @and_v32i8(ptr, ptr, ptr)
@name.and_v32i8 = private constant [10 x i8] c"and_v32i8\00"
declare void @or_v32i8(ptr, ptr, ptr)
@name.or_v32i8 = private constant [9 x i8] c"or_v32i8\00"
declare void @xor_v32i8(ptr, ptr, ptr)
@name.xor_v32i8 = private constant [10 x i8] c"xor_v32i8\00"
declare void @shl_v8i32_3(ptr, ptr, ptr)
@name.shl_v8i32_3 = private constant [12 x i8] c"shl_v8i32_3\00"
declare void @lshr_v8i32_3(ptr, ptr, ptr)
@name.lshr_v8i32_3 = private constant [13 x i8] c"lshr_v8i32_3\00"
declare void @ashr_v8i32_3(ptr, ptr, ptr)
@name.ashr_v8i32_3 = private constant [13 x i8] c"ashr_v8i32_3\00"
declare void @shl_v16i16_3(ptr, ptr, ptr)
@name.shl_v16i16_3 = private constant [13 x i8] c"shl_v16i16_3\00"
declare void @lshr_v16i16_3(ptr, ptr, ptr)
@name.lshr_v16i16_3 = private constant [14 x i8] c"lshr_v16i16_3\00"
declare void @ashr_v16i16_3(ptr, ptr, ptr)
@name.ashr_v16i16_3 = private constant [14 x i8] c"ashr_v16i16_3\00"
declare void @shl_v4i64_3(ptr, ptr, ptr)
@name.shl_v4i64_3 = private constant [12 x i8] c"shl_v4i64_3\00"
declare void @lshr_v4i64_3(ptr, ptr, ptr)
@name.lshr_v4i64_3 = private constant [13 x i8] c"lshr_v4i64_3\00"
declare void @shl_v16i8_3(ptr, ptr, ptr)
@name.shl_v16i8_3 = private constant [12 x i8] c"shl_v16i8_3\00"
declare void @lshr_v16i8_3(ptr, ptr, ptr)
@name.lshr_v16i8_3 = private constant [13 x i8] c"lshr_v16i8_3\00"
declare void @ashr_v16i8_3(ptr, ptr, ptr)
@name.ashr_v16i8_3 = private constant [13 x i8] c"ashr_v16i8_3\00"
declare void @shl_v32i8_3(ptr, ptr, ptr)
@name.shl_v32i8_3 = private constant [12 x i8] c"shl_v32i8_3\00"
declare void @lshr_v32i8_3(ptr, ptr, ptr)
@name.lshr_v32i8_3 = private constant [13 x i8] c"lshr_v32i8_3\00"
declare void @ashr_v32i8_3(ptr, ptr, ptr)
@name.ashr_v32i8_3 = private constant [13 x i8] c"ashr_v32i8_3\00"
declare void @fadd_v4double(ptr, ptr, ptr)
@name.fadd_v4double = private constant [14 x i8] c"fadd_v4double\00"
declare void @fsub_v4double(ptr, ptr, ptr)
@name.fsub_v4double = private constant [14 x i8] c"fsub_v4double\00"
declare void @fmul_v4double(ptr, ptr, ptr)
@name.fmul_v4double = private constant [14 x i8] c"fmul_v4double\00"
declare void @fdiv_v4double(ptr, ptr, ptr)
@name.fdiv_v4double = private constant [14 x i8] c"fdiv_v4double\00"
declare void @fneg_v4double(ptr, ptr, ptr)
@name.fneg_v4double = private constant [14 x i8] c"fneg_v4double\00"
declare void @fadd_v8float(ptr, ptr, ptr)
@name.fadd_v8float = private constant [13 x i8] c"fadd_v8float\00"
declare void @fsub_v8float(ptr, ptr, ptr)
@name.fsub_v8float = private constant [13 x i8] c"fsub_v8float\00"
declare void @fmul_v8float(ptr, ptr, ptr)
@name.fmul_v8float = private constant [13 x i8] c"fmul_v8float\00"
declare void @fdiv_v8float(ptr, ptr, ptr)
@name.fdiv_v8float = private constant [13 x i8] c"fdiv_v8float\00"
declare void @fneg_v8float(ptr, ptr, ptr)
@name.fneg_v8float = private constant [13 x i8] c"fneg_v8float\00"
declare void @fadd_v8double(ptr, ptr, ptr)
@name.fadd_v8double = private constant [14 x i8] c"fadd_v8double\00"
declare void @fsub_v8double(ptr, ptr, ptr)
@name.fsub_v8double = private constant [14 x i8] c"fsub_v8double\00"
declare void @fmul_v8double(ptr, ptr, ptr)
@name.fmul_v8double = private constant [14 x i8] c"fmul_v8double\00"
declare void @fdiv_v8double(ptr, ptr, ptr)
@name.fdiv_v8double = private constant [14 x i8] c"fdiv_v8double\00"
declare void @fneg_v8double(ptr, ptr, ptr)
@name.fneg_v8double = private constant [14 x i8] c"fneg_v8double\00"
declare void @sext_v16i8_i32(ptr, ptr, ptr)
@name.sext_v16i8_i32 = private constant [15 x i8] c"sext_v16i8_i32\00"
declare void @zext_v16i8_i32(ptr, ptr, ptr)
@name.zext_v16i8_i32 = private constant [15 x i8] c"zext_v16i8_i32\00"
declare void @sext_v8i16_i64(ptr, ptr, ptr)
@name.sext_v8i16_i64 = private constant [15 x i8] c"sext_v8i16_i64\00"
declare void @zext_v8i32_i64(ptr, ptr, ptr)
@name.zext_v8i32_i64 = private constant [15 x i8] c"zext_v8i32_i64\00"
declare void @sext_v32i8_i16(ptr, ptr, ptr)
@name.sext_v32i8_i16 = private constant [15 x i8] c"sext_v32i8_i16\00"
declare void @trunc_v8i64_i32(ptr, ptr, ptr)
@name.trunc_v8i64_i32 = private constant [16 x i8] c"trunc_v8i64_i32\00"
declare void @trunc_v16i32_i8(ptr, ptr, ptr)
@name.trunc_v16i32_i8 = private constant [16 x i8] c"trunc_v16i32_i8\00"
declare void @trunc_v32i16_i8(ptr, ptr, ptr)
@name.trunc_v32i16_i8 = private constant [16 x i8] c"trunc_v32i16_i8\00"
declare void @trunc_v16i32_i16(ptr, ptr, ptr)
@name.trunc_v16i32_i16 = private constant [17 x i8] c"trunc_v16i32_i16\00"
declare void @sitofp_v8i32_float(ptr, ptr, ptr)
@name.sitofp_v8i32_float = private constant [19 x i8] c"sitofp_v8i32_float\00"
declare void @sitofp_v8i32_double(ptr, ptr, ptr)
@name.sitofp_v8i32_double = private constant [20 x i8] c"sitofp_v8i32_double\00"
declare void @uitofp_v8i32_double(ptr, ptr, ptr)
@name.uitofp_v8i32_double = private constant [20 x i8] c"uitofp_v8i32_double\00"
declare void @fptrunc_v8double_float(ptr, ptr, ptr)
@name.fptrunc_v8double_float = private constant [23 x i8] c"fptrunc_v8double_float\00"
declare void @fpext_v8float_double(ptr, ptr, ptr)
@name.fpext_v8float_double = private constant [21 x i8] c"fpext_v8float_double\00"
declare void @fptosi_v8float_i32(ptr, ptr, ptr)
@name.fptosi_v8float_i32 = private constant [19 x i8] c"fptosi_v8float_i32\00"
declare void @deinterleave_v64i8(ptr, ptr, ptr)
@name.deinterleave_v64i8 = private constant [19 x i8] c"deinterleave_v64i8\00"
declare void @reverse_v8i32(ptr, ptr, ptr)
@name.reverse_v8i32 = private constant [14 x i8] c"reverse_v8i32\00"
declare void @interleave_v8i32(ptr, ptr, ptr)
@name.interleave_v8i32 = private constant [17 x i8] c"interleave_v8i32\00"
declare void @splat_v8i32(ptr, ptr, ptr)
@name.splat_v8i32 = private constant [12 x i8] c"splat_v8i32\00"
declare void @bitcast_v8i32_v4i64(ptr, ptr, ptr)
@name.bitcast_v8i32_v4i64 = private constant [20 x i8] c"bitcast_v8i32_v4i64\00"
declare void @extract_v8i32(ptr, ptr, ptr)
@name.extract_v8i32 = private constant [14 x i8] c"extract_v8i32\00"
declare void @reduce_add_v8i32(ptr, ptr, ptr)
@name.reduce_add_v8i32 = private constant [17 x i8] c"reduce_add_v8i32\00"
declare void @reduce_xor_v32i8(ptr, ptr, ptr)
@name.reduce_xor_v32i8 = private constant [17 x i8] c"reduce_xor_v32i8\00"
declare void @reduce_and_v4i64(ptr, ptr, ptr)
@name.reduce_and_v4i64 = private constant [17 x i8] c"reduce_and_v4i64\00"
declare void @reduce_or_v16i16(ptr, ptr, ptr)
@name.reduce_or_v16i16 = private constant [17 x i8] c"reduce_or_v16i16\00"
declare void @reduce_add_v16i32(ptr, ptr, ptr)
@name.reduce_add_v16i32 = private constant [18 x i8] c"reduce_add_v16i32\00"
declare void @reduce_add_v32i8(ptr, ptr, ptr)
@name.reduce_add_v32i8 = private constant [17 x i8] c"reduce_add_v32i8\00"
declare void @loop_v8i32(ptr, ptr, ptr)
@name.loop_v8i32 = private constant [11 x i8] c"loop_v8i32\00"
declare void @build_v4i64(ptr, ptr, ptr)
@name.build_v4i64 = private constant [12 x i8] c"build_v4i64\00"
declare void @build_v8i32(ptr, ptr, ptr)
@name.build_v8i32 = private constant [12 x i8] c"build_v8i32\00"
declare void @build_v16i16(ptr, ptr, ptr)
@name.build_v16i16 = private constant [13 x i8] c"build_v16i16\00"
declare void @build_v32i8(ptr, ptr, ptr)
@name.build_v32i8 = private constant [12 x i8] c"build_v32i8\00"
declare void @build_v4double(ptr, ptr, ptr)
@name.build_v4double = private constant [15 x i8] c"build_v4double\00"
declare void @build_v8float(ptr, ptr, ptr)
@name.build_v8float = private constant [14 x i8] c"build_v8float\00"
declare void @trunc_v8i64_i8(ptr, ptr, ptr)
@name.trunc_v8i64_i8 = private constant [15 x i8] c"trunc_v8i64_i8\00"
declare void @trunc_v16i64_i16(ptr, ptr, ptr)
@name.trunc_v16i64_i16 = private constant [17 x i8] c"trunc_v16i64_i16\00"
declare void @zext_v16i8_i64(ptr, ptr, ptr)
@name.zext_v16i8_i64 = private constant [15 x i8] c"zext_v16i8_i64\00"
declare void @sext_v8i8_i64(ptr, ptr, ptr)
@name.sext_v8i8_i64 = private constant [14 x i8] c"sext_v8i8_i64\00"
declare void @sext_v16i16_i64(ptr, ptr, ptr)
@name.sext_v16i16_i64 = private constant [16 x i8] c"sext_v16i16_i64\00"
declare void @trunc_v32i32_i8(ptr, ptr, ptr)
@name.trunc_v32i32_i8 = private constant [16 x i8] c"trunc_v32i32_i8\00"
declare void @mul_v16i8(ptr, ptr, ptr)
@name.mul_v16i8 = private constant [10 x i8] c"mul_v16i8\00"
declare void @mul_v32i8(ptr, ptr, ptr)
@name.mul_v32i8 = private constant [10 x i8] c"mul_v32i8\00"
declare void @mul_v8i8(ptr, ptr, ptr)
@name.mul_v8i8 = private constant [9 x i8] c"mul_v8i8\00"
declare void @lshr_lanes_v4i64(ptr, ptr, ptr)
@name.lshr_lanes_v4i64 = private constant [17 x i8] c"lshr_lanes_v4i64\00"
declare void @shl_lanes_v2i64(ptr, ptr, ptr)
@name.shl_lanes_v2i64 = private constant [16 x i8] c"shl_lanes_v2i64\00"
declare void @lshr_lanes_v8i32(ptr, ptr, ptr)
@name.lshr_lanes_v8i32 = private constant [17 x i8] c"lshr_lanes_v8i32\00"
declare void @ashr_lanes_v4i32(ptr, ptr, ptr)
@name.ashr_lanes_v4i32 = private constant [17 x i8] c"ashr_lanes_v4i32\00"
declare void @ashr_v4i64_13(ptr, ptr, ptr)
@name.ashr_v4i64_13 = private constant [14 x i8] c"ashr_v4i64_13\00"
declare void @ashr_v2i64_63(ptr, ptr, ptr)
@name.ashr_v2i64_63 = private constant [14 x i8] c"ashr_v2i64_63\00"
declare void @zext_v3i8_i64(ptr, ptr, ptr)
@name.zext_v3i8_i64 = private constant [14 x i8] c"zext_v3i8_i64\00"
declare void @fmuladd_v8float(ptr, ptr, ptr)
@name.fmuladd_v8float = private constant [16 x i8] c"fmuladd_v8float\00"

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
  call void @run(ptr @add_v8i32, ptr @name.add_v8i32)
  call void @run(ptr @sub_v8i32, ptr @name.sub_v8i32)
  call void @run(ptr @and_v8i32, ptr @name.and_v8i32)
  call void @run(ptr @or_v8i32, ptr @name.or_v8i32)
  call void @run(ptr @xor_v8i32, ptr @name.xor_v8i32)
  call void @run(ptr @mul_v8i32, ptr @name.mul_v8i32)
  call void @run(ptr @add_v16i16, ptr @name.add_v16i16)
  call void @run(ptr @sub_v16i16, ptr @name.sub_v16i16)
  call void @run(ptr @and_v16i16, ptr @name.and_v16i16)
  call void @run(ptr @or_v16i16, ptr @name.or_v16i16)
  call void @run(ptr @xor_v16i16, ptr @name.xor_v16i16)
  call void @run(ptr @mul_v16i16, ptr @name.mul_v16i16)
  call void @run(ptr @add_v4i64, ptr @name.add_v4i64)
  call void @run(ptr @sub_v4i64, ptr @name.sub_v4i64)
  call void @run(ptr @and_v4i64, ptr @name.and_v4i64)
  call void @run(ptr @or_v4i64, ptr @name.or_v4i64)
  call void @run(ptr @xor_v4i64, ptr @name.xor_v4i64)
  call void @run(ptr @mul_v4i64, ptr @name.mul_v4i64)
  call void @run(ptr @add_v16i32, ptr @name.add_v16i32)
  call void @run(ptr @sub_v16i32, ptr @name.sub_v16i32)
  call void @run(ptr @and_v16i32, ptr @name.and_v16i32)
  call void @run(ptr @or_v16i32, ptr @name.or_v16i32)
  call void @run(ptr @xor_v16i32, ptr @name.xor_v16i32)
  call void @run(ptr @mul_v16i32, ptr @name.mul_v16i32)
  call void @run(ptr @add_v32i8, ptr @name.add_v32i8)
  call void @run(ptr @sub_v32i8, ptr @name.sub_v32i8)
  call void @run(ptr @and_v32i8, ptr @name.and_v32i8)
  call void @run(ptr @or_v32i8, ptr @name.or_v32i8)
  call void @run(ptr @xor_v32i8, ptr @name.xor_v32i8)
  call void @run(ptr @shl_v8i32_3, ptr @name.shl_v8i32_3)
  call void @run(ptr @lshr_v8i32_3, ptr @name.lshr_v8i32_3)
  call void @run(ptr @ashr_v8i32_3, ptr @name.ashr_v8i32_3)
  call void @run(ptr @shl_v16i16_3, ptr @name.shl_v16i16_3)
  call void @run(ptr @lshr_v16i16_3, ptr @name.lshr_v16i16_3)
  call void @run(ptr @ashr_v16i16_3, ptr @name.ashr_v16i16_3)
  call void @run(ptr @shl_v4i64_3, ptr @name.shl_v4i64_3)
  call void @run(ptr @lshr_v4i64_3, ptr @name.lshr_v4i64_3)
  call void @run(ptr @shl_v16i8_3, ptr @name.shl_v16i8_3)
  call void @run(ptr @lshr_v16i8_3, ptr @name.lshr_v16i8_3)
  call void @run(ptr @ashr_v16i8_3, ptr @name.ashr_v16i8_3)
  call void @run(ptr @shl_v32i8_3, ptr @name.shl_v32i8_3)
  call void @run(ptr @lshr_v32i8_3, ptr @name.lshr_v32i8_3)
  call void @run(ptr @ashr_v32i8_3, ptr @name.ashr_v32i8_3)
  call void @run(ptr @fadd_v4double, ptr @name.fadd_v4double)
  call void @run(ptr @fsub_v4double, ptr @name.fsub_v4double)
  call void @run(ptr @fmul_v4double, ptr @name.fmul_v4double)
  call void @run(ptr @fdiv_v4double, ptr @name.fdiv_v4double)
  call void @run(ptr @fneg_v4double, ptr @name.fneg_v4double)
  call void @run(ptr @fadd_v8float, ptr @name.fadd_v8float)
  call void @run(ptr @fsub_v8float, ptr @name.fsub_v8float)
  call void @run(ptr @fmul_v8float, ptr @name.fmul_v8float)
  call void @run(ptr @fdiv_v8float, ptr @name.fdiv_v8float)
  call void @run(ptr @fneg_v8float, ptr @name.fneg_v8float)
  call void @run(ptr @fadd_v8double, ptr @name.fadd_v8double)
  call void @run(ptr @fsub_v8double, ptr @name.fsub_v8double)
  call void @run(ptr @fmul_v8double, ptr @name.fmul_v8double)
  call void @run(ptr @fdiv_v8double, ptr @name.fdiv_v8double)
  call void @run(ptr @fneg_v8double, ptr @name.fneg_v8double)
  call void @run(ptr @sext_v16i8_i32, ptr @name.sext_v16i8_i32)
  call void @run(ptr @zext_v16i8_i32, ptr @name.zext_v16i8_i32)
  call void @run(ptr @sext_v8i16_i64, ptr @name.sext_v8i16_i64)
  call void @run(ptr @zext_v8i32_i64, ptr @name.zext_v8i32_i64)
  call void @run(ptr @sext_v32i8_i16, ptr @name.sext_v32i8_i16)
  call void @run(ptr @trunc_v8i64_i32, ptr @name.trunc_v8i64_i32)
  call void @run(ptr @trunc_v16i32_i8, ptr @name.trunc_v16i32_i8)
  call void @run(ptr @trunc_v32i16_i8, ptr @name.trunc_v32i16_i8)
  call void @run(ptr @trunc_v16i32_i16, ptr @name.trunc_v16i32_i16)
  call void @run(ptr @sitofp_v8i32_float, ptr @name.sitofp_v8i32_float)
  call void @run(ptr @sitofp_v8i32_double, ptr @name.sitofp_v8i32_double)
  call void @run(ptr @uitofp_v8i32_double, ptr @name.uitofp_v8i32_double)
  call void @run(ptr @fptrunc_v8double_float, ptr @name.fptrunc_v8double_float)
  call void @run(ptr @fpext_v8float_double, ptr @name.fpext_v8float_double)
  call void @run(ptr @fptosi_v8float_i32, ptr @name.fptosi_v8float_i32)
  call void @run(ptr @deinterleave_v64i8, ptr @name.deinterleave_v64i8)
  call void @run(ptr @reverse_v8i32, ptr @name.reverse_v8i32)
  call void @run(ptr @interleave_v8i32, ptr @name.interleave_v8i32)
  call void @run(ptr @splat_v8i32, ptr @name.splat_v8i32)
  call void @run(ptr @bitcast_v8i32_v4i64, ptr @name.bitcast_v8i32_v4i64)
  call void @run(ptr @extract_v8i32, ptr @name.extract_v8i32)
  call void @run(ptr @reduce_add_v8i32, ptr @name.reduce_add_v8i32)
  call void @run(ptr @reduce_xor_v32i8, ptr @name.reduce_xor_v32i8)
  call void @run(ptr @reduce_and_v4i64, ptr @name.reduce_and_v4i64)
  call void @run(ptr @reduce_or_v16i16, ptr @name.reduce_or_v16i16)
  call void @run(ptr @reduce_add_v16i32, ptr @name.reduce_add_v16i32)
  call void @run(ptr @reduce_add_v32i8, ptr @name.reduce_add_v32i8)
  call void @run(ptr @loop_v8i32, ptr @name.loop_v8i32)
  call void @run(ptr @build_v4i64, ptr @name.build_v4i64)
  call void @run(ptr @build_v8i32, ptr @name.build_v8i32)
  call void @run(ptr @build_v16i16, ptr @name.build_v16i16)
  call void @run(ptr @build_v32i8, ptr @name.build_v32i8)
  call void @run(ptr @build_v4double, ptr @name.build_v4double)
  call void @run(ptr @build_v8float, ptr @name.build_v8float)
  call void @run(ptr @trunc_v8i64_i8, ptr @name.trunc_v8i64_i8)
  call void @run(ptr @trunc_v16i64_i16, ptr @name.trunc_v16i64_i16)
  call void @run(ptr @zext_v16i8_i64, ptr @name.zext_v16i8_i64)
  call void @run(ptr @sext_v8i8_i64, ptr @name.sext_v8i8_i64)
  call void @run(ptr @sext_v16i16_i64, ptr @name.sext_v16i16_i64)
  call void @run(ptr @trunc_v32i32_i8, ptr @name.trunc_v32i32_i8)
  call void @run(ptr @mul_v16i8, ptr @name.mul_v16i8)
  call void @run(ptr @mul_v32i8, ptr @name.mul_v32i8)
  call void @run(ptr @mul_v8i8, ptr @name.mul_v8i8)
  call void @run(ptr @lshr_lanes_v4i64, ptr @name.lshr_lanes_v4i64)
  call void @run(ptr @shl_lanes_v2i64, ptr @name.shl_lanes_v2i64)
  call void @run(ptr @lshr_lanes_v8i32, ptr @name.lshr_lanes_v8i32)
  call void @run(ptr @ashr_lanes_v4i32, ptr @name.ashr_lanes_v4i32)
  call void @run(ptr @ashr_v4i64_13, ptr @name.ashr_v4i64_13)
  call void @run(ptr @ashr_v2i64_63, ptr @name.ashr_v2i64_63)
  call void @run(ptr @zext_v3i8_i64, ptr @name.zext_v3i8_i64)
  call void @run(ptr @fmuladd_v8float, ptr @name.fmuladd_v8float)
  ret i32 0
}
