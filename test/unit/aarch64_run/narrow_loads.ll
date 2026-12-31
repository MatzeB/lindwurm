target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; Stores of one width followed by a load of another from the same
; address whose readers see only its low byte or halfword.

define i64 @s8_s8at0_l32_zb(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i8
  store i8 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 0
  %sb = trunc i64 %b to i8
  store i8 %sb, ptr %pb, align 1
  %w = load i32, ptr %p, align 1
  %bt = trunc i64 %b to i32
  %t = trunc i32 %w to i8
  %r = zext i8 %t to i64
  ret i64 %r
}

define i64 @s8_s8at0_l32_ch(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i8
  store i8 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 0
  %sb = trunc i64 %b to i8
  store i8 %sb, ptr %pb, align 1
  %w = load i32, ptr %p, align 1
  %bt = trunc i64 %b to i32
  %t = trunc i32 %w to i16
  %u = trunc i64 %b to i16
  %c = icmp slt i16 %t, %u
  %r = zext i1 %c to i64
  ret i64 %r
}

define i64 @s8_s8at0_l64_cb(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i8
  store i8 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 0
  %sb = trunc i64 %b to i8
  store i8 %sb, ptr %pb, align 1
  %w = load i64, ptr %p, align 1
  %bt = add i64 %b, 0
  %m = and i64 %w, 255
  %bb = and i64 %bt, 255
  %c = icmp ugt i64 %m, %bb
  %r = zext i1 %c to i64
  ret i64 %r
}

define i64 @s8_s8at1_l32_m7(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i8
  store i8 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 1
  %sb = trunc i64 %b to i8
  store i8 %sb, ptr %pb, align 1
  %w = load i32, ptr %p, align 1
  %bt = trunc i64 %b to i32
  %m = and i32 %w, 127
  %r = zext i32 %m to i64
  ret i64 %r
}

define i64 @s8_s8at1_l64_mh(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i8
  store i8 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 1
  %sb = trunc i64 %b to i8
  store i8 %sb, ptr %pb, align 1
  %w = load i64, ptr %p, align 1
  %bt = add i64 %b, 0
  %m = and i64 %w, 65535
  %r = add i64 %m, 0
  ret i64 %r
}

define i64 @s8_s8at2_l32_mb(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i8
  store i8 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 2
  %sb = trunc i64 %b to i8
  store i8 %sb, ptr %pb, align 1
  %w = load i32, ptr %p, align 1
  %bt = trunc i64 %b to i32
  %m = and i32 %w, 255
  %r = zext i32 %m to i64
  ret i64 %r
}

define i64 @s8_s8at2_l64_sh(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i8
  store i8 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 2
  %sb = trunc i64 %b to i8
  store i8 %sb, ptr %pb, align 1
  %w = load i64, ptr %p, align 1
  %bt = add i64 %b, 0
  %t = trunc i64 %w to i16
  %r = sext i16 %t to i64
  ret i64 %r
}

define i64 @s8_s8at3_l32_sb(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i8
  store i8 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 3
  %sb = trunc i64 %b to i8
  store i8 %sb, ptr %pb, align 1
  %w = load i32, ptr %p, align 1
  %bt = trunc i64 %b to i32
  %t = trunc i32 %w to i8
  %r = sext i8 %t to i64
  ret i64 %r
}

define i64 @s8_s8at3_l64_zb(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i8
  store i8 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 3
  %sb = trunc i64 %b to i8
  store i8 %sb, ptr %pb, align 1
  %w = load i64, ptr %p, align 1
  %bt = add i64 %b, 0
  %t = trunc i64 %w to i8
  %r = zext i8 %t to i64
  ret i64 %r
}

define i64 @s8_s8at3_l64_ch(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i8
  store i8 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 3
  %sb = trunc i64 %b to i8
  store i8 %sb, ptr %pb, align 1
  %w = load i64, ptr %p, align 1
  %bt = add i64 %b, 0
  %t = trunc i64 %w to i16
  %u = trunc i64 %b to i16
  %c = icmp slt i16 %t, %u
  %r = zext i1 %c to i64
  ret i64 %r
}

define i64 @s8_s16at0_l32_cb(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i8
  store i8 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 0
  %sb = trunc i64 %b to i16
  store i16 %sb, ptr %pb, align 1
  %w = load i32, ptr %p, align 1
  %bt = trunc i64 %b to i32
  %m = and i32 %w, 255
  %bb = and i32 %bt, 255
  %c = icmp ugt i32 %m, %bb
  %r = zext i1 %c to i64
  ret i64 %r
}

define i64 @s8_s16at0_l64_m7(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i8
  store i8 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 0
  %sb = trunc i64 %b to i16
  store i16 %sb, ptr %pb, align 1
  %w = load i64, ptr %p, align 1
  %bt = add i64 %b, 0
  %m = and i64 %w, 127
  %r = add i64 %m, 0
  ret i64 %r
}

define i64 @s8_s16at1_l32_mh(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i8
  store i8 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 1
  %sb = trunc i64 %b to i16
  store i16 %sb, ptr %pb, align 1
  %w = load i32, ptr %p, align 1
  %bt = trunc i64 %b to i32
  %m = and i32 %w, 65535
  %r = zext i32 %m to i64
  ret i64 %r
}

define i64 @s8_s16at0_l64_mb(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i8
  store i8 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 0
  %sb = trunc i64 %b to i16
  store i16 %sb, ptr %pb, align 1
  %w = load i64, ptr %p, align 1
  %bt = add i64 %b, 0
  %m = and i64 %w, 255
  %r = add i64 %m, 0
  ret i64 %r
}

