target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; Calls each function of narrow_products.ll and its llc copy (`ref_`) on
; vectors of edge values and compares every lane that is not poison; those
; of odd lane counts read and write memory.

declare i32 @puts(ptr)
@values = private constant [8 x i64] [i64 0, i64 1, i64 -1, i64 32767, i64 -32768, i64 2147483647, i64 -2147483648, i64 4294967295]
@input = global [8 x i64] zeroinitializer, align 16
@ours = global [8 x i64] zeroinitializer, align 16
@ref = global [8 x i64] zeroinitializer, align 16

define void @compare(ptr %failures, ptr %name, i64 %ours, i64 %ref) {
  %same = icmp eq i64 %ours, %ref
  br i1 %same, label %done, label %fail
fail:
  call i32 @puts(ptr %name)
  %f = load i32, ptr %failures
  %g = add i32 %f, 1
  store i32 %g, ptr %failures
  br label %done
done:
  ret void
}

define i64 @value(i64 %i) {
  %k = urem i64 %i, 8
  %p = getelementptr [8 x i64], ptr @values, i64 0, i64 %k
  %v = load i64, ptr %p
  ret i64 %v
}
declare <8 x i64> @halfwords(<8 x i16> %a, <8 x i16> %b)
declare <8 x i64> @ref_halfwords(<8 x i16> %a, <8 x i16> %b)
@name_halfwords = private constant [10 x i8] c"halfwords\00"
declare <2 x i64> @words_unsigned(<2 x i32> %a, <2 x i32> %b)
declare <2 x i64> @ref_words_unsigned(<2 x i32> %a, <2 x i32> %b)
@name_words_unsigned = private constant [15 x i8] c"words_unsigned\00"
declare <4 x i64> @constant_factor(<4 x i16> %a)
declare <4 x i64> @ref_constant_factor(<4 x i16> %a)
@name_constant_factor = private constant [16 x i8] c"constant_factor\00"
declare <2 x i64> @known_sign_bits(<2 x i64> %a)
declare <2 x i64> @ref_known_sign_bits(<2 x i64> %a)
@name_known_sign_bits = private constant [16 x i8] c"known_sign_bits\00"
declare <2 x i64> @wide_shift(<2 x i64> %a, <2 x i32> %b)
declare <2 x i64> @ref_wide_shift(<2 x i64> %a, <2 x i32> %b)
@name_wide_shift = private constant [11 x i8] c"wide_shift\00"
declare <4 x i64> @shifted_splat(<4 x i16> %a, i16 %b)
declare <4 x i64> @ref_shifted_splat(<4 x i16> %a, i16 %b)
@name_shifted_splat = private constant [14 x i8] c"shifted_splat\00"
declare <4 x i64> @wide_constant_lane(<4 x i16> %a)
declare <4 x i64> @ref_wide_constant_lane(<4 x i16> %a)
@name_wide_constant_lane = private constant [19 x i8] c"wide_constant_lane\00"
declare <2 x i64> @wide_lane(<2 x i16> %a, <2 x i16> %b, i64 %c)
declare <2 x i64> @ref_wide_lane(<2 x i16> %a, <2 x i16> %b, i64 %c)
@name_wide_lane = private constant [10 x i8] c"wide_lane\00"
declare <2 x i64> @wide_mixed(<2 x i16> %a, <2 x i32> %b)
declare <2 x i64> @ref_wide_mixed(<2 x i16> %a, <2 x i32> %b)
@name_wide_mixed = private constant [11 x i8] c"wide_mixed\00"
declare <2 x i64> @unsigned_halfword_signed(<2 x i16> %a, <2 x i16> %b)
declare <2 x i64> @ref_unsigned_halfword_signed(<2 x i16> %a, <2 x i16> %b)
@name_unsigned_halfword_signed = private constant [25 x i8] c"unsigned_halfword_signed\00"
declare <4 x i64> @splat_times_words(<4 x i32> %a, i32 %s)
declare <4 x i64> @ref_splat_times_words(<4 x i32> %a, i32 %s)
@name_splat_times_words = private constant [18 x i8] c"splat_times_words\00"
declare <2 x i64> @poison_lane(<2 x i32> %a)
declare <2 x i64> @ref_poison_lane(<2 x i32> %a)
@name_poison_lane = private constant [12 x i8] c"poison_lane\00"
declare void @odd_halfwords(ptr %p, ptr %o)
declare void @ref_odd_halfwords(ptr %p, ptr %o)
@name_odd_halfwords = private constant [14 x i8] c"odd_halfwords\00"
declare void @odd_mask(ptr %p, ptr %o)
declare void @ref_odd_mask(ptr %p, ptr %o)
@name_odd_mask = private constant [9 x i8] c"odd_mask\00"
declare void @odd_widths(ptr %p, ptr %o)
declare void @ref_odd_widths(ptr %p, ptr %o)
@name_odd_widths = private constant [11 x i8] c"odd_widths\00"
declare void @mask_pair(ptr %p, ptr %o)
declare void @ref_mask_pair(ptr %p, ptr %o)
@name_mask_pair = private constant [10 x i8] c"mask_pair\00"
declare void @odd_constant(ptr %p, ptr %o)
declare void @ref_odd_constant(ptr %p, ptr %o)
@name_odd_constant = private constant [13 x i8] c"odd_constant\00"
declare void @wide_odd_width(ptr %p, ptr %o)
declare void @ref_wide_odd_width(ptr %p, ptr %o)
@name_wide_odd_width = private constant [15 x i8] c"wide_odd_width\00"
declare void @wide_odd_constant(ptr %p, ptr %o)
declare void @ref_wide_odd_constant(ptr %p, ptr %o)
@name_wide_odd_constant = private constant [18 x i8] c"wide_odd_constant\00"
declare void @inserted_lanes(ptr %p, ptr %o)
declare void @ref_inserted_lanes(ptr %p, ptr %o)
@name_inserted_lanes = private constant [15 x i8] c"inserted_lanes\00"

