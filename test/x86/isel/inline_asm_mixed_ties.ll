target triple = "x86_64-unknown-linux-gnu"

@failure = private constant [20 x i8] c"mixed-width asm tie\00"
declare i32 @puts(ptr)

define i32 @high_class(i64 %v) {
  %r = call i32 asm "shrq $$32, ${1:q}", "=r,0,~{flags}"(i64 %v)
  ret i32 %r
}

define i32 @high_named(i64 %v) {
  %r = call i32 asm "shrq $$32, ${1:q}", "={cx},0,~{flags}"(i64 %v)
  ret i32 %r
}

define i32 @high_early(i64 %v, i64 %other) {
  %r = call i32 asm "shrq $$32, ${1:q}; addl ${2:k}, $0", "=&{ax},0,r,~{flags}"(i64 %v, i64 %other)
  ret i32 %r
}

define i64 @widen_class(i32 %v) {
  %r = call i64 asm "incq $1", "=r,0,~{flags}"(i32 %v)
  ret i64 %r
}

define i64 @widen_named(i32 %v) {
  %r = call i64 asm "incq $1", "=&{cx},0,~{flags}"(i32 %v)
  ret i64 %r
}

define i32 @main() {
  %a = call i32 @high_class(i64 1311768467463790320)
  %b = call i32 @high_named(i64 1311768467463790320)
  %c = call i32 @high_early(i64 1311768467463790320, i64 2596069104)
  %d = call i64 @widen_class(i32 -1)
  %e = call i64 @widen_named(i32 -1)
  %aok = icmp eq i32 %a, 305419896
  %bok = icmp eq i32 %b, 305419896
  %cok = icmp eq i32 %c, -1393478296
  %dok = icmp eq i64 %d, 4294967296
  %eok = icmp eq i64 %e, 4294967296
  %ab = and i1 %aok, %bok
  %abc = and i1 %ab, %cok
  %de = and i1 %dok, %eok
  %ok = and i1 %abc, %de
  br i1 %ok, label %pass, label %fail
pass:
  ret i32 0
fail:
  call i32 @puts(ptr @failure)
  ret i32 1
}