define i64 @s8_s16at2_l32_sh(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i8
  store i8 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 2
  %sb = trunc i64 %b to i16
  store i16 %sb, ptr %pb, align 1
  %w = load i32, ptr %p, align 1
  %bt = trunc i64 %b to i32
  %t = trunc i32 %w to i16
  %r = sext i16 %t to i64
  ret i64 %r
}

define i64 @s8_s16at2_l64_sb(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i8
  store i8 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 2
  %sb = trunc i64 %b to i16
  store i16 %sb, ptr %pb, align 1
  %w = load i64, ptr %p, align 1
  %bt = add i64 %b, 0
  %t = trunc i64 %w to i8
  %r = sext i8 %t to i64
  ret i64 %r
}

define i64 @s8_s16at3_l32_zb(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i8
  store i8 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 3
  %sb = trunc i64 %b to i16
  store i16 %sb, ptr %pb, align 1
  %w = load i32, ptr %p, align 1
  %bt = trunc i64 %b to i32
  %t = trunc i32 %w to i8
  %r = zext i8 %t to i64
  ret i64 %r
}

define i64 @s8_s16at0_l32_ch(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i8
  store i8 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 0
  %sb = trunc i64 %b to i16
  store i16 %sb, ptr %pb, align 1
  %w = load i32, ptr %p, align 1
  %bt = trunc i64 %b to i32
  %t = trunc i32 %w to i16
  %u = trunc i64 %b to i16
  %c = icmp slt i16 %t, %u
  %r = zext i1 %c to i64
  ret i64 %r
}

define i64 @s8_s16at3_l64_cb(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i8
  store i8 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 3
  %sb = trunc i64 %b to i16
  store i16 %sb, ptr %pb, align 1
  %w = load i64, ptr %p, align 1
  %bt = add i64 %b, 0
  %m = and i64 %w, 255
  %bb = and i64 %bt, 255
  %c = icmp ugt i64 %m, %bb
  %r = zext i1 %c to i64
  ret i64 %r
}

define i64 @s8_s32at0_l32_m7(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i8
  store i8 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 0
  %sb = trunc i64 %b to i32
  store i32 %sb, ptr %pb, align 1
  %w = load i32, ptr %p, align 1
  %bt = trunc i64 %b to i32
  %m = and i32 %w, 127
  %r = zext i32 %m to i64
  ret i64 %r
}

define i64 @s8_s32at0_l64_mh(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i8
  store i8 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 0
  %sb = trunc i64 %b to i32
  store i32 %sb, ptr %pb, align 1
  %w = load i64, ptr %p, align 1
  %bt = add i64 %b, 0
  %m = and i64 %w, 65535
  %r = add i64 %m, 0
  ret i64 %r
}

define i64 @s8_s32at0_l32_mb(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i8
  store i8 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 0
  %sb = trunc i64 %b to i32
  store i32 %sb, ptr %pb, align 1
  %w = load i32, ptr %p, align 1
  %bt = trunc i64 %b to i32
  %m = and i32 %w, 255
  %r = zext i32 %m to i64
  ret i64 %r
}

define i64 @s8_s32at1_l64_sh(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i8
  store i8 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 1
  %sb = trunc i64 %b to i32
  store i32 %sb, ptr %pb, align 1
  %w = load i64, ptr %p, align 1
  %bt = add i64 %b, 0
  %t = trunc i64 %w to i16
  %r = sext i16 %t to i64
  ret i64 %r
}

define i64 @s8_s32at0_l32_sb(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i8
  store i8 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 0
  %sb = trunc i64 %b to i32
  store i32 %sb, ptr %pb, align 1
  %w = load i32, ptr %p, align 1
  %bt = trunc i64 %b to i32
  %t = trunc i32 %w to i8
  %r = sext i8 %t to i64
  ret i64 %r
}

define i64 @s8_s32at2_l64_zb(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i8
  store i8 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 2
  %sb = trunc i64 %b to i32
  store i32 %sb, ptr %pb, align 1
  %w = load i64, ptr %p, align 1
  %bt = add i64 %b, 0
  %t = trunc i64 %w to i8
  %r = zext i8 %t to i64
  ret i64 %r
}

define i64 @s8_s32at0_l64_ch(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i8
  store i8 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 0
  %sb = trunc i64 %b to i32
  store i32 %sb, ptr %pb, align 1
  %w = load i64, ptr %p, align 1
  %bt = add i64 %b, 0
  %t = trunc i64 %w to i16
  %u = trunc i64 %b to i16
  %c = icmp slt i16 %t, %u
  %r = zext i1 %c to i64
  ret i64 %r
}

define i64 @s8_s32at3_l32_cb(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i8
  store i8 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 3
  %sb = trunc i64 %b to i32
  store i32 %sb, ptr %pb, align 1
  %w = load i32, ptr %p, align 1
  %bt = trunc i64 %b to i32
  %m = and i32 %w, 255
  %bb = and i32 %bt, 255
  %c = icmp ugt i32 %m, %bb
  %r = zext i1 %c to i64
  ret i64 %r
}

define i64 @s8_s32at0_l64_m7(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i8
  store i8 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 0
  %sb = trunc i64 %b to i32
  store i32 %sb, ptr %pb, align 1
  %w = load i64, ptr %p, align 1
  %bt = add i64 %b, 0
  %m = and i64 %w, 127
  %r = add i64 %m, 0
  ret i64 %r
}

define i64 @s16_s8at0_l32_mh(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i16
  store i16 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 0
  %sb = trunc i64 %b to i8
  store i8 %sb, ptr %pb, align 1
  %w = load i32, ptr %p, align 1
  %bt = trunc i64 %b to i32
  %m = and i32 %w, 65535
  %r = zext i32 %m to i64
  ret i64 %r
}

