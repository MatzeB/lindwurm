; Both edges of a conditional branch lead to one block (c3 to b1), and
; after simplification they pass different copies of one value: selection
; takes each edge's own values. duplicate_targets_check.ll runs @f.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

define i64 @f(i64 %a0, i64 %a1, i64 %a2, i64 %a3, i64 %a4, i64 %a5) #0 {
b0:
  %k0 = add i64 3, 0
  %k1 = add i64 -77, 0
  %k2 = add i64 3, 0
  %t1 = xor i64 %a2, 20
  %t2 = xor i64 %a1, 652
  %t3 = xor i64 %k0, 704
  %t4 = xor i64 %a2, 103
  %t5 = xor i64 %a4, 445
  %t6 = xor i64 %a1, 557
  %t7 = xor i64 %k2, 812
  %t8 = xor i64 %k0, 92
  %t9 = xor i64 %a4, 357
  %t10 = and i64 %a0, 63
  %t11 = add i64 %t10, 40
  %t12 = and i64 %t4, 31
  %t13 = shl i64 %t5, %t12
  %t14 = xor i64 %a4, %a1
  %t15 = call i64 @g(i64 %t3)
  %t16 = sub i64 %t11, 1
  %t17 = icmp slt i64 %t16, 0
  br i1 %t17, label %exit, label %c0
c0:
  %t18 = trunc i64 %t4 to i1
  br i1 %t18, label %b2, label %b1
b1:
  %p1_v0 = phi i64 [ %t14, %c0 ], [ %p3_v0, %c3 ], [ %p3_v0, %c3 ]
  %p1_v1 = phi i64 [ %t2, %c0 ], [ %p3_v1, %c3 ], [ %p3_v1, %c3 ]
  %p1_v2 = phi i64 [ %t15, %c0 ], [ %p3_v2, %c3 ], [ %p3_v2, %c3 ]
  %p1_v3 = phi i64 [ %t4, %c0 ], [ %p3_v3, %c3 ], [ %p3_v3, %c3 ]
  %p1_v4 = phi i64 [ %t5, %c0 ], [ %p3_v4, %c3 ], [ %p3_v4, %c3 ]
  %p1_v5 = phi i64 [ %t6, %c0 ], [ %t31, %c3 ], [ %t31, %c3 ]
  %p1_v6 = phi i64 [ %t7, %c0 ], [ %p3_v6, %c3 ], [ %p3_v6, %c3 ]
  %p1_v7 = phi i64 [ %t8, %c0 ], [ %t32, %c3 ], [ %t32, %c3 ]
  %p1_v8 = phi i64 [ %t9, %c0 ], [ %p3_v8, %c3 ], [ %p3_v8, %c3 ]
  %p1_fuel = phi i64 [ %t16, %c0 ], [ %t33, %c3 ], [ %t33, %c3 ]
  %t19 = add i64 %a2, %p1_v5
  %t20 = sub i64 %k1, %p1_v6
  %t21 = add i64 %p1_v7, 17
  %t22 = and i64 %t19, %a5
  %t23 = add i64 %p1_v4, %k0
  %t24 = sub i64 %p1_fuel, 1
  %t25 = icmp slt i64 %t24, 0
  br i1 %t25, label %exit, label %c1
c1:
  %t26 = trunc i64 %p1_v4 to i1
  br i1 %t26, label %b2, label %b3
b2:
  %p2_v0 = phi i64 [ %t14, %c0 ], [ %t19, %c1 ], [ %p2_v0, %c2 ]
  %p2_v1 = phi i64 [ %t2, %c0 ], [ %t21, %c1 ], [ %p2_v1, %c2 ]
  %p2_v2 = phi i64 [ %t15, %c0 ], [ %t23, %c1 ], [ %p2_v2, %c2 ]
  %p2_v3 = phi i64 [ %t4, %c0 ], [ %p1_v3, %c1 ], [ %t27, %c2 ]
  %p2_v4 = phi i64 [ %t5, %c0 ], [ %p1_v4, %c1 ], [ %p2_v4, %c2 ]
  %p2_v5 = phi i64 [ %t6, %c0 ], [ %t20, %c1 ], [ %p2_v5, %c2 ]
  %p2_v6 = phi i64 [ %t7, %c0 ], [ %p1_v6, %c1 ], [ %p2_v6, %c2 ]
  %p2_v7 = phi i64 [ %t8, %c0 ], [ %t22, %c1 ], [ %p2_v7, %c2 ]
  %p2_v8 = phi i64 [ %t9, %c0 ], [ %p1_v8, %c1 ], [ %p2_v8, %c2 ]
  %p2_fuel = phi i64 [ %t16, %c0 ], [ %t24, %c1 ], [ %t28, %c2 ]
  %t27 = add i64 %p2_v3, %p2_v6
  %t28 = sub i64 %p2_fuel, 1
  %t29 = icmp slt i64 %t28, 0
  br i1 %t29, label %exit, label %c2
