target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"


@n0 = private unnamed_addr constant [11 x i8] c"permvar_qi\00"
@n1 = private unnamed_addr constant [7 x i8] c"min_ps\00"
@n2 = private unnamed_addr constant [12 x i8] c"rndscale_pd\00"
@n3 = private unnamed_addr constant [8 x i8] c"permi2d\00"
@n4 = private unnamed_addr constant [10 x i8] c"pmovus_db\00"
@n5 = private unnamed_addr constant [9 x i8] c"packsswb\00"
@n6 = private unnamed_addr constant [7 x i8] c"affine\00"
@n7 = private unnamed_addr constant [6 x i8] c"permd\00"
@n8 = private unnamed_addr constant [11 x i8] c"avx_max_ps\00"
@n9 = private unnamed_addr constant [13 x i8] c"avx_cvtps2dq\00"
@n10 = private unnamed_addr constant [10 x i8] c"avx_ptest\00"
@n11 = private unnamed_addr constant [13 x i8] c"loop_permvar\00"
@n12 = private unnamed_addr constant [13 x i8] c"loop_avx_max\00"
@t_table = private constant [13 x ptr] [ptr @t_permvar_qi, ptr @t_min_ps, ptr @t_rndscale_pd, ptr @t_permi2d, ptr @t_pmovus_db, ptr @t_packsswb, ptr @t_affine, ptr @t_permd, ptr @t_avx_max_ps, ptr @t_avx_cvtps2dq, ptr @t_avx_ptest, ptr @t_loop_permvar, ptr @t_loop_avx_max]
@o_table = private constant [13 x ptr] [ptr @o_permvar_qi, ptr @o_min_ps, ptr @o_rndscale_pd, ptr @o_permi2d, ptr @o_pmovus_db, ptr @o_packsswb, ptr @o_affine, ptr @o_permd, ptr @o_avx_max_ps, ptr @o_avx_cvtps2dq, ptr @o_avx_ptest, ptr @o_loop_permvar, ptr @o_loop_avx_max]
@names = private constant [13 x ptr] [ptr @n0, ptr @n1, ptr @n2, ptr @n3, ptr @n4, ptr @n5, ptr @n6, ptr @n7, ptr @n8, ptr @n9, ptr @n10, ptr @n11, ptr @n12]
@in = internal global [2048 x i8] zeroinitializer, align 64
@ours = internal global [2048 x i8] zeroinitializer, align 64
@oracle = internal global [2048 x i8] zeroinitializer, align 64
@floats = private constant [8 x float] [float 0.0, float -0.0, float 1.0, float -1.0, float 0x7FF0000000000000, float 0xFFF0000000000000, float 0x7FF8000000000000, float 2.0]
@doubles = private constant [8 x double] [double 0.0, double -0.0, double 1.0, double -1.0, double 0x7FF0000000000000, double 0xFFF0000000000000, double 0x7FF8000000000000, double 2.0]

declare i32 @puts(ptr)
declare i32 @memcmp(ptr, ptr, i64)
declare void @llvm.memset.p0.i64(ptr, i8, i64, i1)

declare void @t_permvar_qi(ptr, ptr)
declare void @t_min_ps(ptr, ptr)
declare void @t_rndscale_pd(ptr, ptr)
declare void @t_permi2d(ptr, ptr)
declare void @t_pmovus_db(ptr, ptr)
declare void @t_packsswb(ptr, ptr)
declare void @t_affine(ptr, ptr)
declare void @t_permd(ptr, ptr)
declare void @t_avx_max_ps(ptr, ptr)
declare void @t_avx_cvtps2dq(ptr, ptr)
declare void @t_avx_ptest(ptr, ptr)
declare void @t_loop_permvar(ptr, ptr)
declare void @t_loop_avx_max(ptr, ptr)
declare void @o_permvar_qi(ptr, ptr)
declare void @o_min_ps(ptr, ptr)
declare void @o_rndscale_pd(ptr, ptr)
declare void @o_permi2d(ptr, ptr)
declare void @o_pmovus_db(ptr, ptr)
declare void @o_packsswb(ptr, ptr)
declare void @o_affine(ptr, ptr)
declare void @o_permd(ptr, ptr)
declare void @o_avx_max_ps(ptr, ptr)
declare void @o_avx_cvtps2dq(ptr, ptr)
declare void @o_avx_ptest(ptr, ptr)
declare void @o_loop_permvar(ptr, ptr)
declare void @o_loop_avx_max(ptr, ptr)

