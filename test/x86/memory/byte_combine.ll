define i32 @read_be32(ptr %p, i32 %v) "target-features"="+movbe" {
%p0 = getelementptr i8, ptr %p, i64 0
%b0 = load  i8, ptr %p0, align 1
%z0 = zext i8 %b0 to i32
%s0 = shl i32 %z0, 24
%p1 = getelementptr i8, ptr %p, i64 1
%b1 = load  i8, ptr %p1, align 1
%z1 = zext i8 %b1 to i32
%s1 = shl i32 %z1, 16
%p2 = getelementptr i8, ptr %p, i64 2
%b2 = load  i8, ptr %p2, align 1
%z2 = zext i8 %b2 to i32
%s2 = shl i32 %z2, 8
%p3 = getelementptr i8, ptr %p, i64 3
%b3 = load  i8, ptr %p3, align 1
%z3 = zext i8 %b3 to i32
%r1 = or i32 %s0, %s1
%r2 = or i32 %r1, %s2
%r3 = or i32 %r2, %z3
ret i32 %r3
}

define void @write_be32(ptr %p, i32 %v) "target-features"="+movbe" {
%p0 = getelementptr i8, ptr %p, i64 0
%s0 = lshr i32 %v, 24
%b0 = trunc i32 %s0 to i8
store  i8 %b0, ptr %p0, align 1
%p1 = getelementptr i8, ptr %p, i64 1
%s1 = lshr i32 %v, 16
%b1 = trunc i32 %s1 to i8
store  i8 %b1, ptr %p1, align 1
%p2 = getelementptr i8, ptr %p, i64 2
%s2 = lshr i32 %v, 8
%b2 = trunc i32 %s2 to i8
store  i8 %b2, ptr %p2, align 1
%p3 = getelementptr i8, ptr %p, i64 3
%b3 = trunc i32 %v to i8
store  i8 %b3, ptr %p3, align 1
ret void
}

define void @write_be16(ptr %p, i16 %v) "target-features"="+movbe" {
%p0 = getelementptr i8, ptr %p, i64 0
%s0 = lshr i16 %v, 8
%b0 = trunc i16 %s0 to i8
store  i8 %b0, ptr %p0, align 1
%p1 = getelementptr i8, ptr %p, i64 1
%b1 = trunc i16 %v to i8
store  i8 %b1, ptr %p1, align 1
ret void
}

define i32 @read_le32(ptr %p, i32 %v) "target-features"="+movbe" {
%p0 = getelementptr i8, ptr %p, i64 0
%b0 = load  i8, ptr %p0, align 1
%z0 = zext i8 %b0 to i32
%p1 = getelementptr i8, ptr %p, i64 1
%b1 = load  i8, ptr %p1, align 1
%z1 = zext i8 %b1 to i32
%s1 = shl i32 %z1, 8
%p2 = getelementptr i8, ptr %p, i64 2
%b2 = load  i8, ptr %p2, align 1
%z2 = zext i8 %b2 to i32
%s2 = shl i32 %z2, 16
%p3 = getelementptr i8, ptr %p, i64 3
%b3 = load  i8, ptr %p3, align 1
%z3 = zext i8 %b3 to i32
%s3 = shl i32 %z3, 24
%r1 = or i32 %z0, %s1
%r2 = or i32 %r1, %s2
%r3 = or i32 %r2, %s3
ret i32 %r3
}

define void @write_le32(ptr %p, i32 %v) "target-features"="+movbe" {
%p0 = getelementptr i8, ptr %p, i64 0
%b0 = trunc i32 %v to i8
store  i8 %b0, ptr %p0, align 1
%p1 = getelementptr i8, ptr %p, i64 1
%s1 = lshr i32 %v, 8
%b1 = trunc i32 %s1 to i8
store  i8 %b1, ptr %p1, align 1
%p2 = getelementptr i8, ptr %p, i64 2
%s2 = lshr i32 %v, 16
%b2 = trunc i32 %s2 to i8
store  i8 %b2, ptr %p2, align 1
%p3 = getelementptr i8, ptr %p, i64 3
%s3 = lshr i32 %v, 24
%b3 = trunc i32 %s3 to i8
store  i8 %b3, ptr %p3, align 1
ret void
}

define i64 @read_be64_fallback(ptr %p, i64 %v) "target-features"="-movbe" {
%p0 = getelementptr i8, ptr %p, i64 0
%b0 = load  i8, ptr %p0, align 1
%z0 = zext i8 %b0 to i64
%s0 = shl i64 %z0, 56
%p1 = getelementptr i8, ptr %p, i64 1
%b1 = load  i8, ptr %p1, align 1
%z1 = zext i8 %b1 to i64
%s1 = shl i64 %z1, 48
%p2 = getelementptr i8, ptr %p, i64 2
%b2 = load  i8, ptr %p2, align 1
%z2 = zext i8 %b2 to i64
%s2 = shl i64 %z2, 40
%p3 = getelementptr i8, ptr %p, i64 3
%b3 = load  i8, ptr %p3, align 1
%z3 = zext i8 %b3 to i64
%s3 = shl i64 %z3, 32
%p4 = getelementptr i8, ptr %p, i64 4
%b4 = load  i8, ptr %p4, align 1
%z4 = zext i8 %b4 to i64
%s4 = shl i64 %z4, 24
%p5 = getelementptr i8, ptr %p, i64 5
%b5 = load  i8, ptr %p5, align 1
%z5 = zext i8 %b5 to i64
%s5 = shl i64 %z5, 16
%p6 = getelementptr i8, ptr %p, i64 6
%b6 = load  i8, ptr %p6, align 1
%z6 = zext i8 %b6 to i64
%s6 = shl i64 %z6, 8
%p7 = getelementptr i8, ptr %p, i64 7
%b7 = load  i8, ptr %p7, align 1
%z7 = zext i8 %b7 to i64
%r1 = or i64 %s0, %s1
%r2 = or i64 %r1, %s2
%r3 = or i64 %r2, %s3
%r4 = or i64 %r3, %s4
%r5 = or i64 %r4, %s5
%r6 = or i64 %r5, %s6
%r7 = or i64 %r6, %z7
ret i64 %r7
}

; MD5's input words: the middle end already merged the low two bytes.
define i64 @read_le32_mixed(ptr %p) {
%w = load i16, ptr %p, align 1
%w64 = zext i16 %w to i64
%p2 = getelementptr inbounds nuw i8, ptr %p, i64 2
%b2 = load i8, ptr %p2, align 1
%z2 = zext i8 %b2 to i64
%s2 = shl nuw nsw i64 %z2, 16
%r1 = or disjoint i64 %s2, %w64
%p3 = getelementptr inbounds nuw i8, ptr %p, i64 3
%b3 = load i8, ptr %p3, align 1
%z3 = zext i8 %b3 to i64
%s3 = shl nuw nsw i64 %z3, 24
%r2 = or disjoint i64 %r1, %s3
ret i64 %r2
}
