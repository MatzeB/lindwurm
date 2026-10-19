; Runs the functions of mask_bits.ll (cg.mask_bits.t) on fixed inputs and
; compares each mask with the one computed beforehand. A failed check
; prints its number; the exit status counts the failures.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"
declare i32 @printf(ptr, ...)
@format = private constant [11 x i8] c"failed %d\0A\00"

declare i8 @eq_8i32(ptr, ptr)
@eq_8i32.a = private constant [8 x i32] [i32 527858757, i32 1038467225, i32 1904202612, i32 639840853, i32 1721854523, i32 -1661267722, i32 -1088461400, i32 187951464]
@eq_8i32.b = private constant [8 x i32] [i32 -1216636254, i32 1038467225, i32 1141282117, i32 639840853, i32 504454731, i32 -1661267722, i32 -1088461400, i32 2071982903]
declare i8 @sgt_8i32_sse2(ptr, ptr)
@sgt_8i32_sse2.a = private constant [8 x i32] [i32 1599479168, i32 -904927395, i32 1982032882, i32 -1267962325, i32 818800919, i32 1691107634, i32 -864195088, i32 -596184694]
@sgt_8i32_sse2.b = private constant [8 x i32] [i32 1599479168, i32 -904927395, i32 1982032882, i32 -1267962325, i32 -696227655, i32 1691107634, i32 -791162561, i32 879047250]
declare i32 @eq_32i8(ptr, ptr)
@eq_32i8.a = private constant [32 x i8] [i8 -99, i8 3, i8 -117, i8 55, i8 78, i8 -119, i8 86, i8 59, i8 64, i8 -124, i8 103, i8 -105, i8 -36, i8 -28, i8 -68, i8 -3, i8 108, i8 48, i8 53, i8 0, i8 108, i8 -73, i8 60, i8 23, i8 -110, i8 93, i8 -82, i8 -22, i8 46, i8 57, i8 -53, i8 46]
@eq_32i8.b = private constant [32 x i8] [i8 -99, i8 -81, i8 -117, i8 55, i8 78, i8 -119, i8 86, i8 119, i8 64, i8 -124, i8 79, i8 -105, i8 48, i8 105, i8 -54, i8 -3, i8 -112, i8 43, i8 -62, i8 -61, i8 83, i8 -73, i8 -52, i8 23, i8 -56, i8 -42, i8 104, i8 34, i8 21, i8 -53, i8 -53, i8 -37]
declare i16 @ult_16i16(ptr, ptr)
@ult_16i16.a = private constant [16 x i16] [i16 32679, i16 11597, i16 -9160, i16 -21085, i16 31701, i16 2924, i16 14591, i16 -24497, i16 13854, i16 -28270, i16 7300, i16 14867, i16 4043, i16 30891, i16 1947, i16 5747]
@ult_16i16.b = private constant [16 x i16] [i16 11806, i16 -31251, i16 90, i16 -21085, i16 31701, i16 2924, i16 13968, i16 -24497, i16 20770, i16 -28270, i16 26186, i16 11054, i16 -10988, i16 30891, i16 1947, i16 4306]
declare i4 @olt_4f64(ptr, ptr)
@olt_4f64.a = private constant [4 x double] [double 9.5, double -10.0, double 10.5, double 8.75]
@olt_4f64.b = private constant [4 x double] [double -7.25, double 6.0, double 0.75, double 5.0]
declare i8 @ogt_8f32(ptr, ptr)
@ogt_8f32.a = private constant [8 x float] [float 12.25, float 7.75, float -4.0, float 10.5, float -11.75, float -6.25, float -7.5, float 6.25]
@ogt_8f32.b = private constant [8 x float] [float 8.25, float 7.75, float -6.75, float -11.25, float -5.5, float -6.25, float -9.0, float -6.75]
declare i16 @sgt_16i32(ptr, ptr)
@sgt_16i32.a = private constant [16 x i32] [i32 -74466702, i32 207536007, i32 -362968643, i32 -639521340, i32 -1269737253, i32 -541118954, i32 -642010058, i32 1941783102, i32 1528384400, i32 1573681374, i32 202907304, i32 1994456837, i32 -853055875, i32 54321463, i32 -1592746739, i32 164865207]
@sgt_16i32.b = private constant [16 x i32] [i32 -1757366610, i32 694318095, i32 -362968643, i32 -639521340, i32 169323131, i32 -541118954, i32 276142536, i32 2047326850, i32 894635406, i32 1573681374, i32 403514322, i32 -855545879, i32 -853055875, i32 54321463, i32 -826830907, i32 -1532051690]
declare i64 @eq_64i8(ptr, ptr)
@eq_64i8.a = private constant [64 x i8] [i8 -116, i8 -66, i8 99, i8 -3, i8 22, i8 -108, i8 -59, i8 72, i8 -122, i8 117, i8 12, i8 -4, i8 114, i8 -110, i8 -3, i8 122, i8 9, i8 -49, i8 18, i8 22, i8 124, i8 115, i8 -68, i8 -120, i8 -64, i8 25, i8 16, i8 44, i8 23, i8 -115, i8 109, i8 51, i8 56, i8 -61, i8 -110, i8 -127, i8 1, i8 105, i8 -73, i8 -31, i8 -121, i8 91, i8 90, i8 118, i8 69, i8 115, i8 72, i8 -28, i8 23, i8 110, i8 -95, i8 27, i8 -127, i8 93, i8 18, i8 113, i8 31, i8 -55, i8 -44, i8 116, i8 126, i8 41, i8 -50, i8 89]
@eq_64i8.b = private constant [64 x i8] [i8 -104, i8 -66, i8 99, i8 -96, i8 -115, i8 -108, i8 -93, i8 121, i8 -122, i8 -16, i8 -72, i8 -60, i8 96, i8 -110, i8 83, i8 -94, i8 -106, i8 66, i8 15, i8 22, i8 76, i8 -60, i8 -68, i8 -120, i8 122, i8 63, i8 -58, i8 -51, i8 20, i8 -16, i8 109, i8 2, i8 17, i8 -60, i8 62, i8 71, i8 1, i8 46, i8 -73, i8 -82, i8 104, i8 91, i8 117, i8 -73, i8 -113, i8 68, i8 72, i8 -28, i8 -14, i8 -86, i8 123, i8 -57, i8 64, i8 93, i8 18, i8 113, i8 50, i8 65, i8 -44, i8 23, i8 93, i8 57, i8 -18, i8 74]
declare i8 @slt_8i64(ptr, ptr)
@slt_8i64.a = private constant [8 x i64] [i64 -7434060842566207822, i64 -5785973640864626112, i64 -8495590480542516221, i64 8063398934206636104, i64 4802561287093977565, i64 -1346839600141905978, i64 7779246409300396136, i64 -635056959669595826]
@slt_8i64.b = private constant [8 x i64] [i64 -7434060842566207822, i64 -5785973640864626112, i64 -8495590480542516221, i64 8063398934206636104, i64 4802561287093977565, i64 960394154493407248, i64 7779246409300396136, i64 -8611806067699747590]
declare i24 @ne_24i32(ptr, ptr)
@ne_24i32.a = private constant [24 x i32] [i32 1702345613, i32 1082324351, i32 -186151291, i32 -1477600125, i32 -754667844, i32 2119987938, i32 -2003464228, i32 922588907, i32 320920311, i32 672030333, i32 505008678, i32 887823098, i32 775348728, i32 -1355164326, i32 -595024588, i32 -137275760, i32 1184732238, i32 466780510, i32 -984787633, i32 -163576772, i32 778794592, i32 -1418381037, i32 280034627, i32 1887658204]
@ne_24i32.b = private constant [24 x i32] [i32 1302206704, i32 1082324351, i32 785080631, i32 -11089457, i32 -1941750115, i32 -232456773, i32 1610975073, i32 -1312124533, i32 603673977, i32 672030333, i32 505008678, i32 1248972565, i32 775348728, i32 988451608, i32 -611543554, i32 1151566390, i32 1100279006, i32 2146118846, i32 -1551700700, i32 -418340243, i32 778794592, i32 -121935043, i32 1283375382, i32 714248050]

