; Frame objects that may and may not share storage, for
; test_aarch64_run.py: compiled by our backend and, renamed, by llc, and
; compared by frame_sharing_check.ll.
target triple = "aarch64-unknown-linux-gnu"

declare void @fill(ptr, i64)
declare i64 @sum(ptr)
declare void @keep(ptr)
declare i64 @read_kept()
declare i64 @opaque(i64)
declare void @die(ptr) noreturn
declare void @llvm.lifetime.start.p0(ptr)
declare void @llvm.lifetime.end.p0(ptr)

; Disjoint regions, one after the other: they share.
define i64 @sequential(i64 %x) {
  %a = alloca [8 x i64], align 16
  %b = alloca [8 x i64], align 16
  call void @llvm.lifetime.start.p0(ptr %a)
  call void @fill(ptr %a, i64 %x)
  %s = call i64 @sum(ptr %a)
  call void @llvm.lifetime.end.p0(ptr %a)
  call void @llvm.lifetime.start.p0(ptr %b)
  %y = add i64 %s, 3
  call void @fill(ptr %b, i64 %y)
  %t = call i64 @sum(ptr %b)
  call void @llvm.lifetime.end.p0(ptr %b)
  %r = xor i64 %s, %t
  ret i64 %r
}

; Overlapping regions: they must not share.
define i64 @overlapping(i64 %x) {
  %a = alloca [8 x i64], align 16
  %b = alloca [8 x i64], align 16
  call void @llvm.lifetime.start.p0(ptr %a)
  call void @fill(ptr %a, i64 %x)
  call void @llvm.lifetime.start.p0(ptr %b)
  %y = add i64 %x, 5
  call void @fill(ptr %b, i64 %y)
  call void @llvm.lifetime.end.p0(ptr %b)
  %s = call i64 @sum(ptr %a)
  call void @llvm.lifetime.end.p0(ptr %a)
  ret i64 %s
}

; The address escapes before the region starts and is read through the
; escaped pointer inside it.
define i64 @escape_before_start(i64 %x) {
  %a = alloca [8 x i64], align 16
  %b = alloca [8 x i64], align 16
  call void @keep(ptr %a)
  call void @llvm.lifetime.start.p0(ptr %a)
  call void @fill(ptr %a, i64 %x)
  call void @llvm.lifetime.start.p0(ptr %b)
  %y = add i64 %x, 7
  call void @fill(ptr %b, i64 %y)
  %t = call i64 @sum(ptr %b)
  call void @llvm.lifetime.end.p0(ptr %b)
  %k = call i64 @read_kept()
  call void @llvm.lifetime.end.p0(ptr %a)
  %r = add i64 %k, %t
  ret i64 %r
}

; The address escapes after the region ends; test_aarch64_lifetime.py
; checks that no proof is left.
define i64 @escape_after_end(i64 %x) {
  %a = alloca [8 x i64], align 16
  %b = alloca [8 x i64], align 16
  call void @llvm.lifetime.start.p0(ptr %a)
  call void @fill(ptr %a, i64 %x)
  %s = call i64 @sum(ptr %a)
  call void @llvm.lifetime.end.p0(ptr %a)
  call void @keep(ptr %a)
  call void @llvm.lifetime.start.p0(ptr %b)
  %y = add i64 %s, 1
  call void @fill(ptr %b, i64 %y)
  %t = call i64 @sum(ptr %b)
  call void @llvm.lifetime.end.p0(ptr %b)
  %r = sub i64 %t, %s
  ret i64 %r
}

; Markers in one arm only: a region in one arm, and a region that starts
; in one arm and ends in the same condition's arm after the join.
define i64 @one_arm(i64 %x) {
entry:
  %a = alloca [8 x i64], align 16
  %b = alloca [8 x i64], align 16
  %c = alloca [8 x i64], align 16
  %odd = trunc i64 %x to i1
  br i1 %odd, label %then, label %join
then:
  call void @llvm.lifetime.start.p0(ptr %a)
  call void @fill(ptr %a, i64 %x)
  %s1 = call i64 @sum(ptr %a)
  call void @llvm.lifetime.end.p0(ptr %a)
  call void @llvm.lifetime.start.p0(ptr %c)
  call void @fill(ptr %c, i64 %s1)
  br label %join
join:
  %s = phi i64 [ %s1, %then ], [ 0, %entry ]
  call void @llvm.lifetime.start.p0(ptr %b)
  %y = add i64 %x, 11
  call void @fill(ptr %b, i64 %y)
  %t = call i64 @sum(ptr %b)
  call void @llvm.lifetime.end.p0(ptr %b)
  %r1 = add i64 %s, %t
  br i1 %odd, label %again, label %done
again:
  %u = call i64 @sum(ptr %c)
  call void @llvm.lifetime.end.p0(ptr %c)
  br label %done
done:
  %w = phi i64 [ %u, %again ], [ 0, %join ]
  %r = add i64 %r1, %w
  ret i64 %r
}