define i64 @s16_s8at0_l64_mb(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i16
  store i16 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 0
  %sb = trunc i64 %b to i8
  store i8 %sb, ptr %pb, align 1
  %w = load i64, ptr %p, align 1
  %bt = add i64 %b, 0
  %m = and i64 %w, 255
  %r = add i64 %m, 0
  ret i64 %r
}

define i64 @s16_s8at1_l32_sh(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i16
  store i16 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 1
  %sb = trunc i64 %b to i8
  store i8 %sb, ptr %pb, align 1
  %w = load i32, ptr %p, align 1
  %bt = trunc i64 %b to i32
  %t = trunc i32 %w to i16
  %r = sext i16 %t to i64
  ret i64 %r
}

define i64 @s16_s8at1_l64_sb(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i16
  store i16 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 1
  %sb = trunc i64 %b to i8
  store i8 %sb, ptr %pb, align 1
  %w = load i64, ptr %p, align 1
  %bt = add i64 %b, 0
  %t = trunc i64 %w to i8
  %r = sext i8 %t to i64
  ret i64 %r
}

define i64 @s16_s8at2_l32_zb(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i16
  store i16 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 2
  %sb = trunc i64 %b to i8
  store i8 %sb, ptr %pb, align 1
  %w = load i32, ptr %p, align 1
  %bt = trunc i64 %b to i32
  %t = trunc i32 %w to i8
  %r = zext i8 %t to i64
  ret i64 %r
}

define i64 @s16_s8at2_l32_ch(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i16
  store i16 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 2
  %sb = trunc i64 %b to i8
  store i8 %sb, ptr %pb, align 1
  %w = load i32, ptr %p, align 1
  %bt = trunc i64 %b to i32
  %t = trunc i32 %w to i16
  %u = trunc i64 %b to i16
  %c = icmp slt i16 %t, %u
  %r = zext i1 %c to i64
  ret i64 %r
}

define i64 @s16_s8at2_l64_cb(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i16
  store i16 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 2
  %sb = trunc i64 %b to i8
  store i8 %sb, ptr %pb, align 1
  %w = load i64, ptr %p, align 1
  %bt = add i64 %b, 0
  %m = and i64 %w, 255
  %bb = and i64 %bt, 255
  %c = icmp ugt i64 %m, %bb
  %r = zext i1 %c to i64
  ret i64 %r
}

define i64 @s16_s8at3_l32_m7(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i16
  store i16 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 3
  %sb = trunc i64 %b to i8
  store i8 %sb, ptr %pb, align 1
  %w = load i32, ptr %p, align 1
  %bt = trunc i64 %b to i32
  %m = and i32 %w, 127
  %r = zext i32 %m to i64
  ret i64 %r
}

define i64 @s16_s8at3_l64_mh(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i16
  store i16 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 3
  %sb = trunc i64 %b to i8
  store i8 %sb, ptr %pb, align 1
  %w = load i64, ptr %p, align 1
  %bt = add i64 %b, 0
  %m = and i64 %w, 65535
  %r = add i64 %m, 0
  ret i64 %r
}

define i64 @s16_s16at0_l32_mb(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i16
  store i16 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 0
  %sb = trunc i64 %b to i16
  store i16 %sb, ptr %pb, align 1
  %w = load i32, ptr %p, align 1
  %bt = trunc i64 %b to i32
  %m = and i32 %w, 255
  %r = zext i32 %m to i64
  ret i64 %r
}

define i64 @s16_s16at0_l64_sh(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i16
  store i16 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 0
  %sb = trunc i64 %b to i16
  store i16 %sb, ptr %pb, align 1
  %w = load i64, ptr %p, align 1
  %bt = add i64 %b, 0
  %t = trunc i64 %w to i16
  %r = sext i16 %t to i64
  ret i64 %r
}

define i64 @s16_s16at0_l32_sb(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i16
  store i16 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 0
  %sb = trunc i64 %b to i16
  store i16 %sb, ptr %pb, align 1
  %w = load i32, ptr %p, align 1
  %bt = trunc i64 %b to i32
  %t = trunc i32 %w to i8
  %r = sext i8 %t to i64
  ret i64 %r
}

define i64 @s16_s16at1_l64_zb(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i16
  store i16 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 1
  %sb = trunc i64 %b to i16
  store i16 %sb, ptr %pb, align 1
  %w = load i64, ptr %p, align 1
  %bt = add i64 %b, 0
  %t = trunc i64 %w to i8
  %r = zext i8 %t to i64
  ret i64 %r
}

define i64 @s16_s16at0_l64_ch(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i16
  store i16 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 0
  %sb = trunc i64 %b to i16
  store i16 %sb, ptr %pb, align 1
  %w = load i64, ptr %p, align 1
  %bt = add i64 %b, 0
  %t = trunc i64 %w to i16
  %u = trunc i64 %b to i16
  %c = icmp slt i16 %t, %u
  %r = zext i1 %c to i64
  ret i64 %r
}

define i64 @s16_s16at2_l32_cb(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i16
  store i16 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 2
  %sb = trunc i64 %b to i16
  store i16 %sb, ptr %pb, align 1
  %w = load i32, ptr %p, align 1
  %bt = trunc i64 %b to i32
  %m = and i32 %w, 255
  %bb = and i32 %bt, 255
  %c = icmp ugt i32 %m, %bb
  %r = zext i1 %c to i64
  ret i64 %r
}

