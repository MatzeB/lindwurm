; Scalar ordered oracle for grouped maximum updates, including input/output
; aliases, repeated values, signed extremes and wrapping candidate sums.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
@a = internal global [257 x i32] zeroinitializer
@b = internal global [257 x i32] zeroinitializer
@ra = internal global [257 x i32] zeroinitializer
@rb = internal global [257 x i32] zeroinitializer
@out = internal global i32 0
@rout = internal global i32 0
@history = internal global i32 0
@rhistory = internal global i32 0
@failures = internal global i32 0
@name = private constant [19 x i8] c"max join exactness\00"
declare void @max_join(ptr, ptr, i64, i32, ptr)
declare void @max_join_live(ptr, ptr, i64, i32, ptr, ptr)
declare i32 @puts(ptr)

define internal void @check(i1 %ok) {
  br i1 %ok, label %done, label %fail
fail:
  call i32 @puts(ptr @name)
  %old = load i32, ptr @failures
  %next = add i32 %old, 1
  store i32 %next, ptr @failures
  br label %done
done:
  ret void
}

define internal void @oracle(ptr %left, ptr %right, i64 %groups, i32 %initial, ptr %out, i1 %live) {
entry:
  %count = shl i64 %groups, 2
  %empty = icmp eq i64 %count, 0
  br i1 %empty, label %done, label %loop
loop:
  %index = phi i64 [0, %entry], [%next, %merge]
  %old = phi i32 [%initial, %entry], [%maximum, %merge]
  %saved = phi i32 [%initial, %entry], [%group.old, %merge]
  %lane = and i64 %index, 3
  %first = icmp eq i64 %lane, 0
  %group.old = select i1 %first, i32 %old, i32 %saved
  %lp = getelementptr i32, ptr %left, i64 %index
  %rp = getelementptr i32, ptr %right, i64 %index
  %l = load i32, ptr %lp
  %r = load i32, ptr %rp
  %candidate = add i32 %l, %r
  %greater = icmp sgt i32 %old, %candidate
  br i1 %greater, label %keep, label %update
keep:
  br label %merge
update:
  br label %merge
merge:
  %maximum = phi i32 [%old, %keep], [%candidate, %update]
  store i32 %maximum, ptr %out
  %previous = load i32, ptr @rhistory
  %last = icmp eq i64 %lane, 3
  %write = and i1 %last, %live
  %h = select i1 %write, i32 %group.old, i32 %previous
  store i32 %h, ptr @rhistory
  %next = add i64 %index, 1
  %more = icmp ult i64 %next, %count
  br i1 %more, label %loop, label %done
done:
  ret void
}

define internal void @fill(i32 %seed) {
entry:
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %j = trunc i64 %i to i32
  %random = mul i32 %j, 2147483647
  %mixed = xor i32 %random, %seed
  %positive = and i32 %j, 31
  %negative = sub i32 0, %positive
  %inverse = xor i32 %mixed, -1
  %mode = and i32 %seed, 3
  %zero.mode = icmp eq i32 %mode, 0
  %one.mode = icmp eq i32 %mode, 1
  %two.mode = icmp eq i32 %mode, 2
  %lv0 = select i1 %zero.mode, i32 0, i32 %mixed
  %lv1 = select i1 %one.mode, i32 %positive, i32 %lv0
  %lv = select i1 %two.mode, i32 %negative, i32 %lv1
  %rv = select i1 %zero.mode, i32 0, i32 %inverse
  %ap = getelementptr [257 x i32], ptr @a, i64 0, i64 %i
  %bp = getelementptr [257 x i32], ptr @b, i64 0, i64 %i
  %rap = getelementptr [257 x i32], ptr @ra, i64 0, i64 %i
  %rbp = getelementptr [257 x i32], ptr @rb, i64 0, i64 %i
  store i32 %lv, ptr %ap
  store i32 %rv, ptr %bp
  store i32 %lv, ptr %rap
  store i32 %rv, ptr %rbp
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, 257
  br i1 %more, label %loop, label %done
done:
  store i32 1729, ptr @out
  store i32 1729, ptr @rout
  store i32 5117, ptr @history
  store i32 5117, ptr @rhistory
  ret void
}

