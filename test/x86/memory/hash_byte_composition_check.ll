; Exercise unaligned ordinary, overlapping-field and volatile compositions.
target triple = "x86_64-unknown-linux-gnu"
@bytes = private constant [9 x i8] c"\FF\01\02\03\04\05\06\07\08", align 1
@failure = private constant [24 x i8] c"byte composition failed\00"
declare i32 @puts(ptr)
declare i64 @read64_or(ptr)
declare i64 @read64_add(ptr)
declare i64 @read64_overlap(ptr)
declare i64 @read64_volatile(ptr)
define i32 @check(i1 %ok) {
entry:
  br i1 %ok, label %good, label %bad
bad:
  %r = call i32 @puts(ptr @failure)
  ret i32 1
good:
  ret i32 0
}
define i32 @main() {
entry:
  %p = getelementptr [9 x i8], ptr @bytes, i64 0, i64 1
  %a = call i64 @read64_or(ptr %p)
  %b = call i64 @read64_add(ptr %p)
  %c = call i64 @read64_overlap(ptr %p)
  %d = call i64 @read64_volatile(ptr %p)
  %ca = icmp eq i64 %a, 578437695752307201
  %cb = icmp eq i64 %b, 578437695752307201
  %cc = icmp eq i64 %c, 4534593461993729
  %cd = icmp eq i64 %d, 578437695752307201
  %ra = call i32 @check(i1 %ca)
  %rb = call i32 @check(i1 %cb)
  %rc = call i32 @check(i1 %cc)
  %rd = call i32 @check(i1 %cd)
  %s0 = add i32 %ra, %rb
  %s1 = add i32 %rc, %rd
  %s = add i32 %s0, %s1
  ret i32 %s
}
