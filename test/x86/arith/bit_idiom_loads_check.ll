; Committed answers of the folded-load idioms, per input.
target triple = "x86_64-unknown-linux-gnu"
@fmt = private constant [17 x i8] c"%s failed: %llx\0A\00"
declare i32 @printf(ptr, ...)
declare i32 @blsr_load32(ptr)
declare i32 @blsi_load32(ptr)
declare i32 @blsmsk_load32(ptr)
declare i32 @tzcnt_load32(ptr)
declare i32 @lzcnt_load32(ptr)
declare i32 @blsr_store_between(ptr)
declare i32 @tzcnt_store_between(ptr)
declare i32 @blsmsk_volatile(ptr)
declare i64 @blsr_load64(ptr)
declare i64 @blsi_load64(ptr)
declare i64 @blsmsk_load64(ptr)
declare i64 @tzcnt_load64(ptr)
declare i64 @popcnt_load64(ptr)
@name_blsr_load32 = private constant [12 x i8] c"blsr_load32\00"
@name_blsi_load32 = private constant [12 x i8] c"blsi_load32\00"
@name_blsmsk_load32 = private constant [14 x i8] c"blsmsk_load32\00"
@name_tzcnt_load32 = private constant [13 x i8] c"tzcnt_load32\00"
@name_lzcnt_load32 = private constant [13 x i8] c"lzcnt_load32\00"
@name_blsr_store_between = private constant [19 x i8] c"blsr_store_between\00"
@name_tzcnt_store_between = private constant [20 x i8] c"tzcnt_store_between\00"
@name_blsmsk_volatile = private constant [16 x i8] c"blsmsk_volatile\00"
@name_blsr_load64 = private constant [12 x i8] c"blsr_load64\00"
@name_blsi_load64 = private constant [12 x i8] c"blsi_load64\00"
@name_blsmsk_load64 = private constant [14 x i8] c"blsmsk_load64\00"
@name_tzcnt_load64 = private constant [13 x i8] c"tzcnt_load64\00"
@name_popcnt_load64 = private constant [14 x i8] c"popcnt_load64\00"

define internal i32 @check(i1 %ok, ptr %name, i64 %x) {
  br i1 %ok, label %good, label %bad
bad:
  %p = call i32 (ptr, ...) @printf(ptr @fmt, ptr %name, i64 %x)
  ret i32 1
good:
  ret i32 0
}