; A loop restarts two disjoint regions and one that spans them.
define i64 @loop(i64 %x) {
entry:
  %a = alloca [8 x i64], align 16
  %b = alloca [8 x i64], align 16
  %c = alloca [8 x i64], align 16
  %n = and i64 %x, 7
  br label %body
body:
  %i = phi i64 [ 0, %entry ], [ %i1, %body ]
  %acc = phi i64 [ %x, %entry ], [ %acc3, %body ]
  call void @llvm.lifetime.start.p0(ptr %c)
  call void @fill(ptr %c, i64 %i)
  call void @llvm.lifetime.start.p0(ptr %a)
  call void @fill(ptr %a, i64 %acc)
  %s = call i64 @sum(ptr %a)
  call void @llvm.lifetime.end.p0(ptr %a)
  call void @llvm.lifetime.start.p0(ptr %b)
  call void @fill(ptr %b, i64 %s)
  %t = call i64 @sum(ptr %b)
  call void @llvm.lifetime.end.p0(ptr %b)
  %u = call i64 @sum(ptr %c)
  call void @llvm.lifetime.end.p0(ptr %c)
  %acc1 = add i64 %acc, %t
  %acc3 = xor i64 %acc1, %u
  %i1 = add i64 %i, 1
  %more = icmp ule i64 %i1, %n
  br i1 %more, label %body, label %exit
exit:
  ret i64 %acc3
}

; One object stays live into a path that never returns; the other's region
; is on the returning path only.
define i64 @noreturn_path(i64 %x) {
entry:
  %a = alloca [8 x i64], align 16
  %b = alloca [8 x i64], align 16
  call void @llvm.lifetime.start.p0(ptr %a)
  call void @fill(ptr %a, i64 %x)
  %bad = icmp eq i64 %x, 123456789
  br i1 %bad, label %fail, label %ok
fail:
  call void @die(ptr %a)
  unreachable
ok:
  %s = call i64 @sum(ptr %a)
  call void @llvm.lifetime.end.p0(ptr %a)
  call void @llvm.lifetime.start.p0(ptr %b)
  call void @fill(ptr %b, i64 %s)
  %t = call i64 @sum(ptr %b)
  call void @llvm.lifetime.end.p0(ptr %b)
  %r = add i64 %s, %t
  ret i64 %r
}

