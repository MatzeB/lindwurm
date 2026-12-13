; The checker of half_lanes.ll: each function on fixed operands against what
; llc's build of it computes; the exit status is the number of failures.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare void @store_lane_half_8_0(ptr, <8 x half>) #0
declare void @store_lane_half_8_3(ptr, <8 x half>) #0
declare void @store_lane_half_16_9(ptr, <16 x half>) #0
declare half @extract_half_8_0(<8 x half>) #0
declare half @extract_half_16_15(<16 x half>) #0
declare float @extract_extend_half_8_1(<8 x half>) #0
declare half @extract_variable_half_8(<8 x half>, i64) #0
declare <8 x half> @insert_half_8_0(<8 x half>, half) #0
declare <8 x half> @insert_half_8_1(<8 x half>, half) #0
declare <8 x half> @insert_load_half_8_0(<8 x half>, ptr) #0
declare <8 x half> @insert_variable_half_8(<8 x half>, half, i64) #0
declare <8 x half> @splat_half_8(half) #0
declare half @sphi_half(ptr, half, i1) #0
declare <8 x half> @phi_half_8(ptr, <8 x half>, i1) #0
declare <8 x half> @select_half_8(<8 x half>, <8 x half>, i1) #0
declare <8 x half> @fabs_half_8(<8 x half>) #0
declare <8 x half> @copysign_half_8(<8 x half>, <8 x half>) #0
declare <8 x i16> @to_bits_half_8(<8 x half>) #0
declare <8 x half> @from_bits_half_8(<8 x i16>) #0
declare half @frem_half(half, half) #0
declare <8 x half> @sqrt_half_8(<8 x half>) #0
declare half @floor_half(half) #0
declare <8 x half> @maxnum_half_8(<8 x half>, <8 x half>) #0
declare <8 x half> @fmuladd_half_8(<8 x half>, <8 x half>, <8 x half>) #0
declare half @sitofp_half_i32(i32) #0
declare <8 x half> @uitofp_half_8_i16(<8 x i16>) #0
declare i64 @fptosi_half_i64(half) #0
declare <8 x i16> @fptosi_half_8_i16(<8 x half>) #0
declare void @store_lane_bfloat_8_0(ptr, <8 x bfloat>) #0
declare void @store_lane_bfloat_8_3(ptr, <8 x bfloat>) #0
declare void @store_lane_bfloat_16_9(ptr, <16 x bfloat>) #0
declare bfloat @extract_bfloat_8_0(<8 x bfloat>) #0
declare bfloat @extract_bfloat_16_15(<16 x bfloat>) #0
declare float @extract_extend_bfloat_8_1(<8 x bfloat>) #0
declare bfloat @extract_variable_bfloat_8(<8 x bfloat>, i64) #0
declare <8 x bfloat> @insert_bfloat_8_0(<8 x bfloat>, bfloat) #0
declare <8 x bfloat> @insert_bfloat_8_1(<8 x bfloat>, bfloat) #0
declare <8 x bfloat> @insert_load_bfloat_8_0(<8 x bfloat>, ptr) #0
declare <8 x bfloat> @insert_variable_bfloat_8(<8 x bfloat>, bfloat, i64) #0
declare <8 x bfloat> @splat_bfloat_8(bfloat) #0
declare bfloat @sphi_bfloat(ptr, bfloat, i1) #0
declare <8 x bfloat> @phi_bfloat_8(ptr, <8 x bfloat>, i1) #0
declare <8 x bfloat> @select_bfloat_8(<8 x bfloat>, <8 x bfloat>, i1) #0
declare <8 x bfloat> @fabs_bfloat_8(<8 x bfloat>) #0
declare <8 x bfloat> @copysign_bfloat_8(<8 x bfloat>, <8 x bfloat>) #0
declare <8 x i16> @to_bits_bfloat_8(<8 x bfloat>) #0
declare <8 x bfloat> @from_bits_bfloat_8(<8 x i16>) #0
declare bfloat @frem_bfloat(bfloat, bfloat) #0
declare <8 x bfloat> @sqrt_bfloat_8(<8 x bfloat>) #0
declare bfloat @floor_bfloat(bfloat) #0
declare <8 x bfloat> @maxnum_bfloat_8(<8 x bfloat>, <8 x bfloat>) #0
declare <8 x bfloat> @fmuladd_bfloat_8(<8 x bfloat>, <8 x bfloat>, <8 x bfloat>) #0
declare bfloat @sitofp_bfloat_i32(i32) #0
declare <8 x bfloat> @uitofp_bfloat_8_i16(<8 x i16>) #0
declare i64 @fptosi_bfloat_i64(bfloat) #0
declare <8 x i16> @fptosi_bfloat_8_i16(<8 x bfloat>) #0
declare <8 x half> @fma_half_8(<8 x half>, <8 x half>, <8 x half>) #0
declare i32 @memcmp(ptr, ptr, i64)
declare i32 @puts(ptr)