define internal i1 @equal_buffers() {
entry:
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %ok = phi i1 [true, %entry], [%both, %loop]
  %ap = getelementptr [257 x i32], ptr @a, i64 0, i64 %i
  %bp = getelementptr [257 x i32], ptr @b, i64 0, i64 %i
  %rap = getelementptr [257 x i32], ptr @ra, i64 0, i64 %i
  %rbp = getelementptr [257 x i32], ptr @rb, i64 0, i64 %i
  %av = load i32, ptr %ap
  %bv = load i32, ptr %bp
  %rav = load i32, ptr %rap
  %rbv = load i32, ptr %rbp
  %aeq = icmp eq i32 %av, %rav
  %beq = icmp eq i32 %bv, %rbv
  %ab = and i1 %aeq, %beq
  %both = and i1 %ok, %ab
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, 257
  br i1 %more, label %loop, label %done
done:
  %ov = load i32, ptr @out
  %rov = load i32, ptr @rout
  %hv = load i32, ptr @history
  %rhv = load i32, ptr @rhistory
  %oeq = icmp eq i32 %ov, %rov
  %heq = icmp eq i32 %hv, %rhv
  %oh = and i1 %oeq, %heq
  %all = and i1 %both, %oh
  ret i1 %all
}

define i32 @main() {
entry:
  br label %cases
cases:
  %case = phi i64 [0, %entry], [%next, %checked]
  %n = urem i64 %case, 65
  %q = udiv i64 %case, 65
  %mode = urem i64 %q, 5
  %q2 = udiv i64 %q, 5
  %seed64 = and i64 %q2, 7
  %seed = trunc i64 %seed64 to i32
  %variant = lshr i64 %q2, 3
  %live = icmp ne i64 %variant, 0
  call void @fill(i32 %seed)
  %even = and i32 %seed, 4
  %odd = icmp ne i32 %even, 0
  %initial = select i1 %odd, i32 2147483647, i32 -2147483648
  %alias.a = icmp eq i64 %mode, 1
  %alias.b = icmp eq i64 %mode, 2
  %alias.a2 = icmp eq i64 %mode, 3
  %overlap = icmp eq i64 %mode, 4
  %a2 = getelementptr i32, ptr @a, i64 2
  %ra2 = getelementptr i32, ptr @ra, i64 2
  %a1 = getelementptr i32, ptr @a, i64 1
  %ra1 = getelementptr i32, ptr @ra, i64 1
  %out0 = select i1 %alias.a, ptr @a, ptr @out
  %rout0 = select i1 %alias.a, ptr @ra, ptr @rout
  %out1 = select i1 %alias.b, ptr @b, ptr %out0
  %rout1 = select i1 %alias.b, ptr @rb, ptr %rout0
  %out = select i1 %alias.a2, ptr %a2, ptr %out1
  %rout = select i1 %alias.a2, ptr %ra2, ptr %rout1
  %right = select i1 %overlap, ptr %a1, ptr @b
  %rright = select i1 %overlap, ptr %ra1, ptr @rb
  call void @oracle(ptr @ra, ptr %rright, i64 %n, i32 %initial, ptr %rout, i1 %live)
  br i1 %live, label %extended, label %simple
simple:
  call void @max_join(ptr @a, ptr %right, i64 %n, i32 %initial, ptr %out)
  br label %checked
extended:
  call void @max_join_live(ptr @a, ptr %right, i64 %n, i32 %initial, ptr %out, ptr @history)
  br label %checked
checked:
  %ok = call i1 @equal_buffers()
  call void @check(i1 %ok)
  %next = add i64 %case, 1
  %more = icmp ult i64 %next, 5200
  br i1 %more, label %cases, label %done
done:
  %failures = load i32, ptr @failures
  ret i32 %failures
}