define i64 @s16_s16at2_l64_m7(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i16
  store i16 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 2
  %sb = trunc i64 %b to i16
  store i16 %sb, ptr %pb, align 1
  %w = load i64, ptr %p, align 1
  %bt = add i64 %b, 0
  %m = and i64 %w, 127
  %r = add i64 %m, 0
  ret i64 %r
}

define i64 @s16_s16at3_l32_mh(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i16
  store i16 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 3
  %sb = trunc i64 %b to i16
  store i16 %sb, ptr %pb, align 1
  %w = load i32, ptr %p, align 1
  %bt = trunc i64 %b to i32
  %m = and i32 %w, 65535
  %r = zext i32 %m to i64
  ret i64 %r
}

define i64 @s16_s16at0_l64_mb(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i16
  store i16 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 0
  %sb = trunc i64 %b to i16
  store i16 %sb, ptr %pb, align 1
  %w = load i64, ptr %p, align 1
  %bt = add i64 %b, 0
  %m = and i64 %w, 255
  %r = add i64 %m, 0
  ret i64 %r
}

define i64 @s16_s32at0_l32_sh(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i16
  store i16 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 0
  %sb = trunc i64 %b to i32
  store i32 %sb, ptr %pb, align 1
  %w = load i32, ptr %p, align 1
  %bt = trunc i64 %b to i32
  %t = trunc i32 %w to i16
  %r = sext i16 %t to i64
  ret i64 %r
}

define i64 @s16_s32at0_l64_sb(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i16
  store i16 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 0
  %sb = trunc i64 %b to i32
  store i32 %sb, ptr %pb, align 1
  %w = load i64, ptr %p, align 1
  %bt = add i64 %b, 0
  %t = trunc i64 %w to i8
  %r = sext i8 %t to i64
  ret i64 %r
}

define i64 @s16_s32at1_l32_zb(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i16
  store i16 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 1
  %sb = trunc i64 %b to i32
  store i32 %sb, ptr %pb, align 1
  %w = load i32, ptr %p, align 1
  %bt = trunc i64 %b to i32
  %t = trunc i32 %w to i8
  %r = zext i8 %t to i64
  ret i64 %r
}

define i64 @s16_s32at0_l32_ch(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i16
  store i16 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 0
  %sb = trunc i64 %b to i32
  store i32 %sb, ptr %pb, align 1
  %w = load i32, ptr %p, align 1
  %bt = trunc i64 %b to i32
  %t = trunc i32 %w to i16
  %u = trunc i64 %b to i16
  %c = icmp slt i16 %t, %u
  %r = zext i1 %c to i64
  ret i64 %r
}

define i64 @s16_s32at1_l64_cb(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i16
  store i16 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 1
  %sb = trunc i64 %b to i32
  store i32 %sb, ptr %pb, align 1
  %w = load i64, ptr %p, align 1
  %bt = add i64 %b, 0
  %m = and i64 %w, 255
  %bb = and i64 %bt, 255
  %c = icmp ugt i64 %m, %bb
  %r = zext i1 %c to i64
  ret i64 %r
}

define i64 @s16_s32at0_l32_m7(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i16
  store i16 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 0
  %sb = trunc i64 %b to i32
  store i32 %sb, ptr %pb, align 1
  %w = load i32, ptr %p, align 1
  %bt = trunc i64 %b to i32
  %m = and i32 %w, 127
  %r = zext i32 %m to i64
  ret i64 %r
}

define i64 @s16_s32at2_l64_mh(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i16
  store i16 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 2
  %sb = trunc i64 %b to i32
  store i32 %sb, ptr %pb, align 1
  %w = load i64, ptr %p, align 1
  %bt = add i64 %b, 0
  %m = and i64 %w, 65535
  %r = add i64 %m, 0
  ret i64 %r
}

define i64 @s16_s32at0_l32_mb(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i16
  store i16 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 0
  %sb = trunc i64 %b to i32
  store i32 %sb, ptr %pb, align 1
  %w = load i32, ptr %p, align 1
  %bt = trunc i64 %b to i32
  %m = and i32 %w, 255
  %r = zext i32 %m to i64
  ret i64 %r
}

define i64 @s16_s32at3_l64_sh(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i16
  store i16 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 3
  %sb = trunc i64 %b to i32
  store i32 %sb, ptr %pb, align 1
  %w = load i64, ptr %p, align 1
  %bt = add i64 %b, 0
  %t = trunc i64 %w to i16
  %r = sext i16 %t to i64
  ret i64 %r
}

define i64 @s32_s8at0_l32_sb(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i32
  store i32 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 0
  %sb = trunc i64 %b to i8
  store i8 %sb, ptr %pb, align 1
  %w = load i32, ptr %p, align 1
  %bt = trunc i64 %b to i32
  %t = trunc i32 %w to i8
  %r = sext i8 %t to i64
  ret i64 %r
}

define i64 @s32_s8at0_l64_zb(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i32
  store i32 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 0
  %sb = trunc i64 %b to i8
  store i8 %sb, ptr %pb, align 1
  %w = load i64, ptr %p, align 1
  %bt = add i64 %b, 0
  %t = trunc i64 %w to i8
  %r = zext i8 %t to i64
  ret i64 %r
}

define i64 @s32_s8at0_l64_ch(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i32
  store i32 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 0
  %sb = trunc i64 %b to i8
  store i8 %sb, ptr %pb, align 1
  %w = load i64, ptr %p, align 1
  %bt = add i64 %b, 0
  %t = trunc i64 %w to i16
  %u = trunc i64 %b to i16
  %c = icmp slt i16 %t, %u
  %r = zext i1 %c to i64
  ret i64 %r
}

