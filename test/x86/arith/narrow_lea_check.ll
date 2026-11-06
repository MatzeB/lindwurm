target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

; Literal oracle: the expected results are constants.
@pa = private constant [169 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 2, i8 2, i8 2, i8 2, i8 2, i8 2, i8 2, i8 2, i8 2, i8 2, i8 2, i8 2, i8 2, i8 7, i8 7, i8 7, i8 7, i8 7, i8 7, i8 7, i8 7, i8 7, i8 7, i8 7, i8 7, i8 7, i8 63, i8 63, i8 63, i8 63, i8 63, i8 63, i8 63, i8 63, i8 63, i8 63, i8 63, i8 63, i8 63, i8 64, i8 64, i8 64, i8 64, i8 64, i8 64, i8 64, i8 64, i8 64, i8 64, i8 64, i8 64, i8 64, i8 100, i8 100, i8 100, i8 100, i8 100, i8 100, i8 100, i8 100, i8 100, i8 100, i8 100, i8 100, i8 100, i8 127, i8 127, i8 127, i8 127, i8 127, i8 127, i8 127, i8 127, i8 127, i8 127, i8 127, i8 127, i8 127, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -127, i8 -127, i8 -127, i8 -127, i8 -127, i8 -127, i8 -127, i8 -127, i8 -127, i8 -127, i8 -127, i8 -127, i8 -127, i8 -56, i8 -56, i8 -56, i8 -56, i8 -56, i8 -56, i8 -56, i8 -56, i8 -56, i8 -56, i8 -56, i8 -56, i8 -56, i8 -2, i8 -2, i8 -2, i8 -2, i8 -2, i8 -2, i8 -2, i8 -2, i8 -2, i8 -2, i8 -2, i8 -2, i8 -2, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1]
@pb = private constant [169 x i8] [i8 0, i8 1, i8 2, i8 7, i8 63, i8 64, i8 100, i8 127, i8 -128, i8 -127, i8 -56, i8 -2, i8 -1, i8 0, i8 1, i8 2, i8 7, i8 63, i8 64, i8 100, i8 127, i8 -128, i8 -127, i8 -56, i8 -2, i8 -1, i8 0, i8 1, i8 2, i8 7, i8 63, i8 64, i8 100, i8 127, i8 -128, i8 -127, i8 -56, i8 -2, i8 -1, i8 0, i8 1, i8 2, i8 7, i8 63, i8 64, i8 100, i8 127, i8 -128, i8 -127, i8 -56, i8 -2, i8 -1, i8 0, i8 1, i8 2, i8 7, i8 63, i8 64, i8 100, i8 127, i8 -128, i8 -127, i8 -56, i8 -2, i8 -1, i8 0, i8 1, i8 2, i8 7, i8 63, i8 64, i8 100, i8 127, i8 -128, i8 -127, i8 -56, i8 -2, i8 -1, i8 0, i8 1, i8 2, i8 7, i8 63, i8 64, i8 100, i8 127, i8 -128, i8 -127, i8 -56, i8 -2, i8 -1, i8 0, i8 1, i8 2, i8 7, i8 63, i8 64, i8 100, i8 127, i8 -128, i8 -127, i8 -56, i8 -2, i8 -1, i8 0, i8 1, i8 2, i8 7, i8 63, i8 64, i8 100, i8 127, i8 -128, i8 -127, i8 -56, i8 -2, i8 -1, i8 0, i8 1, i8 2, i8 7, i8 63, i8 64, i8 100, i8 127, i8 -128, i8 -127, i8 -56, i8 -2, i8 -1, i8 0, i8 1, i8 2, i8 7, i8 63, i8 64, i8 100, i8 127, i8 -128, i8 -127, i8 -56, i8 -2, i8 -1, i8 0, i8 1, i8 2, i8 7, i8 63, i8 64, i8 100, i8 127, i8 -128, i8 -127, i8 -56, i8 -2, i8 -1, i8 0, i8 1, i8 2, i8 7, i8 63, i8 64, i8 100, i8 127, i8 -128, i8 -127, i8 -56, i8 -2, i8 -1]
@exp.add8 = private constant [169 x i8] [i8 0, i8 1, i8 2, i8 7, i8 63, i8 64, i8 100, i8 127, i8 -128, i8 -127, i8 -56, i8 -2, i8 -1, i8 1, i8 2, i8 3, i8 8, i8 64, i8 65, i8 101, i8 -128, i8 -127, i8 -126, i8 -55, i8 -1, i8 0, i8 2, i8 3, i8 4, i8 9, i8 65, i8 66, i8 102, i8 -127, i8 -126, i8 -125, i8 -54, i8 0, i8 1, i8 7, i8 8, i8 9, i8 14, i8 70, i8 71, i8 107, i8 -122, i8 -121, i8 -120, i8 -49, i8 5, i8 6, i8 63, i8 64, i8 65, i8 70, i8 126, i8 127, i8 -93, i8 -66, i8 -65, i8 -64, i8 7, i8 61, i8 62, i8 64, i8 65, i8 66, i8 71, i8 127, i8 -128, i8 -92, i8 -65, i8 -64, i8 -63, i8 8, i8 62, i8 63, i8 100, i8 101, i8 102, i8 107, i8 -93, i8 -92, i8 -56, i8 -29, i8 -28, i8 -27, i8 44, i8 98, i8 99, i8 127, i8 -128, i8 -127, i8 -122, i8 -66, i8 -65, i8 -29, i8 -2, i8 -1, i8 0, i8 71, i8 125, i8 126, i8 -128, i8 -127, i8 -126, i8 -121, i8 -65, i8 -64, i8 -28, i8 -1, i8 0, i8 1, i8 72, i8 126, i8 127, i8 -127, i8 -126, i8 -125, i8 -120, i8 -64, i8 -63, i8 -27, i8 0, i8 1, i8 2, i8 73, i8 127, i8 -128, i8 -56, i8 -55, i8 -54, i8 -49, i8 7, i8 8, i8 44, i8 71, i8 72, i8 73, i8 -112, i8 -58, i8 -57, i8 -2, i8 -1, i8 0, i8 5, i8 61, i8 62, i8 98, i8 125, i8 126, i8 127, i8 -58, i8 -4, i8 -3, i8 -1, i8 0, i8 1, i8 6, i8 62, i8 63, i8 99, i8 126, i8 127, i8 -128, i8 -57, i8 -3, i8 -2]
@add8z = private constant [169 x i32] [i32 0, i32 1, i32 2, i32 7, i32 63, i32 64, i32 100, i32 127, i32 128, i32 129, i32 200, i32 254, i32 255, i32 1, i32 2, i32 3, i32 8, i32 64, i32 65, i32 101, i32 128, i32 129, i32 130, i32 201, i32 255, i32 0, i32 2, i32 3, i32 4, i32 9, i32 65, i32 66, i32 102, i32 129, i32 130, i32 131, i32 202, i32 0, i32 1, i32 7, i32 8, i32 9, i32 14, i32 70, i32 71, i32 107, i32 134, i32 135, i32 136, i32 207, i32 5, i32 6, i32 63, i32 64, i32 65, i32 70, i32 126, i32 127, i32 163, i32 190, i32 191, i32 192, i32 7, i32 61, i32 62, i32 64, i32 65, i32 66, i32 71, i32 127, i32 128, i32 164, i32 191, i32 192, i32 193, i32 8, i32 62, i32 63, i32 100, i32 101, i32 102, i32 107, i32 163, i32 164, i32 200, i32 227, i32 228, i32 229, i32 44, i32 98, i32 99, i32 127, i32 128, i32 129, i32 134, i32 190, i32 191, i32 227, i32 254, i32 255, i32 0, i32 71, i32 125, i32 126, i32 128, i32 129, i32 130, i32 135, i32 191, i32 192, i32 228, i32 255, i32 0, i32 1, i32 72, i32 126, i32 127, i32 129, i32 130, i32 131, i32 136, i32 192, i32 193, i32 229, i32 0, i32 1, i32 2, i32 73, i32 127, i32 128, i32 200, i32 201, i32 202, i32 207, i32 7, i32 8, i32 44, i32 71, i32 72, i32 73, i32 144, i32 198, i32 199, i32 254, i32 255, i32 0, i32 5, i32 61, i32 62, i32 98, i32 125, i32 126, i32 127, i32 198, i32 252, i32 253, i32 255, i32 0, i32 1, i32 6, i32 62, i32 63, i32 99, i32 126, i32 127, i32 128, i32 199, i32 253, i32 254]
@scaled = private constant [169 x i32] [i32 249, i32 1, i32 9, i32 49, i32 241, i32 249, i32 25, i32 241, i32 249, i32 1, i32 57, i32 233, i32 241, i32 250, i32 2, i32 10, i32 50, i32 242, i32 250, i32 26, i32 242, i32 250, i32 2, i32 58, i32 234, i32 242, i32 251, i32 3, i32 11, i32 51, i32 243, i32 251, i32 27, i32 243, i32 251, i32 3, i32 59, i32 235, i32 243, i32 0, i32 8, i32 16, i32 56, i32 248, i32 0, i32 32, i32 248, i32 0, i32 8, i32 64, i32 240, i32 248, i32 56, i32 64, i32 72, i32 112, i32 48, i32 56, i32 88, i32 48, i32 56, i32 64, i32 120, i32 40, i32 48, i32 57, i32 65, i32 73, i32 113, i32 49, i32 57, i32 89, i32 49, i32 57, i32 65, i32 121, i32 41, i32 49, i32 93, i32 101, i32 109, i32 149, i32 85, i32 93, i32 125, i32 85, i32 93, i32 101, i32 157, i32 77, i32 85, i32 120, i32 128, i32 136, i32 176, i32 112, i32 120, i32 152, i32 112, i32 120, i32 128, i32 184, i32 104, i32 112, i32 121, i32 129, i32 137, i32 177, i32 113, i32 121, i32 153, i32 113, i32 121, i32 129, i32 185, i32 105, i32 113, i32 122, i32 130, i32 138, i32 178, i32 114, i32 122, i32 154, i32 114, i32 122, i32 130, i32 186, i32 106, i32 114, i32 193, i32 201, i32 209, i32 249, i32 185, i32 193, i32 225, i32 185, i32 193, i32 201, i32 1, i32 177, i32 185, i32 247, i32 255, i32 7, i32 47, i32 239, i32 247, i32 23, i32 239, i32 247, i32 255, i32 55, i32 231, i32 239, i32 248, i32 0, i32 8, i32 48, i32 240, i32 248, i32 24, i32 240, i32 248, i32 0, i32 56, i32 232, i32 240]
@va = private constant [13 x i8] [i8 0, i8 1, i8 2, i8 7, i8 63, i8 64, i8 100, i8 127, i8 -128, i8 -127, i8 -56, i8 -2, i8 -1]
@shl = private constant [13 x i32] [i32 0, i32 4, i32 8, i32 28, i32 252, i32 0, i32 144, i32 252, i32 0, i32 4, i32 32, i32 248, i32 252]
@mul = private constant [13 x i32] [i32 0, i32 5, i32 10, i32 35, i32 59, i32 64, i32 244, i32 123, i32 128, i32 133, i32 232, i32 246, i32 251]
@vh = private constant [10 x i16] [i16 0, i16 1, i16 299, i16 -301, i16 -300, i16 32767, i16 -32768, i16 -1, i16 1000, i16 -25536]
@addh = private constant [10 x i32] [i32 300, i32 301, i32 599, i32 -1, i32 0, i32 -32469, i32 -32468, i32 299, i32 1300, i32 -25236]
@name.add8 = private constant [5 x i8] c"add8\00"
@name.add8_zext = private constant [10 x i8] c"add8_zext\00"
@name.scaled_sum8_zext = private constant [17 x i8] c"scaled_sum8_zext\00"
@name.shl8_zext = private constant [10 x i8] c"shl8_zext\00"
@name.mul8_zext = private constant [10 x i8] c"mul8_zext\00"
@name.add16_imm_sext = private constant [15 x i8] c"add16_imm_sext\00"
@name.packed_pair = private constant [12 x i8] c"packed_pair\00"

