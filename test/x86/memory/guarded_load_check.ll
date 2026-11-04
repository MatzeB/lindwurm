@pair = global [2 x i64] [i64 7, i64 8], align 16
@gate = global i64 0, align 8
@small = global i32 43, align 4
@eager = private constant [6 x i8] c"eager\00"
@phi = private constant [4 x i8] c"phi\00"
@target = private constant [13 x i8] c"target store\00"
@alias = private constant [13 x i8] c"source alias\00"
@disjoint = private constant [16 x i8] c"source disjoint\00"
@call = private constant [12 x i8] c"source call\00"
@both = private constant [11 x i8] c"both paths\00"
@ordered = private constant [14 x i8] c"ordered reads\00"
@null = private constant [13 x i8] c"guarded null\00"
@branches = private constant [9 x i8] c"branches\00"
@loop = private constant [5 x i8] c"loop\00"
@dynamic = private constant [16 x i8] c"dynamic address\00"
@word = private constant [7 x i8] c"word32\00"

declare i64 @dynamic_payload(ptr, i1)
declare i64 @indexed_payload(i64, i1)
declare i32 @puts(ptr)
declare i64 @guarded_payload(ptr, ptr, i64)
declare i64 @guarded_phi(ptr, i1)
declare i64 @target_store(ptr, i1)
declare i64 @source_alias(ptr, i1)
declare i64 @source_disjoint(ptr, i1)
declare i64 @source_call(ptr, i1)
declare i64 @both_paths(ptr, i1)
declare i64 @volatile_payload(ptr, i1)
declare i64 @atomic_payload(ptr, i1)
declare i64 @already_guarded(ptr, i1)
declare i32 @guarded32(ptr, i1, i32)
declare i64 @target_branch(ptr, i1, i1)
declare i64 @nested_loop(ptr, i1, i64)
declare i64 @multiple_entries(ptr, i1, i1)

define void @touch(ptr %p) {
  store i64 99, ptr %p, align 8
  ret void
}

define i32 @check(i1 %ok, ptr %name) {
  br i1 %ok, label %good, label %bad
bad:
  call i32 @puts(ptr %name)
  ret i32 1
good:
  ret i32 0
}