define i64 @s32_s8at1_l32_cb(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i32
  store i32 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 1
  %sb = trunc i64 %b to i8
  store i8 %sb, ptr %pb, align 1
  %w = load i32, ptr %p, align 1
  %bt = trunc i64 %b to i32
  %m = and i32 %w, 255
  %bb = and i32 %bt, 255
  %c = icmp ugt i32 %m, %bb
  %r = zext i1 %c to i64
  ret i64 %r
}

define i64 @s32_s8at1_l64_m7(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i32
  store i32 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 1
  %sb = trunc i64 %b to i8
  store i8 %sb, ptr %pb, align 1
  %w = load i64, ptr %p, align 1
  %bt = add i64 %b, 0
  %m = and i64 %w, 127
  %r = add i64 %m, 0
  ret i64 %r
}

define i64 @s32_s8at2_l32_mh(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i32
  store i32 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 2
  %sb = trunc i64 %b to i8
  store i8 %sb, ptr %pb, align 1
  %w = load i32, ptr %p, align 1
  %bt = trunc i64 %b to i32
  %m = and i32 %w, 65535
  %r = zext i32 %m to i64
  ret i64 %r
}

define i64 @s32_s8at2_l64_mb(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i32
  store i32 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 2
  %sb = trunc i64 %b to i8
  store i8 %sb, ptr %pb, align 1
  %w = load i64, ptr %p, align 1
  %bt = add i64 %b, 0
  %m = and i64 %w, 255
  %r = add i64 %m, 0
  ret i64 %r
}

define i64 @s32_s8at3_l32_sh(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i32
  store i32 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 3
  %sb = trunc i64 %b to i8
  store i8 %sb, ptr %pb, align 1
  %w = load i32, ptr %p, align 1
  %bt = trunc i64 %b to i32
  %t = trunc i32 %w to i16
  %r = sext i16 %t to i64
  ret i64 %r
}

define i64 @s32_s8at3_l64_sb(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i32
  store i32 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 3
  %sb = trunc i64 %b to i8
  store i8 %sb, ptr %pb, align 1
  %w = load i64, ptr %p, align 1
  %bt = add i64 %b, 0
  %t = trunc i64 %w to i8
  %r = sext i8 %t to i64
  ret i64 %r
}

define i64 @s32_s16at0_l32_zb(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i32
  store i32 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 0
  %sb = trunc i64 %b to i16
  store i16 %sb, ptr %pb, align 1
  %w = load i32, ptr %p, align 1
  %bt = trunc i64 %b to i32
  %t = trunc i32 %w to i8
  %r = zext i8 %t to i64
  ret i64 %r
}

define i64 @s32_s16at0_l32_ch(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i32
  store i32 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 0
  %sb = trunc i64 %b to i16
  store i16 %sb, ptr %pb, align 1
  %w = load i32, ptr %p, align 1
  %bt = trunc i64 %b to i32
  %t = trunc i32 %w to i16
  %u = trunc i64 %b to i16
  %c = icmp slt i16 %t, %u
  %r = zext i1 %c to i64
  ret i64 %r
}

define i64 @s32_s16at0_l64_cb(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i32
  store i32 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 0
  %sb = trunc i64 %b to i16
  store i16 %sb, ptr %pb, align 1
  %w = load i64, ptr %p, align 1
  %bt = add i64 %b, 0
  %m = and i64 %w, 255
  %bb = and i64 %bt, 255
  %c = icmp ugt i64 %m, %bb
  %r = zext i1 %c to i64
  ret i64 %r
}

define i64 @s32_s16at0_l32_m7(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i32
  store i32 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 0
  %sb = trunc i64 %b to i16
  store i16 %sb, ptr %pb, align 1
  %w = load i32, ptr %p, align 1
  %bt = trunc i64 %b to i32
  %m = and i32 %w, 127
  %r = zext i32 %m to i64
  ret i64 %r
}

define i64 @s32_s16at1_l64_mh(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i32
  store i32 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 1
  %sb = trunc i64 %b to i16
  store i16 %sb, ptr %pb, align 1
  %w = load i64, ptr %p, align 1
  %bt = add i64 %b, 0
  %m = and i64 %w, 65535
  %r = add i64 %m, 0
  ret i64 %r
}

define i64 @s32_s16at2_l32_mb(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i32
  store i32 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 2
  %sb = trunc i64 %b to i16
  store i16 %sb, ptr %pb, align 1
  %w = load i32, ptr %p, align 1
  %bt = trunc i64 %b to i32
  %m = and i32 %w, 255
  %r = zext i32 %m to i64
  ret i64 %r
}

define i64 @s32_s16at2_l64_sh(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i32
  store i32 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 2
  %sb = trunc i64 %b to i16
  store i16 %sb, ptr %pb, align 1
  %w = load i64, ptr %p, align 1
  %bt = add i64 %b, 0
  %t = trunc i64 %w to i16
  %r = sext i16 %t to i64
  ret i64 %r
}

define i64 @s32_s16at0_l32_sb(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i32
  store i32 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 0
  %sb = trunc i64 %b to i16
  store i16 %sb, ptr %pb, align 1
  %w = load i32, ptr %p, align 1
  %bt = trunc i64 %b to i32
  %t = trunc i32 %w to i8
  %r = sext i8 %t to i64
  ret i64 %r
}

define i64 @s32_s16at3_l64_zb(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i32
  store i32 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 3
  %sb = trunc i64 %b to i16
  store i16 %sb, ptr %pb, align 1
  %w = load i64, ptr %p, align 1
  %bt = add i64 %b, 0
  %t = trunc i64 %w to i8
  %r = zext i8 %t to i64
  ret i64 %r
}