@failures = internal global i32 0
@half.0 = private constant [64 x i8] c"\004@\C5\00A@\C8\C0\C7\00G\00\C7\00>@H \C8\00F\80\C2\80\C8@\C7\80C\80B\00\C8\00\C1@\C7\80G\00C \C8\00H@\C6\00\C2@H \C8 H@H\00A@\C8\00\C2"
@bfloat.0 = private constant [64 x i8] c"\80>\A8\C0 @\08\C1\F8\C0\E0@\E0\C0\C0?\08A\04\C1\C0@P\C0\10\C1\E8\C0p@P@\00\C1 \C0\E8\C0\F0@`@\04\C1\00A\C8\C0@\C0\08A\04\C1\04A\08A @\08\C1@\C0"
@int.0 = private constant [64 x i8] c"\B0\D7\EC\0B>\97\81\8E\CB\96\C4\DB\AD\BE\17\22\96\D5#JB\B2Lk\A4\E6\ED$\ECcj\8A\C0\A1'\1EXf'\928\AA\F8NX\05m\8F/\A8\ED\D0\94\BA\97\AE\8B\15D.\E2\DBa\1A"
@half.1 = private constant [64 x i8] c"@H H\00\C4\00?\00\C7\80G\00\C8\00H \C8\E0H\00\C3\C0E\00G\00C\00\00\C0D@H\80D\00>\00\B8\80\C0@\C4\80\C0\80\C7 H\00\B8\C0F\C0E\00:@D\00\BC\A0H"
@bfloat.1 = private constant [64 x i8] c"\08A\04A\80\C0\E0?\E0\C0\F0@\00\C1\00A\04\C1\1CA`\C0\B8@\E0@`@\00\00\98@\08A\90@\C0?\00\BF\10\C0\88\C0\10\C0\F0\C0\04A\00\BF\D8@\B8@@?\88@\80\BF\14A"
@half.2 = private constant [64 x i8] c"\C0G H\00\00\00:\00<\80H\C0E@H\80D\00\C8@\C7\00\BE\00E\00\C8 \C8\00\B4 H@D\00\BC\80@\00<\C0\C8\C0D\00=\C0\C4\C0H\80\C6\C0E \C8\80\C2\00\BC\00\C6"
@bfloat.2 = private constant [64 x i8] c"\F8@\04A\00\00@?\80?\10A\B8@\08A\90@\00\C1\E8\C0\C0\BF\A0@\00\C1\04\C1\80\BE\04A\88@\80\BF\10@\80?\18\C1\98@\A0?\98\C0\18A\D0\C0\B8@\04\C1P\C0\80\BF\C0\C0"

@want.store_lane_half_8_0 = private constant [2 x i8] c"@H"
@want.store_lane_half_8_3 = private constant [2 x i8] c"\00?"
@want.store_lane_half_16_9 = private constant [2 x i8] c"\E0H"
@want.extract_half_8_0 = private constant [2 x i8] c"\004"
@want.extract_half_16_15 = private constant [2 x i8] c"\80B"
@want.extract_extend_half_8_1 = private constant [4 x i8] c"\00\00\A8\C0"
@want.extract_variable_half_8 = private constant [2 x i8] c"\00G"
@want.insert_half_8_0 = private constant [16 x i8] c"@H@\C5\00A@\C8\C0\C7\00G\00\C7\00>"
@want.insert_half_8_1 = private constant [16 x i8] c"\004@H\00A@\C8\C0\C7\00G\00\C7\00>"
@want.insert_load_half_8_0 = private constant [16 x i8] c"@H@\C5\00A@\C8\C0\C7\00G\00\C7\00>"
@want.insert_variable_half_8 = private constant [16 x i8] c"\004@\C5\00A@\C8\C0\C7@H\00\C7\00>"
@want.splat_half_8 = private constant [16 x i8] c"\004\004\004\004\004\004\004\004"
@want.sphi_half = private constant [2 x i8] c"\004"
@want.phi_half_8 = private constant [16 x i8] c"\004@\C5\00A@\C8\C0\C7\00G\00\C7\00>"
@want.select_half_8 = private constant [16 x i8] c"\004@\C5\00A@\C8\C0\C7\00G\00\C7\00>"
@want.fabs_half_8 = private constant [16 x i8] c"\004@E\00A@H\C0G\00G\00G\00>"
@want.copysign_half_8 = private constant [16 x i8] c"\004@E\00\C1@H\C0\C7\00G\00\C7\00>"
@want.to_bits_half_8 = private constant [16 x i8] c"\004@\C5\00A@\C8\C0\C7\00G\00\C7\00>"
@want.from_bits_half_8 = private constant [16 x i8] c"\B0\D7\EC\0B>\97\81\8E\CB\96\C4\DB\AD\BE\17\22"
@want.frem_half = private constant [2 x i8] c"\004"
@want.sqrt_half_8 = private constant [16 x i8] c"\008\00\FES>\00\FE\00\FEKA\00\FE\E6<"
@want.floor_half = private constant [2 x i8] c"\00\00"
@want.maxnum_half_8 = private constant [16 x i8] c"@H H\00A\00?\00\C7\80G\00\C7\00H"
@want.fmuladd_half_8 = private constant [16 x i8] c"\F0Hb\D0\00\C9\10\CB\E8R\B0S\B8S M"
@want.sitofp_half_i32 = private constant [2 x i8] c"\00|"
@want.uitofp_half_8_i16 = private constant [16 x i8] c"\BEz\F6i\BAxtx\B6x\DEz\F5yCp"
@want.fptosi_half_i64 = private constant [8 x i8] c"\00\00\00\00\00\00\00\00"
@want.fptosi_half_8_i16 = private constant [16 x i8] c"\00\00\FB\FF\02\00\F8\FF\F9\FF\07\00\F9\FF\01\00"
@want.store_lane_bfloat_8_0 = private constant [2 x i8] c"\08A"
@want.store_lane_bfloat_8_3 = private constant [2 x i8] c"\E0?"
@want.store_lane_bfloat_16_9 = private constant [2 x i8] c"\1CA"
@want.extract_bfloat_8_0 = private constant [2 x i8] c"\80>"
@want.extract_bfloat_16_15 = private constant [2 x i8] c"P@"
@want.extract_extend_bfloat_8_1 = private constant [4 x i8] c"\00\00\A8\C0"
@want.extract_variable_bfloat_8 = private constant [2 x i8] c"\E0@"
@want.insert_bfloat_8_0 = private constant [16 x i8] c"\08A\A8\C0 @\08\C1\F8\C0\E0@\E0\C0\C0?"
@want.insert_bfloat_8_1 = private constant [16 x i8] c"\80>\08A @\08\C1\F8\C0\E0@\E0\C0\C0?"
@want.insert_load_bfloat_8_0 = private constant [16 x i8] c"\08A\A8\C0 @\08\C1\F8\C0\E0@\E0\C0\C0?"
@want.insert_variable_bfloat_8 = private constant [16 x i8] c"\80>\A8\C0 @\08\C1\F8\C0\08A\E0\C0\C0?"
@want.splat_bfloat_8 = private constant [16 x i8] c"\80>\80>\80>\80>\80>\80>\80>\80>"
@want.sphi_bfloat = private constant [2 x i8] c"\80>"
@want.phi_bfloat_8 = private constant [16 x i8] c"\80>\A8\C0 @\08\C1\F8\C0\E0@\E0\C0\C0?"
@want.select_bfloat_8 = private constant [16 x i8] c"\80>\A8\C0 @\08\C1\F8\C0\E0@\E0\C0\C0?"
@want.fabs_bfloat_8 = private constant [16 x i8] c"\80>\A8@ @\08A\F8@\E0@\E0@\C0?"
@want.copysign_bfloat_8 = private constant [16 x i8] c"\80>\A8@ \C0\08A\F8\C0\E0@\E0\C0\C0?"
@want.to_bits_bfloat_8 = private constant [16 x i8] c"\80>\A8\C0 @\08\C1\F8\C0\E0@\E0\C0\C0?"
@want.from_bits_bfloat_8 = private constant [16 x i8] c"\B0\D7\EC\0B>\97\81\8E\CB\96\C4\DB\AD\BE\17\22"
@want.frem_bfloat = private constant [2 x i8] c"\80>"
@want.sqrt_bfloat_8 = private constant [16 x i8] c"\00?\C0\FF\CA?\C0\FF\C0\FF)@\C0\FF\9D?"
@want.floor_bfloat = private constant [2 x i8] c"\00\00"
@want.maxnum_bfloat_8 = private constant [16 x i8] c"\08A\04A @\E0?\E0\C0\F0@\E0\C0\00A"
@want.fmuladd_bfloat_8 = private constant [16 x i8] c"\1EA\0C\C2 \C1b\C1]BvBwB\A4A"
@want.sitofp_bfloat_i32 = private constant [2 x i8] c"?M"
@want.uitofp_bfloat_8_i16 = private constant [16 x i8] c"XG?E\17G\0FG\17G\5CG?G\08F"
@want.fptosi_bfloat_i64 = private constant [8 x i8] c"\00\00\00\00\00\00\00\00"
@want.fptosi_bfloat_8_i16 = private constant [16 x i8] c"\00\00\FB\FF\02\00\F8\FF\F9\FF\07\00\F9\FF\01\00"
@want.fma_half_8 = private constant [16 x i8] c"\F0Hb\D0\00\C9\10\CB\E8R\B0S\B8S M"

