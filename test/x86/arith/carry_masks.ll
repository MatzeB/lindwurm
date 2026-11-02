target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

define i32 @mask_ult_8_32(i8 %a, i8 %b) {
 %c = icmp ult i8 %a, %b
 %m = sext i1 %c to i32
 ret i32 %m
}

define i32 @mask_uge_8_32(i8 %a, i8 %b) {
 %c = icmp uge i8 %a, %b
 %m = sext i1 %c to i32
 ret i32 %m
}

define i32 @mask_ugt_8_32(i8 %a, i8 %b) {
 %c = icmp ugt i8 %a, %b
 %m = sext i1 %c to i32
 ret i32 %m
}

define i32 @mask_ule_8_32(i8 %a, i8 %b) {
 %c = icmp ule i8 %a, %b
 %m = sext i1 %c to i32
 ret i32 %m
}

define i32 @mask_slt_8_32(i8 %a, i8 %b) {
 %c = icmp slt i8 %a, %b
 %m = sext i1 %c to i32
 ret i32 %m
}

define i32 @mask_sge_8_32(i8 %a, i8 %b) {
 %c = icmp sge i8 %a, %b
 %m = sext i1 %c to i32
 ret i32 %m
}

define i64 @mask_ult_8_64(i8 %a, i8 %b) {
 %c = icmp ult i8 %a, %b
 %m = sext i1 %c to i64
 ret i64 %m
}

define i64 @mask_uge_8_64(i8 %a, i8 %b) {
 %c = icmp uge i8 %a, %b
 %m = sext i1 %c to i64
 ret i64 %m
}

define i64 @mask_ugt_8_64(i8 %a, i8 %b) {
 %c = icmp ugt i8 %a, %b
 %m = sext i1 %c to i64
 ret i64 %m
}

define i64 @mask_ule_8_64(i8 %a, i8 %b) {
 %c = icmp ule i8 %a, %b
 %m = sext i1 %c to i64
 ret i64 %m
}

define i64 @mask_slt_8_64(i8 %a, i8 %b) {
 %c = icmp slt i8 %a, %b
 %m = sext i1 %c to i64
 ret i64 %m
}

define i64 @mask_sge_8_64(i8 %a, i8 %b) {
 %c = icmp sge i8 %a, %b
 %m = sext i1 %c to i64
 ret i64 %m
}

define i32 @mask_ult_16_32(i16 %a, i16 %b) {
 %c = icmp ult i16 %a, %b
 %m = sext i1 %c to i32
 ret i32 %m
}

define i32 @mask_uge_16_32(i16 %a, i16 %b) {
 %c = icmp uge i16 %a, %b
 %m = sext i1 %c to i32
 ret i32 %m
}

define i32 @mask_ugt_16_32(i16 %a, i16 %b) {
 %c = icmp ugt i16 %a, %b
 %m = sext i1 %c to i32
 ret i32 %m
}

define i32 @mask_ule_16_32(i16 %a, i16 %b) {
 %c = icmp ule i16 %a, %b
 %m = sext i1 %c to i32
 ret i32 %m
}

define i32 @mask_slt_16_32(i16 %a, i16 %b) {
 %c = icmp slt i16 %a, %b
 %m = sext i1 %c to i32
 ret i32 %m
}

define i32 @mask_sge_16_32(i16 %a, i16 %b) {
 %c = icmp sge i16 %a, %b
 %m = sext i1 %c to i32
 ret i32 %m
}

define i64 @mask_ult_16_64(i16 %a, i16 %b) {
 %c = icmp ult i16 %a, %b
 %m = sext i1 %c to i64
 ret i64 %m
}

define i64 @mask_uge_16_64(i16 %a, i16 %b) {
 %c = icmp uge i16 %a, %b
 %m = sext i1 %c to i64
 ret i64 %m
}

define i64 @mask_ugt_16_64(i16 %a, i16 %b) {
 %c = icmp ugt i16 %a, %b
 %m = sext i1 %c to i64
 ret i64 %m
}

define i64 @mask_ule_16_64(i16 %a, i16 %b) {
 %c = icmp ule i16 %a, %b
 %m = sext i1 %c to i64
 ret i64 %m
}

define i64 @mask_slt_16_64(i16 %a, i16 %b) {
 %c = icmp slt i16 %a, %b
 %m = sext i1 %c to i64
 ret i64 %m
}

define i64 @mask_sge_16_64(i16 %a, i16 %b) {
 %c = icmp sge i16 %a, %b
 %m = sext i1 %c to i64
 ret i64 %m
}

define i32 @mask_ult_32_32(i32 %a, i32 %b) {
 %c = icmp ult i32 %a, %b
 %m = sext i1 %c to i32
 ret i32 %m
}

define i32 @mask_uge_32_32(i32 %a, i32 %b) {
 %c = icmp uge i32 %a, %b
 %m = sext i1 %c to i32
 ret i32 %m
}