define i64 @s32_s16at0_l64_ch(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i32
  store i32 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 0
  %sb = trunc i64 %b to i16
  store i16 %sb, ptr %pb, align 1
  %w = load i64, ptr %p, align 1
  %bt = add i64 %b, 0
  %t = trunc i64 %w to i16
  %u = trunc i64 %b to i16
  %c = icmp slt i16 %t, %u
  %r = zext i1 %c to i64
  ret i64 %r
}

define i64 @s32_s32at0_l32_cb(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i32
  store i32 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 0
  %sb = trunc i64 %b to i32
  store i32 %sb, ptr %pb, align 1
  %w = load i32, ptr %p, align 1
  %bt = trunc i64 %b to i32
  %m = and i32 %w, 255
  %bb = and i32 %bt, 255
  %c = icmp ugt i32 %m, %bb
  %r = zext i1 %c to i64
  ret i64 %r
}

define i64 @s32_s32at0_l64_m7(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i32
  store i32 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 0
  %sb = trunc i64 %b to i32
  store i32 %sb, ptr %pb, align 1
  %w = load i64, ptr %p, align 1
  %bt = add i64 %b, 0
  %m = and i64 %w, 127
  %r = add i64 %m, 0
  ret i64 %r
}

define i64 @s32_s32at1_l32_mh(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i32
  store i32 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 1
  %sb = trunc i64 %b to i32
  store i32 %sb, ptr %pb, align 1
  %w = load i32, ptr %p, align 1
  %bt = trunc i64 %b to i32
  %m = and i32 %w, 65535
  %r = zext i32 %m to i64
  ret i64 %r
}

define i64 @s32_s32at0_l64_mb(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i32
  store i32 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 0
  %sb = trunc i64 %b to i32
  store i32 %sb, ptr %pb, align 1
  %w = load i64, ptr %p, align 1
  %bt = add i64 %b, 0
  %m = and i64 %w, 255
  %r = add i64 %m, 0
  ret i64 %r
}

define i64 @s32_s32at2_l32_sh(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i32
  store i32 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 2
  %sb = trunc i64 %b to i32
  store i32 %sb, ptr %pb, align 1
  %w = load i32, ptr %p, align 1
  %bt = trunc i64 %b to i32
  %t = trunc i32 %w to i16
  %r = sext i16 %t to i64
  ret i64 %r
}

define i64 @s32_s32at0_l64_sb(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i32
  store i32 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 0
  %sb = trunc i64 %b to i32
  store i32 %sb, ptr %pb, align 1
  %w = load i64, ptr %p, align 1
  %bt = add i64 %b, 0
  %t = trunc i64 %w to i8
  %r = sext i8 %t to i64
  ret i64 %r
}

define i64 @s32_s32at3_l32_zb(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i32
  store i32 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 3
  %sb = trunc i64 %b to i32
  store i32 %sb, ptr %pb, align 1
  %w = load i32, ptr %p, align 1
  %bt = trunc i64 %b to i32
  %t = trunc i32 %w to i8
  %r = zext i8 %t to i64
  ret i64 %r
}

define i64 @s32_s32at0_l32_ch(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i32
  store i32 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 0
  %sb = trunc i64 %b to i32
  store i32 %sb, ptr %pb, align 1
  %w = load i32, ptr %p, align 1
  %bt = trunc i64 %b to i32
  %t = trunc i32 %w to i16
  %u = trunc i64 %b to i16
  %c = icmp slt i16 %t, %u
  %r = zext i1 %c to i64
  ret i64 %r
}

define i64 @s32_s32at3_l64_cb(ptr %p, i64 %a, i64 %b) {
  %sa = trunc i64 %a to i32
  store i32 %sa, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 3
  %sb = trunc i64 %b to i32
  store i32 %sb, ptr %pb, align 1
  %w = load i64, ptr %p, align 1
  %bt = add i64 %b, 0
  %m = and i64 %w, 255
  %bb = and i64 %bt, 255
  %c = icmp ugt i64 %m, %bb
  %r = zext i1 %c to i64
  ret i64 %r
}

define i64 @s64_s8at0_l32_m7(ptr %p, i64 %a, i64 %b) {
  store i64 %a, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 0
  %sb = trunc i64 %b to i8
  store i8 %sb, ptr %pb, align 1
  %w = load i32, ptr %p, align 1
  %bt = trunc i64 %b to i32
  %m = and i32 %w, 127
  %r = zext i32 %m to i64
  ret i64 %r
}

define i64 @s64_s8at0_l64_mh(ptr %p, i64 %a, i64 %b) {
  store i64 %a, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 0
  %sb = trunc i64 %b to i8
  store i8 %sb, ptr %pb, align 1
  %w = load i64, ptr %p, align 1
  %bt = add i64 %b, 0
  %m = and i64 %w, 65535
  %r = add i64 %m, 0
  ret i64 %r
}

define i64 @s64_s8at1_l32_mb(ptr %p, i64 %a, i64 %b) {
  store i64 %a, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 1
  %sb = trunc i64 %b to i8
  store i8 %sb, ptr %pb, align 1
  %w = load i32, ptr %p, align 1
  %bt = trunc i64 %b to i32
  %m = and i32 %w, 255
  %r = zext i32 %m to i64
  ret i64 %r
}

define i64 @s64_s8at1_l64_sh(ptr %p, i64 %a, i64 %b) {
  store i64 %a, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 1
  %sb = trunc i64 %b to i8
  store i8 %sb, ptr %pb, align 1
  %w = load i64, ptr %p, align 1
  %bt = add i64 %b, 0
  %t = trunc i64 %w to i16
  %r = sext i16 %t to i64
  ret i64 %r
}

