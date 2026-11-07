target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

; Runtime oracle for dispatch_out_slot.ll: a program of every opcode ends in
; the values llc's code computes, whichever values the loop keeps in memory.

%op = type { i8, i8, i32, i32 }

; code, unused, p1, p2: every opcode, the jump skipping one.
@program = private constant [20 x %op] [
  %op { i8 1, i8 0, i32 5, i32 1 },
  %op { i8 2, i8 0, i32 3, i32 0 },
  %op { i8 5, i8 0, i32 0, i32 0 },
  %op { i8 3, i8 0, i32 0, i32 2 },
  %op { i8 4, i8 0, i32 0, i32 0 },
  %op { i8 6, i8 0, i32 0, i32 3 },
  %op { i8 2, i8 0, i32 7, i32 0 },
  %op { i8 7, i8 0, i32 9, i32 0 },
  %op { i8 5, i8 0, i32 0, i32 0 },
  %op { i8 1, i8 0, i32 9, i32 0 },
  %op { i8 2, i8 0, i32 2, i32 0 },
  %op { i8 5, i8 0, i32 0, i32 0 },
  %op { i8 4, i8 0, i32 0, i32 0 },
  %op { i8 3, i8 0, i32 0, i32 1 },
  %op { i8 4, i8 0, i32 0, i32 0 },
  %op { i8 6, i8 0, i32 0, i32 2 },
  %op { i8 5, i8 0, i32 0, i32 0 },
  %op { i8 2, i8 0, i32 4, i32 0 },
  %op { i8 4, i8 0, i32 0, i32 0 },
  %op { i8 0, i8 0, i32 0, i32 0 }
]
@released = global i64 0
@result_name = private constant [7 x i8] c"result\00"
@log_name = private constant [4 x i8] c"log\00"
@mem_name = private constant [4 x i8] c"mem\00"
@released_name = private constant [9 x i8] c"released\00"

declare i32 @puts(ptr)
declare i64 @run(ptr, ptr, ptr, i32)

; Counts its calls and adds the count to the word released.
define void @release(ptr %p) {
entry:
  %n = load i64, ptr @released, align 8
  %n.next = add i64 %n, 1
  store i64 %n.next, ptr @released, align 8
  %v = load i64, ptr %p, align 8
  %w = add i64 %v, %n.next
  store i64 %w, ptr %p, align 8
  ret void
}

define i64 @mix(i64 %a, i64 %b) {
entry:
  %m = mul i64 %a, 31
  %r = add i64 %m, %b
  ret i64 %r
}

define i32 @check(i1 %ok, ptr %name) {
entry:
  br i1 %ok, label %pass, label %fail
pass:
  ret i32 0
fail:
  %0 = call i32 @puts(ptr %name)
  ret i32 1
}

define i32 @main() {
entry:
  %ops = alloca [20 x %op], align 4
  call void @llvm.memcpy.p0.p0.i64(ptr %ops, ptr @program, i64 240, i1 false)
  %mem = alloca [4 x i64], align 8
  store i64 11, ptr %mem, align 8
  %m1 = getelementptr inbounds i64, ptr %mem, i64 1
  store i64 0, ptr %m1, align 8
  %m2 = getelementptr inbounds i64, ptr %mem, i64 2
  store i64 2, ptr %m2, align 8
  %m3 = getelementptr inbounds i64, ptr %mem, i64 3
  store i64 0, ptr %m3, align 8
  %log = alloca [64 x i64], align 8
  call void @llvm.memset.p0.i64(ptr %log, i8 0, i64 512, i1 false)
  %r = call i64 @run(ptr %ops, ptr %mem, ptr %log, i32 0)
  %c1 = icmp eq i64 %r, 13709496
  %f1 = call i32 @check(i1 %c1, ptr @result_name)
  %l = getelementptr inbounds i64, ptr %log, i64 39
  %lv = load i64, ptr %l, align 8
  %c2 = icmp eq i64 %lv, 14209
  %f2 = call i32 @check(i1 %c2, ptr @log_name)
  %mv = load i64, ptr %m3, align 8
  %c3 = icmp eq i64 %mv, 18
  %f3 = call i32 @check(i1 %c3, ptr @mem_name)
  %rel = load i64, ptr @released, align 8
  %c4 = icmp eq i64 %rel, 6
  %f4 = call i32 @check(i1 %c4, ptr @released_name)
  %s1 = add i32 %f1, %f2
  %s2 = add i32 %s1, %f3
  %s3 = add i32 %s2, %f4
  ret i32 %s3
}

declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1)
declare void @llvm.memset.p0.i64(ptr, i8, i64, i1)