define void @round(ptr %failures, i64 %r) {
  %t1 = add i64 %r, 1
  %t2 = call i64 @value(i64 %t1)
  %t3 = trunc i64 %t2 to i16
  %t4 = insertelement <8 x i16> poison, i16 %t3, i64 0
  %t5 = add i64 %r, 4
  %t6 = call i64 @value(i64 %t5)
  %t7 = trunc i64 %t6 to i16
  %t8 = insertelement <8 x i16> %t4, i16 %t7, i64 1
  %t9 = add i64 %r, 7
  %t10 = call i64 @value(i64 %t9)
  %t11 = trunc i64 %t10 to i16
  %t12 = insertelement <8 x i16> %t8, i16 %t11, i64 2
  %t13 = add i64 %r, 10
  %t14 = call i64 @value(i64 %t13)
  %t15 = trunc i64 %t14 to i16
  %t16 = insertelement <8 x i16> %t12, i16 %t15, i64 3
  %t17 = add i64 %r, 13
  %t18 = call i64 @value(i64 %t17)
  %t19 = trunc i64 %t18 to i16
  %t20 = insertelement <8 x i16> %t16, i16 %t19, i64 4
  %t21 = add i64 %r, 16
  %t22 = call i64 @value(i64 %t21)
  %t23 = trunc i64 %t22 to i16
  %t24 = insertelement <8 x i16> %t20, i16 %t23, i64 5
  %t25 = add i64 %r, 19
  %t26 = call i64 @value(i64 %t25)
  %t27 = trunc i64 %t26 to i16
  %t28 = insertelement <8 x i16> %t24, i16 %t27, i64 6
  %t29 = add i64 %r, 22
  %t30 = call i64 @value(i64 %t29)
  %t31 = trunc i64 %t30 to i16
  %t32 = insertelement <8 x i16> %t28, i16 %t31, i64 7
  %t33 = add i64 %r, 6
  %t34 = call i64 @value(i64 %t33)
  %t35 = trunc i64 %t34 to i16
  %t36 = insertelement <8 x i16> poison, i16 %t35, i64 0
  %t37 = add i64 %r, 9
  %t38 = call i64 @value(i64 %t37)
  %t39 = trunc i64 %t38 to i16
  %t40 = insertelement <8 x i16> %t36, i16 %t39, i64 1
  %t41 = add i64 %r, 12
  %t42 = call i64 @value(i64 %t41)
  %t43 = trunc i64 %t42 to i16
  %t44 = insertelement <8 x i16> %t40, i16 %t43, i64 2
  %t45 = add i64 %r, 15
  %t46 = call i64 @value(i64 %t45)
  %t47 = trunc i64 %t46 to i16
  %t48 = insertelement <8 x i16> %t44, i16 %t47, i64 3
  %t49 = add i64 %r, 18
  %t50 = call i64 @value(i64 %t49)
  %t51 = trunc i64 %t50 to i16
  %t52 = insertelement <8 x i16> %t48, i16 %t51, i64 4
  %t53 = add i64 %r, 21
  %t54 = call i64 @value(i64 %t53)
  %t55 = trunc i64 %t54 to i16
  %t56 = insertelement <8 x i16> %t52, i16 %t55, i64 5
  %t57 = add i64 %r, 24
  %t58 = call i64 @value(i64 %t57)
  %t59 = trunc i64 %t58 to i16
  %t60 = insertelement <8 x i16> %t56, i16 %t59, i64 6
  %t61 = add i64 %r, 27
  %t62 = call i64 @value(i64 %t61)
  %t63 = trunc i64 %t62 to i16
  %t64 = insertelement <8 x i16> %t60, i16 %t63, i64 7
  %t65 = call <8 x i64> @halfwords(<8 x i16> %t32, <8 x i16> %t64)
  %t66 = call <8 x i64> @ref_halfwords(<8 x i16> %t32, <8 x i16> %t64)
  %t67 = extractelement <8 x i64> %t65, i64 0
  %t68 = extractelement <8 x i64> %t66, i64 0
  call void @compare(ptr %failures, ptr @name_halfwords, i64 %t67, i64 %t68)
  %t69 = extractelement <8 x i64> %t65, i64 1
  %t70 = extractelement <8 x i64> %t66, i64 1
  call void @compare(ptr %failures, ptr @name_halfwords, i64 %t69, i64 %t70)
  %t71 = extractelement <8 x i64> %t65, i64 2
  %t72 = extractelement <8 x i64> %t66, i64 2
  call void @compare(ptr %failures, ptr @name_halfwords, i64 %t71, i64 %t72)
  %t73 = extractelement <8 x i64> %t65, i64 3
  %t74 = extractelement <8 x i64> %t66, i64 3
  call void @compare(ptr %failures, ptr @name_halfwords, i64 %t73, i64 %t74)
  %t75 = extractelement <8 x i64> %t65, i64 4
  %t76 = extractelement <8 x i64> %t66, i64 4
  call void @compare(ptr %failures, ptr @name_halfwords, i64 %t75, i64 %t76)
  %t77 = extractelement <8 x i64> %t65, i64 5
  %t78 = extractelement <8 x i64> %t66, i64 5
  call void @compare(ptr %failures, ptr @name_halfwords, i64 %t77, i64 %t78)
  %t79 = extractelement <8 x i64> %t65, i64 6
  %t80 = extractelement <8 x i64> %t66, i64 6
  call void @compare(ptr %failures, ptr @name_halfwords, i64 %t79, i64 %t80)
  %t81 = extractelement <8 x i64> %t65, i64 7
  %t82 = extractelement <8 x i64> %t66, i64 7
  call void @compare(ptr %failures, ptr @name_halfwords, i64 %t81, i64 %t82)
  %t83 = add i64 %r, 1
  %t84 = call i64 @value(i64 %t83)
  %t85 = trunc i64 %t84 to i32
  %t86 = insertelement <2 x i32> poison, i32 %t85, i64 0
  %t87 = add i64 %r, 4
  %t88 = call i64 @value(i64 %t87)
  %t89 = trunc i64 %t88 to i32
  %t90 = insertelement <2 x i32> %t86, i32 %t89, i64 1
  %t91 = add i64 %r, 6
  %t92 = call i64 @value(i64 %t91)
  %t93 = trunc i64 %t92 to i32
  %t94 = insertelement <2 x i32> poison, i32 %t93, i64 0
  %t95 = add i64 %r, 9
  %t96 = call i64 @value(i64 %t95)
  %t97 = trunc i64 %t96 to i32
  %t98 = insertelement <2 x i32> %t94, i32 %t97, i64 1
  %t99 = call <2 x i64> @words_unsigned(<2 x i32> %t90, <2 x i32> %t98)
  %t100 = call <2 x i64> @ref_words_unsigned(<2 x i32> %t90, <2 x i32> %t98)
  %t101 = extractelement <2 x i64> %t99, i64 0
  %t102 = extractelement <2 x i64> %t100, i64 0
  call void @compare(ptr %failures, ptr @name_words_unsigned, i64 %t101, i64 %t102)
  %t103 = extractelement <2 x i64> %t99, i64 1
  %t104 = extractelement <2 x i64> %t100, i64 1
  call void @compare(ptr %failures, ptr @name_words_unsigned, i64 %t103, i64 %t104)
  %t105 = add i64 %r, 1
  %t106 = call i64 @value(i64 %t105)
  %t107 = trunc i64 %t106 to i16
  %t108 = insertelement <4 x i16> poison, i16 %t107, i64 0
  %t109 = add i64 %r, 4
  %t110 = call i64 @value(i64 %t109)
  %t111 = trunc i64 %t110 to i16
  %t112 = insertelement <4 x i16> %t108, i16 %t111, i64 1
  %t113 = add i64 %r, 7
  %t114 = call i64 @value(i64 %t113)
  %t115 = trunc i64 %t114 to i16
  %t116 = insertelement <4 x i16> %t112, i16 %t115, i64 2
  %t117 = add i64 %r, 10
  %t118 = call i64 @value(i64 %t117)
  %t119 = trunc i64 %t118 to i16
  %t120 = insertelement <4 x i16> %t116, i16 %t119, i64 3
  %t121 = call <4 x i64> @constant_factor(<4 x i16> %t120)
  %t122 = call <4 x i64> @ref_constant_factor(<4 x i16> %t120)
  %t123 = extractelement <4 x i64> %t121, i64 0
  %t124 = extractelement <4 x i64> %t122, i64 0
  call void @compare(ptr %failures, ptr @name_constant_factor, i64 %t123, i64 %t124)
  %t125 = extractelement <4 x i64> %t121, i64 1
  %t126 = extractelement <4 x i64> %t122, i64 1
  call void @compare(ptr %failures, ptr @name_constant_factor, i64 %t125, i64 %t126)
  %t127 = extractelement <4 x i64> %t121, i64 2
  %t128 = extractelement <4 x i64> %t122, i64 2
  call void @compare(ptr %failures, ptr @name_constant_factor, i64 %t127, i64 %t128)
  %t129 = extractelement <4 x i64> %t121, i64 3
  %t130 = extractelement <4 x i64> %t122, i64 3
  call void @compare(ptr %failures, ptr @name_constant_factor, i64 %t129, i64 %t130)
  %t131 = add i64 %r, 1
  %t132 = call i64 @value(i64 %t131)
  %t133 = insertelement <2 x i64> poison, i64 %t132, i64 0
  %t134 = add i64 %r, 4
  %t135 = call i64 @value(i64 %t134)
  %t136 = insertelement <2 x i64> %t133, i64 %t135, i64 1
  %t137 = call <2 x i64> @known_sign_bits(<2 x i64> %t136)
  %t138 = call <2 x i64> @ref_known_sign_bits(<2 x i64> %t136)
  %t139 = extractelement <2 x i64> %t137, i64 0
  %t140 = extractelement <2 x i64> %t138, i64 0
  call void @compare(ptr %failures, ptr @name_known_sign_bits, i64 %t139, i64 %t140)
  %t141 = extractelement <2 x i64> %t137, i64 1
  %t142 = extractelement <2 x i64> %t138, i64 1
  call void @compare(ptr %failures, ptr @name_known_sign_bits, i64 %t141, i64 %t142)
  %t143 = add i64 %r, 1
  %t144 = call i64 @value(i64 %t143)
  %t145 = insertelement <2 x i64> poison, i64 %t144, i64 0
  %t146 = add i64 %r, 4
  %t147 = call i64 @value(i64 %t146)
  %t148 = insertelement <2 x i64> %t145, i64 %t147, i64 1
  %t149 = add i64 %r, 6
  %t150 = call i64 @value(i64 %t149)
  %t151 = trunc i64 %t150 to i32
  %t152 = insertelement <2 x i32> poison, i32 %t151, i64 0
  %t153 = add i64 %r, 9
  %t154 = call i64 @value(i64 %t153)
  %t155 = trunc i64 %t154 to i32
  %t156 = insertelement <2 x i32> %t152, i32 %t155, i64 1
  %t157 = call <2 x i64> @wide_shift(<2 x i64> %t148, <2 x i32> %t156)
  %t158 = call <2 x i64> @ref_wide_shift(<2 x i64> %t148, <2 x i32> %t156)
  %t159 = extractelement <2 x i64> %t157, i64 0
  %t160 = extractelement <2 x i64> %t158, i64 0
  call void @compare(ptr %failures, ptr @name_wide_shift, i64 %t159, i64 %t160)
  %t161 = extractelement <2 x i64> %t157, i64 1
  %t162 = extractelement <2 x i64> %t158, i64 1
  call void @compare(ptr %failures, ptr @name_wide_shift, i64 %t161, i64 %t162)
  %t163 = add i64 %r, 1
  %t164 = call i64 @value(i64 %t163)
  %t165 = trunc i64 %t164 to i16
  %t166 = insertelement <4 x i16> poison, i16 %t165, i64 0
  %t167 = add i64 %r, 4
  %t168 = call i64 @value(i64 %t167)
  %t169 = trunc i64 %t168 to i16
  %t170 = insertelement <4 x i16> %t166, i16 %t169, i64 1
  %t171 = add i64 %r, 7
  %t172 = call i64 @value(i64 %t171)
  %t173 = trunc i64 %t172 to i16
  %t174 = insertelement <4 x i16> %t170, i16 %t173, i64 2
  %t175 = add i64 %r, 10
  %t176 = call i64 @value(i64 %t175)
  %t177 = trunc i64 %t176 to i16
  %t178 = insertelement <4 x i16> %t174, i16 %t177, i64 3
  %t179 = add i64 %r, 9
  %t180 = call i64 @value(i64 %t179)
  %t181 = trunc i64 %t180 to i16
  %t182 = call <4 x i64> @shifted_splat(<4 x i16> %t178, i16 %t181)
  %t183 = call <4 x i64> @ref_shifted_splat(<4 x i16> %t178, i16 %t181)
  %t184 = extractelement <4 x i64> %t182, i64 0
  %t185 = extractelement <4 x i64> %t183, i64 0
  call void @compare(ptr %failures, ptr @name_shifted_splat, i64 %t184, i64 %t185)
  %t186 = extractelement <4 x i64> %t182, i64 1
  %t187 = extractelement <4 x i64> %t183, i64 1
  call void @compare(ptr %failures, ptr @name_shifted_splat, i64 %t186, i64 %t187)
  %t188 = extractelement <4 x i64> %t182, i64 2
  %t189 = extractelement <4 x i64> %t183, i64 2
  call void @compare(ptr %failures, ptr @name_shifted_splat, i64 %t188, i64 %t189)
  %t190 = extractelement <4 x i64> %t182, i64 3
  %t191 = extractelement <4 x i64> %t183, i64 3
  call void @compare(ptr %failures, ptr @name_shifted_splat, i64 %t190, i64 %t191)
  %t192 = add i64 %r, 1
  %t193 = call i64 @value(i64 %t192)
  %t194 = trunc i64 %t193 to i16
  %t195 = insertelement <4 x i16> poison, i16 %t194, i64 0
  %t196 = add i64 %r, 4
  %t197 = call i64 @value(i64 %t196)
  %t198 = trunc i64 %t197 to i16
  %t199 = insertelement <4 x i16> %t195, i16 %t198, i64 1
  %t200 = add i64 %r, 7
  %t201 = call i64 @value(i64 %t200)
  %t202 = trunc i64 %t201 to i16
  %t203 = insertelement <4 x i16> %t199, i16 %t202, i64 2
  %t204 = add i64 %r, 10
  %t205 = call i64 @value(i64 %t204)
  %t206 = trunc i64 %t205 to i16
  %t207 = insertelement <4 x i16> %t203, i16 %t206, i64 3
  %t208 = call <4 x i64> @wide_constant_lane(<4 x i16> %t207)
  %t209 = call <4 x i64> @ref_wide_constant_lane(<4 x i16> %t207)
  %t210 = extractelement <4 x i64> %t208, i64 0
  %t211 = extractelement <4 x i64> %t209, i64 0
  call void @compare(ptr %failures, ptr @name_wide_constant_lane, i64 %t210, i64 %t211)
  %t212 = extractelement <4 x i64> %t208, i64 1
  %t213 = extractelement <4 x i64> %t209, i64 1
  call void @compare(ptr %failures, ptr @name_wide_constant_lane, i64 %t212, i64 %t213)
  %t214 = extractelement <4 x i64> %t208, i64 2
  %t215 = extractelement <4 x i64> %t209, i64 2
  call void @compare(ptr %failures, ptr @name_wide_constant_lane, i64 %t214, i64 %t215)
  %t216 = extractelement <4 x i64> %t208, i64 3
  %t217 = extractelement <4 x i64> %t209, i64 3
  call void @compare(ptr %failures, ptr @name_wide_constant_lane, i64 %t216, i64 %t217)
  %t218 = add i64 %r, 1
  %t219 = call i64 @value(i64 %t218)
  %t220 = trunc i64 %t219 to i16
  %t221 = insertelement <2 x i16> poison, i16 %t220, i64 0
  %t222 = add i64 %r, 4
  %t223 = call i64 @value(i64 %t222)
  %t224 = trunc i64 %t223 to i16
  %t225 = insertelement <2 x i16> %t221, i16 %t224, i64 1
  %t226 = add i64 %r, 6
  %t227 = call i64 @value(i64 %t226)
  %t228 = trunc i64 %t227 to i16
  %t229 = insertelement <2 x i16> poison, i16 %t228, i64 0
  %t230 = add i64 %r, 9
  %t231 = call i64 @value(i64 %t230)
  %t232 = trunc i64 %t231 to i16
  %t233 = insertelement <2 x i16> %t229, i16 %t232, i64 1
  %t234 = add i64 %r, 16
  %t235 = call i64 @value(i64 %t234)
  %t236 = call <2 x i64> @wide_lane(<2 x i16> %t225, <2 x i16> %t233, i64 %t235)
  %t237 = call <2 x i64> @ref_wide_lane(<2 x i16> %t225, <2 x i16> %t233, i64 %t235)
  %t238 = extractelement <2 x i64> %t236, i64 0
  %t239 = extractelement <2 x i64> %t237, i64 0
  call void @compare(ptr %failures, ptr @name_wide_lane, i64 %t238, i64 %t239)
  %t240 = extractelement <2 x i64> %t236, i64 1
  %t241 = extractelement <2 x i64> %t237, i64 1
  call void @compare(ptr %failures, ptr @name_wide_lane, i64 %t240, i64 %t241)
  %t242 = add i64 %r, 1
  %t243 = call i64 @value(i64 %t242)
  %t244 = trunc i64 %t243 to i16
  %t245 = insertelement <2 x i16> poison, i16 %t244, i64 0
  %t246 = add i64 %r, 4
  %t247 = call i64 @value(i64 %t246)
  %t248 = trunc i64 %t247 to i16
  %t249 = insertelement <2 x i16> %t245, i16 %t248, i64 1
  %t250 = add i64 %r, 6
  %t251 = call i64 @value(i64 %t250)
  %t252 = trunc i64 %t251 to i32
  %t253 = insertelement <2 x i32> poison, i32 %t252, i64 0
  %t254 = add i64 %r, 9
  %t255 = call i64 @value(i64 %t254)
  %t256 = trunc i64 %t255 to i32
  %t257 = insertelement <2 x i32> %t253, i32 %t256, i64 1
  %t258 = call <2 x i64> @wide_mixed(<2 x i16> %t249, <2 x i32> %t257)
  %t259 = call <2 x i64> @ref_wide_mixed(<2 x i16> %t249, <2 x i32> %t257)
  %t260 = extractelement <2 x i64> %t258, i64 0
  %t261 = extractelement <2 x i64> %t259, i64 0
  call void @compare(ptr %failures, ptr @name_wide_mixed, i64 %t260, i64 %t261)
  %t262 = extractelement <2 x i64> %t258, i64 1
  %t263 = extractelement <2 x i64> %t259, i64 1
  call void @compare(ptr %failures, ptr @name_wide_mixed, i64 %t262, i64 %t263)
  %t264 = add i64 %r, 1
  %t265 = call i64 @value(i64 %t264)
  %t266 = trunc i64 %t265 to i16
  %t267 = insertelement <2 x i16> poison, i16 %t266, i64 0
  %t268 = add i64 %r, 4
  %t269 = call i64 @value(i64 %t268)
  %t270 = trunc i64 %t269 to i16
  %t271 = insertelement <2 x i16> %t267, i16 %t270, i64 1
  %t272 = add i64 %r, 6
  %t273 = call i64 @value(i64 %t272)
  %t274 = trunc i64 %t273 to i16
  %t275 = insertelement <2 x i16> poison, i16 %t274, i64 0
  %t276 = add i64 %r, 9
  %t277 = call i64 @value(i64 %t276)
  %t278 = trunc i64 %t277 to i16
  %t279 = insertelement <2 x i16> %t275, i16 %t278, i64 1
  %t280 = call <2 x i64> @unsigned_halfword_signed(<2 x i16> %t271, <2 x i16> %t279)
  %t281 = call <2 x i64> @ref_unsigned_halfword_signed(<2 x i16> %t271, <2 x i16> %t279)
  %t282 = extractelement <2 x i64> %t280, i64 0
  %t283 = extractelement <2 x i64> %t281, i64 0
  call void @compare(ptr %failures, ptr @name_unsigned_halfword_signed, i64 %t282, i64 %t283)
  %t284 = extractelement <2 x i64> %t280, i64 1
  %t285 = extractelement <2 x i64> %t281, i64 1
  call void @compare(ptr %failures, ptr @name_unsigned_halfword_signed, i64 %t284, i64 %t285)
  %t286 = add i64 %r, 1
  %t287 = call i64 @value(i64 %t286)
  %t288 = trunc i64 %t287 to i32
  %t289 = insertelement <4 x i32> poison, i32 %t288, i64 0
  %t290 = add i64 %r, 4
  %t291 = call i64 @value(i64 %t290)
  %t292 = trunc i64 %t291 to i32
  %t293 = insertelement <4 x i32> %t289, i32 %t292, i64 1
  %t294 = add i64 %r, 7
  %t295 = call i64 @value(i64 %t294)
  %t296 = trunc i64 %t295 to i32
  %t297 = insertelement <4 x i32> %t293, i32 %t296, i64 2
  %t298 = add i64 %r, 10
  %t299 = call i64 @value(i64 %t298)
  %t300 = trunc i64 %t299 to i32
  %t301 = insertelement <4 x i32> %t297, i32 %t300, i64 3
  %t302 = add i64 %r, 9
  %t303 = call i64 @value(i64 %t302)
  %t304 = trunc i64 %t303 to i32
  %t305 = call <4 x i64> @splat_times_words(<4 x i32> %t301, i32 %t304)
  %t306 = call <4 x i64> @ref_splat_times_words(<4 x i32> %t301, i32 %t304)
  %t307 = extractelement <4 x i64> %t305, i64 0
  %t308 = extractelement <4 x i64> %t306, i64 0
  call void @compare(ptr %failures, ptr @name_splat_times_words, i64 %t307, i64 %t308)
  %t309 = extractelement <4 x i64> %t305, i64 1
  %t310 = extractelement <4 x i64> %t306, i64 1
  call void @compare(ptr %failures, ptr @name_splat_times_words, i64 %t309, i64 %t310)
  %t311 = extractelement <4 x i64> %t305, i64 2
  %t312 = extractelement <4 x i64> %t306, i64 2
  call void @compare(ptr %failures, ptr @name_splat_times_words, i64 %t311, i64 %t312)
  %t313 = extractelement <4 x i64> %t305, i64 3
  %t314 = extractelement <4 x i64> %t306, i64 3
  call void @compare(ptr %failures, ptr @name_splat_times_words, i64 %t313, i64 %t314)
  %t315 = add i64 %r, 1
  %t316 = call i64 @value(i64 %t315)
  %t317 = trunc i64 %t316 to i32
  %t318 = insertelement <2 x i32> poison, i32 %t317, i64 0
  %t319 = add i64 %r, 4
  %t320 = call i64 @value(i64 %t319)
  %t321 = trunc i64 %t320 to i32
  %t322 = insertelement <2 x i32> %t318, i32 %t321, i64 1
  %t323 = call <2 x i64> @poison_lane(<2 x i32> %t322)
  %t324 = call <2 x i64> @ref_poison_lane(<2 x i32> %t322)
  %t325 = extractelement <2 x i64> %t323, i64 1
  %t326 = extractelement <2 x i64> %t324, i64 1
  call void @compare(ptr %failures, ptr @name_poison_lane, i64 %t325, i64 %t326)
  %t327 = add i64 %r, 1
  %t328 = call i64 @value(i64 %t327)
  %t329 = getelementptr [8 x i64], ptr @input, i64 0, i64 0
  store i64 %t328, ptr %t329
  %t330 = add i64 %r, 4
  %t331 = call i64 @value(i64 %t330)
  %t332 = getelementptr [8 x i64], ptr @input, i64 0, i64 1
  store i64 %t331, ptr %t332
  %t333 = add i64 %r, 7
  %t334 = call i64 @value(i64 %t333)
  %t335 = getelementptr [8 x i64], ptr @input, i64 0, i64 2
  store i64 %t334, ptr %t335
  %t336 = add i64 %r, 10
  %t337 = call i64 @value(i64 %t336)
  %t338 = getelementptr [8 x i64], ptr @input, i64 0, i64 3
  store i64 %t337, ptr %t338
  %t339 = add i64 %r, 13
  %t340 = call i64 @value(i64 %t339)
  %t341 = getelementptr [8 x i64], ptr @input, i64 0, i64 4
  store i64 %t340, ptr %t341
  %t342 = add i64 %r, 16
  %t343 = call i64 @value(i64 %t342)
  %t344 = getelementptr [8 x i64], ptr @input, i64 0, i64 5
  store i64 %t343, ptr %t344
  %t345 = add i64 %r, 19
  %t346 = call i64 @value(i64 %t345)
  %t347 = getelementptr [8 x i64], ptr @input, i64 0, i64 6
  store i64 %t346, ptr %t347
  %t348 = add i64 %r, 22
  %t349 = call i64 @value(i64 %t348)
  %t350 = getelementptr [8 x i64], ptr @input, i64 0, i64 7
  store i64 %t349, ptr %t350
  call void @odd_halfwords(ptr @input, ptr @ours)
  call void @ref_odd_halfwords(ptr @input, ptr @ref)
  %t351 = getelementptr [8 x i64], ptr @ours, i64 0, i64 0
  %t352 = getelementptr [8 x i64], ptr @ref, i64 0, i64 0
  %t353 = load i64, ptr %t351
  %t354 = load i64, ptr %t352
  call void @compare(ptr %failures, ptr @name_odd_halfwords, i64 %t353, i64 %t354)
  %t355 = getelementptr [8 x i64], ptr @ours, i64 0, i64 1
  %t356 = getelementptr [8 x i64], ptr @ref, i64 0, i64 1
  %t357 = load i64, ptr %t355
  %t358 = load i64, ptr %t356
  call void @compare(ptr %failures, ptr @name_odd_halfwords, i64 %t357, i64 %t358)
  %t359 = getelementptr [8 x i64], ptr @ours, i64 0, i64 2
  %t360 = getelementptr [8 x i64], ptr @ref, i64 0, i64 2
  %t361 = load i64, ptr %t359
  %t362 = load i64, ptr %t360
  call void @compare(ptr %failures, ptr @name_odd_halfwords, i64 %t361, i64 %t362)
  %t363 = add i64 %r, 1
  %t364 = call i64 @value(i64 %t363)
  %t365 = getelementptr [8 x i64], ptr @input, i64 0, i64 0
  store i64 %t364, ptr %t365
  %t366 = add i64 %r, 4
  %t367 = call i64 @value(i64 %t366)
  %t368 = getelementptr [8 x i64], ptr @input, i64 0, i64 1
  store i64 %t367, ptr %t368
  %t369 = add i64 %r, 7
  %t370 = call i64 @value(i64 %t369)
  %t371 = getelementptr [8 x i64], ptr @input, i64 0, i64 2
  store i64 %t370, ptr %t371
  %t372 = add i64 %r, 10
  %t373 = call i64 @value(i64 %t372)
  %t374 = getelementptr [8 x i64], ptr @input, i64 0, i64 3
  store i64 %t373, ptr %t374
  %t375 = add i64 %r, 13
  %t376 = call i64 @value(i64 %t375)
  %t377 = getelementptr [8 x i64], ptr @input, i64 0, i64 4
  store i64 %t376, ptr %t377
  %t378 = add i64 %r, 16
  %t379 = call i64 @value(i64 %t378)
  %t380 = getelementptr [8 x i64], ptr @input, i64 0, i64 5
  store i64 %t379, ptr %t380
  %t381 = add i64 %r, 19
  %t382 = call i64 @value(i64 %t381)
  %t383 = getelementptr [8 x i64], ptr @input, i64 0, i64 6
  store i64 %t382, ptr %t383
  %t384 = add i64 %r, 22
  %t385 = call i64 @value(i64 %t384)
  %t386 = getelementptr [8 x i64], ptr @input, i64 0, i64 7
  store i64 %t385, ptr %t386
  call void @odd_mask(ptr @input, ptr @ours)
  call void @ref_odd_mask(ptr @input, ptr @ref)
  %t387 = getelementptr [8 x i64], ptr @ours, i64 0, i64 0
  %t388 = getelementptr [8 x i64], ptr @ref, i64 0, i64 0
  %t389 = load i64, ptr %t387
  %t390 = load i64, ptr %t388
  call void @compare(ptr %failures, ptr @name_odd_mask, i64 %t389, i64 %t390)
  %t391 = getelementptr [8 x i64], ptr @ours, i64 0, i64 1
  %t392 = getelementptr [8 x i64], ptr @ref, i64 0, i64 1
  %t393 = load i64, ptr %t391
  %t394 = load i64, ptr %t392
  call void @compare(ptr %failures, ptr @name_odd_mask, i64 %t393, i64 %t394)
  %t395 = getelementptr [8 x i64], ptr @ours, i64 0, i64 2
  %t396 = getelementptr [8 x i64], ptr @ref, i64 0, i64 2
  %t397 = load i64, ptr %t395
  %t398 = load i64, ptr %t396
  call void @compare(ptr %failures, ptr @name_odd_mask, i64 %t397, i64 %t398)
  %t399 = getelementptr [8 x i64], ptr @ours, i64 0, i64 3
  %t400 = getelementptr [8 x i64], ptr @ref, i64 0, i64 3
  %t401 = load i64, ptr %t399
  %t402 = load i64, ptr %t400
  call void @compare(ptr %failures, ptr @name_odd_mask, i64 %t401, i64 %t402)
  %t403 = getelementptr [8 x i64], ptr @ours, i64 0, i64 4
  %t404 = getelementptr [8 x i64], ptr @ref, i64 0, i64 4
  %t405 = load i64, ptr %t403
  %t406 = load i64, ptr %t404
  call void @compare(ptr %failures, ptr @name_odd_mask, i64 %t405, i64 %t406)
  %t407 = add i64 %r, 1
  %t408 = call i64 @value(i64 %t407)
  %t409 = getelementptr [8 x i64], ptr @input, i64 0, i64 0
  store i64 %t408, ptr %t409
  %t410 = add i64 %r, 4
  %t411 = call i64 @value(i64 %t410)
  %t412 = getelementptr [8 x i64], ptr @input, i64 0, i64 1
  store i64 %t411, ptr %t412
  %t413 = add i64 %r, 7
  %t414 = call i64 @value(i64 %t413)
  %t415 = getelementptr [8 x i64], ptr @input, i64 0, i64 2
  store i64 %t414, ptr %t415
  %t416 = add i64 %r, 10
  %t417 = call i64 @value(i64 %t416)
  %t418 = getelementptr [8 x i64], ptr @input, i64 0, i64 3
  store i64 %t417, ptr %t418
  %t419 = add i64 %r, 13
  %t420 = call i64 @value(i64 %t419)
  %t421 = getelementptr [8 x i64], ptr @input, i64 0, i64 4
  store i64 %t420, ptr %t421
  %t422 = add i64 %r, 16
  %t423 = call i64 @value(i64 %t422)
  %t424 = getelementptr [8 x i64], ptr @input, i64 0, i64 5
  store i64 %t423, ptr %t424
  %t425 = add i64 %r, 19
  %t426 = call i64 @value(i64 %t425)
  %t427 = getelementptr [8 x i64], ptr @input, i64 0, i64 6
  store i64 %t426, ptr %t427
  %t428 = add i64 %r, 22
  %t429 = call i64 @value(i64 %t428)
  %t430 = getelementptr [8 x i64], ptr @input, i64 0, i64 7
  store i64 %t429, ptr %t430
  call void @odd_widths(ptr @input, ptr @ours)
  call void @ref_odd_widths(ptr @input, ptr @ref)
  %t431 = getelementptr [8 x i64], ptr @ours, i64 0, i64 0
  %t432 = getelementptr [8 x i64], ptr @ref, i64 0, i64 0
  %t433 = load i64, ptr %t431
  %t434 = load i64, ptr %t432
  call void @compare(ptr %failures, ptr @name_odd_widths, i64 %t433, i64 %t434)
  %t435 = getelementptr [8 x i64], ptr @ours, i64 0, i64 1
  %t436 = getelementptr [8 x i64], ptr @ref, i64 0, i64 1
  %t437 = load i64, ptr %t435
  %t438 = load i64, ptr %t436
  call void @compare(ptr %failures, ptr @name_odd_widths, i64 %t437, i64 %t438)
  %t439 = getelementptr [8 x i64], ptr @ours, i64 0, i64 2
  %t440 = getelementptr [8 x i64], ptr @ref, i64 0, i64 2
  %t441 = load i64, ptr %t439
  %t442 = load i64, ptr %t440
  call void @compare(ptr %failures, ptr @name_odd_widths, i64 %t441, i64 %t442)
  %t443 = getelementptr [8 x i64], ptr @ours, i64 0, i64 3
  %t444 = getelementptr [8 x i64], ptr @ref, i64 0, i64 3
  %t445 = load i64, ptr %t443
  %t446 = load i64, ptr %t444
  call void @compare(ptr %failures, ptr @name_odd_widths, i64 %t445, i64 %t446)
  %t447 = getelementptr [8 x i64], ptr @ours, i64 0, i64 4
  %t448 = getelementptr [8 x i64], ptr @ref, i64 0, i64 4
  %t449 = load i64, ptr %t447
  %t450 = load i64, ptr %t448
  call void @compare(ptr %failures, ptr @name_odd_widths, i64 %t449, i64 %t450)
  %t451 = getelementptr [8 x i64], ptr @ours, i64 0, i64 5
  %t452 = getelementptr [8 x i64], ptr @ref, i64 0, i64 5
  %t453 = load i64, ptr %t451
  %t454 = load i64, ptr %t452
  call void @compare(ptr %failures, ptr @name_odd_widths, i64 %t453, i64 %t454)
  %t455 = getelementptr [8 x i64], ptr @ours, i64 0, i64 6
  %t456 = getelementptr [8 x i64], ptr @ref, i64 0, i64 6
  %t457 = load i64, ptr %t455
  %t458 = load i64, ptr %t456
  call void @compare(ptr %failures, ptr @name_odd_widths, i64 %t457, i64 %t458)
  %t459 = add i64 %r, 1
  %t460 = call i64 @value(i64 %t459)
  %t461 = getelementptr [8 x i64], ptr @input, i64 0, i64 0
  store i64 %t460, ptr %t461
  %t462 = add i64 %r, 4
  %t463 = call i64 @value(i64 %t462)
  %t464 = getelementptr [8 x i64], ptr @input, i64 0, i64 1
  store i64 %t463, ptr %t464
  %t465 = add i64 %r, 7
  %t466 = call i64 @value(i64 %t465)
  %t467 = getelementptr [8 x i64], ptr @input, i64 0, i64 2
  store i64 %t466, ptr %t467
  %t468 = add i64 %r, 10
  %t469 = call i64 @value(i64 %t468)
  %t470 = getelementptr [8 x i64], ptr @input, i64 0, i64 3
  store i64 %t469, ptr %t470
  %t471 = add i64 %r, 13
  %t472 = call i64 @value(i64 %t471)
  %t473 = getelementptr [8 x i64], ptr @input, i64 0, i64 4
  store i64 %t472, ptr %t473
  %t474 = add i64 %r, 16
  %t475 = call i64 @value(i64 %t474)
  %t476 = getelementptr [8 x i64], ptr @input, i64 0, i64 5
  store i64 %t475, ptr %t476
  %t477 = add i64 %r, 19
  %t478 = call i64 @value(i64 %t477)
  %t479 = getelementptr [8 x i64], ptr @input, i64 0, i64 6
  store i64 %t478, ptr %t479
  %t480 = add i64 %r, 22
  %t481 = call i64 @value(i64 %t480)
  %t482 = getelementptr [8 x i64], ptr @input, i64 0, i64 7
  store i64 %t481, ptr %t482
  call void @mask_pair(ptr @input, ptr @ours)
  call void @ref_mask_pair(ptr @input, ptr @ref)
  %t483 = getelementptr [8 x i64], ptr @ours, i64 0, i64 0
  %t484 = getelementptr [8 x i64], ptr @ref, i64 0, i64 0
  %t485 = load i64, ptr %t483
  %t486 = load i64, ptr %t484
  call void @compare(ptr %failures, ptr @name_mask_pair, i64 %t485, i64 %t486)
  %t487 = getelementptr [8 x i64], ptr @ours, i64 0, i64 1
  %t488 = getelementptr [8 x i64], ptr @ref, i64 0, i64 1
  %t489 = load i64, ptr %t487
  %t490 = load i64, ptr %t488
  call void @compare(ptr %failures, ptr @name_mask_pair, i64 %t489, i64 %t490)
  %t491 = getelementptr [8 x i64], ptr @ours, i64 0, i64 2
  %t492 = getelementptr [8 x i64], ptr @ref, i64 0, i64 2
  %t493 = load i64, ptr %t491
  %t494 = load i64, ptr %t492
  call void @compare(ptr %failures, ptr @name_mask_pair, i64 %t493, i64 %t494)
  %t495 = getelementptr [8 x i64], ptr @ours, i64 0, i64 3
  %t496 = getelementptr [8 x i64], ptr @ref, i64 0, i64 3
  %t497 = load i64, ptr %t495
  %t498 = load i64, ptr %t496
  call void @compare(ptr %failures, ptr @name_mask_pair, i64 %t497, i64 %t498)
  %t499 = add i64 %r, 1
  %t500 = call i64 @value(i64 %t499)
  %t501 = getelementptr [8 x i64], ptr @input, i64 0, i64 0
  store i64 %t500, ptr %t501
  %t502 = add i64 %r, 4
  %t503 = call i64 @value(i64 %t502)
  %t504 = getelementptr [8 x i64], ptr @input, i64 0, i64 1
  store i64 %t503, ptr %t504
  %t505 = add i64 %r, 7
  %t506 = call i64 @value(i64 %t505)
  %t507 = getelementptr [8 x i64], ptr @input, i64 0, i64 2
  store i64 %t506, ptr %t507
  %t508 = add i64 %r, 10
  %t509 = call i64 @value(i64 %t508)
  %t510 = getelementptr [8 x i64], ptr @input, i64 0, i64 3
  store i64 %t509, ptr %t510
  %t511 = add i64 %r, 13
  %t512 = call i64 @value(i64 %t511)
  %t513 = getelementptr [8 x i64], ptr @input, i64 0, i64 4
  store i64 %t512, ptr %t513
  %t514 = add i64 %r, 16
  %t515 = call i64 @value(i64 %t514)
  %t516 = getelementptr [8 x i64], ptr @input, i64 0, i64 5
  store i64 %t515, ptr %t516
  %t517 = add i64 %r, 19
  %t518 = call i64 @value(i64 %t517)
  %t519 = getelementptr [8 x i64], ptr @input, i64 0, i64 6
  store i64 %t518, ptr %t519
  %t520 = add i64 %r, 22
  %t521 = call i64 @value(i64 %t520)
  %t522 = getelementptr [8 x i64], ptr @input, i64 0, i64 7
  store i64 %t521, ptr %t522
  call void @odd_constant(ptr @input, ptr @ours)
  call void @ref_odd_constant(ptr @input, ptr @ref)
  %t523 = getelementptr [8 x i64], ptr @ours, i64 0, i64 0
  %t524 = getelementptr [8 x i64], ptr @ref, i64 0, i64 0
  %t525 = load i64, ptr %t523
  %t526 = load i64, ptr %t524
  call void @compare(ptr %failures, ptr @name_odd_constant, i64 %t525, i64 %t526)
  %t527 = getelementptr [8 x i64], ptr @ours, i64 0, i64 1
  %t528 = getelementptr [8 x i64], ptr @ref, i64 0, i64 1
  %t529 = load i64, ptr %t527
  %t530 = load i64, ptr %t528
  call void @compare(ptr %failures, ptr @name_odd_constant, i64 %t529, i64 %t530)
  %t531 = getelementptr [8 x i64], ptr @ours, i64 0, i64 2
  %t532 = getelementptr [8 x i64], ptr @ref, i64 0, i64 2
  %t533 = load i64, ptr %t531
  %t534 = load i64, ptr %t532
  call void @compare(ptr %failures, ptr @name_odd_constant, i64 %t533, i64 %t534)
  %t535 = getelementptr [8 x i64], ptr @ours, i64 0, i64 3
  %t536 = getelementptr [8 x i64], ptr @ref, i64 0, i64 3
  %t537 = load i64, ptr %t535
  %t538 = load i64, ptr %t536
  call void @compare(ptr %failures, ptr @name_odd_constant, i64 %t537, i64 %t538)
  %t539 = getelementptr [8 x i64], ptr @ours, i64 0, i64 4
  %t540 = getelementptr [8 x i64], ptr @ref, i64 0, i64 4
  %t541 = load i64, ptr %t539
  %t542 = load i64, ptr %t540
  call void @compare(ptr %failures, ptr @name_odd_constant, i64 %t541, i64 %t542)
  %t543 = add i64 %r, 1
  %t544 = call i64 @value(i64 %t543)
  %t545 = getelementptr [8 x i64], ptr @input, i64 0, i64 0
  store i64 %t544, ptr %t545
  %t546 = add i64 %r, 4
  %t547 = call i64 @value(i64 %t546)
  %t548 = getelementptr [8 x i64], ptr @input, i64 0, i64 1
  store i64 %t547, ptr %t548
  %t549 = add i64 %r, 7
  %t550 = call i64 @value(i64 %t549)
  %t551 = getelementptr [8 x i64], ptr @input, i64 0, i64 2
  store i64 %t550, ptr %t551
  %t552 = add i64 %r, 10
  %t553 = call i64 @value(i64 %t552)
  %t554 = getelementptr [8 x i64], ptr @input, i64 0, i64 3
  store i64 %t553, ptr %t554
  %t555 = add i64 %r, 13
  %t556 = call i64 @value(i64 %t555)
  %t557 = getelementptr [8 x i64], ptr @input, i64 0, i64 4
  store i64 %t556, ptr %t557
  %t558 = add i64 %r, 16
  %t559 = call i64 @value(i64 %t558)
  %t560 = getelementptr [8 x i64], ptr @input, i64 0, i64 5
  store i64 %t559, ptr %t560
  %t561 = add i64 %r, 19
  %t562 = call i64 @value(i64 %t561)
  %t563 = getelementptr [8 x i64], ptr @input, i64 0, i64 6
  store i64 %t562, ptr %t563
  %t564 = add i64 %r, 22
  %t565 = call i64 @value(i64 %t564)
  %t566 = getelementptr [8 x i64], ptr @input, i64 0, i64 7
  store i64 %t565, ptr %t566
  call void @wide_odd_width(ptr @input, ptr @ours)
  call void @ref_wide_odd_width(ptr @input, ptr @ref)
  %t567 = getelementptr [8 x i64], ptr @ours, i64 0, i64 0
  %t568 = getelementptr [8 x i64], ptr @ref, i64 0, i64 0
  %t569 = load i64, ptr %t567
  %t570 = load i64, ptr %t568
  call void @compare(ptr %failures, ptr @name_wide_odd_width, i64 %t569, i64 %t570)
  %t571 = getelementptr [8 x i64], ptr @ours, i64 0, i64 1
  %t572 = getelementptr [8 x i64], ptr @ref, i64 0, i64 1
  %t573 = load i64, ptr %t571
  %t574 = load i64, ptr %t572
  call void @compare(ptr %failures, ptr @name_wide_odd_width, i64 %t573, i64 %t574)
  %t575 = getelementptr [8 x i64], ptr @ours, i64 0, i64 2
  %t576 = getelementptr [8 x i64], ptr @ref, i64 0, i64 2
  %t577 = load i64, ptr %t575
  %t578 = load i64, ptr %t576
  call void @compare(ptr %failures, ptr @name_wide_odd_width, i64 %t577, i64 %t578)
  %t579 = add i64 %r, 1
  %t580 = call i64 @value(i64 %t579)
  %t581 = getelementptr [8 x i64], ptr @input, i64 0, i64 0
  store i64 %t580, ptr %t581
  %t582 = add i64 %r, 4
  %t583 = call i64 @value(i64 %t582)
  %t584 = getelementptr [8 x i64], ptr @input, i64 0, i64 1
  store i64 %t583, ptr %t584
  %t585 = add i64 %r, 7
  %t586 = call i64 @value(i64 %t585)
  %t587 = getelementptr [8 x i64], ptr @input, i64 0, i64 2
  store i64 %t586, ptr %t587
  %t588 = add i64 %r, 10
  %t589 = call i64 @value(i64 %t588)
  %t590 = getelementptr [8 x i64], ptr @input, i64 0, i64 3
  store i64 %t589, ptr %t590
  %t591 = add i64 %r, 13
  %t592 = call i64 @value(i64 %t591)
  %t593 = getelementptr [8 x i64], ptr @input, i64 0, i64 4
  store i64 %t592, ptr %t593
  %t594 = add i64 %r, 16
  %t595 = call i64 @value(i64 %t594)
  %t596 = getelementptr [8 x i64], ptr @input, i64 0, i64 5
  store i64 %t595, ptr %t596
  %t597 = add i64 %r, 19
  %t598 = call i64 @value(i64 %t597)
  %t599 = getelementptr [8 x i64], ptr @input, i64 0, i64 6
  store i64 %t598, ptr %t599
  %t600 = add i64 %r, 22
  %t601 = call i64 @value(i64 %t600)
  %t602 = getelementptr [8 x i64], ptr @input, i64 0, i64 7
  store i64 %t601, ptr %t602
  call void @wide_odd_constant(ptr @input, ptr @ours)
  call void @ref_wide_odd_constant(ptr @input, ptr @ref)
  %t603 = getelementptr [8 x i64], ptr @ours, i64 0, i64 0
  %t604 = getelementptr [8 x i64], ptr @ref, i64 0, i64 0
  %t605 = load i64, ptr %t603
  %t606 = load i64, ptr %t604
  call void @compare(ptr %failures, ptr @name_wide_odd_constant, i64 %t605, i64 %t606)
  %t607 = getelementptr [8 x i64], ptr @ours, i64 0, i64 1
  %t608 = getelementptr [8 x i64], ptr @ref, i64 0, i64 1
  %t609 = load i64, ptr %t607
  %t610 = load i64, ptr %t608
  call void @compare(ptr %failures, ptr @name_wide_odd_constant, i64 %t609, i64 %t610)
  %t611 = getelementptr [8 x i64], ptr @ours, i64 0, i64 2
  %t612 = getelementptr [8 x i64], ptr @ref, i64 0, i64 2
  %t613 = load i64, ptr %t611
  %t614 = load i64, ptr %t612
  call void @compare(ptr %failures, ptr @name_wide_odd_constant, i64 %t613, i64 %t614)
  %t615 = getelementptr [8 x i64], ptr @ours, i64 0, i64 3
  %t616 = getelementptr [8 x i64], ptr @ref, i64 0, i64 3
  %t617 = load i64, ptr %t615
  %t618 = load i64, ptr %t616
  call void @compare(ptr %failures, ptr @name_wide_odd_constant, i64 %t617, i64 %t618)
  %t619 = getelementptr [8 x i64], ptr @ours, i64 0, i64 4
  %t620 = getelementptr [8 x i64], ptr @ref, i64 0, i64 4
  %t621 = load i64, ptr %t619
  %t622 = load i64, ptr %t620
  call void @compare(ptr %failures, ptr @name_wide_odd_constant, i64 %t621, i64 %t622)
  %t623 = add i64 %r, 1
  %t624 = call i64 @value(i64 %t623)
  %t625 = getelementptr [8 x i64], ptr @input, i64 0, i64 0
  store i64 %t624, ptr %t625
  %t626 = add i64 %r, 4
  %t627 = call i64 @value(i64 %t626)
  %t628 = getelementptr [8 x i64], ptr @input, i64 0, i64 1
  store i64 %t627, ptr %t628
  %t629 = add i64 %r, 7
  %t630 = call i64 @value(i64 %t629)
  %t631 = getelementptr [8 x i64], ptr @input, i64 0, i64 2
  store i64 %t630, ptr %t631
  %t632 = add i64 %r, 10
  %t633 = call i64 @value(i64 %t632)
  %t634 = getelementptr [8 x i64], ptr @input, i64 0, i64 3
  store i64 %t633, ptr %t634
  %t635 = add i64 %r, 13
  %t636 = call i64 @value(i64 %t635)
  %t637 = getelementptr [8 x i64], ptr @input, i64 0, i64 4
  store i64 %t636, ptr %t637
  %t638 = add i64 %r, 16
  %t639 = call i64 @value(i64 %t638)
  %t640 = getelementptr [8 x i64], ptr @input, i64 0, i64 5
  store i64 %t639, ptr %t640
  %t641 = add i64 %r, 19
  %t642 = call i64 @value(i64 %t641)
  %t643 = getelementptr [8 x i64], ptr @input, i64 0, i64 6
  store i64 %t642, ptr %t643
  %t644 = add i64 %r, 22
  %t645 = call i64 @value(i64 %t644)
  %t646 = getelementptr [8 x i64], ptr @input, i64 0, i64 7
  store i64 %t645, ptr %t646
  call void @inserted_lanes(ptr @input, ptr @ours)
  call void @ref_inserted_lanes(ptr @input, ptr @ref)
  %t647 = getelementptr [8 x i64], ptr @ours, i64 0, i64 0
  %t648 = getelementptr [8 x i64], ptr @ref, i64 0, i64 0
  %t649 = load i64, ptr %t647
  %t650 = load i64, ptr %t648
  call void @compare(ptr %failures, ptr @name_inserted_lanes, i64 %t649, i64 %t650)
  %t651 = getelementptr [8 x i64], ptr @ours, i64 0, i64 1
  %t652 = getelementptr [8 x i64], ptr @ref, i64 0, i64 1
  %t653 = load i64, ptr %t651
  %t654 = load i64, ptr %t652
  call void @compare(ptr %failures, ptr @name_inserted_lanes, i64 %t653, i64 %t654)
  %t655 = getelementptr [8 x i64], ptr @ours, i64 0, i64 2
  %t656 = getelementptr [8 x i64], ptr @ref, i64 0, i64 2
  %t657 = load i64, ptr %t655
  %t658 = load i64, ptr %t656
  call void @compare(ptr %failures, ptr @name_inserted_lanes, i64 %t657, i64 %t658)
  %t659 = getelementptr [8 x i64], ptr @ours, i64 0, i64 3
  %t660 = getelementptr [8 x i64], ptr @ref, i64 0, i64 3
  %t661 = load i64, ptr %t659
  %t662 = load i64, ptr %t660
  call void @compare(ptr %failures, ptr @name_inserted_lanes, i64 %t661, i64 %t662)
  ret void
}

define i32 @main() {
entry:
  %failures = alloca i32
  store i32 0, ptr %failures
  br label %loop
loop:
  %r = phi i64 [ 0, %entry ], [ %r1, %loop ]
  call void @round(ptr %failures, i64 %r)
  %r1 = add i64 %r, 1
  %c = icmp ult i64 %r1, 64
  br i1 %c, label %loop, label %done
done:
  %n = load i32, ptr %failures
  ret i32 %n
}