define internal i32 @check(i1 %bad, ptr %message) {
  br i1 %bad, label %fail, label %pass
fail:
  call i32 @puts(ptr %message)
  ret i32 1
pass:
  ret i32 0
}

; Random bits, every other round small numbers of either sign, where
; saturating truncations do not all saturate. From byte 1024, eight floats or
; doubles that compare in every way.
define internal i64 @fill(i64 %seed, i64 %round) {
entry:
  %odd = trunc i64 %round to i1
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %s = phi i64 [ %seed, %entry ], [ %s.next, %loop ]
  %s.1 = mul i64 %s, 6364136223846793005
  %s.next = add i64 %s.1, 1442695040888963407
  %high = lshr i64 %s.next, 29
  %bits = xor i64 %high, %s.next
  %small = ashr i64 %s.next, 56
  %kind = and i64 %i, 3
  %wide = icmp eq i64 %kind, 0
  %dword = and i64 %small, 4294967295
  %pair = mul i64 %dword, 4294967297
  %lane = select i1 %wide, i64 %small, i64 %pair
  %word = select i1 %odd, i64 %lane, i64 %bits
  %p = getelementptr i64, ptr @in, i64 %i
  store i64 %word, ptr %p
  %i.next = add i64 %i, 1
  %more = icmp ult i64 %i.next, 256
  br i1 %more, label %loop, label %special
special:
  %j = phi i64 [ 0, %loop ], [ %j.next, %next ]
  %t = phi i64 [ %s.next, %loop ], [ %t.next, %next ]
  %t.1 = mul i64 %t, 6364136223846793005
  %t.next = add i64 %t.1, 1442695040888963407
  %pick = lshr i64 %t.next, 61
  %f.p = getelementptr float, ptr @floats, i64 %pick
  %f = load float, ptr %f.p
  %d.p = getelementptr double, ptr @doubles, i64 %pick
  %d = load double, ptr %d.p
  %to = getelementptr i8, ptr @in, i64 1024
  %to.f = getelementptr float, ptr %to, i64 %j
  %to.d = getelementptr double, ptr %to, i64 %j
  %half = icmp ult i64 %j, 16
  %doubles = and i1 %odd, %half
  br i1 %odd, label %double, label %float
double:
  br i1 %doubles, label %double.store, label %next
double.store:
  store double %d, ptr %to.d
  br label %next
float:
  store float %f, ptr %to.f
  br label %next
next:
  %j.next = add i64 %j, 1
  %again = icmp ult i64 %j.next, 32
  br i1 %again, label %special, label %done
done:
  ret i64 %t.next
}

define i32 @main() {
entry:
  br label %function
function:
  %k = phi i64 [ 0, %entry ], [ %k.next, %reported ]
  %seed = phi i64 [ 88172645463325252, %entry ], [ %seed.next, %reported ]
  %failures = phi i32 [ 0, %entry ], [ %failures.next, %reported ]
  %t.p = getelementptr ptr, ptr @t_table, i64 %k
  %t = load ptr, ptr %t.p
  %o.p = getelementptr ptr, ptr @o_table, i64 %k
  %o = load ptr, ptr %o.p
  %n.p = getelementptr ptr, ptr @names, i64 %k
  %n = load ptr, ptr %n.p
  br label %round
round:
  %r = phi i64 [ 0, %function ], [ %r.next, %round ]
  %s = phi i64 [ %seed, %function ], [ %seed.next, %round ]
  %wrong = phi i32 [ 0, %function ], [ %wrong.next, %round ]
  %seed.next = call i64 @fill(i64 %s, i64 %r)
  call void @llvm.memset.p0.i64(ptr @ours, i8 90, i64 2048, i1 false)
  call void @llvm.memset.p0.i64(ptr @oracle, i8 90, i64 2048, i1 false)
  call void %t(ptr @in, ptr @ours)
  call void %o(ptr @in, ptr @oracle)
  %differ = call i32 @memcmp(ptr @ours, ptr @oracle, i64 2048)
  %wrong.next = or i32 %wrong, %differ
  %r.next = add i64 %r, 1
  %more = icmp ult i64 %r.next, 64
  br i1 %more, label %round, label %reported
reported:
  %bad = icmp ne i32 %wrong.next, 0
  %one = call i32 @check(i1 %bad, ptr %n)
  %failures.next = add i32 %failures, %one
  %k.next = add i64 %k, 1
  %last = icmp eq i64 %k.next, 13
  br i1 %last, label %done, label %function
done:
  ret i32 %failures.next
}