define i32 @main() {
  %slot32 = alloca i32
  %slot64 = alloca i64
  store volatile i32 0, ptr %slot32
  %r0 = call i32 @blsr_load32(ptr %slot32)
  %c0 = icmp eq i32 %r0, 0
  %f0 = call i32 @check(i1 %c0, ptr @name_blsr_load32, i64 0)
  %a0 = add i32 0, %f0
  store volatile i32 0, ptr %slot32
  %r1 = call i32 @blsi_load32(ptr %slot32)
  %c1 = icmp eq i32 %r1, 0
  %f1 = call i32 @check(i1 %c1, ptr @name_blsi_load32, i64 0)
  %a1 = add i32 %a0, %f1
  store volatile i32 0, ptr %slot32
  %r2 = call i32 @blsmsk_load32(ptr %slot32)
  %c2 = icmp eq i32 %r2, -1
  %f2 = call i32 @check(i1 %c2, ptr @name_blsmsk_load32, i64 0)
  %a2 = add i32 %a1, %f2
  store volatile i32 0, ptr %slot32
  %r3 = call i32 @tzcnt_load32(ptr %slot32)
  %c3 = icmp eq i32 %r3, 32
  %f3 = call i32 @check(i1 %c3, ptr @name_tzcnt_load32, i64 0)
  %a3 = add i32 %a2, %f3
  store volatile i32 0, ptr %slot32
  %r4 = call i32 @lzcnt_load32(ptr %slot32)
  %c4 = icmp eq i32 %r4, 32
  %f4 = call i32 @check(i1 %c4, ptr @name_lzcnt_load32, i64 0)
  %a4 = add i32 %a3, %f4
  store volatile i32 0, ptr %slot32
  %r5 = call i32 @blsr_store_between(ptr %slot32)
  %c5 = icmp eq i32 %r5, 0
  %f5 = call i32 @check(i1 %c5, ptr @name_blsr_store_between, i64 0)
  %a5 = add i32 %a4, %f5
  store volatile i32 0, ptr %slot32
  %r6 = call i32 @tzcnt_store_between(ptr %slot32)
  %c6 = icmp eq i32 %r6, 32
  %f6 = call i32 @check(i1 %c6, ptr @name_tzcnt_store_between, i64 0)
  %a6 = add i32 %a5, %f6
  store volatile i32 0, ptr %slot32
  %r7 = call i32 @blsmsk_volatile(ptr %slot32)
  %c7 = icmp eq i32 %r7, -1
  %f7 = call i32 @check(i1 %c7, ptr @name_blsmsk_volatile, i64 0)
  %a7 = add i32 %a6, %f7
  store volatile i64 0, ptr %slot64
  %r8 = call i64 @blsr_load64(ptr %slot64)
  %c8 = icmp eq i64 %r8, 0
  %f8 = call i32 @check(i1 %c8, ptr @name_blsr_load64, i64 0)
  %a8 = add i32 %a7, %f8
  store volatile i64 0, ptr %slot64
  %r9 = call i64 @blsi_load64(ptr %slot64)
  %c9 = icmp eq i64 %r9, 0
  %f9 = call i32 @check(i1 %c9, ptr @name_blsi_load64, i64 0)
  %a9 = add i32 %a8, %f9
  store volatile i64 0, ptr %slot64
  %r10 = call i64 @blsmsk_load64(ptr %slot64)
  %c10 = icmp eq i64 %r10, -1
  %f10 = call i32 @check(i1 %c10, ptr @name_blsmsk_load64, i64 0)
  %a10 = add i32 %a9, %f10
  store volatile i64 0, ptr %slot64
  %r11 = call i64 @tzcnt_load64(ptr %slot64)
  %c11 = icmp eq i64 %r11, 64
  %f11 = call i32 @check(i1 %c11, ptr @name_tzcnt_load64, i64 0)
  %a11 = add i32 %a10, %f11
  store volatile i64 0, ptr %slot64
  %r12 = call i64 @popcnt_load64(ptr %slot64)
  %c12 = icmp eq i64 %r12, 0
  %f12 = call i32 @check(i1 %c12, ptr @name_popcnt_load64, i64 0)
  %a12 = add i32 %a11, %f12
  store volatile i32 1, ptr %slot32
  %r13 = call i32 @blsr_load32(ptr %slot32)
  %c13 = icmp eq i32 %r13, 0
  %f13 = call i32 @check(i1 %c13, ptr @name_blsr_load32, i64 1)
  %a13 = add i32 %a12, %f13
  store volatile i32 1, ptr %slot32
  %r14 = call i32 @blsi_load32(ptr %slot32)
  %c14 = icmp eq i32 %r14, 1
  %f14 = call i32 @check(i1 %c14, ptr @name_blsi_load32, i64 1)
  %a14 = add i32 %a13, %f14
  store volatile i32 1, ptr %slot32
  %r15 = call i32 @blsmsk_load32(ptr %slot32)
  %c15 = icmp eq i32 %r15, 1
  %f15 = call i32 @check(i1 %c15, ptr @name_blsmsk_load32, i64 1)
  %a15 = add i32 %a14, %f15
  store volatile i32 1, ptr %slot32
  %r16 = call i32 @tzcnt_load32(ptr %slot32)
  %c16 = icmp eq i32 %r16, 0
  %f16 = call i32 @check(i1 %c16, ptr @name_tzcnt_load32, i64 1)
  %a16 = add i32 %a15, %f16
  store volatile i32 1, ptr %slot32
  %r17 = call i32 @lzcnt_load32(ptr %slot32)
  %c17 = icmp eq i32 %r17, 31
  %f17 = call i32 @check(i1 %c17, ptr @name_lzcnt_load32, i64 1)
  %a17 = add i32 %a16, %f17
  store volatile i32 1, ptr %slot32
  %r18 = call i32 @blsr_store_between(ptr %slot32)
  %c18 = icmp eq i32 %r18, 0
  %f18 = call i32 @check(i1 %c18, ptr @name_blsr_store_between, i64 1)
  %a18 = add i32 %a17, %f18
  store volatile i32 1, ptr %slot32
  %r19 = call i32 @tzcnt_store_between(ptr %slot32)
  %c19 = icmp eq i32 %r19, 0
  %f19 = call i32 @check(i1 %c19, ptr @name_tzcnt_store_between, i64 1)
  %a19 = add i32 %a18, %f19
  store volatile i32 1, ptr %slot32
  %r20 = call i32 @blsmsk_volatile(ptr %slot32)
  %c20 = icmp eq i32 %r20, 1
  %f20 = call i32 @check(i1 %c20, ptr @name_blsmsk_volatile, i64 1)
  %a20 = add i32 %a19, %f20
  store volatile i64 1, ptr %slot64
  %r21 = call i64 @blsr_load64(ptr %slot64)
  %c21 = icmp eq i64 %r21, 0
  %f21 = call i32 @check(i1 %c21, ptr @name_blsr_load64, i64 1)
  %a21 = add i32 %a20, %f21
  store volatile i64 1, ptr %slot64
  %r22 = call i64 @blsi_load64(ptr %slot64)
  %c22 = icmp eq i64 %r22, 1
  %f22 = call i32 @check(i1 %c22, ptr @name_blsi_load64, i64 1)
  %a22 = add i32 %a21, %f22
  store volatile i64 1, ptr %slot64
  %r23 = call i64 @blsmsk_load64(ptr %slot64)
  %c23 = icmp eq i64 %r23, 1
  %f23 = call i32 @check(i1 %c23, ptr @name_blsmsk_load64, i64 1)
  %a23 = add i32 %a22, %f23
  store volatile i64 1, ptr %slot64
  %r24 = call i64 @tzcnt_load64(ptr %slot64)
  %c24 = icmp eq i64 %r24, 0
  %f24 = call i32 @check(i1 %c24, ptr @name_tzcnt_load64, i64 1)
  %a24 = add i32 %a23, %f24
  store volatile i64 1, ptr %slot64
  %r25 = call i64 @popcnt_load64(ptr %slot64)
  %c25 = icmp eq i64 %r25, 1
  %f25 = call i32 @check(i1 %c25, ptr @name_popcnt_load64, i64 1)
  %a25 = add i32 %a24, %f25
  store volatile i32 2, ptr %slot32
  %r26 = call i32 @blsr_load32(ptr %slot32)
  %c26 = icmp eq i32 %r26, 0
  %f26 = call i32 @check(i1 %c26, ptr @name_blsr_load32, i64 2)
  %a26 = add i32 %a25, %f26
  store volatile i32 2, ptr %slot32
  %r27 = call i32 @blsi_load32(ptr %slot32)
  %c27 = icmp eq i32 %r27, 2
  %f27 = call i32 @check(i1 %c27, ptr @name_blsi_load32, i64 2)
  %a27 = add i32 %a26, %f27
  store volatile i32 2, ptr %slot32
  %r28 = call i32 @blsmsk_load32(ptr %slot32)
  %c28 = icmp eq i32 %r28, 3
  %f28 = call i32 @check(i1 %c28, ptr @name_blsmsk_load32, i64 2)
  %a28 = add i32 %a27, %f28
  store volatile i32 2, ptr %slot32
  %r29 = call i32 @tzcnt_load32(ptr %slot32)
  %c29 = icmp eq i32 %r29, 1
  %f29 = call i32 @check(i1 %c29, ptr @name_tzcnt_load32, i64 2)
  %a29 = add i32 %a28, %f29
  store volatile i32 2, ptr %slot32
  %r30 = call i32 @lzcnt_load32(ptr %slot32)
  %c30 = icmp eq i32 %r30, 30
  %f30 = call i32 @check(i1 %c30, ptr @name_lzcnt_load32, i64 2)
  %a30 = add i32 %a29, %f30
  store volatile i32 2, ptr %slot32
  %r31 = call i32 @blsr_store_between(ptr %slot32)
  %c31 = icmp eq i32 %r31, 0
  %f31 = call i32 @check(i1 %c31, ptr @name_blsr_store_between, i64 2)
  %a31 = add i32 %a30, %f31
  store volatile i32 2, ptr %slot32
  %r32 = call i32 @tzcnt_store_between(ptr %slot32)
  %c32 = icmp eq i32 %r32, 1
  %f32 = call i32 @check(i1 %c32, ptr @name_tzcnt_store_between, i64 2)
  %a32 = add i32 %a31, %f32
  store volatile i32 2, ptr %slot32
  %r33 = call i32 @blsmsk_volatile(ptr %slot32)
  %c33 = icmp eq i32 %r33, 3
  %f33 = call i32 @check(i1 %c33, ptr @name_blsmsk_volatile, i64 2)
  %a33 = add i32 %a32, %f33
  store volatile i64 2, ptr %slot64
  %r34 = call i64 @blsr_load64(ptr %slot64)
  %c34 = icmp eq i64 %r34, 0
  %f34 = call i32 @check(i1 %c34, ptr @name_blsr_load64, i64 2)
  %a34 = add i32 %a33, %f34
  store volatile i64 2, ptr %slot64
  %r35 = call i64 @blsi_load64(ptr %slot64)
  %c35 = icmp eq i64 %r35, 2
  %f35 = call i32 @check(i1 %c35, ptr @name_blsi_load64, i64 2)
  %a35 = add i32 %a34, %f35
  store volatile i64 2, ptr %slot64
  %r36 = call i64 @blsmsk_load64(ptr %slot64)
  %c36 = icmp eq i64 %r36, 3
  %f36 = call i32 @check(i1 %c36, ptr @name_blsmsk_load64, i64 2)
  %a36 = add i32 %a35, %f36
  store volatile i64 2, ptr %slot64
  %r37 = call i64 @tzcnt_load64(ptr %slot64)
  %c37 = icmp eq i64 %r37, 1
  %f37 = call i32 @check(i1 %c37, ptr @name_tzcnt_load64, i64 2)
  %a37 = add i32 %a36, %f37
  store volatile i64 2, ptr %slot64
  %r38 = call i64 @popcnt_load64(ptr %slot64)
  %c38 = icmp eq i64 %r38, 1
  %f38 = call i32 @check(i1 %c38, ptr @name_popcnt_load64, i64 2)
  %a38 = add i32 %a37, %f38
  store volatile i32 3, ptr %slot32
  %r39 = call i32 @blsr_load32(ptr %slot32)
  %c39 = icmp eq i32 %r39, 2
  %f39 = call i32 @check(i1 %c39, ptr @name_blsr_load32, i64 3)
  %a39 = add i32 %a38, %f39
  store volatile i32 3, ptr %slot32
  %r40 = call i32 @blsi_load32(ptr %slot32)
  %c40 = icmp eq i32 %r40, 1
  %f40 = call i32 @check(i1 %c40, ptr @name_blsi_load32, i64 3)
  %a40 = add i32 %a39, %f40
  store volatile i32 3, ptr %slot32
  %r41 = call i32 @blsmsk_load32(ptr %slot32)
  %c41 = icmp eq i32 %r41, 1
  %f41 = call i32 @check(i1 %c41, ptr @name_blsmsk_load32, i64 3)
  %a41 = add i32 %a40, %f41
  store volatile i32 3, ptr %slot32
  %r42 = call i32 @tzcnt_load32(ptr %slot32)
  %c42 = icmp eq i32 %r42, 0
  %f42 = call i32 @check(i1 %c42, ptr @name_tzcnt_load32, i64 3)
  %a42 = add i32 %a41, %f42
  store volatile i32 3, ptr %slot32
  %r43 = call i32 @lzcnt_load32(ptr %slot32)
  %c43 = icmp eq i32 %r43, 30
  %f43 = call i32 @check(i1 %c43, ptr @name_lzcnt_load32, i64 3)
  %a43 = add i32 %a42, %f43
  store volatile i32 3, ptr %slot32
  %r44 = call i32 @blsr_store_between(ptr %slot32)
  %c44 = icmp eq i32 %r44, 2
  %f44 = call i32 @check(i1 %c44, ptr @name_blsr_store_between, i64 3)
  %a44 = add i32 %a43, %f44
  store volatile i32 3, ptr %slot32
  %r45 = call i32 @tzcnt_store_between(ptr %slot32)
  %c45 = icmp eq i32 %r45, 0
  %f45 = call i32 @check(i1 %c45, ptr @name_tzcnt_store_between, i64 3)
  %a45 = add i32 %a44, %f45
  store volatile i32 3, ptr %slot32
  %r46 = call i32 @blsmsk_volatile(ptr %slot32)
  %c46 = icmp eq i32 %r46, 1
  %f46 = call i32 @check(i1 %c46, ptr @name_blsmsk_volatile, i64 3)
  %a46 = add i32 %a45, %f46
  store volatile i64 3, ptr %slot64
  %r47 = call i64 @blsr_load64(ptr %slot64)
  %c47 = icmp eq i64 %r47, 2
  %f47 = call i32 @check(i1 %c47, ptr @name_blsr_load64, i64 3)
  %a47 = add i32 %a46, %f47
  store volatile i64 3, ptr %slot64
  %r48 = call i64 @blsi_load64(ptr %slot64)
  %c48 = icmp eq i64 %r48, 1
  %f48 = call i32 @check(i1 %c48, ptr @name_blsi_load64, i64 3)
  %a48 = add i32 %a47, %f48
  store volatile i64 3, ptr %slot64
  %r49 = call i64 @blsmsk_load64(ptr %slot64)
  %c49 = icmp eq i64 %r49, 1
  %f49 = call i32 @check(i1 %c49, ptr @name_blsmsk_load64, i64 3)
  %a49 = add i32 %a48, %f49
  store volatile i64 3, ptr %slot64
  %r50 = call i64 @tzcnt_load64(ptr %slot64)
  %c50 = icmp eq i64 %r50, 0
  %f50 = call i32 @check(i1 %c50, ptr @name_tzcnt_load64, i64 3)
  %a50 = add i32 %a49, %f50
  store volatile i64 3, ptr %slot64
  %r51 = call i64 @popcnt_load64(ptr %slot64)
  %c51 = icmp eq i64 %r51, 2
  %f51 = call i32 @check(i1 %c51, ptr @name_popcnt_load64, i64 3)
  %a51 = add i32 %a50, %f51
  store volatile i32 6, ptr %slot32
  %r52 = call i32 @blsr_load32(ptr %slot32)
  %c52 = icmp eq i32 %r52, 4
  %f52 = call i32 @check(i1 %c52, ptr @name_blsr_load32, i64 6)
  %a52 = add i32 %a51, %f52
  store volatile i32 6, ptr %slot32
  %r53 = call i32 @blsi_load32(ptr %slot32)
  %c53 = icmp eq i32 %r53, 2
  %f53 = call i32 @check(i1 %c53, ptr @name_blsi_load32, i64 6)
  %a53 = add i32 %a52, %f53
  store volatile i32 6, ptr %slot32
  %r54 = call i32 @blsmsk_load32(ptr %slot32)
  %c54 = icmp eq i32 %r54, 3
  %f54 = call i32 @check(i1 %c54, ptr @name_blsmsk_load32, i64 6)
  %a54 = add i32 %a53, %f54
  store volatile i32 6, ptr %slot32
  %r55 = call i32 @tzcnt_load32(ptr %slot32)
  %c55 = icmp eq i32 %r55, 1
  %f55 = call i32 @check(i1 %c55, ptr @name_tzcnt_load32, i64 6)
  %a55 = add i32 %a54, %f55
  store volatile i32 6, ptr %slot32
  %r56 = call i32 @lzcnt_load32(ptr %slot32)
  %c56 = icmp eq i32 %r56, 29
  %f56 = call i32 @check(i1 %c56, ptr @name_lzcnt_load32, i64 6)
  %a56 = add i32 %a55, %f56
  store volatile i32 6, ptr %slot32
  %r57 = call i32 @blsr_store_between(ptr %slot32)
  %c57 = icmp eq i32 %r57, 4
  %f57 = call i32 @check(i1 %c57, ptr @name_blsr_store_between, i64 6)
  %a57 = add i32 %a56, %f57
  store volatile i32 6, ptr %slot32
  %r58 = call i32 @tzcnt_store_between(ptr %slot32)
  %c58 = icmp eq i32 %r58, 1
  %f58 = call i32 @check(i1 %c58, ptr @name_tzcnt_store_between, i64 6)
  %a58 = add i32 %a57, %f58
  store volatile i32 6, ptr %slot32
  %r59 = call i32 @blsmsk_volatile(ptr %slot32)
  %c59 = icmp eq i32 %r59, 3
  %f59 = call i32 @check(i1 %c59, ptr @name_blsmsk_volatile, i64 6)
  %a59 = add i32 %a58, %f59
  store volatile i64 6, ptr %slot64
  %r60 = call i64 @blsr_load64(ptr %slot64)
  %c60 = icmp eq i64 %r60, 4
  %f60 = call i32 @check(i1 %c60, ptr @name_blsr_load64, i64 6)
  %a60 = add i32 %a59, %f60
  store volatile i64 6, ptr %slot64
  %r61 = call i64 @blsi_load64(ptr %slot64)
  %c61 = icmp eq i64 %r61, 2
  %f61 = call i32 @check(i1 %c61, ptr @name_blsi_load64, i64 6)
  %a61 = add i32 %a60, %f61
  store volatile i64 6, ptr %slot64
  %r62 = call i64 @blsmsk_load64(ptr %slot64)
  %c62 = icmp eq i64 %r62, 3
  %f62 = call i32 @check(i1 %c62, ptr @name_blsmsk_load64, i64 6)
  %a62 = add i32 %a61, %f62
  store volatile i64 6, ptr %slot64
  %r63 = call i64 @tzcnt_load64(ptr %slot64)
  %c63 = icmp eq i64 %r63, 1
  %f63 = call i32 @check(i1 %c63, ptr @name_tzcnt_load64, i64 6)
  %a63 = add i32 %a62, %f63
  store volatile i64 6, ptr %slot64
  %r64 = call i64 @popcnt_load64(ptr %slot64)
  %c64 = icmp eq i64 %r64, 2
  %f64 = call i32 @check(i1 %c64, ptr @name_popcnt_load64, i64 6)
  %a64 = add i32 %a63, %f64
  store volatile i32 128, ptr %slot32
  %r65 = call i32 @blsr_load32(ptr %slot32)
  %c65 = icmp eq i32 %r65, 0
  %f65 = call i32 @check(i1 %c65, ptr @name_blsr_load32, i64 128)
  %a65 = add i32 %a64, %f65
  store volatile i32 128, ptr %slot32
  %r66 = call i32 @blsi_load32(ptr %slot32)
  %c66 = icmp eq i32 %r66, 128
  %f66 = call i32 @check(i1 %c66, ptr @name_blsi_load32, i64 128)
  %a66 = add i32 %a65, %f66
  store volatile i32 128, ptr %slot32
  %r67 = call i32 @blsmsk_load32(ptr %slot32)
  %c67 = icmp eq i32 %r67, 255
  %f67 = call i32 @check(i1 %c67, ptr @name_blsmsk_load32, i64 128)
  %a67 = add i32 %a66, %f67
  store volatile i32 128, ptr %slot32
  %r68 = call i32 @tzcnt_load32(ptr %slot32)
  %c68 = icmp eq i32 %r68, 7
  %f68 = call i32 @check(i1 %c68, ptr @name_tzcnt_load32, i64 128)
  %a68 = add i32 %a67, %f68
  store volatile i32 128, ptr %slot32
  %r69 = call i32 @lzcnt_load32(ptr %slot32)
  %c69 = icmp eq i32 %r69, 24
  %f69 = call i32 @check(i1 %c69, ptr @name_lzcnt_load32, i64 128)
  %a69 = add i32 %a68, %f69
  store volatile i32 128, ptr %slot32
  %r70 = call i32 @blsr_store_between(ptr %slot32)
  %c70 = icmp eq i32 %r70, 0
  %f70 = call i32 @check(i1 %c70, ptr @name_blsr_store_between, i64 128)
  %a70 = add i32 %a69, %f70
  store volatile i32 128, ptr %slot32
  %r71 = call i32 @tzcnt_store_between(ptr %slot32)
  %c71 = icmp eq i32 %r71, 7
  %f71 = call i32 @check(i1 %c71, ptr @name_tzcnt_store_between, i64 128)
  %a71 = add i32 %a70, %f71
  store volatile i32 128, ptr %slot32
  %r72 = call i32 @blsmsk_volatile(ptr %slot32)
  %c72 = icmp eq i32 %r72, 255
  %f72 = call i32 @check(i1 %c72, ptr @name_blsmsk_volatile, i64 128)
  %a72 = add i32 %a71, %f72
  store volatile i64 128, ptr %slot64
  %r73 = call i64 @blsr_load64(ptr %slot64)
  %c73 = icmp eq i64 %r73, 0
  %f73 = call i32 @check(i1 %c73, ptr @name_blsr_load64, i64 128)
  %a73 = add i32 %a72, %f73
  store volatile i64 128, ptr %slot64
  %r74 = call i64 @blsi_load64(ptr %slot64)
  %c74 = icmp eq i64 %r74, 128
  %f74 = call i32 @check(i1 %c74, ptr @name_blsi_load64, i64 128)
  %a74 = add i32 %a73, %f74
  store volatile i64 128, ptr %slot64
  %r75 = call i64 @blsmsk_load64(ptr %slot64)
  %c75 = icmp eq i64 %r75, 255
  %f75 = call i32 @check(i1 %c75, ptr @name_blsmsk_load64, i64 128)
  %a75 = add i32 %a74, %f75
  store volatile i64 128, ptr %slot64
  %r76 = call i64 @tzcnt_load64(ptr %slot64)
  %c76 = icmp eq i64 %r76, 7
  %f76 = call i32 @check(i1 %c76, ptr @name_tzcnt_load64, i64 128)
  %a76 = add i32 %a75, %f76
  store volatile i64 128, ptr %slot64
  %r77 = call i64 @popcnt_load64(ptr %slot64)
  %c77 = icmp eq i64 %r77, 1
  %f77 = call i32 @check(i1 %c77, ptr @name_popcnt_load64, i64 128)
  %a77 = add i32 %a76, %f77
  store volatile i32 240, ptr %slot32
  %r78 = call i32 @blsr_load32(ptr %slot32)
  %c78 = icmp eq i32 %r78, 224
  %f78 = call i32 @check(i1 %c78, ptr @name_blsr_load32, i64 240)
  %a78 = add i32 %a77, %f78
  store volatile i32 240, ptr %slot32
  %r79 = call i32 @blsi_load32(ptr %slot32)
  %c79 = icmp eq i32 %r79, 16
  %f79 = call i32 @check(i1 %c79, ptr @name_blsi_load32, i64 240)
  %a79 = add i32 %a78, %f79
  store volatile i32 240, ptr %slot32
  %r80 = call i32 @blsmsk_load32(ptr %slot32)
  %c80 = icmp eq i32 %r80, 31
  %f80 = call i32 @check(i1 %c80, ptr @name_blsmsk_load32, i64 240)
  %a80 = add i32 %a79, %f80
  store volatile i32 240, ptr %slot32
  %r81 = call i32 @tzcnt_load32(ptr %slot32)
  %c81 = icmp eq i32 %r81, 4
  %f81 = call i32 @check(i1 %c81, ptr @name_tzcnt_load32, i64 240)
  %a81 = add i32 %a80, %f81
  store volatile i32 240, ptr %slot32
  %r82 = call i32 @lzcnt_load32(ptr %slot32)
  %c82 = icmp eq i32 %r82, 24
  %f82 = call i32 @check(i1 %c82, ptr @name_lzcnt_load32, i64 240)
  %a82 = add i32 %a81, %f82
  store volatile i32 240, ptr %slot32
  %r83 = call i32 @blsr_store_between(ptr %slot32)
  %c83 = icmp eq i32 %r83, 224
  %f83 = call i32 @check(i1 %c83, ptr @name_blsr_store_between, i64 240)
  %a83 = add i32 %a82, %f83
  store volatile i32 240, ptr %slot32
  %r84 = call i32 @tzcnt_store_between(ptr %slot32)
  %c84 = icmp eq i32 %r84, 4
  %f84 = call i32 @check(i1 %c84, ptr @name_tzcnt_store_between, i64 240)
  %a84 = add i32 %a83, %f84
  store volatile i32 240, ptr %slot32
  %r85 = call i32 @blsmsk_volatile(ptr %slot32)
  %c85 = icmp eq i32 %r85, 31
  %f85 = call i32 @check(i1 %c85, ptr @name_blsmsk_volatile, i64 240)
  %a85 = add i32 %a84, %f85
  store volatile i64 240, ptr %slot64
  %r86 = call i64 @blsr_load64(ptr %slot64)
  %c86 = icmp eq i64 %r86, 224
  %f86 = call i32 @check(i1 %c86, ptr @name_blsr_load64, i64 240)
  %a86 = add i32 %a85, %f86
  store volatile i64 240, ptr %slot64
  %r87 = call i64 @blsi_load64(ptr %slot64)
  %c87 = icmp eq i64 %r87, 16
  %f87 = call i32 @check(i1 %c87, ptr @name_blsi_load64, i64 240)
  %a87 = add i32 %a86, %f87
  store volatile i64 240, ptr %slot64
  %r88 = call i64 @blsmsk_load64(ptr %slot64)
  %c88 = icmp eq i64 %r88, 31
  %f88 = call i32 @check(i1 %c88, ptr @name_blsmsk_load64, i64 240)
  %a88 = add i32 %a87, %f88
  store volatile i64 240, ptr %slot64
  %r89 = call i64 @tzcnt_load64(ptr %slot64)
  %c89 = icmp eq i64 %r89, 4
  %f89 = call i32 @check(i1 %c89, ptr @name_tzcnt_load64, i64 240)
  %a89 = add i32 %a88, %f89
  store volatile i64 240, ptr %slot64
  %r90 = call i64 @popcnt_load64(ptr %slot64)
  %c90 = icmp eq i64 %r90, 4
  %f90 = call i32 @check(i1 %c90, ptr @name_popcnt_load64, i64 240)
  %a90 = add i32 %a89, %f90
  store volatile i32 4660, ptr %slot32
  %r91 = call i32 @blsr_load32(ptr %slot32)
  %c91 = icmp eq i32 %r91, 4656
  %f91 = call i32 @check(i1 %c91, ptr @name_blsr_load32, i64 4660)
  %a91 = add i32 %a90, %f91
  store volatile i32 4660, ptr %slot32
  %r92 = call i32 @blsi_load32(ptr %slot32)
  %c92 = icmp eq i32 %r92, 4
  %f92 = call i32 @check(i1 %c92, ptr @name_blsi_load32, i64 4660)
  %a92 = add i32 %a91, %f92
  store volatile i32 4660, ptr %slot32
  %r93 = call i32 @blsmsk_load32(ptr %slot32)
  %c93 = icmp eq i32 %r93, 7
  %f93 = call i32 @check(i1 %c93, ptr @name_blsmsk_load32, i64 4660)
  %a93 = add i32 %a92, %f93
  store volatile i32 4660, ptr %slot32
  %r94 = call i32 @tzcnt_load32(ptr %slot32)
  %c94 = icmp eq i32 %r94, 2
  %f94 = call i32 @check(i1 %c94, ptr @name_tzcnt_load32, i64 4660)
  %a94 = add i32 %a93, %f94
  store volatile i32 4660, ptr %slot32
  %r95 = call i32 @lzcnt_load32(ptr %slot32)
  %c95 = icmp eq i32 %r95, 19
  %f95 = call i32 @check(i1 %c95, ptr @name_lzcnt_load32, i64 4660)
  %a95 = add i32 %a94, %f95
  store volatile i32 4660, ptr %slot32
  %r96 = call i32 @blsr_store_between(ptr %slot32)
  %c96 = icmp eq i32 %r96, 4656
  %f96 = call i32 @check(i1 %c96, ptr @name_blsr_store_between, i64 4660)
  %a96 = add i32 %a95, %f96
  store volatile i32 4660, ptr %slot32
  %r97 = call i32 @tzcnt_store_between(ptr %slot32)
  %c97 = icmp eq i32 %r97, 2
  %f97 = call i32 @check(i1 %c97, ptr @name_tzcnt_store_between, i64 4660)
  %a97 = add i32 %a96, %f97
  store volatile i32 4660, ptr %slot32
  %r98 = call i32 @blsmsk_volatile(ptr %slot32)
  %c98 = icmp eq i32 %r98, 7
  %f98 = call i32 @check(i1 %c98, ptr @name_blsmsk_volatile, i64 4660)
  %a98 = add i32 %a97, %f98
  store volatile i64 4660, ptr %slot64
  %r99 = call i64 @blsr_load64(ptr %slot64)
  %c99 = icmp eq i64 %r99, 4656
  %f99 = call i32 @check(i1 %c99, ptr @name_blsr_load64, i64 4660)
  %a99 = add i32 %a98, %f99
  store volatile i64 4660, ptr %slot64
  %r100 = call i64 @blsi_load64(ptr %slot64)
  %c100 = icmp eq i64 %r100, 4
  %f100 = call i32 @check(i1 %c100, ptr @name_blsi_load64, i64 4660)
  %a100 = add i32 %a99, %f100
  store volatile i64 4660, ptr %slot64
  %r101 = call i64 @blsmsk_load64(ptr %slot64)
  %c101 = icmp eq i64 %r101, 7
  %f101 = call i32 @check(i1 %c101, ptr @name_blsmsk_load64, i64 4660)
  %a101 = add i32 %a100, %f101
  store volatile i64 4660, ptr %slot64
  %r102 = call i64 @tzcnt_load64(ptr %slot64)
  %c102 = icmp eq i64 %r102, 2
  %f102 = call i32 @check(i1 %c102, ptr @name_tzcnt_load64, i64 4660)
  %a102 = add i32 %a101, %f102
  store volatile i64 4660, ptr %slot64
  %r103 = call i64 @popcnt_load64(ptr %slot64)
  %c103 = icmp eq i64 %r103, 5
  %f103 = call i32 @check(i1 %c103, ptr @name_popcnt_load64, i64 4660)
  %a103 = add i32 %a102, %f103
  store volatile i32 -2147483648, ptr %slot32
  %r104 = call i32 @blsr_load32(ptr %slot32)
  %c104 = icmp eq i32 %r104, 0
  %f104 = call i32 @check(i1 %c104, ptr @name_blsr_load32, i64 2147483648)
  %a104 = add i32 %a103, %f104
  store volatile i32 -2147483648, ptr %slot32
  %r105 = call i32 @blsi_load32(ptr %slot32)
  %c105 = icmp eq i32 %r105, -2147483648
  %f105 = call i32 @check(i1 %c105, ptr @name_blsi_load32, i64 2147483648)
  %a105 = add i32 %a104, %f105
  store volatile i32 -2147483648, ptr %slot32
  %r106 = call i32 @blsmsk_load32(ptr %slot32)
  %c106 = icmp eq i32 %r106, -1
  %f106 = call i32 @check(i1 %c106, ptr @name_blsmsk_load32, i64 2147483648)
  %a106 = add i32 %a105, %f106
  store volatile i32 -2147483648, ptr %slot32
  %r107 = call i32 @tzcnt_load32(ptr %slot32)
  %c107 = icmp eq i32 %r107, 31
  %f107 = call i32 @check(i1 %c107, ptr @name_tzcnt_load32, i64 2147483648)
  %a107 = add i32 %a106, %f107
  store volatile i32 -2147483648, ptr %slot32
  %r108 = call i32 @lzcnt_load32(ptr %slot32)
  %c108 = icmp eq i32 %r108, 0
  %f108 = call i32 @check(i1 %c108, ptr @name_lzcnt_load32, i64 2147483648)
  %a108 = add i32 %a107, %f108
  store volatile i32 -2147483648, ptr %slot32
  %r109 = call i32 @blsr_store_between(ptr %slot32)
  %c109 = icmp eq i32 %r109, 0
  %f109 = call i32 @check(i1 %c109, ptr @name_blsr_store_between, i64 2147483648)
  %a109 = add i32 %a108, %f109
  store volatile i32 -2147483648, ptr %slot32
  %r110 = call i32 @tzcnt_store_between(ptr %slot32)
  %c110 = icmp eq i32 %r110, 31
  %f110 = call i32 @check(i1 %c110, ptr @name_tzcnt_store_between, i64 2147483648)
  %a110 = add i32 %a109, %f110
  store volatile i32 -2147483648, ptr %slot32
  %r111 = call i32 @blsmsk_volatile(ptr %slot32)
  %c111 = icmp eq i32 %r111, -1
  %f111 = call i32 @check(i1 %c111, ptr @name_blsmsk_volatile, i64 2147483648)
  %a111 = add i32 %a110, %f111
  store volatile i64 2147483648, ptr %slot64
  %r112 = call i64 @blsr_load64(ptr %slot64)
  %c112 = icmp eq i64 %r112, 0
  %f112 = call i32 @check(i1 %c112, ptr @name_blsr_load64, i64 2147483648)
  %a112 = add i32 %a111, %f112
  store volatile i64 2147483648, ptr %slot64
  %r113 = call i64 @blsi_load64(ptr %slot64)
  %c113 = icmp eq i64 %r113, 2147483648
  %f113 = call i32 @check(i1 %c113, ptr @name_blsi_load64, i64 2147483648)
  %a113 = add i32 %a112, %f113
  store volatile i64 2147483648, ptr %slot64
  %r114 = call i64 @blsmsk_load64(ptr %slot64)
  %c114 = icmp eq i64 %r114, 4294967295
  %f114 = call i32 @check(i1 %c114, ptr @name_blsmsk_load64, i64 2147483648)
  %a114 = add i32 %a113, %f114
  store volatile i64 2147483648, ptr %slot64
  %r115 = call i64 @tzcnt_load64(ptr %slot64)
  %c115 = icmp eq i64 %r115, 31
  %f115 = call i32 @check(i1 %c115, ptr @name_tzcnt_load64, i64 2147483648)
  %a115 = add i32 %a114, %f115
  store volatile i64 2147483648, ptr %slot64
  %r116 = call i64 @popcnt_load64(ptr %slot64)
  %c116 = icmp eq i64 %r116, 1
  %f116 = call i32 @check(i1 %c116, ptr @name_popcnt_load64, i64 2147483648)
  %a116 = add i32 %a115, %f116
  store volatile i32 2147483647, ptr %slot32
  %r117 = call i32 @blsr_load32(ptr %slot32)
  %c117 = icmp eq i32 %r117, 2147483646
  %f117 = call i32 @check(i1 %c117, ptr @name_blsr_load32, i64 2147483647)
  %a117 = add i32 %a116, %f117
  store volatile i32 2147483647, ptr %slot32
  %r118 = call i32 @blsi_load32(ptr %slot32)
  %c118 = icmp eq i32 %r118, 1
  %f118 = call i32 @check(i1 %c118, ptr @name_blsi_load32, i64 2147483647)
  %a118 = add i32 %a117, %f118
  store volatile i32 2147483647, ptr %slot32
  %r119 = call i32 @blsmsk_load32(ptr %slot32)
  %c119 = icmp eq i32 %r119, 1
  %f119 = call i32 @check(i1 %c119, ptr @name_blsmsk_load32, i64 2147483647)
  %a119 = add i32 %a118, %f119
  store volatile i32 2147483647, ptr %slot32
  %r120 = call i32 @tzcnt_load32(ptr %slot32)
  %c120 = icmp eq i32 %r120, 0
  %f120 = call i32 @check(i1 %c120, ptr @name_tzcnt_load32, i64 2147483647)
  %a120 = add i32 %a119, %f120
  store volatile i32 2147483647, ptr %slot32
  %r121 = call i32 @lzcnt_load32(ptr %slot32)
  %c121 = icmp eq i32 %r121, 1
  %f121 = call i32 @check(i1 %c121, ptr @name_lzcnt_load32, i64 2147483647)
  %a121 = add i32 %a120, %f121
  store volatile i32 2147483647, ptr %slot32
  %r122 = call i32 @blsr_store_between(ptr %slot32)
  %c122 = icmp eq i32 %r122, 2147483646
  %f122 = call i32 @check(i1 %c122, ptr @name_blsr_store_between, i64 2147483647)
  %a122 = add i32 %a121, %f122
  store volatile i32 2147483647, ptr %slot32
  %r123 = call i32 @tzcnt_store_between(ptr %slot32)
  %c123 = icmp eq i32 %r123, 0
  %f123 = call i32 @check(i1 %c123, ptr @name_tzcnt_store_between, i64 2147483647)
  %a123 = add i32 %a122, %f123
  store volatile i32 2147483647, ptr %slot32
  %r124 = call i32 @blsmsk_volatile(ptr %slot32)
  %c124 = icmp eq i32 %r124, 1
  %f124 = call i32 @check(i1 %c124, ptr @name_blsmsk_volatile, i64 2147483647)
  %a124 = add i32 %a123, %f124
  store volatile i64 2147483647, ptr %slot64
  %r125 = call i64 @blsr_load64(ptr %slot64)
  %c125 = icmp eq i64 %r125, 2147483646
  %f125 = call i32 @check(i1 %c125, ptr @name_blsr_load64, i64 2147483647)
  %a125 = add i32 %a124, %f125
  store volatile i64 2147483647, ptr %slot64
  %r126 = call i64 @blsi_load64(ptr %slot64)
  %c126 = icmp eq i64 %r126, 1
  %f126 = call i32 @check(i1 %c126, ptr @name_blsi_load64, i64 2147483647)
  %a126 = add i32 %a125, %f126
  store volatile i64 2147483647, ptr %slot64
  %r127 = call i64 @blsmsk_load64(ptr %slot64)
  %c127 = icmp eq i64 %r127, 1
  %f127 = call i32 @check(i1 %c127, ptr @name_blsmsk_load64, i64 2147483647)
  %a127 = add i32 %a126, %f127
  store volatile i64 2147483647, ptr %slot64
  %r128 = call i64 @tzcnt_load64(ptr %slot64)
  %c128 = icmp eq i64 %r128, 0
  %f128 = call i32 @check(i1 %c128, ptr @name_tzcnt_load64, i64 2147483647)
  %a128 = add i32 %a127, %f128
  store volatile i64 2147483647, ptr %slot64
  %r129 = call i64 @popcnt_load64(ptr %slot64)
  %c129 = icmp eq i64 %r129, 31
  %f129 = call i32 @check(i1 %c129, ptr @name_popcnt_load64, i64 2147483647)
  %a129 = add i32 %a128, %f129
  store volatile i32 -1, ptr %slot32
  %r130 = call i32 @blsr_load32(ptr %slot32)
  %c130 = icmp eq i32 %r130, -2
  %f130 = call i32 @check(i1 %c130, ptr @name_blsr_load32, i64 4294967295)
  %a130 = add i32 %a129, %f130
  store volatile i32 -1, ptr %slot32
  %r131 = call i32 @blsi_load32(ptr %slot32)
  %c131 = icmp eq i32 %r131, 1
  %f131 = call i32 @check(i1 %c131, ptr @name_blsi_load32, i64 4294967295)
  %a131 = add i32 %a130, %f131
  store volatile i32 -1, ptr %slot32
  %r132 = call i32 @blsmsk_load32(ptr %slot32)
  %c132 = icmp eq i32 %r132, 1
  %f132 = call i32 @check(i1 %c132, ptr @name_blsmsk_load32, i64 4294967295)
  %a132 = add i32 %a131, %f132
  store volatile i32 -1, ptr %slot32
  %r133 = call i32 @tzcnt_load32(ptr %slot32)
  %c133 = icmp eq i32 %r133, 0
  %f133 = call i32 @check(i1 %c133, ptr @name_tzcnt_load32, i64 4294967295)
  %a133 = add i32 %a132, %f133
  store volatile i32 -1, ptr %slot32
  %r134 = call i32 @lzcnt_load32(ptr %slot32)
  %c134 = icmp eq i32 %r134, 0
  %f134 = call i32 @check(i1 %c134, ptr @name_lzcnt_load32, i64 4294967295)
  %a134 = add i32 %a133, %f134
  store volatile i32 -1, ptr %slot32
  %r135 = call i32 @blsr_store_between(ptr %slot32)
  %c135 = icmp eq i32 %r135, -2
  %f135 = call i32 @check(i1 %c135, ptr @name_blsr_store_between, i64 4294967295)
  %a135 = add i32 %a134, %f135
  store volatile i32 -1, ptr %slot32
  %r136 = call i32 @tzcnt_store_between(ptr %slot32)
  %c136 = icmp eq i32 %r136, 0
  %f136 = call i32 @check(i1 %c136, ptr @name_tzcnt_store_between, i64 4294967295)
  %a136 = add i32 %a135, %f136
  store volatile i32 -1, ptr %slot32
  %r137 = call i32 @blsmsk_volatile(ptr %slot32)
  %c137 = icmp eq i32 %r137, 1
  %f137 = call i32 @check(i1 %c137, ptr @name_blsmsk_volatile, i64 4294967295)
  %a137 = add i32 %a136, %f137
  store volatile i64 4294967295, ptr %slot64
  %r138 = call i64 @blsr_load64(ptr %slot64)
  %c138 = icmp eq i64 %r138, 4294967294
  %f138 = call i32 @check(i1 %c138, ptr @name_blsr_load64, i64 4294967295)
  %a138 = add i32 %a137, %f138
  store volatile i64 4294967295, ptr %slot64
  %r139 = call i64 @blsi_load64(ptr %slot64)
  %c139 = icmp eq i64 %r139, 1
  %f139 = call i32 @check(i1 %c139, ptr @name_blsi_load64, i64 4294967295)
  %a139 = add i32 %a138, %f139
  store volatile i64 4294967295, ptr %slot64
  %r140 = call i64 @blsmsk_load64(ptr %slot64)
  %c140 = icmp eq i64 %r140, 1
  %f140 = call i32 @check(i1 %c140, ptr @name_blsmsk_load64, i64 4294967295)
  %a140 = add i32 %a139, %f140
  store volatile i64 4294967295, ptr %slot64
  %r141 = call i64 @tzcnt_load64(ptr %slot64)
  %c141 = icmp eq i64 %r141, 0
  %f141 = call i32 @check(i1 %c141, ptr @name_tzcnt_load64, i64 4294967295)
  %a141 = add i32 %a140, %f141
  store volatile i64 4294967295, ptr %slot64
  %r142 = call i64 @popcnt_load64(ptr %slot64)
  %c142 = icmp eq i64 %r142, 32
  %f142 = call i32 @check(i1 %c142, ptr @name_popcnt_load64, i64 4294967295)
  %a142 = add i32 %a141, %f142
  store volatile i32 0, ptr %slot32
  %r143 = call i32 @blsr_load32(ptr %slot32)
  %c143 = icmp eq i32 %r143, 0
  %f143 = call i32 @check(i1 %c143, ptr @name_blsr_load32, i64 0)
  %a143 = add i32 %a142, %f143
  store volatile i32 0, ptr %slot32
  %r144 = call i32 @blsi_load32(ptr %slot32)
  %c144 = icmp eq i32 %r144, 0
  %f144 = call i32 @check(i1 %c144, ptr @name_blsi_load32, i64 0)
  %a144 = add i32 %a143, %f144
  store volatile i32 0, ptr %slot32
  %r145 = call i32 @blsmsk_load32(ptr %slot32)
  %c145 = icmp eq i32 %r145, -1
  %f145 = call i32 @check(i1 %c145, ptr @name_blsmsk_load32, i64 0)
  %a145 = add i32 %a144, %f145
  store volatile i32 0, ptr %slot32
  %r146 = call i32 @tzcnt_load32(ptr %slot32)
  %c146 = icmp eq i32 %r146, 32
  %f146 = call i32 @check(i1 %c146, ptr @name_tzcnt_load32, i64 0)
  %a146 = add i32 %a145, %f146
  store volatile i32 0, ptr %slot32
  %r147 = call i32 @lzcnt_load32(ptr %slot32)
  %c147 = icmp eq i32 %r147, 32
  %f147 = call i32 @check(i1 %c147, ptr @name_lzcnt_load32, i64 0)
  %a147 = add i32 %a146, %f147
  store volatile i32 0, ptr %slot32
  %r148 = call i32 @blsr_store_between(ptr %slot32)
  %c148 = icmp eq i32 %r148, 0
  %f148 = call i32 @check(i1 %c148, ptr @name_blsr_store_between, i64 0)
  %a148 = add i32 %a147, %f148
  store volatile i32 0, ptr %slot32
  %r149 = call i32 @tzcnt_store_between(ptr %slot32)
  %c149 = icmp eq i32 %r149, 32
  %f149 = call i32 @check(i1 %c149, ptr @name_tzcnt_store_between, i64 0)
  %a149 = add i32 %a148, %f149
  store volatile i32 0, ptr %slot32
  %r150 = call i32 @blsmsk_volatile(ptr %slot32)
  %c150 = icmp eq i32 %r150, -1
  %f150 = call i32 @check(i1 %c150, ptr @name_blsmsk_volatile, i64 0)
  %a150 = add i32 %a149, %f150
  store volatile i64 -9223372036854775808, ptr %slot64
  %r151 = call i64 @blsr_load64(ptr %slot64)
  %c151 = icmp eq i64 %r151, 0
  %f151 = call i32 @check(i1 %c151, ptr @name_blsr_load64, i64 -9223372036854775808)
  %a151 = add i32 %a150, %f151
  store volatile i64 -9223372036854775808, ptr %slot64
  %r152 = call i64 @blsi_load64(ptr %slot64)
  %c152 = icmp eq i64 %r152, -9223372036854775808
  %f152 = call i32 @check(i1 %c152, ptr @name_blsi_load64, i64 -9223372036854775808)
  %a152 = add i32 %a151, %f152
  store volatile i64 -9223372036854775808, ptr %slot64
  %r153 = call i64 @blsmsk_load64(ptr %slot64)
  %c153 = icmp eq i64 %r153, -1
  %f153 = call i32 @check(i1 %c153, ptr @name_blsmsk_load64, i64 -9223372036854775808)
  %a153 = add i32 %a152, %f153
  store volatile i64 -9223372036854775808, ptr %slot64
  %r154 = call i64 @tzcnt_load64(ptr %slot64)
  %c154 = icmp eq i64 %r154, 63
  %f154 = call i32 @check(i1 %c154, ptr @name_tzcnt_load64, i64 -9223372036854775808)
  %a154 = add i32 %a153, %f154
  store volatile i64 -9223372036854775808, ptr %slot64
  %r155 = call i64 @popcnt_load64(ptr %slot64)
  %c155 = icmp eq i64 %r155, 1
  %f155 = call i32 @check(i1 %c155, ptr @name_popcnt_load64, i64 -9223372036854775808)
  %a155 = add i32 %a154, %f155
  store volatile i32 16711680, ptr %slot32
  %r156 = call i32 @blsr_load32(ptr %slot32)
  %c156 = icmp eq i32 %r156, 16646144
  %f156 = call i32 @check(i1 %c156, ptr @name_blsr_load32, i64 16711680)
  %a156 = add i32 %a155, %f156
  store volatile i32 16711680, ptr %slot32
  %r157 = call i32 @blsi_load32(ptr %slot32)
  %c157 = icmp eq i32 %r157, 65536
  %f157 = call i32 @check(i1 %c157, ptr @name_blsi_load32, i64 16711680)
  %a157 = add i32 %a156, %f157
  store volatile i32 16711680, ptr %slot32
  %r158 = call i32 @blsmsk_load32(ptr %slot32)
  %c158 = icmp eq i32 %r158, 131071
  %f158 = call i32 @check(i1 %c158, ptr @name_blsmsk_load32, i64 16711680)
  %a158 = add i32 %a157, %f158
  store volatile i32 16711680, ptr %slot32
  %r159 = call i32 @tzcnt_load32(ptr %slot32)
  %c159 = icmp eq i32 %r159, 16
  %f159 = call i32 @check(i1 %c159, ptr @name_tzcnt_load32, i64 16711680)
  %a159 = add i32 %a158, %f159
  store volatile i32 16711680, ptr %slot32
  %r160 = call i32 @lzcnt_load32(ptr %slot32)
  %c160 = icmp eq i32 %r160, 8
  %f160 = call i32 @check(i1 %c160, ptr @name_lzcnt_load32, i64 16711680)
  %a160 = add i32 %a159, %f160
  store volatile i32 16711680, ptr %slot32
  %r161 = call i32 @blsr_store_between(ptr %slot32)
  %c161 = icmp eq i32 %r161, 16646144
  %f161 = call i32 @check(i1 %c161, ptr @name_blsr_store_between, i64 16711680)
  %a161 = add i32 %a160, %f161
  store volatile i32 16711680, ptr %slot32
  %r162 = call i32 @tzcnt_store_between(ptr %slot32)
  %c162 = icmp eq i32 %r162, 16
  %f162 = call i32 @check(i1 %c162, ptr @name_tzcnt_store_between, i64 16711680)
  %a162 = add i32 %a161, %f162
  store volatile i32 16711680, ptr %slot32
  %r163 = call i32 @blsmsk_volatile(ptr %slot32)
  %c163 = icmp eq i32 %r163, 131071
  %f163 = call i32 @check(i1 %c163, ptr @name_blsmsk_volatile, i64 16711680)
  %a163 = add i32 %a162, %f163
  store volatile i64 71777214294589440, ptr %slot64
  %r164 = call i64 @blsr_load64(ptr %slot64)
  %c164 = icmp eq i64 %r164, 71777214294523904
  %f164 = call i32 @check(i1 %c164, ptr @name_blsr_load64, i64 71777214294589440)
  %a164 = add i32 %a163, %f164
  store volatile i64 71777214294589440, ptr %slot64
  %r165 = call i64 @blsi_load64(ptr %slot64)
  %c165 = icmp eq i64 %r165, 65536
  %f165 = call i32 @check(i1 %c165, ptr @name_blsi_load64, i64 71777214294589440)
  %a165 = add i32 %a164, %f165
  store volatile i64 71777214294589440, ptr %slot64
  %r166 = call i64 @blsmsk_load64(ptr %slot64)
  %c166 = icmp eq i64 %r166, 131071
  %f166 = call i32 @check(i1 %c166, ptr @name_blsmsk_load64, i64 71777214294589440)
  %a166 = add i32 %a165, %f166
  store volatile i64 71777214294589440, ptr %slot64
  %r167 = call i64 @tzcnt_load64(ptr %slot64)
  %c167 = icmp eq i64 %r167, 16
  %f167 = call i32 @check(i1 %c167, ptr @name_tzcnt_load64, i64 71777214294589440)
  %a167 = add i32 %a166, %f167
  store volatile i64 71777214294589440, ptr %slot64
  %r168 = call i64 @popcnt_load64(ptr %slot64)
  %c168 = icmp eq i64 %r168, 24
  %f168 = call i32 @check(i1 %c168, ptr @name_popcnt_load64, i64 71777214294589440)
  %a168 = add i32 %a167, %f168
  store volatile i32 -1, ptr %slot32
  %r169 = call i32 @blsr_load32(ptr %slot32)
  %c169 = icmp eq i32 %r169, -2
  %f169 = call i32 @check(i1 %c169, ptr @name_blsr_load32, i64 4294967295)
  %a169 = add i32 %a168, %f169
  store volatile i32 -1, ptr %slot32
  %r170 = call i32 @blsi_load32(ptr %slot32)
  %c170 = icmp eq i32 %r170, 1
  %f170 = call i32 @check(i1 %c170, ptr @name_blsi_load32, i64 4294967295)
  %a170 = add i32 %a169, %f170
  store volatile i32 -1, ptr %slot32
  %r171 = call i32 @blsmsk_load32(ptr %slot32)
  %c171 = icmp eq i32 %r171, 1
  %f171 = call i32 @check(i1 %c171, ptr @name_blsmsk_load32, i64 4294967295)
  %a171 = add i32 %a170, %f171
  store volatile i32 -1, ptr %slot32
  %r172 = call i32 @tzcnt_load32(ptr %slot32)
  %c172 = icmp eq i32 %r172, 0
  %f172 = call i32 @check(i1 %c172, ptr @name_tzcnt_load32, i64 4294967295)
  %a172 = add i32 %a171, %f172
  store volatile i32 -1, ptr %slot32
  %r173 = call i32 @lzcnt_load32(ptr %slot32)
  %c173 = icmp eq i32 %r173, 0
  %f173 = call i32 @check(i1 %c173, ptr @name_lzcnt_load32, i64 4294967295)
  %a173 = add i32 %a172, %f173
  store volatile i32 -1, ptr %slot32
  %r174 = call i32 @blsr_store_between(ptr %slot32)
  %c174 = icmp eq i32 %r174, -2
  %f174 = call i32 @check(i1 %c174, ptr @name_blsr_store_between, i64 4294967295)
  %a174 = add i32 %a173, %f174
  store volatile i32 -1, ptr %slot32
  %r175 = call i32 @tzcnt_store_between(ptr %slot32)
  %c175 = icmp eq i32 %r175, 0
  %f175 = call i32 @check(i1 %c175, ptr @name_tzcnt_store_between, i64 4294967295)
  %a175 = add i32 %a174, %f175
  store volatile i32 -1, ptr %slot32
  %r176 = call i32 @blsmsk_volatile(ptr %slot32)
  %c176 = icmp eq i32 %r176, 1
  %f176 = call i32 @check(i1 %c176, ptr @name_blsmsk_volatile, i64 4294967295)
  %a176 = add i32 %a175, %f176
  store volatile i64 -1, ptr %slot64
  %r177 = call i64 @blsr_load64(ptr %slot64)
  %c177 = icmp eq i64 %r177, -2
  %f177 = call i32 @check(i1 %c177, ptr @name_blsr_load64, i64 -1)
  %a177 = add i32 %a176, %f177
  store volatile i64 -1, ptr %slot64
  %r178 = call i64 @blsi_load64(ptr %slot64)
  %c178 = icmp eq i64 %r178, 1
  %f178 = call i32 @check(i1 %c178, ptr @name_blsi_load64, i64 -1)
  %a178 = add i32 %a177, %f178
  store volatile i64 -1, ptr %slot64
  %r179 = call i64 @blsmsk_load64(ptr %slot64)
  %c179 = icmp eq i64 %r179, 1
  %f179 = call i32 @check(i1 %c179, ptr @name_blsmsk_load64, i64 -1)
  %a179 = add i32 %a178, %f179
  store volatile i64 -1, ptr %slot64
  %r180 = call i64 @tzcnt_load64(ptr %slot64)
  %c180 = icmp eq i64 %r180, 0
  %f180 = call i32 @check(i1 %c180, ptr @name_tzcnt_load64, i64 -1)
  %a180 = add i32 %a179, %f180
  store volatile i64 -1, ptr %slot64
  %r181 = call i64 @popcnt_load64(ptr %slot64)
  %c181 = icmp eq i64 %r181, 64
  %f181 = call i32 @check(i1 %c181, ptr @name_popcnt_load64, i64 -1)
  %a181 = add i32 %a180, %f181
  store volatile i32 -1985229329, ptr %slot32
  %r182 = call i32 @blsr_load32(ptr %slot32)
  %c182 = icmp eq i32 %r182, -1985229330
  %f182 = call i32 @check(i1 %c182, ptr @name_blsr_load32, i64 2309737967)
  %a182 = add i32 %a181, %f182
  store volatile i32 -1985229329, ptr %slot32
  %r183 = call i32 @blsi_load32(ptr %slot32)
  %c183 = icmp eq i32 %r183, 1
  %f183 = call i32 @check(i1 %c183, ptr @name_blsi_load32, i64 2309737967)
  %a183 = add i32 %a182, %f183
  store volatile i32 -1985229329, ptr %slot32
  %r184 = call i32 @blsmsk_load32(ptr %slot32)
  %c184 = icmp eq i32 %r184, 1
  %f184 = call i32 @check(i1 %c184, ptr @name_blsmsk_load32, i64 2309737967)
  %a184 = add i32 %a183, %f184
  store volatile i32 -1985229329, ptr %slot32
  %r185 = call i32 @tzcnt_load32(ptr %slot32)
  %c185 = icmp eq i32 %r185, 0
  %f185 = call i32 @check(i1 %c185, ptr @name_tzcnt_load32, i64 2309737967)
  %a185 = add i32 %a184, %f185
  store volatile i32 -1985229329, ptr %slot32
  %r186 = call i32 @lzcnt_load32(ptr %slot32)
  %c186 = icmp eq i32 %r186, 0
  %f186 = call i32 @check(i1 %c186, ptr @name_lzcnt_load32, i64 2309737967)
  %a186 = add i32 %a185, %f186
  store volatile i32 -1985229329, ptr %slot32
  %r187 = call i32 @blsr_store_between(ptr %slot32)
  %c187 = icmp eq i32 %r187, -1985229330
  %f187 = call i32 @check(i1 %c187, ptr @name_blsr_store_between, i64 2309737967)
  %a187 = add i32 %a186, %f187
  store volatile i32 -1985229329, ptr %slot32
  %r188 = call i32 @tzcnt_store_between(ptr %slot32)
  %c188 = icmp eq i32 %r188, 0
  %f188 = call i32 @check(i1 %c188, ptr @name_tzcnt_store_between, i64 2309737967)
  %a188 = add i32 %a187, %f188
  store volatile i32 -1985229329, ptr %slot32
  %r189 = call i32 @blsmsk_volatile(ptr %slot32)
  %c189 = icmp eq i32 %r189, 1
  %f189 = call i32 @check(i1 %c189, ptr @name_blsmsk_volatile, i64 2309737967)
  %a189 = add i32 %a188, %f189
  store volatile i64 81985529216486895, ptr %slot64
  %r190 = call i64 @blsr_load64(ptr %slot64)
  %c190 = icmp eq i64 %r190, 81985529216486894
  %f190 = call i32 @check(i1 %c190, ptr @name_blsr_load64, i64 81985529216486895)
  %a190 = add i32 %a189, %f190
  store volatile i64 81985529216486895, ptr %slot64
  %r191 = call i64 @blsi_load64(ptr %slot64)
  %c191 = icmp eq i64 %r191, 1
  %f191 = call i32 @check(i1 %c191, ptr @name_blsi_load64, i64 81985529216486895)
  %a191 = add i32 %a190, %f191
  store volatile i64 81985529216486895, ptr %slot64
  %r192 = call i64 @blsmsk_load64(ptr %slot64)
  %c192 = icmp eq i64 %r192, 1
  %f192 = call i32 @check(i1 %c192, ptr @name_blsmsk_load64, i64 81985529216486895)
  %a192 = add i32 %a191, %f192
  store volatile i64 81985529216486895, ptr %slot64
  %r193 = call i64 @tzcnt_load64(ptr %slot64)
  %c193 = icmp eq i64 %r193, 0
  %f193 = call i32 @check(i1 %c193, ptr @name_tzcnt_load64, i64 81985529216486895)
  %a193 = add i32 %a192, %f193
  store volatile i64 81985529216486895, ptr %slot64
  %r194 = call i64 @popcnt_load64(ptr %slot64)
  %c194 = icmp eq i64 %r194, 32
  %f194 = call i32 @check(i1 %c194, ptr @name_popcnt_load64, i64 81985529216486895)
  %a194 = add i32 %a193, %f194
  ret i32 %a194
}