define i64 @s64_s8at2_l32_sb(ptr %p, i64 %a, i64 %b) {
  store i64 %a, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 2
  %sb = trunc i64 %b to i8
  store i8 %sb, ptr %pb, align 1
  %w = load i32, ptr %p, align 1
  %bt = trunc i64 %b to i32
  %t = trunc i32 %w to i8
  %r = sext i8 %t to i64
  ret i64 %r
}

define i64 @s64_s8at2_l64_zb(ptr %p, i64 %a, i64 %b) {
  store i64 %a, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 2
  %sb = trunc i64 %b to i8
  store i8 %sb, ptr %pb, align 1
  %w = load i64, ptr %p, align 1
  %bt = add i64 %b, 0
  %t = trunc i64 %w to i8
  %r = zext i8 %t to i64
  ret i64 %r
}

define i64 @s64_s8at2_l64_ch(ptr %p, i64 %a, i64 %b) {
  store i64 %a, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 2
  %sb = trunc i64 %b to i8
  store i8 %sb, ptr %pb, align 1
  %w = load i64, ptr %p, align 1
  %bt = add i64 %b, 0
  %t = trunc i64 %w to i16
  %u = trunc i64 %b to i16
  %c = icmp slt i16 %t, %u
  %r = zext i1 %c to i64
  ret i64 %r
}

define i64 @s64_s8at3_l32_cb(ptr %p, i64 %a, i64 %b) {
  store i64 %a, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 3
  %sb = trunc i64 %b to i8
  store i8 %sb, ptr %pb, align 1
  %w = load i32, ptr %p, align 1
  %bt = trunc i64 %b to i32
  %m = and i32 %w, 255
  %bb = and i32 %bt, 255
  %c = icmp ugt i32 %m, %bb
  %r = zext i1 %c to i64
  ret i64 %r
}

define i64 @s64_s8at3_l64_m7(ptr %p, i64 %a, i64 %b) {
  store i64 %a, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 3
  %sb = trunc i64 %b to i8
  store i8 %sb, ptr %pb, align 1
  %w = load i64, ptr %p, align 1
  %bt = add i64 %b, 0
  %m = and i64 %w, 127
  %r = add i64 %m, 0
  ret i64 %r
}

define i64 @s64_s16at0_l32_mh(ptr %p, i64 %a, i64 %b) {
  store i64 %a, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 0
  %sb = trunc i64 %b to i16
  store i16 %sb, ptr %pb, align 1
  %w = load i32, ptr %p, align 1
  %bt = trunc i64 %b to i32
  %m = and i32 %w, 65535
  %r = zext i32 %m to i64
  ret i64 %r
}

define i64 @s64_s16at0_l64_mb(ptr %p, i64 %a, i64 %b) {
  store i64 %a, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 0
  %sb = trunc i64 %b to i16
  store i16 %sb, ptr %pb, align 1
  %w = load i64, ptr %p, align 1
  %bt = add i64 %b, 0
  %m = and i64 %w, 255
  %r = add i64 %m, 0
  ret i64 %r
}

define i64 @s64_s16at1_l32_sh(ptr %p, i64 %a, i64 %b) {
  store i64 %a, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 1
  %sb = trunc i64 %b to i16
  store i16 %sb, ptr %pb, align 1
  %w = load i32, ptr %p, align 1
  %bt = trunc i64 %b to i32
  %t = trunc i32 %w to i16
  %r = sext i16 %t to i64
  ret i64 %r
}

define i64 @s64_s16at0_l64_sb(ptr %p, i64 %a, i64 %b) {
  store i64 %a, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 0
  %sb = trunc i64 %b to i16
  store i16 %sb, ptr %pb, align 1
  %w = load i64, ptr %p, align 1
  %bt = add i64 %b, 0
  %t = trunc i64 %w to i8
  %r = sext i8 %t to i64
  ret i64 %r
}

define i64 @s64_s16at2_l32_zb(ptr %p, i64 %a, i64 %b) {
  store i64 %a, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 2
  %sb = trunc i64 %b to i16
  store i16 %sb, ptr %pb, align 1
  %w = load i32, ptr %p, align 1
  %bt = trunc i64 %b to i32
  %t = trunc i32 %w to i8
  %r = zext i8 %t to i64
  ret i64 %r
}

define i64 @s64_s16at2_l32_ch(ptr %p, i64 %a, i64 %b) {
  store i64 %a, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 2
  %sb = trunc i64 %b to i16
  store i16 %sb, ptr %pb, align 1
  %w = load i32, ptr %p, align 1
  %bt = trunc i64 %b to i32
  %t = trunc i32 %w to i16
  %u = trunc i64 %b to i16
  %c = icmp slt i16 %t, %u
  %r = zext i1 %c to i64
  ret i64 %r
}

define i64 @s64_s16at2_l64_cb(ptr %p, i64 %a, i64 %b) {
  store i64 %a, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 2
  %sb = trunc i64 %b to i16
  store i16 %sb, ptr %pb, align 1
  %w = load i64, ptr %p, align 1
  %bt = add i64 %b, 0
  %m = and i64 %w, 255
  %bb = and i64 %bt, 255
  %c = icmp ugt i64 %m, %bb
  %r = zext i1 %c to i64
  ret i64 %r
}

define i64 @s64_s16at0_l32_m7(ptr %p, i64 %a, i64 %b) {
  store i64 %a, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 0
  %sb = trunc i64 %b to i16
  store i16 %sb, ptr %pb, align 1
  %w = load i32, ptr %p, align 1
  %bt = trunc i64 %b to i32
  %m = and i32 %w, 127
  %r = zext i32 %m to i64
  ret i64 %r
}