define internal i32 @check(i32 %number, i64 %actual, i64 %expected) {
  %same = icmp eq i64 %actual, %expected
  br i1 %same, label %ok, label %failed
ok:
  ret i32 0
failed:
  call i32 (ptr, ...) @printf(ptr @format, i32 %number)
  ret i32 1
}

define i32 @main() {
  %m0 = call i8 @eq_8i32(ptr @eq_8i32.a, ptr @eq_8i32.b)
  %x0 = zext i8 %m0 to i64
  %r0 = call i32 @check(i32 0, i64 %x0, i64 106)
  %s0 = add i32 0, %r0
  %m1 = call i8 @sgt_8i32_sse2(ptr @sgt_8i32_sse2.a, ptr @sgt_8i32_sse2.b)
  %x1 = zext i8 %m1 to i64
  %r1 = call i32 @check(i32 1, i64 %x1, i64 16)
  %s1 = add i32 %s0, %r1
  %m2 = call i32 @eq_32i8(ptr @eq_32i8.a, ptr @eq_32i8.b)
  %x2 = zext i32 %m2 to i64
  %r2 = call i32 @check(i32 2, i64 %x2, i64 1084263293)
  %s2 = add i32 %s1, %r2
  %m3 = call i16 @ult_16i16(ptr @ult_16i16.a, ptr @ult_16i16.b)
  %x3 = zext i16 %m3 to i64
  %r3 = call i32 @check(i32 3, i64 %x3, i64 5378)
  %s3 = add i32 %s2, %r3
  %m4 = call i4 @olt_4f64(ptr @olt_4f64.a, ptr @olt_4f64.b)
  %x4 = zext i4 %m4 to i64
  %r4 = call i32 @check(i32 4, i64 %x4, i64 2)
  %s4 = add i32 %s3, %r4
  %m5 = call i8 @ogt_8f32(ptr @ogt_8f32.a, ptr @ogt_8f32.b)
  %x5 = zext i8 %m5 to i64
  %r5 = call i32 @check(i32 5, i64 %x5, i64 205)
  %s5 = add i32 %s4, %r5
  %m6 = call i16 @sgt_16i32(ptr @sgt_16i32.a, ptr @sgt_16i32.b)
  %x6 = zext i16 %m6 to i64
  %r6 = call i32 @check(i32 6, i64 %x6, i64 35073)
  %s6 = add i32 %s5, %r6
  %m7 = call i64 @eq_64i8(ptr @eq_64i8.a, ptr @eq_64i8.b)
  %r7 = call i32 @check(i32 7, i64 %m7, i64 351494420874928422)
  %s7 = add i32 %s6, %r7
  %m8 = call i8 @slt_8i64(ptr @slt_8i64.a, ptr @slt_8i64.b)
  %x8 = zext i8 %m8 to i64
  %r8 = call i32 @check(i32 8, i64 %x8, i64 32)
  %s8 = add i32 %s7, %r8
  %m9 = call i24 @ne_24i32(ptr @ne_24i32.a, ptr @ne_24i32.b)
  %x9 = zext i24 %m9 to i64
  %r9 = call i32 @check(i32 9, i64 %x9, i64 15723005)
  %s9 = add i32 %s8, %r9
  ret i32 %s9
}