@name.store_lane_half_8_0 = private constant [20 x i8] c"store_lane_half_8_0\00"
@name.store_lane_half_8_3 = private constant [20 x i8] c"store_lane_half_8_3\00"
@name.store_lane_half_16_9 = private constant [21 x i8] c"store_lane_half_16_9\00"
@name.extract_half_8_0 = private constant [17 x i8] c"extract_half_8_0\00"
@name.extract_half_16_15 = private constant [19 x i8] c"extract_half_16_15\00"
@name.extract_extend_half_8_1 = private constant [24 x i8] c"extract_extend_half_8_1\00"
@name.extract_variable_half_8 = private constant [24 x i8] c"extract_variable_half_8\00"
@name.insert_half_8_0 = private constant [16 x i8] c"insert_half_8_0\00"
@name.insert_half_8_1 = private constant [16 x i8] c"insert_half_8_1\00"
@name.insert_load_half_8_0 = private constant [21 x i8] c"insert_load_half_8_0\00"
@name.insert_variable_half_8 = private constant [23 x i8] c"insert_variable_half_8\00"
@name.splat_half_8 = private constant [13 x i8] c"splat_half_8\00"
@name.sphi_half = private constant [10 x i8] c"sphi_half\00"
@name.phi_half_8 = private constant [11 x i8] c"phi_half_8\00"
@name.select_half_8 = private constant [14 x i8] c"select_half_8\00"
@name.fabs_half_8 = private constant [12 x i8] c"fabs_half_8\00"
@name.copysign_half_8 = private constant [16 x i8] c"copysign_half_8\00"
@name.to_bits_half_8 = private constant [15 x i8] c"to_bits_half_8\00"
@name.from_bits_half_8 = private constant [17 x i8] c"from_bits_half_8\00"
@name.frem_half = private constant [10 x i8] c"frem_half\00"
@name.sqrt_half_8 = private constant [12 x i8] c"sqrt_half_8\00"
@name.floor_half = private constant [11 x i8] c"floor_half\00"
@name.maxnum_half_8 = private constant [14 x i8] c"maxnum_half_8\00"
@name.fmuladd_half_8 = private constant [15 x i8] c"fmuladd_half_8\00"
@name.sitofp_half_i32 = private constant [16 x i8] c"sitofp_half_i32\00"
@name.uitofp_half_8_i16 = private constant [18 x i8] c"uitofp_half_8_i16\00"
@name.fptosi_half_i64 = private constant [16 x i8] c"fptosi_half_i64\00"
@name.fptosi_half_8_i16 = private constant [18 x i8] c"fptosi_half_8_i16\00"
@name.store_lane_bfloat_8_0 = private constant [22 x i8] c"store_lane_bfloat_8_0\00"
@name.store_lane_bfloat_8_3 = private constant [22 x i8] c"store_lane_bfloat_8_3\00"
@name.store_lane_bfloat_16_9 = private constant [23 x i8] c"store_lane_bfloat_16_9\00"
@name.extract_bfloat_8_0 = private constant [19 x i8] c"extract_bfloat_8_0\00"
@name.extract_bfloat_16_15 = private constant [21 x i8] c"extract_bfloat_16_15\00"
@name.extract_extend_bfloat_8_1 = private constant [26 x i8] c"extract_extend_bfloat_8_1\00"
@name.extract_variable_bfloat_8 = private constant [26 x i8] c"extract_variable_bfloat_8\00"
@name.insert_bfloat_8_0 = private constant [18 x i8] c"insert_bfloat_8_0\00"
@name.insert_bfloat_8_1 = private constant [18 x i8] c"insert_bfloat_8_1\00"
@name.insert_load_bfloat_8_0 = private constant [23 x i8] c"insert_load_bfloat_8_0\00"
@name.insert_variable_bfloat_8 = private constant [25 x i8] c"insert_variable_bfloat_8\00"
@name.splat_bfloat_8 = private constant [15 x i8] c"splat_bfloat_8\00"
@name.sphi_bfloat = private constant [12 x i8] c"sphi_bfloat\00"
@name.phi_bfloat_8 = private constant [13 x i8] c"phi_bfloat_8\00"
@name.select_bfloat_8 = private constant [16 x i8] c"select_bfloat_8\00"
@name.fabs_bfloat_8 = private constant [14 x i8] c"fabs_bfloat_8\00"
@name.copysign_bfloat_8 = private constant [18 x i8] c"copysign_bfloat_8\00"
@name.to_bits_bfloat_8 = private constant [17 x i8] c"to_bits_bfloat_8\00"
@name.from_bits_bfloat_8 = private constant [19 x i8] c"from_bits_bfloat_8\00"
@name.frem_bfloat = private constant [12 x i8] c"frem_bfloat\00"
@name.sqrt_bfloat_8 = private constant [14 x i8] c"sqrt_bfloat_8\00"
@name.floor_bfloat = private constant [13 x i8] c"floor_bfloat\00"
@name.maxnum_bfloat_8 = private constant [16 x i8] c"maxnum_bfloat_8\00"
@name.fmuladd_bfloat_8 = private constant [17 x i8] c"fmuladd_bfloat_8\00"
@name.sitofp_bfloat_i32 = private constant [18 x i8] c"sitofp_bfloat_i32\00"
@name.uitofp_bfloat_8_i16 = private constant [20 x i8] c"uitofp_bfloat_8_i16\00"
@name.fptosi_bfloat_i64 = private constant [18 x i8] c"fptosi_bfloat_i64\00"
@name.fptosi_bfloat_8_i16 = private constant [20 x i8] c"fptosi_bfloat_8_i16\00"
@name.fma_half_8 = private constant [11 x i8] c"fma_half_8\00"