define i32 @main() {
  %next = getelementptr [2 x i64], ptr @pair, i64 0, i64 1
  %a0 = call i64 @guarded_payload(ptr @gate, ptr @pair, i64 3)
  store i64 1, ptr @gate
  %a1 = call i64 @guarded_payload(ptr @gate, ptr @pair, i64 3)
  %a2 = icmp eq i64 %a0, 0
  %a3 = icmp eq i64 %a1, 3
  %a4 = and i1 %a2, %a3
  %f0 = call i32 @check(i1 %a4, ptr @eager)

  %b0 = call i64 @guarded_phi(ptr @pair, i1 false)
  %b1 = call i64 @guarded_phi(ptr @pair, i1 true)
  %b2 = icmp eq i64 %b0, 0
  %b3 = icmp eq i64 %b1, 7
  %b4 = and i1 %b2, %b3
  %f1 = call i32 @check(i1 %b4, ptr @phi)

  %c0 = call i64 @target_store(ptr @pair, i1 false)
  %c1 = load i64, ptr @pair, align 8
  %c2 = call i64 @target_store(ptr @pair, i1 true)
  %c3 = load i64, ptr @pair, align 8
  %c4 = icmp eq i64 %c0, 0
  %c5 = icmp eq i64 %c1, 7
  %c6 = icmp eq i64 %c2, 7
  %c7 = icmp eq i64 %c3, 99
  %c8 = and i1 %c4, %c5
  %c9 = and i1 %c6, %c7
  %c10 = and i1 %c8, %c9
  %f2 = call i32 @check(i1 %c10, ptr @target)

  store i64 7, ptr @pair
  %d0 = call i64 @source_alias(ptr @pair, i1 true)
  %d1 = load i64, ptr @pair, align 8
  store i64 7, ptr @pair
  %d2 = call i64 @source_alias(ptr @pair, i1 false)
  %d3 = load i64, ptr @pair, align 8
  %d4 = icmp eq i64 %d0, 7
  %d5 = icmp eq i64 %d1, 99
  %d6 = icmp eq i64 %d2, 0
  %d7 = icmp eq i64 %d3, 99
  %d8 = and i1 %d4, %d5
  %d9 = and i1 %d6, %d7
  %d10 = and i1 %d8, %d9
  %f3 = call i32 @check(i1 %d10, ptr @alias)

  store i64 7, ptr @pair
  %e0 = call i64 @source_disjoint(ptr @pair, i1 true)
  %e1 = load i64, ptr %next, align 8
  store i64 8, ptr %next
  %e2 = call i64 @source_disjoint(ptr @pair, i1 false)
  %e3 = load i64, ptr %next, align 8
  %e4 = icmp eq i64 %e0, 7
  %e5 = icmp eq i64 %e1, 99
  %e6 = icmp eq i64 %e2, 0
  %e7 = icmp eq i64 %e3, 99
  %e8 = and i1 %e4, %e5
  %e9 = and i1 %e6, %e7
  %e10 = and i1 %e8, %e9
  %f4 = call i32 @check(i1 %e10, ptr @disjoint)

  %g0 = call i64 @source_call(ptr @pair, i1 true)
  %g1 = load i64, ptr @pair, align 8
  %g2 = icmp eq i64 %g0, 7
  %g3 = icmp eq i64 %g1, 99
  %g4 = and i1 %g2, %g3
  %f5 = call i32 @check(i1 %g4, ptr @call)
  store i64 7, ptr @pair

  %h0 = call i64 @both_paths(ptr @pair, i1 true)
  %h1 = call i64 @both_paths(ptr @pair, i1 false)
  %h2 = icmp eq i64 %h0, 9
  %h3 = icmp eq i64 %h1, 10
  %h4 = and i1 %h2, %h3
  %f6 = call i32 @check(i1 %h4, ptr @both)

  %i0 = call i64 @volatile_payload(ptr @pair, i1 true)
  %i1 = call i64 @volatile_payload(ptr @pair, i1 false)
  %i2 = call i64 @atomic_payload(ptr @pair, i1 true)
  %i3 = call i64 @atomic_payload(ptr @pair, i1 false)
  %i4 = icmp eq i64 %i0, 7
  %i5 = icmp eq i64 %i1, 0
  %i6 = icmp eq i64 %i2, 7
  %i7 = icmp eq i64 %i3, 0
  %i8 = and i1 %i4, %i5
  %i9 = and i1 %i6, %i7
  %i10 = and i1 %i8, %i9
  %f7 = call i32 @check(i1 %i10, ptr @ordered)

  %j0 = call i64 @already_guarded(ptr null, i1 false)
  %j1 = call i64 @already_guarded(ptr @pair, i1 true)
  %j2 = icmp eq i64 %j0, 0
  %j3 = icmp eq i64 %j1, 7
  %j4 = and i1 %j2, %j3
  %f8 = call i32 @check(i1 %j4, ptr @null)

  %k0 = call i32 @guarded32(ptr @small, i1 true, i32 31)
  %k1 = call i32 @guarded32(ptr @small, i1 false, i32 31)
  %k2 = icmp eq i32 %k0, 11
  %k3 = icmp eq i32 %k1, 0
  %k4 = and i1 %k2, %k3
  %f9 = call i32 @check(i1 %k4, ptr @word)

  %l0 = call i64 @target_branch(ptr @pair, i1 false, i1 true)
  %l1 = call i64 @target_branch(ptr @pair, i1 true, i1 true)
  %l2 = call i64 @target_branch(ptr @pair, i1 true, i1 false)
  %l3 = icmp eq i64 %l0, 0
  %l4 = icmp eq i64 %l1, 7
  %l5 = icmp eq i64 %l2, 8
  %l6 = and i1 %l3, %l4
  %l7 = and i1 %l6, %l5
  %f10 = call i32 @check(i1 %l7, ptr @branches)

  %m0 = call i64 @nested_loop(ptr @pair, i1 false, i64 4)
  %m1 = call i64 @nested_loop(ptr @pair, i1 true, i64 4)
  %m2 = icmp eq i64 %m0, 0
  %m3 = icmp eq i64 %m1, 28
  %m4 = and i1 %m2, %m3
  %f11 = call i32 @check(i1 %m4, ptr @loop)

  %o0 = call i64 @multiple_entries(ptr @pair, i1 true, i1 false)
  %o1 = call i64 @multiple_entries(ptr @pair, i1 false, i1 true)
  %o2 = call i64 @multiple_entries(ptr @pair, i1 false, i1 false)
  %o3 = icmp eq i64 %o0, 7
  %o4 = icmp eq i64 %o1, 7
  %o5 = icmp eq i64 %o2, 0
  %o6 = and i1 %o3, %o4
  %o7 = and i1 %o6, %o5
  %f12 = call i32 @check(i1 %o7, ptr @branches)

  %p0 = call i64 @dynamic_payload(ptr @pair, i1 true)
  %p1 = call i64 @dynamic_payload(ptr @pair, i1 false)
  %p2 = call i64 @indexed_payload(i64 0, i1 true)
  %p3 = call i64 @indexed_payload(i64 1, i1 false)
  %p4 = icmp eq i64 %p0, 7
  %p5 = icmp eq i64 %p1, 0
  %p6 = icmp eq i64 %p2, 7
  %p7 = icmp eq i64 %p3, 0
  %p8 = and i1 %p4, %p5
  %p9 = and i1 %p6, %p7
  %p10 = and i1 %p8, %p9
  %f13 = call i32 @check(i1 %p10, ptr @dynamic)

  %s0 = add i32 %f0, %f1
  %s1 = add i32 %s0, %f2
  %s2 = add i32 %s1, %f3
  %s3 = add i32 %s2, %f4
  %s4 = add i32 %s3, %f5
  %s5 = add i32 %s4, %f6
  %s6 = add i32 %s5, %f7
  %s7 = add i32 %s6, %f8
  %s8 = add i32 %s7, %f9
  %s9 = add i32 %s8, %f10
  %s10 = add i32 %s9, %f11
  %s11 = add i32 %s10, %f12
  %s12 = add i32 %s11, %f13
  ret i32 %s12
}
