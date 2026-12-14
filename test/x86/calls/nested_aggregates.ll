; Structs and arrays inside of others as arguments and results: their scalars
; pass one after the other, as if there were no nesting. @large returns in
; memory. nested_aggregates_check.ll calls these.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define { i64, { i32, float }, [2 x i16] } @shuffle({ i64, { i32, float }, [2 x i16] } %a, float %f) noinline nounwind {
  %i = extractvalue { i64, { i32, float }, [2 x i16] } %a, 0
  %n = extractvalue { i64, { i32, float }, [2 x i16] } %a, 1, 0
  %h = extractvalue { i64, { i32, float }, [2 x i16] } %a, 2, 1
  %w = zext i16 %h to i64
  %s = add i64 %i, %w
  %m = add i32 %n, 1
  %r0 = insertvalue { i64, { i32, float }, [2 x i16] } %a, i64 %s, 0
  %r1 = insertvalue { i64, { i32, float }, [2 x i16] } %r0, i32 %m, 1, 0
  %r2 = insertvalue { i64, { i32, float }, [2 x i16] } %r1, float %f, 1, 1
  ret { i64, { i32, float }, [2 x i16] } %r2
}

; Members that are aggregates, taken out and put in whole, and one that
; arrives over an edge.
define { i64, { i32, float }, [2 x i16] } @whole(i1 %c, { i32, float } %p, { i64, { i32, float }, [2 x i16] } %a) noinline nounwind {
  br i1 %c, label %take, label %join
take:
  %own = extractvalue { i64, { i32, float }, [2 x i16] } %a, 1
  br label %join
join:
  %q = phi { i32, float } [ %p, %0 ], [ %own, %take ]
  %n = extractvalue { i32, float } %q, 0
  %f = extractvalue { i32, float } %q, 1
  %d = fadd float %f, %f
  %t = insertvalue { i32, float } %q, float %d, 1
  %r = insertvalue { i64, { i32, float }, [2 x i16] } { i64 7, { i32, float } { i32 1, float 2.0 }, [2 x i16] [i16 3, i16 4] }, { i32, float } %t, 1
  ret { i64, { i32, float }, [2 x i16] } %r
}

define { [3 x { i64, double }], i8 } @large(i64 %x, double %d) noinline nounwind {
  %a = insertvalue { [3 x { i64, double }], i8 } zeroinitializer, i64 %x, 0, 1, 0
  %b = insertvalue { [3 x { i64, double }], i8 } %a, double %d, 0, 2, 1
  %c = insertvalue { [3 x { i64, double }], i8 } %b, i8 9, 1
  ret { [3 x { i64, double }], i8 } %c
}