; One failure, reported by name, unless the `size` bytes at `got` are `want`.
define internal void @check(ptr %got, ptr %want, i64 %size, ptr %name) {
  %c = call i32 @memcmp(ptr %got, ptr %want, i64 %size)
  %ok = icmp eq i32 %c, 0
  br i1 %ok, label %done, label %failed

failed:
  %p = call i32 @puts(ptr %name)
  %n = load i32, ptr @failures
  %n1 = add i32 %n, 1
  store i32 %n1, ptr @failures
  br label %done

done:
  ret void
}

define i32 @main() #0 {
  %out = alloca [64 x i8], align 64
  %store_lane_half_8_0.1 = load <8 x half>, ptr @half.1, align 1
  call void @store_lane_half_8_0(ptr %out, <8 x half> %store_lane_half_8_0.1)
  call void @check(ptr %out, ptr @want.store_lane_half_8_0, i64 2, ptr @name.store_lane_half_8_0)
  %store_lane_half_8_3.1 = load <8 x half>, ptr @half.1, align 1
  call void @store_lane_half_8_3(ptr %out, <8 x half> %store_lane_half_8_3.1)
  call void @check(ptr %out, ptr @want.store_lane_half_8_3, i64 2, ptr @name.store_lane_half_8_3)
  %store_lane_half_16_9.1 = load <16 x half>, ptr @half.1, align 1
  call void @store_lane_half_16_9(ptr %out, <16 x half> %store_lane_half_16_9.1)
  call void @check(ptr %out, ptr @want.store_lane_half_16_9, i64 2, ptr @name.store_lane_half_16_9)
  %extract_half_8_0.0 = load <8 x half>, ptr @half.0, align 1
  %extract_half_8_0.r = call half @extract_half_8_0(<8 x half> %extract_half_8_0.0)
  store half %extract_half_8_0.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.extract_half_8_0, i64 2, ptr @name.extract_half_8_0)
  %extract_half_16_15.0 = load <16 x half>, ptr @half.0, align 1
  %extract_half_16_15.r = call half @extract_half_16_15(<16 x half> %extract_half_16_15.0)
  store half %extract_half_16_15.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.extract_half_16_15, i64 2, ptr @name.extract_half_16_15)
  %extract_extend_half_8_1.0 = load <8 x half>, ptr @half.0, align 1
  %extract_extend_half_8_1.r = call float @extract_extend_half_8_1(<8 x half> %extract_extend_half_8_1.0)
  store float %extract_extend_half_8_1.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.extract_extend_half_8_1, i64 4, ptr @name.extract_extend_half_8_1)
  %extract_variable_half_8.0 = load <8 x half>, ptr @half.0, align 1
  %extract_variable_half_8.r = call half @extract_variable_half_8(<8 x half> %extract_variable_half_8.0, i64 5)
  store half %extract_variable_half_8.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.extract_variable_half_8, i64 2, ptr @name.extract_variable_half_8)
  %insert_half_8_0.0 = load <8 x half>, ptr @half.0, align 1
  %insert_half_8_0.1 = load half, ptr @half.1, align 1
  %insert_half_8_0.r = call <8 x half> @insert_half_8_0(<8 x half> %insert_half_8_0.0, half %insert_half_8_0.1)
  store <8 x half> %insert_half_8_0.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.insert_half_8_0, i64 16, ptr @name.insert_half_8_0)
  %insert_half_8_1.0 = load <8 x half>, ptr @half.0, align 1
  %insert_half_8_1.1 = load half, ptr @half.1, align 1
  %insert_half_8_1.r = call <8 x half> @insert_half_8_1(<8 x half> %insert_half_8_1.0, half %insert_half_8_1.1)
  store <8 x half> %insert_half_8_1.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.insert_half_8_1, i64 16, ptr @name.insert_half_8_1)
  %insert_load_half_8_0.0 = load <8 x half>, ptr @half.0, align 1
  %insert_load_half_8_0.r = call <8 x half> @insert_load_half_8_0(<8 x half> %insert_load_half_8_0.0, ptr @half.1)
  store <8 x half> %insert_load_half_8_0.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.insert_load_half_8_0, i64 16, ptr @name.insert_load_half_8_0)
  %insert_variable_half_8.0 = load <8 x half>, ptr @half.0, align 1
  %insert_variable_half_8.1 = load half, ptr @half.1, align 1
  %insert_variable_half_8.r = call <8 x half> @insert_variable_half_8(<8 x half> %insert_variable_half_8.0, half %insert_variable_half_8.1, i64 5)
  store <8 x half> %insert_variable_half_8.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.insert_variable_half_8, i64 16, ptr @name.insert_variable_half_8)
  %splat_half_8.0 = load half, ptr @half.0, align 1
  %splat_half_8.r = call <8 x half> @splat_half_8(half %splat_half_8.0)
  store <8 x half> %splat_half_8.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.splat_half_8, i64 16, ptr @name.splat_half_8)
  %sphi_half.1 = load half, ptr @half.1, align 1
  %sphi_half.r = call half @sphi_half(ptr @half.0, half %sphi_half.1, i1 true)
  store half %sphi_half.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.sphi_half, i64 2, ptr @name.sphi_half)
  %phi_half_8.1 = load <8 x half>, ptr @half.1, align 1
  %phi_half_8.r = call <8 x half> @phi_half_8(ptr @half.0, <8 x half> %phi_half_8.1, i1 true)
  store <8 x half> %phi_half_8.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.phi_half_8, i64 16, ptr @name.phi_half_8)
  %select_half_8.0 = load <8 x half>, ptr @half.0, align 1
  %select_half_8.1 = load <8 x half>, ptr @half.1, align 1
  %select_half_8.r = call <8 x half> @select_half_8(<8 x half> %select_half_8.0, <8 x half> %select_half_8.1, i1 true)
  store <8 x half> %select_half_8.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.select_half_8, i64 16, ptr @name.select_half_8)
  %fabs_half_8.0 = load <8 x half>, ptr @half.0, align 1
  %fabs_half_8.r = call <8 x half> @fabs_half_8(<8 x half> %fabs_half_8.0)
  store <8 x half> %fabs_half_8.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.fabs_half_8, i64 16, ptr @name.fabs_half_8)
  %copysign_half_8.0 = load <8 x half>, ptr @half.0, align 1
  %copysign_half_8.1 = load <8 x half>, ptr @half.1, align 1
  %copysign_half_8.r = call <8 x half> @copysign_half_8(<8 x half> %copysign_half_8.0, <8 x half> %copysign_half_8.1)
  store <8 x half> %copysign_half_8.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.copysign_half_8, i64 16, ptr @name.copysign_half_8)
  %to_bits_half_8.0 = load <8 x half>, ptr @half.0, align 1
  %to_bits_half_8.r = call <8 x i16> @to_bits_half_8(<8 x half> %to_bits_half_8.0)
  store <8 x i16> %to_bits_half_8.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.to_bits_half_8, i64 16, ptr @name.to_bits_half_8)
  %from_bits_half_8.0 = load <8 x i16>, ptr @int.0, align 1
  %from_bits_half_8.r = call <8 x half> @from_bits_half_8(<8 x i16> %from_bits_half_8.0)
  store <8 x half> %from_bits_half_8.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.from_bits_half_8, i64 16, ptr @name.from_bits_half_8)
  %frem_half.0 = load half, ptr @half.0, align 1
  %frem_half.1 = load half, ptr @half.1, align 1
  %frem_half.r = call half @frem_half(half %frem_half.0, half %frem_half.1)
  store half %frem_half.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.frem_half, i64 2, ptr @name.frem_half)
  %sqrt_half_8.0 = load <8 x half>, ptr @half.0, align 1
  %sqrt_half_8.r = call <8 x half> @sqrt_half_8(<8 x half> %sqrt_half_8.0)
  store <8 x half> %sqrt_half_8.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.sqrt_half_8, i64 16, ptr @name.sqrt_half_8)
  %floor_half.0 = load half, ptr @half.0, align 1
  %floor_half.r = call half @floor_half(half %floor_half.0)
  store half %floor_half.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.floor_half, i64 2, ptr @name.floor_half)
  %maxnum_half_8.0 = load <8 x half>, ptr @half.0, align 1
  %maxnum_half_8.1 = load <8 x half>, ptr @half.1, align 1
  %maxnum_half_8.r = call <8 x half> @maxnum_half_8(<8 x half> %maxnum_half_8.0, <8 x half> %maxnum_half_8.1)
  store <8 x half> %maxnum_half_8.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.maxnum_half_8, i64 16, ptr @name.maxnum_half_8)
  %fmuladd_half_8.0 = load <8 x half>, ptr @half.0, align 1
  %fmuladd_half_8.1 = load <8 x half>, ptr @half.1, align 1
  %fmuladd_half_8.2 = load <8 x half>, ptr @half.2, align 1
  %fmuladd_half_8.r = call <8 x half> @fmuladd_half_8(<8 x half> %fmuladd_half_8.0, <8 x half> %fmuladd_half_8.1, <8 x half> %fmuladd_half_8.2)
  store <8 x half> %fmuladd_half_8.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.fmuladd_half_8, i64 16, ptr @name.fmuladd_half_8)
  %sitofp_half_i32.0 = load i32, ptr @int.0, align 1
  %sitofp_half_i32.r = call half @sitofp_half_i32(i32 %sitofp_half_i32.0)
  store half %sitofp_half_i32.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.sitofp_half_i32, i64 2, ptr @name.sitofp_half_i32)
  %uitofp_half_8_i16.0 = load <8 x i16>, ptr @int.0, align 1
  %uitofp_half_8_i16.r = call <8 x half> @uitofp_half_8_i16(<8 x i16> %uitofp_half_8_i16.0)
  store <8 x half> %uitofp_half_8_i16.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.uitofp_half_8_i16, i64 16, ptr @name.uitofp_half_8_i16)
  %fptosi_half_i64.0 = load half, ptr @half.0, align 1
  %fptosi_half_i64.r = call i64 @fptosi_half_i64(half %fptosi_half_i64.0)
  store i64 %fptosi_half_i64.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.fptosi_half_i64, i64 8, ptr @name.fptosi_half_i64)
  %fptosi_half_8_i16.0 = load <8 x half>, ptr @half.0, align 1
  %fptosi_half_8_i16.r = call <8 x i16> @fptosi_half_8_i16(<8 x half> %fptosi_half_8_i16.0)
  store <8 x i16> %fptosi_half_8_i16.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.fptosi_half_8_i16, i64 16, ptr @name.fptosi_half_8_i16)
  %store_lane_bfloat_8_0.1 = load <8 x bfloat>, ptr @bfloat.1, align 1
  call void @store_lane_bfloat_8_0(ptr %out, <8 x bfloat> %store_lane_bfloat_8_0.1)
  call void @check(ptr %out, ptr @want.store_lane_bfloat_8_0, i64 2, ptr @name.store_lane_bfloat_8_0)
  %store_lane_bfloat_8_3.1 = load <8 x bfloat>, ptr @bfloat.1, align 1
  call void @store_lane_bfloat_8_3(ptr %out, <8 x bfloat> %store_lane_bfloat_8_3.1)
  call void @check(ptr %out, ptr @want.store_lane_bfloat_8_3, i64 2, ptr @name.store_lane_bfloat_8_3)
  %store_lane_bfloat_16_9.1 = load <16 x bfloat>, ptr @bfloat.1, align 1
  call void @store_lane_bfloat_16_9(ptr %out, <16 x bfloat> %store_lane_bfloat_16_9.1)
  call void @check(ptr %out, ptr @want.store_lane_bfloat_16_9, i64 2, ptr @name.store_lane_bfloat_16_9)
  %extract_bfloat_8_0.0 = load <8 x bfloat>, ptr @bfloat.0, align 1
  %extract_bfloat_8_0.r = call bfloat @extract_bfloat_8_0(<8 x bfloat> %extract_bfloat_8_0.0)
  store bfloat %extract_bfloat_8_0.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.extract_bfloat_8_0, i64 2, ptr @name.extract_bfloat_8_0)
  %extract_bfloat_16_15.0 = load <16 x bfloat>, ptr @bfloat.0, align 1
  %extract_bfloat_16_15.r = call bfloat @extract_bfloat_16_15(<16 x bfloat> %extract_bfloat_16_15.0)
  store bfloat %extract_bfloat_16_15.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.extract_bfloat_16_15, i64 2, ptr @name.extract_bfloat_16_15)
  %extract_extend_bfloat_8_1.0 = load <8 x bfloat>, ptr @bfloat.0, align 1
  %extract_extend_bfloat_8_1.r = call float @extract_extend_bfloat_8_1(<8 x bfloat> %extract_extend_bfloat_8_1.0)
  store float %extract_extend_bfloat_8_1.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.extract_extend_bfloat_8_1, i64 4, ptr @name.extract_extend_bfloat_8_1)
  %extract_variable_bfloat_8.0 = load <8 x bfloat>, ptr @bfloat.0, align 1
  %extract_variable_bfloat_8.r = call bfloat @extract_variable_bfloat_8(<8 x bfloat> %extract_variable_bfloat_8.0, i64 5)
  store bfloat %extract_variable_bfloat_8.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.extract_variable_bfloat_8, i64 2, ptr @name.extract_variable_bfloat_8)
  %insert_bfloat_8_0.0 = load <8 x bfloat>, ptr @bfloat.0, align 1
  %insert_bfloat_8_0.1 = load bfloat, ptr @bfloat.1, align 1
  %insert_bfloat_8_0.r = call <8 x bfloat> @insert_bfloat_8_0(<8 x bfloat> %insert_bfloat_8_0.0, bfloat %insert_bfloat_8_0.1)
  store <8 x bfloat> %insert_bfloat_8_0.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.insert_bfloat_8_0, i64 16, ptr @name.insert_bfloat_8_0)
  %insert_bfloat_8_1.0 = load <8 x bfloat>, ptr @bfloat.0, align 1
  %insert_bfloat_8_1.1 = load bfloat, ptr @bfloat.1, align 1
  %insert_bfloat_8_1.r = call <8 x bfloat> @insert_bfloat_8_1(<8 x bfloat> %insert_bfloat_8_1.0, bfloat %insert_bfloat_8_1.1)
  store <8 x bfloat> %insert_bfloat_8_1.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.insert_bfloat_8_1, i64 16, ptr @name.insert_bfloat_8_1)
  %insert_load_bfloat_8_0.0 = load <8 x bfloat>, ptr @bfloat.0, align 1
  %insert_load_bfloat_8_0.r = call <8 x bfloat> @insert_load_bfloat_8_0(<8 x bfloat> %insert_load_bfloat_8_0.0, ptr @bfloat.1)
  store <8 x bfloat> %insert_load_bfloat_8_0.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.insert_load_bfloat_8_0, i64 16, ptr @name.insert_load_bfloat_8_0)
  %insert_variable_bfloat_8.0 = load <8 x bfloat>, ptr @bfloat.0, align 1
  %insert_variable_bfloat_8.1 = load bfloat, ptr @bfloat.1, align 1
  %insert_variable_bfloat_8.r = call <8 x bfloat> @insert_variable_bfloat_8(<8 x bfloat> %insert_variable_bfloat_8.0, bfloat %insert_variable_bfloat_8.1, i64 5)
  store <8 x bfloat> %insert_variable_bfloat_8.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.insert_variable_bfloat_8, i64 16, ptr @name.insert_variable_bfloat_8)
  %splat_bfloat_8.0 = load bfloat, ptr @bfloat.0, align 1
  %splat_bfloat_8.r = call <8 x bfloat> @splat_bfloat_8(bfloat %splat_bfloat_8.0)
  store <8 x bfloat> %splat_bfloat_8.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.splat_bfloat_8, i64 16, ptr @name.splat_bfloat_8)
  %sphi_bfloat.1 = load bfloat, ptr @bfloat.1, align 1
  %sphi_bfloat.r = call bfloat @sphi_bfloat(ptr @bfloat.0, bfloat %sphi_bfloat.1, i1 true)
  store bfloat %sphi_bfloat.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.sphi_bfloat, i64 2, ptr @name.sphi_bfloat)
  %phi_bfloat_8.1 = load <8 x bfloat>, ptr @bfloat.1, align 1
  %phi_bfloat_8.r = call <8 x bfloat> @phi_bfloat_8(ptr @bfloat.0, <8 x bfloat> %phi_bfloat_8.1, i1 true)
  store <8 x bfloat> %phi_bfloat_8.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.phi_bfloat_8, i64 16, ptr @name.phi_bfloat_8)
  %select_bfloat_8.0 = load <8 x bfloat>, ptr @bfloat.0, align 1
  %select_bfloat_8.1 = load <8 x bfloat>, ptr @bfloat.1, align 1
  %select_bfloat_8.r = call <8 x bfloat> @select_bfloat_8(<8 x bfloat> %select_bfloat_8.0, <8 x bfloat> %select_bfloat_8.1, i1 true)
  store <8 x bfloat> %select_bfloat_8.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.select_bfloat_8, i64 16, ptr @name.select_bfloat_8)
  %fabs_bfloat_8.0 = load <8 x bfloat>, ptr @bfloat.0, align 1
  %fabs_bfloat_8.r = call <8 x bfloat> @fabs_bfloat_8(<8 x bfloat> %fabs_bfloat_8.0)
  store <8 x bfloat> %fabs_bfloat_8.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.fabs_bfloat_8, i64 16, ptr @name.fabs_bfloat_8)
  %copysign_bfloat_8.0 = load <8 x bfloat>, ptr @bfloat.0, align 1
  %copysign_bfloat_8.1 = load <8 x bfloat>, ptr @bfloat.1, align 1
  %copysign_bfloat_8.r = call <8 x bfloat> @copysign_bfloat_8(<8 x bfloat> %copysign_bfloat_8.0, <8 x bfloat> %copysign_bfloat_8.1)
  store <8 x bfloat> %copysign_bfloat_8.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.copysign_bfloat_8, i64 16, ptr @name.copysign_bfloat_8)
  %to_bits_bfloat_8.0 = load <8 x bfloat>, ptr @bfloat.0, align 1
  %to_bits_bfloat_8.r = call <8 x i16> @to_bits_bfloat_8(<8 x bfloat> %to_bits_bfloat_8.0)
  store <8 x i16> %to_bits_bfloat_8.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.to_bits_bfloat_8, i64 16, ptr @name.to_bits_bfloat_8)
  %from_bits_bfloat_8.0 = load <8 x i16>, ptr @int.0, align 1
  %from_bits_bfloat_8.r = call <8 x bfloat> @from_bits_bfloat_8(<8 x i16> %from_bits_bfloat_8.0)
  store <8 x bfloat> %from_bits_bfloat_8.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.from_bits_bfloat_8, i64 16, ptr @name.from_bits_bfloat_8)
  %frem_bfloat.0 = load bfloat, ptr @bfloat.0, align 1
  %frem_bfloat.1 = load bfloat, ptr @bfloat.1, align 1
  %frem_bfloat.r = call bfloat @frem_bfloat(bfloat %frem_bfloat.0, bfloat %frem_bfloat.1)
  store bfloat %frem_bfloat.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.frem_bfloat, i64 2, ptr @name.frem_bfloat)
  %sqrt_bfloat_8.0 = load <8 x bfloat>, ptr @bfloat.0, align 1
  %sqrt_bfloat_8.r = call <8 x bfloat> @sqrt_bfloat_8(<8 x bfloat> %sqrt_bfloat_8.0)
  store <8 x bfloat> %sqrt_bfloat_8.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.sqrt_bfloat_8, i64 16, ptr @name.sqrt_bfloat_8)
  %floor_bfloat.0 = load bfloat, ptr @bfloat.0, align 1
  %floor_bfloat.r = call bfloat @floor_bfloat(bfloat %floor_bfloat.0)
  store bfloat %floor_bfloat.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.floor_bfloat, i64 2, ptr @name.floor_bfloat)
  %maxnum_bfloat_8.0 = load <8 x bfloat>, ptr @bfloat.0, align 1
  %maxnum_bfloat_8.1 = load <8 x bfloat>, ptr @bfloat.1, align 1
  %maxnum_bfloat_8.r = call <8 x bfloat> @maxnum_bfloat_8(<8 x bfloat> %maxnum_bfloat_8.0, <8 x bfloat> %maxnum_bfloat_8.1)
  store <8 x bfloat> %maxnum_bfloat_8.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.maxnum_bfloat_8, i64 16, ptr @name.maxnum_bfloat_8)
  %fmuladd_bfloat_8.0 = load <8 x bfloat>, ptr @bfloat.0, align 1
  %fmuladd_bfloat_8.1 = load <8 x bfloat>, ptr @bfloat.1, align 1
  %fmuladd_bfloat_8.2 = load <8 x bfloat>, ptr @bfloat.2, align 1
  %fmuladd_bfloat_8.r = call <8 x bfloat> @fmuladd_bfloat_8(<8 x bfloat> %fmuladd_bfloat_8.0, <8 x bfloat> %fmuladd_bfloat_8.1, <8 x bfloat> %fmuladd_bfloat_8.2)
  store <8 x bfloat> %fmuladd_bfloat_8.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.fmuladd_bfloat_8, i64 16, ptr @name.fmuladd_bfloat_8)
  %sitofp_bfloat_i32.0 = load i32, ptr @int.0, align 1
  %sitofp_bfloat_i32.r = call bfloat @sitofp_bfloat_i32(i32 %sitofp_bfloat_i32.0)
  store bfloat %sitofp_bfloat_i32.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.sitofp_bfloat_i32, i64 2, ptr @name.sitofp_bfloat_i32)
  %uitofp_bfloat_8_i16.0 = load <8 x i16>, ptr @int.0, align 1
  %uitofp_bfloat_8_i16.r = call <8 x bfloat> @uitofp_bfloat_8_i16(<8 x i16> %uitofp_bfloat_8_i16.0)
  store <8 x bfloat> %uitofp_bfloat_8_i16.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.uitofp_bfloat_8_i16, i64 16, ptr @name.uitofp_bfloat_8_i16)
  %fptosi_bfloat_i64.0 = load bfloat, ptr @bfloat.0, align 1
  %fptosi_bfloat_i64.r = call i64 @fptosi_bfloat_i64(bfloat %fptosi_bfloat_i64.0)
  store i64 %fptosi_bfloat_i64.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.fptosi_bfloat_i64, i64 8, ptr @name.fptosi_bfloat_i64)
  %fptosi_bfloat_8_i16.0 = load <8 x bfloat>, ptr @bfloat.0, align 1
  %fptosi_bfloat_8_i16.r = call <8 x i16> @fptosi_bfloat_8_i16(<8 x bfloat> %fptosi_bfloat_8_i16.0)
  store <8 x i16> %fptosi_bfloat_8_i16.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.fptosi_bfloat_8_i16, i64 16, ptr @name.fptosi_bfloat_8_i16)
  %fma_half_8.0 = load <8 x half>, ptr @half.0, align 1
  %fma_half_8.1 = load <8 x half>, ptr @half.1, align 1
  %fma_half_8.2 = load <8 x half>, ptr @half.2, align 1
  %fma_half_8.r = call <8 x half> @fma_half_8(<8 x half> %fma_half_8.0, <8 x half> %fma_half_8.1, <8 x half> %fma_half_8.2)
  store <8 x half> %fma_half_8.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.fma_half_8, i64 16, ptr @name.fma_half_8)
  %n = load i32, ptr @failures
  ret i32 %n
}

attributes #0 = { "target-cpu"="haswell" }