declare signext i8 @add8(i8 signext, i8 signext)
declare i32 @add8_zext(i8, i8)
declare i32 @add16_imm_sext(i16)
declare i32 @shl8_zext(i8)
declare i32 @mul8_zext(i8)
declare i32 @scaled_sum8_zext(i8, i8)
declare i32 @packed_pair(i32, i32)
declare i32 @puts(ptr)

define i32 @check(i1 %ok, ptr %name) {
entry:
  br i1 %ok, label %pass, label %fail
fail:
  call i32 @puts(ptr %name)
  ret i32 1
pass:
  ret i32 0
}

define i32 @main() {
entry:
  br label %pairs

pairs:
  %i = phi i64 [ 0, %entry ], [ %inext, %pairs ]
  %f0 = phi i32 [ 0, %entry ], [ %f3, %pairs ]
  %ap = getelementptr [169 x i8], ptr @pa, i64 0, i64 %i
  %a = load i8, ptr %ap
  %bp = getelementptr [169 x i8], ptr @pb, i64 0, i64 %i
  %b = load i8, ptr %bp
  %ep = getelementptr [169 x i8], ptr @exp.add8, i64 0, i64 %i
  %e = load i8, ptr %ep
  %r = call i8 @add8(i8 %a, i8 %b)
  %ok = icmp eq i8 %r, %e
  %c1 = call i32 @check(i1 %ok, ptr @name.add8)
  %zp = getelementptr [169 x i32], ptr @add8z, i64 0, i64 %i
  %z = load i32, ptr %zp
  %rz = call i32 @add8_zext(i8 %a, i8 %b)
  %okz = icmp eq i32 %rz, %z
  %c2 = call i32 @check(i1 %okz, ptr @name.add8_zext)
  %sp = getelementptr [169 x i32], ptr @scaled, i64 0, i64 %i
  %s = load i32, ptr %sp
  %rs = call i32 @scaled_sum8_zext(i8 %a, i8 %b)
  %oks = icmp eq i32 %rs, %s
  %c3 = call i32 @check(i1 %oks, ptr @name.scaled_sum8_zext)
  %f1 = add i32 %f0, %c1
  %f2 = add i32 %f1, %c2
  %f3 = add i32 %f2, %c3
  %inext = add i64 %i, 1
  %more = icmp ult i64 %inext, 169
  br i1 %more, label %pairs, label %singles

singles:
  %j = phi i64 [ 0, %pairs ], [ %jnext, %singles ]
  %g0 = phi i32 [ %f3, %pairs ], [ %g2, %singles ]
  %vp = getelementptr [13 x i8], ptr @va, i64 0, i64 %j
  %v = load i8, ptr %vp
  %shp = getelementptr [13 x i32], ptr @shl, i64 0, i64 %j
  %she = load i32, ptr %shp
  %shr = call i32 @shl8_zext(i8 %v)
  %okh = icmp eq i32 %shr, %she
  %c4 = call i32 @check(i1 %okh, ptr @name.shl8_zext)
  %mp = getelementptr [13 x i32], ptr @mul, i64 0, i64 %j
  %me = load i32, ptr %mp
  %mr = call i32 @mul8_zext(i8 %v)
  %okm = icmp eq i32 %mr, %me
  %c5 = call i32 @check(i1 %okm, ptr @name.mul8_zext)
  %g1 = add i32 %g0, %c4
  %g2 = add i32 %g1, %c5
  %jnext = add i64 %j, 1
  %more2 = icmp ult i64 %jnext, 13
  br i1 %more2, label %singles, label %halves

halves:
  %k = phi i64 [ 0, %singles ], [ %knext, %halves ]
  %h0 = phi i32 [ %g2, %singles ], [ %h1, %halves ]
  %hp = getelementptr [10 x i16], ptr @vh, i64 0, i64 %k
  %h = load i16, ptr %hp
  %hep = getelementptr [10 x i32], ptr @addh, i64 0, i64 %k
  %he = load i32, ptr %hep
  %hr = call i32 @add16_imm_sext(i16 %h)
  %okhh = icmp eq i32 %hr, %he
  %c6 = call i32 @check(i1 %okhh, ptr @name.add16_imm_sext)
  %h1 = add i32 %h0, %c6
  %knext = add i64 %k, 1
  %more3 = icmp ult i64 %knext, 10
  br i1 %more3, label %halves, label %packed

packed:
  %p00 = call i32 @packed_pair(i32 0, i32 0)
  %p10 = call i32 @packed_pair(i32 5, i32 0)
  %p01 = call i32 @packed_pair(i32 0, i32 -1)
  %p11 = call i32 @packed_pair(i32 -3, i32 9)
  %q00 = icmp eq i32 %p00, 0
  %q10 = icmp eq i32 %p10, 1
  %q01 = icmp eq i32 %p01, 2
  %q11 = icmp eq i32 %p11, 3
  %qa = and i1 %q00, %q10
  %qb = and i1 %q01, %q11
  %q = and i1 %qa, %qb
  %c7 = call i32 @check(i1 %q, ptr @name.packed_pair)
  %total = add i32 %h1, %c7
  ret i32 %total
}