define i32 @mask_ugt_32_32(i32 %a, i32 %b) {
 %c = icmp ugt i32 %a, %b
 %m = sext i1 %c to i32
 ret i32 %m
}

define i32 @mask_ule_32_32(i32 %a, i32 %b) {
 %c = icmp ule i32 %a, %b
 %m = sext i1 %c to i32
 ret i32 %m
}

define i32 @mask_slt_32_32(i32 %a, i32 %b) {
 %c = icmp slt i32 %a, %b
 %m = sext i1 %c to i32
 ret i32 %m
}

define i32 @mask_sge_32_32(i32 %a, i32 %b) {
 %c = icmp sge i32 %a, %b
 %m = sext i1 %c to i32
 ret i32 %m
}

define i64 @mask_ult_32_64(i32 %a, i32 %b) {
 %c = icmp ult i32 %a, %b
 %m = sext i1 %c to i64
 ret i64 %m
}

define i64 @mask_uge_32_64(i32 %a, i32 %b) {
 %c = icmp uge i32 %a, %b
 %m = sext i1 %c to i64
 ret i64 %m
}

define i64 @mask_ugt_32_64(i32 %a, i32 %b) {
 %c = icmp ugt i32 %a, %b
 %m = sext i1 %c to i64
 ret i64 %m
}

define i64 @mask_ule_32_64(i32 %a, i32 %b) {
 %c = icmp ule i32 %a, %b
 %m = sext i1 %c to i64
 ret i64 %m
}

define i64 @mask_slt_32_64(i32 %a, i32 %b) {
 %c = icmp slt i32 %a, %b
 %m = sext i1 %c to i64
 ret i64 %m
}

define i64 @mask_sge_32_64(i32 %a, i32 %b) {
 %c = icmp sge i32 %a, %b
 %m = sext i1 %c to i64
 ret i64 %m
}

define i32 @mask_ult_64_32(i64 %a, i64 %b) {
 %c = icmp ult i64 %a, %b
 %m = sext i1 %c to i32
 ret i32 %m
}

define i32 @mask_uge_64_32(i64 %a, i64 %b) {
 %c = icmp uge i64 %a, %b
 %m = sext i1 %c to i32
 ret i32 %m
}

define i32 @mask_ugt_64_32(i64 %a, i64 %b) {
 %c = icmp ugt i64 %a, %b
 %m = sext i1 %c to i32
 ret i32 %m
}

define i32 @mask_ule_64_32(i64 %a, i64 %b) {
 %c = icmp ule i64 %a, %b
 %m = sext i1 %c to i32
 ret i32 %m
}

define i32 @mask_slt_64_32(i64 %a, i64 %b) {
 %c = icmp slt i64 %a, %b
 %m = sext i1 %c to i32
 ret i32 %m
}

define i32 @mask_sge_64_32(i64 %a, i64 %b) {
 %c = icmp sge i64 %a, %b
 %m = sext i1 %c to i32
 ret i32 %m
}

define i64 @mask_ult_64_64(i64 %a, i64 %b) {
 %c = icmp ult i64 %a, %b
 %m = sext i1 %c to i64
 ret i64 %m
}

define i64 @mask_uge_64_64(i64 %a, i64 %b) {
 %c = icmp uge i64 %a, %b
 %m = sext i1 %c to i64
 ret i64 %m
}

define i64 @mask_ugt_64_64(i64 %a, i64 %b) {
 %c = icmp ugt i64 %a, %b
 %m = sext i1 %c to i64
 ret i64 %m
}

define i64 @mask_ule_64_64(i64 %a, i64 %b) {
 %c = icmp ule i64 %a, %b
 %m = sext i1 %c to i64
 ret i64 %m
}

define i64 @mask_slt_64_64(i64 %a, i64 %b) {
 %c = icmp slt i64 %a, %b
 %m = sext i1 %c to i64
 ret i64 %m
}

define i64 @mask_sge_64_64(i64 %a, i64 %b) {
 %c = icmp sge i64 %a, %b
 %m = sext i1 %c to i64
 ret i64 %m
}

define i64 @mask_shared(i64 %a, i64 %b, ptr %p) {
 %c = icmp ult i64 %a, %b
 store i1 %c, ptr %p
 %m = sext i1 %c to i64
 ret i64 %m
}
define i64 @mask_frozen(i64 %a, i64 %b) {
 %c = icmp ult i64 %a, %b
 %f = freeze i1 %c
 %m = sext i1 %f to i64
 ret i64 %m
}
define i64 @mask_sum(i64 %a, i64 %b) {
 %s = add i64 %a, %b
 %c = icmp ult i64 %s, %a
 %m = sext i1 %c to i64
 ret i64 %m
}
define i64 @mask_zero(i64 %a) {
 %c = icmp eq i64 %a, 0
 %m = sext i1 %c to i64
 ret i64 %m
}
define i64 @mask_nonzero(i64 %a) {
 %c = icmp ne i64 %a, 0
 %m = sext i1 %c to i64
 ret i64 %m
}