; Two phases of values live across calls, more than the callee-saved
; registers hold: wide ones, then narrow ones in their place, so that
; their spill slots can share.
define i64 @spills(i64 %x) {
  %v0 = call i64 @opaque(i64 %x)
  %v1 = call i64 @opaque(i64 %v0)
  %v2 = call i64 @opaque(i64 %v1)
  %v3 = call i64 @opaque(i64 %v2)
  %v4 = call i64 @opaque(i64 %v3)
  %v5 = call i64 @opaque(i64 %v4)
  %v6 = call i64 @opaque(i64 %v5)
  %v7 = call i64 @opaque(i64 %v6)
  %v8 = call i64 @opaque(i64 %v7)
  %byte = trunc i64 %v8 to i8
  %v9 = call i64 @distant(i64 %v0, i64 %v1, i64 %v2, i64 %v3,
                           i64 %v4, i64 %v5, i64 %v6, i64 %v7, i8 %byte)
  %v10 = call i64 @opaque(i64 %v9)
  %v11 = call i64 @opaque(i64 %v10)
  %v12 = call i64 @opaque(i64 %v11)
  %v13 = call i64 @opaque(i64 %v12)
  %m0 = call i64 @opaque(i64 %v0)
  %a0 = add i64 %v13, %m0
  %m1 = call i64 @opaque(i64 %v1)
  %a1 = add i64 %a0, %m1
  %m2 = call i64 @opaque(i64 %v2)
  %a2 = add i64 %a1, %m2
  %m3 = call i64 @opaque(i64 %v3)
  %a3 = add i64 %a2, %m3
  %m4 = call i64 @opaque(i64 %v4)
  %a4 = add i64 %a3, %m4
  %m5 = call i64 @opaque(i64 %v5)
  %a5 = add i64 %a4, %m5
  %m6 = call i64 @opaque(i64 %v6)
  %a6 = add i64 %a5, %m6
  %m7 = call i64 @opaque(i64 %v7)
  %a7 = add i64 %a6, %m7
  %m8 = call i64 @opaque(i64 %v8)
  %a8 = add i64 %a7, %m8
  %m9 = call i64 @opaque(i64 %v9)
  %a9 = add i64 %a8, %m9
  %m10 = call i64 @opaque(i64 %v10)
  %a10 = add i64 %a9, %m10
  %m11 = call i64 @opaque(i64 %v11)
  %a11 = add i64 %a10, %m11
  %m12 = call i64 @opaque(i64 %v12)
  %a12 = add i64 %a11, %m12
  %m13 = call i64 @opaque(i64 %v13)
  %a13 = add i64 %a12, %m13
  %c0 = call i64 @opaque(i64 %a13)
  %n0 = trunc i64 %c0 to i32
  %c1 = call i64 @opaque(i64 %c0)
  %n1 = trunc i64 %c1 to i32
  %c2 = call i64 @opaque(i64 %c1)
  %n2 = trunc i64 %c2 to i32
  %c3 = call i64 @opaque(i64 %c2)
  %n3 = trunc i64 %c3 to i32
  %c4 = call i64 @opaque(i64 %c3)
  %n4 = trunc i64 %c4 to i32
  %c5 = call i64 @opaque(i64 %c4)
  %n5 = trunc i64 %c5 to i32
  %c6 = call i64 @opaque(i64 %c5)
  %n6 = trunc i64 %c6 to i32
  %c7 = call i64 @opaque(i64 %c6)
  %n7 = trunc i64 %c7 to i32
  %c8 = call i64 @opaque(i64 %c7)
  %n8 = trunc i64 %c8 to i32
  %c9 = call i64 @opaque(i64 %c8)
  %n9 = trunc i64 %c9 to i32
  %c10 = call i64 @opaque(i64 %c9)
  %n10 = trunc i64 %c10 to i32
  %c11 = call i64 @opaque(i64 %c10)
  %n11 = trunc i64 %c11 to i32
  %c12 = call i64 @opaque(i64 %c11)
  %n12 = trunc i64 %c12 to i32
  %c13 = call i64 @opaque(i64 %c12)
  %n13 = trunc i64 %c13 to i32
  %e0 = zext i32 %n0 to i64
  %o0 = call i64 @opaque(i64 %e0)
  %t0 = trunc i64 %o0 to i32
  %k0 = xor i32 0, %t0
  %e1 = zext i32 %n1 to i64
  %o1 = call i64 @opaque(i64 %e1)
  %t1 = trunc i64 %o1 to i32
  %k1 = xor i32 %k0, %t1
  %e2 = zext i32 %n2 to i64
  %o2 = call i64 @opaque(i64 %e2)
  %t2 = trunc i64 %o2 to i32
  %k2 = xor i32 %k1, %t2
  %e3 = zext i32 %n3 to i64
  %o3 = call i64 @opaque(i64 %e3)
  %t3 = trunc i64 %o3 to i32
  %k3 = xor i32 %k2, %t3
  %e4 = zext i32 %n4 to i64
  %o4 = call i64 @opaque(i64 %e4)
  %t4 = trunc i64 %o4 to i32
  %k4 = xor i32 %k3, %t4
  %e5 = zext i32 %n5 to i64
  %o5 = call i64 @opaque(i64 %e5)
  %t5 = trunc i64 %o5 to i32
  %k5 = xor i32 %k4, %t5
  %e6 = zext i32 %n6 to i64
  %o6 = call i64 @opaque(i64 %e6)
  %t6 = trunc i64 %o6 to i32
  %k6 = xor i32 %k5, %t6
  %e7 = zext i32 %n7 to i64
  %o7 = call i64 @opaque(i64 %e7)
  %t7 = trunc i64 %o7 to i32
  %k7 = xor i32 %k6, %t7
  %e8 = zext i32 %n8 to i64
  %o8 = call i64 @opaque(i64 %e8)
  %t8 = trunc i64 %o8 to i32
  %k8 = xor i32 %k7, %t8
  %e9 = zext i32 %n9 to i64
  %o9 = call i64 @opaque(i64 %e9)
  %t9 = trunc i64 %o9 to i32
  %k9 = xor i32 %k8, %t9
  %e10 = zext i32 %n10 to i64
  %o10 = call i64 @opaque(i64 %e10)
  %t10 = trunc i64 %o10 to i32
  %k10 = xor i32 %k9, %t10
  %e11 = zext i32 %n11 to i64
  %o11 = call i64 @opaque(i64 %e11)
  %t11 = trunc i64 %o11 to i32
  %k11 = xor i32 %k10, %t11
  %e12 = zext i32 %n12 to i64
  %o12 = call i64 @opaque(i64 %e12)
  %t12 = trunc i64 %o12 to i32
  %k12 = xor i32 %k11, %t12
  %e13 = zext i32 %n13 to i64
  %o13 = call i64 @opaque(i64 %e13)
  %t13 = trunc i64 %o13 to i32
  %k13 = xor i32 %k12, %t13
  %narrow = zext i32 %k13 to i64
  %r = add i64 %narrow, %a13
  ret i64 %r
}

; The ninth argument lies above the frame, beyond LDRB's 12-bit offset.
; X16 forms the address above the local array and save area.
define i64 @distant(i64 %a, i64 %b, i64 %c, i64 %d, i64 %e, i64 %f,
                    i64 %g, i64 %h, i8 %byte) noinline {
  %buf = alloca [4096 x i8], align 16
  call void @fill(ptr %buf, i64 %a)
  %s = call i64 @sum(ptr %buf)
  %x = zext i8 %byte to i64
  %ab = add i64 %s, %b
  %cd = xor i64 %c, %d
  %ef = add i64 %e, %f
  %gh = xor i64 %g, %h
  %lo = add i64 %ab, %cd
  %hi = add i64 %ef, %gh
  %both = xor i64 %lo, %hi
  %r = add i64 %both, %x
  ret i64 %r
}
