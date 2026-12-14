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

; The template names the 16- and 8-bit parts without a size suffix, so the
; spelling alone says how many bytes each store writes.
define i16 @store_word(i32 %v, ptr %p) {
  %r = call i16 asm "mov $0, $1", "=r,=*m,0"(ptr elementtype(i16) %p, i32 %v)
  ret i16 %r
}

define i16 @store_word_named(i64 %v, ptr %p) {
  %r = call i16 asm "mov $2, $1", "=&{cx},=*m,0"(ptr elementtype(i16) %p, i64 %v)
  ret i16 %r
}

define i8 @store_byte(i64 %v, ptr %p) {
  %r = call i8 asm "mov $0, $1", "=r,=*m,0"(ptr elementtype(i8) %p, i64 %v)
  ret i8 %r
}

define i1 @stores_ok() {
  %p = alloca i64
  store i64 -1, ptr %p
  %a = call i16 @store_word(i32 305419896, ptr %p)
  %x = load i64, ptr %p
  %xok = icmp eq i64 %x, -43400
  store i64 -1, ptr %p
  %b = call i16 @store_word_named(i64 1311768467463790320, ptr %p)
  %y = load i64, ptr %p
  %yok = icmp eq i64 %y, -8464
  store i64 -1, ptr %p
  %c = call i8 @store_byte(i64 1311768467463790320, ptr %p)
  %z = load i64, ptr %p
  %zok = icmp eq i64 %z, -16
  %aok = icmp eq i16 %a, 22136
  %xy = and i1 %xok, %yok
  %xyz = and i1 %xy, %zok
  %ok = and i1 %xyz, %aok
  ret i1 %ok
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
  %stores = call i1 @stores_ok()
  %ties = and i1 %abc, %de
  %ok = and i1 %ties, %stores
  br i1 %ok, label %pass, label %fail
pass:
  ret i32 0
fail:
  call i32 @puts(ptr @failure)
  ret i32 1
}
