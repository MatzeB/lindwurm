; Reduced from Polybench 2mm init_array. The DIV of the urem in %bb102 reads
; the zero for EDX from another register, which the allocator copies into
; RDX; the divisor, in memory, then has to be reloaded into another
; register than that copy, which the same operation reads. The test turns
; off carrying loop invariants, which keeps the divisor in a register.

define void @init_array(i32 %arg, i32 %arg1, i32 %arg2, i32 %arg3, ptr %arg6, ptr %arg7) {
bb:
  %i15 = zext nneg i32 %arg2 to i64
  %i18 = and i64 %i15, 2147483646
  br label %bb20

bb20:                                             ; preds = %bb53, %bb
  %i21 = phi i64 [ 0, %bb ], [ 0, %bb53 ]
  br i1 false, label %bb53, label %bb22

bb22:                                             ; preds = %bb22, %bb20
  %i23 = phi i64 [ %i40, %bb22 ], [ 0, %bb20 ]
  %i25 = mul i64 %i23, %i21
  %i26 = trunc i64 %i25 to i32
  %i27 = or disjoint i32 %i26, 1
  %i28 = urem i32 %i27, %arg
  %i39 = getelementptr [70 x double], ptr %arg6, i64 %i21, i64 0
  store double 0x7FF8000000000000, ptr %i39, align 8
  %i40 = add i64 %i23, 2
  %i42 = icmp eq i64 0, %i18
  br i1 %i42, label %bb53, label %bb22

bb53:                                             ; preds = %bb22, %bb20
  br i1 false, label %bb56, label %bb20

bb56:                                             ; preds = %bb53
  br i1 false, label %bb58, label %bb102

bb58:                                             ; preds = %bb56
  br i1 false, label %bb61, label %bb153

bb61:                                             ; preds = %bb58
  br label %bb68

bb68:                                             ; preds = %bb99, %bb61
  %i69 = phi i64 [ 0, %bb61 ], [ %i100, %bb99 ]
  br i1 false, label %bb89, label %bb70

bb70:                                             ; preds = %bb70, %bb68
  br i1 false, label %bb89, label %bb70

bb89:                                             ; preds = %bb70, %bb68
  %i90 = phi i64 [ 0, %bb68 ], [ 0, %bb70 ]
  br i1 false, label %bb99, label %bb91

bb91:                                             ; preds = %bb89
  %i95 = urem i32 0, %arg1
  %i98 = getelementptr [50 x double], ptr %arg7, i64 %i69, i64 %i90
  store double 0.000000e+00, ptr %i98, align 8
  br label %bb99

bb99:                                             ; preds = %bb91, %bb89
  %i100 = add i64 %i69, 1
  br i1 false, label %bb102, label %bb68

bb102:                                            ; preds = %bb99, %bb56
  %i119 = add i64 0, 3
  %i120 = mul i64 %i119, 0
  %i121 = trunc i64 %i120 to i32
  %i122 = add i32 %i121, 1
  %i123 = urem i32 %i122, %arg3
  ret void

bb153:                                            ; preds = %bb58
  %i177 = add i64 0, 3
  %i178 = mul i64 %i177, 0
  %i179 = trunc i64 %i178 to i32
  %i180 = srem i32 %i179, %arg2
  ret void
}

