target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"
declare i64 @compare_rhs()

define i32 @compare64(i64 %left) {
entry:
  %right64 = call i64 @compare_rhs()
  %c0 = icmp eq i64 %left, %right64
  %v0 = zext i1 %c0 to i32
  %c1 = icmp ne i64 %left, %right64
  %v1 = zext i1 %c1 to i32
  %s1 = shl i32 %v1, 1
  %c2 = icmp slt i64 %left, %right64
  %v2 = zext i1 %c2 to i32
  %s2 = shl i32 %v2, 2
  %c3 = icmp sgt i64 %left, %right64
  %v3 = zext i1 %c3 to i32
  %s3 = shl i32 %v3, 3
  %c4 = icmp ult i64 %left, %right64
  %v4 = zext i1 %c4 to i32
  %s4 = shl i32 %v4, 4
  %c5 = icmp ugt i64 %left, %right64
  %v5 = zext i1 %c5 to i32
  %s5 = shl i32 %v5, 5
  %m1 = or i32 %v0, %s1
  %m2 = or i32 %m1, %s2
  %m3 = or i32 %m2, %s3
  %m4 = or i32 %m3, %s4
  %m5 = or i32 %m4, %s5
  ret i32 %m5
}

define i32 @compare32(i32 %left) {
entry:
  %right64 = call i64 @compare_rhs()
  %right = trunc i64 %right64 to i32
  %c0 = icmp eq i32 %left, %right
  %v0 = zext i1 %c0 to i32
  %c1 = icmp ne i32 %left, %right
  %v1 = zext i1 %c1 to i32
  %s1 = shl i32 %v1, 1
  %c2 = icmp slt i32 %left, %right
  %v2 = zext i1 %c2 to i32
  %s2 = shl i32 %v2, 2
  %c3 = icmp sgt i32 %left, %right
  %v3 = zext i1 %c3 to i32
  %s3 = shl i32 %v3, 3
  %c4 = icmp ult i32 %left, %right
  %v4 = zext i1 %c4 to i32
  %s4 = shl i32 %v4, 4
  %c5 = icmp ugt i32 %left, %right
  %v5 = zext i1 %c5 to i32
  %s5 = shl i32 %v5, 5
  %m1 = or i32 %v0, %s1
  %m2 = or i32 %m1, %s2
  %m3 = or i32 %m2, %s3
  %m4 = or i32 %m3, %s4
  %m5 = or i32 %m4, %s5
  ret i32 %m5
}

define i32 @compare16(i16 %left) {
entry:
  %right64 = call i64 @compare_rhs()
  %right = trunc i64 %right64 to i16
  %c0 = icmp eq i16 %left, %right
  %v0 = zext i1 %c0 to i32
  %c1 = icmp ne i16 %left, %right
  %v1 = zext i1 %c1 to i32
  %s1 = shl i32 %v1, 1
  %c2 = icmp slt i16 %left, %right
  %v2 = zext i1 %c2 to i32
  %s2 = shl i32 %v2, 2
  %c3 = icmp sgt i16 %left, %right
  %v3 = zext i1 %c3 to i32
  %s3 = shl i32 %v3, 3
  %c4 = icmp ult i16 %left, %right
  %v4 = zext i1 %c4 to i32
  %s4 = shl i32 %v4, 4
  %c5 = icmp ugt i16 %left, %right
  %v5 = zext i1 %c5 to i32
  %s5 = shl i32 %v5, 5
  %m1 = or i32 %v0, %s1
  %m2 = or i32 %m1, %s2
  %m3 = or i32 %m2, %s3
  %m4 = or i32 %m3, %s4
  %m5 = or i32 %m4, %s5
  ret i32 %m5
}

define i32 @compare8(i8 %left) {
entry:
  %right64 = call i64 @compare_rhs()
  %right = trunc i64 %right64 to i8
  %c0 = icmp eq i8 %left, %right
  %v0 = zext i1 %c0 to i32
  %c1 = icmp ne i8 %left, %right
  %v1 = zext i1 %c1 to i32
  %s1 = shl i32 %v1, 1
  %c2 = icmp slt i8 %left, %right
  %v2 = zext i1 %c2 to i32
  %s2 = shl i32 %v2, 2
  %c3 = icmp sgt i8 %left, %right
  %v3 = zext i1 %c3 to i32
  %s3 = shl i32 %v3, 3
  %c4 = icmp ult i8 %left, %right
  %v4 = zext i1 %c4 to i32
  %s4 = shl i32 %v4, 4
  %c5 = icmp ugt i8 %left, %right
  %v5 = zext i1 %c5 to i32
  %s5 = shl i32 %v5, 5
  %m1 = or i32 %v0, %s1
  %m2 = or i32 %m1, %s2
  %m3 = or i32 %m2, %s3
  %m4 = or i32 %m3, %s4
  %m5 = or i32 %m4, %s5
  ret i32 %m5
}
