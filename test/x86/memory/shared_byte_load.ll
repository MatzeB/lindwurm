target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"
define i64 @signed_byte_hash(ptr %p) {
entry:
  %first = load volatile i8, ptr %p, align 1
  %empty = icmp eq i8 %first, 0
  br i1 %empty, label %done, label %loop
loop:
  %q = phi ptr [%p, %entry], [%nextp, %loop]
  %c = phi i8 [%first, %entry], [%next, %loop]
  %sum = phi i64 [0, %entry], [%hash, %loop]
  store volatile i8 0, ptr %q, align 1
  %signed = sext i8 %c to i64
  %times5 = mul i64 %sum, 5
  %hash = add i64 %times5, %signed
  %nextp = getelementptr i8, ptr %q, i64 1
  %next = load volatile i8, ptr %nextp, align 1
  %more = icmp ne i8 %next, 0
  br i1 %more, label %loop, label %done
done:
  %result = phi i64 [0, %entry], [%hash, %loop]
  ret i64 %result
}
; A full unsigned view must keep its zero extension.
define i64 @both_views(ptr %p) {
entry:
  %v = load volatile i8, ptr %p, align 1
  %s = sext i8 %v to i64
  %u = zext i8 %v to i64
  %r = add i64 %s, %u
  ret i64 %r
}

; A poison incoming edge cannot establish the promoted load's upper bits.
; Freeze makes that path defined, with one stable but arbitrary byte.
define {i64, i64} @frozen_views(ptr %p, i1 %choose_load) {
entry:
  %v = load volatile i8, ptr %p, align 1
  br i1 %choose_load, label %loaded, label %arbitrary
loaded:
  br label %merge
arbitrary:
  br label %merge
merge:
  %c = phi i8 [%v, %loaded], [poison, %arbitrary]
  %frozen = freeze i8 %c
  %s = sext i8 %frozen to i64
  %u = zext i8 %frozen to i64
  %a = insertvalue {i64, i64} poison, i64 %u, 0
  %b = insertvalue {i64, i64} %a, i64 %s, 1
  ret {i64, i64} %b
}