define i64 @s64_s16at3_l64_mh(ptr %p, i64 %a, i64 %b) {
  store i64 %a, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 3
  %sb = trunc i64 %b to i16
  store i16 %sb, ptr %pb, align 1
  %w = load i64, ptr %p, align 1
  %bt = add i64 %b, 0
  %m = and i64 %w, 65535
  %r = add i64 %m, 0
  ret i64 %r
}

define i64 @s64_s32at0_l32_mb(ptr %p, i64 %a, i64 %b) {
  store i64 %a, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 0
  %sb = trunc i64 %b to i32
  store i32 %sb, ptr %pb, align 1
  %w = load i32, ptr %p, align 1
  %bt = trunc i64 %b to i32
  %m = and i32 %w, 255
  %r = zext i32 %m to i64
  ret i64 %r
}

define i64 @s64_s32at0_l64_sh(ptr %p, i64 %a, i64 %b) {
  store i64 %a, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 0
  %sb = trunc i64 %b to i32
  store i32 %sb, ptr %pb, align 1
  %w = load i64, ptr %p, align 1
  %bt = add i64 %b, 0
  %t = trunc i64 %w to i16
  %r = sext i16 %t to i64
  ret i64 %r
}

define i64 @s64_s32at0_l32_sb(ptr %p, i64 %a, i64 %b) {
  store i64 %a, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 0
  %sb = trunc i64 %b to i32
  store i32 %sb, ptr %pb, align 1
  %w = load i32, ptr %p, align 1
  %bt = trunc i64 %b to i32
  %t = trunc i32 %w to i8
  %r = sext i8 %t to i64
  ret i64 %r
}

define i64 @s64_s32at1_l64_zb(ptr %p, i64 %a, i64 %b) {
  store i64 %a, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 1
  %sb = trunc i64 %b to i32
  store i32 %sb, ptr %pb, align 1
  %w = load i64, ptr %p, align 1
  %bt = add i64 %b, 0
  %t = trunc i64 %w to i8
  %r = zext i8 %t to i64
  ret i64 %r
}

define i64 @s64_s32at0_l64_ch(ptr %p, i64 %a, i64 %b) {
  store i64 %a, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 0
  %sb = trunc i64 %b to i32
  store i32 %sb, ptr %pb, align 1
  %w = load i64, ptr %p, align 1
  %bt = add i64 %b, 0
  %t = trunc i64 %w to i16
  %u = trunc i64 %b to i16
  %c = icmp slt i16 %t, %u
  %r = zext i1 %c to i64
  ret i64 %r
}

define i64 @s64_s32at2_l32_cb(ptr %p, i64 %a, i64 %b) {
  store i64 %a, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 2
  %sb = trunc i64 %b to i32
  store i32 %sb, ptr %pb, align 1
  %w = load i32, ptr %p, align 1
  %bt = trunc i64 %b to i32
  %m = and i32 %w, 255
  %bb = and i32 %bt, 255
  %c = icmp ugt i32 %m, %bb
  %r = zext i1 %c to i64
  ret i64 %r
}

define i64 @s64_s32at0_l64_m7(ptr %p, i64 %a, i64 %b) {
  store i64 %a, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 0
  %sb = trunc i64 %b to i32
  store i32 %sb, ptr %pb, align 1
  %w = load i64, ptr %p, align 1
  %bt = add i64 %b, 0
  %m = and i64 %w, 127
  %r = add i64 %m, 0
  ret i64 %r
}

define i64 @s64_s32at3_l32_mh(ptr %p, i64 %a, i64 %b) {
  store i64 %a, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 3
  %sb = trunc i64 %b to i32
  store i32 %sb, ptr %pb, align 1
  %w = load i32, ptr %p, align 1
  %bt = trunc i64 %b to i32
  %m = and i32 %w, 65535
  %r = zext i32 %m to i64
  ret i64 %r
}

define i64 @s64_s32at0_l64_mb(ptr %p, i64 %a, i64 %b) {
  store i64 %a, ptr %p, align 1
  %pb = getelementptr i8, ptr %p, i64 0
  %sb = trunc i64 %b to i32
  store i32 %sb, ptr %pb, align 1
  %w = load i64, ptr %p, align 1
  %bt = add i64 %b, 0
  %m = and i64 %w, 255
  %r = add i64 %m, 0
  ret i64 %r
}

define i64 @volatile_byte(ptr %p, i64 %a, i64 %b) {
  store i64 %a, ptr %p, align 8
  %w = load volatile i32, ptr %p, align 4
  %m = and i32 %w, 255
  %r = zext i32 %m to i64
  ret i64 %r
}

define i64 @atomic_half(ptr %p, i64 %a, i64 %b) {
  store i64 %a, ptr %p, align 8
  %w = load atomic i64, ptr %p monotonic, align 8
  %t = trunc i64 %w to i16
  %r = zext i16 %t to i64
  ret i64 %r
}

define i64 @switch_byte(ptr %p, i64 %a, i64 %b) {
  store i64 %a, ptr %p, align 8
  %pb = getelementptr i8, ptr %p, i64 1
  %sb = trunc i64 %b to i8
  store i8 %sb, ptr %pb, align 1
  %w = load i32, ptr %p, align 4
  %t = trunc i32 %w to i8
  switch i8 %t, label %other [
    i8 43, label %masked
    i8 -128, label %masked
  ]
masked:
  %m = and i32 %w, 255
  %r = zext i32 %m to i64
  ret i64 %r
other:
  %s = sext i8 %t to i64
  ret i64 %s
}