c2:
  %t30 = trunc i64 %p2_v5 to i1
  br i1 %t30, label %b2, label %b3
b3:
  %p3_v0 = phi i64 [ %t19, %c1 ], [ %p2_v0, %c2 ]
  %p3_v1 = phi i64 [ %t21, %c1 ], [ %p2_v1, %c2 ]
  %p3_v2 = phi i64 [ %t23, %c1 ], [ %p2_v2, %c2 ]
  %p3_v3 = phi i64 [ %p1_v3, %c1 ], [ %t27, %c2 ]
  %p3_v4 = phi i64 [ %p1_v4, %c1 ], [ %p2_v4, %c2 ]
  %p3_v5 = phi i64 [ %t20, %c1 ], [ %p2_v5, %c2 ]
  %p3_v6 = phi i64 [ %p1_v6, %c1 ], [ %p2_v6, %c2 ]
  %p3_v7 = phi i64 [ %t22, %c1 ], [ %p2_v7, %c2 ]
  %p3_v8 = phi i64 [ %p1_v8, %c1 ], [ %p2_v8, %c2 ]
  %p3_fuel = phi i64 [ %t24, %c1 ], [ %t28, %c2 ]
  %t31 = sub i64 %k1, %k0
  %t32 = call i64 @g(i64 %p3_v7)
  %t33 = sub i64 %p3_fuel, 1
  %t34 = icmp slt i64 %t33, 0
  br i1 %t34, label %exit, label %c3
c3:
  %t35 = trunc i64 %t31 to i1
  br i1 %t35, label %b1, label %b1
exit:
  %e_v0 = phi i64 [ %t14, %b0 ], [ %t19, %b1 ], [ %p2_v0, %b2 ], [ %p3_v0, %b3 ]
  %e_v1 = phi i64 [ %t2, %b0 ], [ %t21, %b1 ], [ %p2_v1, %b2 ], [ %p3_v1, %b3 ]
  %e_v2 = phi i64 [ %t15, %b0 ], [ %t23, %b1 ], [ %p2_v2, %b2 ], [ %p3_v2, %b3 ]
  %e_v3 = phi i64 [ %t4, %b0 ], [ %p1_v3, %b1 ], [ %t27, %b2 ], [ %p3_v3, %b3 ]
  %e_v4 = phi i64 [ %t5, %b0 ], [ %p1_v4, %b1 ], [ %p2_v4, %b2 ], [ %p3_v4, %b3 ]
  %e_v5 = phi i64 [ %t6, %b0 ], [ %t20, %b1 ], [ %p2_v5, %b2 ], [ %t31, %b3 ]
  %e_v6 = phi i64 [ %t7, %b0 ], [ %p1_v6, %b1 ], [ %p2_v6, %b2 ], [ %p3_v6, %b3 ]
  %e_v7 = phi i64 [ %t8, %b0 ], [ %t22, %b1 ], [ %p2_v7, %b2 ], [ %t32, %b3 ]
  %e_v8 = phi i64 [ %t9, %b0 ], [ %p1_v8, %b1 ], [ %p2_v8, %b2 ], [ %p3_v8, %b3 ]
  %e_fuel = phi i64 [ %t16, %b0 ], [ %t24, %b1 ], [ %t28, %b2 ], [ %t33, %b3 ]
  %t36 = mul i64 %a5, 31
  %t37 = add i64 %t36, %e_v0
  %t38 = mul i64 %t37, 31
  %t39 = add i64 %t38, %e_v1
  %t40 = mul i64 %t39, 31
  %t41 = add i64 %t40, %e_v2
  %t42 = mul i64 %t41, 31
  %t43 = add i64 %t42, %e_v3
  %t44 = mul i64 %t43, 31
  %t45 = add i64 %t44, %e_v4
  %t46 = mul i64 %t45, 31
  %t47 = add i64 %t46, %e_v5
  %t48 = mul i64 %t47, 31
  %t49 = add i64 %t48, %e_v6
  %t50 = mul i64 %t49, 31
  %t51 = add i64 %t50, %e_v7
  %t52 = mul i64 %t51, 31
  %t53 = add i64 %t52, %e_v8
  %t54 = mul i64 %t53, 31
  %t55 = add i64 %t54, %e_fuel
  %t56 = xor i64 %t55, %a0
  %t57 = xor i64 %t56, %a1
  %t58 = xor i64 %t57, %a2
  %t59 = xor i64 %t58, %a3
  %t60 = xor i64 %t59, %a4
  %t61 = xor i64 %t60, %a5
  %t62 = xor i64 %t61, %k0
  %t63 = xor i64 %t62, %k1
  %t64 = xor i64 %t63, %k2
  ret i64 %t64
}
declare i64 @g(i64)
attributes #0 = { nounwind "target-cpu"="haswell" "tune-cpu"="znver4" }
