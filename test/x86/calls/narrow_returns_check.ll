; Named checks of narrow_returns.ll: every result read as a zero- and as a
; sign-extended i32, and through an invoke, against what the values were.

target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p:64:64-i64:64-n8:16:32:64-S128"


declare i32 @puts(ptr)
declare i32 @__gxx_personality_v0(...)

declare   i1 @dirty_i1_plain(i32)

declare fastcc  i1 @dirty_i1_plain_fast(i32)

declare  i1 @less_i1_plain_cmp(i32, i32)

declare  zeroext i1 @dirty_i1_zeroext(i32)

declare fastcc zeroext i1 @dirty_i1_zeroext_fast(i32)

declare zeroext i1 @less_i1_zeroext_cmp(i32, i32)

declare  signext i1 @dirty_i1_signext(i32)

declare fastcc signext i1 @dirty_i1_signext_fast(i32)

declare signext i1 @less_i1_signext_cmp(i32, i32)

declare   i8 @dirty_i8_plain(i32)

declare fastcc  i8 @dirty_i8_plain_fast(i32)

declare  i8 @less_i8_plain_zext(i32, i32)

declare  i8 @less_i8_plain_sext(i32, i32)

declare  zeroext i8 @dirty_i8_zeroext(i32)

declare fastcc zeroext i8 @dirty_i8_zeroext_fast(i32)

declare zeroext i8 @less_i8_zeroext_zext(i32, i32)

declare zeroext i8 @less_i8_zeroext_sext(i32, i32)

declare  signext i8 @dirty_i8_signext(i32)

declare fastcc signext i8 @dirty_i8_signext_fast(i32)

declare signext i8 @less_i8_signext_zext(i32, i32)

declare signext i8 @less_i8_signext_sext(i32, i32)

declare   i16 @dirty_i16_plain(i32)

declare fastcc  i16 @dirty_i16_plain_fast(i32)

declare  i16 @less_i16_plain_zext(i32, i32)

declare  i16 @less_i16_plain_sext(i32, i32)

declare  zeroext i16 @dirty_i16_zeroext(i32)

declare fastcc zeroext i16 @dirty_i16_zeroext_fast(i32)

declare zeroext i16 @less_i16_zeroext_zext(i32, i32)

declare zeroext i16 @less_i16_zeroext_sext(i32, i32)

declare  signext i16 @dirty_i16_signext(i32)

declare fastcc signext i16 @dirty_i16_signext_fast(i32)

declare signext i16 @less_i16_signext_zext(i32, i32)

declare signext i16 @less_i16_signext_sext(i32, i32)

declare zeroext i1 @double_ogt_zeroext(double, double)

declare signext i1 @double_ogt_signext(double, double)

declare zeroext i1 @double_oeq_zeroext(double, double)

declare signext i1 @double_oeq_signext(double, double)

declare zeroext i1 @double_une_zeroext(double, double)

declare signext i1 @double_une_signext(double, double)

declare  i8 @tail_dirty_i8_plain(i32)

declare zeroext i1 @tail_dirty_i1_zeroext(i32)

declare signext i16 @tail_dirty_i16_signext(i32)

declare zeroext i1 @tail_less_i1_zeroext_cmp(i32, i32)

define i32 @check(ptr %name, i1 %ok, i32 %failures) {
  br i1 %ok, label %pass, label %fail
fail:
  %unused = call i32 @puts(ptr %name)
  %next = add i32 %failures, 1
  ret i32 %next
pass:
  ret i32 %failures
}

@s0 = private constant [22 x i8] c"dirty_i1_plain_0_zext\00"

@s1 = private constant [22 x i8] c"dirty_i1_plain_0_sext\00"

@s2 = private constant [22 x i8] c"dirty_i1_plain_1_zext\00"

@s3 = private constant [22 x i8] c"dirty_i1_plain_1_sext\00"

@s4 = private constant [22 x i8] c"dirty_i1_plain_2_zext\00"

@s5 = private constant [22 x i8] c"dirty_i1_plain_2_sext\00"

@s6 = private constant [27 x i8] c"dirty_i1_plain_fast_0_zext\00"

@s7 = private constant [27 x i8] c"dirty_i1_plain_fast_0_sext\00"

@s8 = private constant [27 x i8] c"dirty_i1_plain_fast_1_zext\00"

@s9 = private constant [27 x i8] c"dirty_i1_plain_fast_1_sext\00"

@s10 = private constant [27 x i8] c"dirty_i1_plain_fast_2_zext\00"

@s11 = private constant [27 x i8] c"dirty_i1_plain_fast_2_sext\00"

@s12 = private constant [25 x i8] c"less_i1_plain_cmp_0_zext\00"

@s13 = private constant [25 x i8] c"less_i1_plain_cmp_0_sext\00"

@s14 = private constant [25 x i8] c"less_i1_plain_cmp_1_zext\00"

@s15 = private constant [25 x i8] c"less_i1_plain_cmp_1_sext\00"

@s16 = private constant [24 x i8] c"dirty_i1_zeroext_0_zext\00"

@s17 = private constant [24 x i8] c"dirty_i1_zeroext_0_sext\00"

@s18 = private constant [24 x i8] c"dirty_i1_zeroext_1_zext\00"

@s19 = private constant [24 x i8] c"dirty_i1_zeroext_1_sext\00"

@s20 = private constant [24 x i8] c"dirty_i1_zeroext_2_zext\00"

@s21 = private constant [24 x i8] c"dirty_i1_zeroext_2_sext\00"

@s22 = private constant [29 x i8] c"dirty_i1_zeroext_fast_0_zext\00"

@s23 = private constant [29 x i8] c"dirty_i1_zeroext_fast_0_sext\00"

@s24 = private constant [29 x i8] c"dirty_i1_zeroext_fast_1_zext\00"

@s25 = private constant [29 x i8] c"dirty_i1_zeroext_fast_1_sext\00"

@s26 = private constant [29 x i8] c"dirty_i1_zeroext_fast_2_zext\00"

@s27 = private constant [29 x i8] c"dirty_i1_zeroext_fast_2_sext\00"

@s28 = private constant [27 x i8] c"less_i1_zeroext_cmp_0_zext\00"

@s29 = private constant [27 x i8] c"less_i1_zeroext_cmp_0_sext\00"

@s30 = private constant [27 x i8] c"less_i1_zeroext_cmp_1_zext\00"

@s31 = private constant [27 x i8] c"less_i1_zeroext_cmp_1_sext\00"

@s32 = private constant [24 x i8] c"dirty_i1_signext_0_zext\00"

@s33 = private constant [24 x i8] c"dirty_i1_signext_0_sext\00"

@s34 = private constant [24 x i8] c"dirty_i1_signext_1_zext\00"

@s35 = private constant [24 x i8] c"dirty_i1_signext_1_sext\00"

@s36 = private constant [24 x i8] c"dirty_i1_signext_2_zext\00"

@s37 = private constant [24 x i8] c"dirty_i1_signext_2_sext\00"

@s38 = private constant [29 x i8] c"dirty_i1_signext_fast_0_zext\00"

@s39 = private constant [29 x i8] c"dirty_i1_signext_fast_0_sext\00"

@s40 = private constant [29 x i8] c"dirty_i1_signext_fast_1_zext\00"

@s41 = private constant [29 x i8] c"dirty_i1_signext_fast_1_sext\00"

@s42 = private constant [29 x i8] c"dirty_i1_signext_fast_2_zext\00"

@s43 = private constant [29 x i8] c"dirty_i1_signext_fast_2_sext\00"

@s44 = private constant [27 x i8] c"less_i1_signext_cmp_0_zext\00"

@s45 = private constant [27 x i8] c"less_i1_signext_cmp_0_sext\00"

@s46 = private constant [27 x i8] c"less_i1_signext_cmp_1_zext\00"

@s47 = private constant [27 x i8] c"less_i1_signext_cmp_1_sext\00"

@s48 = private constant [22 x i8] c"dirty_i8_plain_0_zext\00"

@s49 = private constant [22 x i8] c"dirty_i8_plain_0_sext\00"

@s50 = private constant [22 x i8] c"dirty_i8_plain_1_zext\00"

@s51 = private constant [22 x i8] c"dirty_i8_plain_1_sext\00"

@s52 = private constant [22 x i8] c"dirty_i8_plain_2_zext\00"

@s53 = private constant [22 x i8] c"dirty_i8_plain_2_sext\00"

@s54 = private constant [27 x i8] c"dirty_i8_plain_fast_0_zext\00"

@s55 = private constant [27 x i8] c"dirty_i8_plain_fast_0_sext\00"

@s56 = private constant [27 x i8] c"dirty_i8_plain_fast_1_zext\00"

@s57 = private constant [27 x i8] c"dirty_i8_plain_fast_1_sext\00"

@s58 = private constant [27 x i8] c"dirty_i8_plain_fast_2_zext\00"

@s59 = private constant [27 x i8] c"dirty_i8_plain_fast_2_sext\00"

@s60 = private constant [26 x i8] c"less_i8_plain_zext_0_zext\00"

@s61 = private constant [26 x i8] c"less_i8_plain_zext_0_sext\00"

@s62 = private constant [26 x i8] c"less_i8_plain_zext_1_zext\00"

@s63 = private constant [26 x i8] c"less_i8_plain_zext_1_sext\00"

@s64 = private constant [26 x i8] c"less_i8_plain_sext_0_zext\00"

@s65 = private constant [26 x i8] c"less_i8_plain_sext_0_sext\00"

@s66 = private constant [26 x i8] c"less_i8_plain_sext_1_zext\00"

@s67 = private constant [26 x i8] c"less_i8_plain_sext_1_sext\00"

@s68 = private constant [24 x i8] c"dirty_i8_zeroext_0_zext\00"

@s69 = private constant [24 x i8] c"dirty_i8_zeroext_0_sext\00"

@s70 = private constant [24 x i8] c"dirty_i8_zeroext_1_zext\00"

@s71 = private constant [24 x i8] c"dirty_i8_zeroext_1_sext\00"

@s72 = private constant [24 x i8] c"dirty_i8_zeroext_2_zext\00"

@s73 = private constant [24 x i8] c"dirty_i8_zeroext_2_sext\00"

@s74 = private constant [29 x i8] c"dirty_i8_zeroext_fast_0_zext\00"

@s75 = private constant [29 x i8] c"dirty_i8_zeroext_fast_0_sext\00"

@s76 = private constant [29 x i8] c"dirty_i8_zeroext_fast_1_zext\00"

@s77 = private constant [29 x i8] c"dirty_i8_zeroext_fast_1_sext\00"

@s78 = private constant [29 x i8] c"dirty_i8_zeroext_fast_2_zext\00"

@s79 = private constant [29 x i8] c"dirty_i8_zeroext_fast_2_sext\00"

@s80 = private constant [28 x i8] c"less_i8_zeroext_zext_0_zext\00"

@s81 = private constant [28 x i8] c"less_i8_zeroext_zext_0_sext\00"

@s82 = private constant [28 x i8] c"less_i8_zeroext_zext_1_zext\00"

@s83 = private constant [28 x i8] c"less_i8_zeroext_zext_1_sext\00"

@s84 = private constant [28 x i8] c"less_i8_zeroext_sext_0_zext\00"

@s85 = private constant [28 x i8] c"less_i8_zeroext_sext_0_sext\00"

@s86 = private constant [28 x i8] c"less_i8_zeroext_sext_1_zext\00"

@s87 = private constant [28 x i8] c"less_i8_zeroext_sext_1_sext\00"

@s88 = private constant [24 x i8] c"dirty_i8_signext_0_zext\00"

@s89 = private constant [24 x i8] c"dirty_i8_signext_0_sext\00"

@s90 = private constant [24 x i8] c"dirty_i8_signext_1_zext\00"

@s91 = private constant [24 x i8] c"dirty_i8_signext_1_sext\00"

@s92 = private constant [24 x i8] c"dirty_i8_signext_2_zext\00"

@s93 = private constant [24 x i8] c"dirty_i8_signext_2_sext\00"

@s94 = private constant [29 x i8] c"dirty_i8_signext_fast_0_zext\00"

@s95 = private constant [29 x i8] c"dirty_i8_signext_fast_0_sext\00"

@s96 = private constant [29 x i8] c"dirty_i8_signext_fast_1_zext\00"

@s97 = private constant [29 x i8] c"dirty_i8_signext_fast_1_sext\00"

@s98 = private constant [29 x i8] c"dirty_i8_signext_fast_2_zext\00"

@s99 = private constant [29 x i8] c"dirty_i8_signext_fast_2_sext\00"

@s100 = private constant [28 x i8] c"less_i8_signext_zext_0_zext\00"

@s101 = private constant [28 x i8] c"less_i8_signext_zext_0_sext\00"

@s102 = private constant [28 x i8] c"less_i8_signext_zext_1_zext\00"

@s103 = private constant [28 x i8] c"less_i8_signext_zext_1_sext\00"

@s104 = private constant [28 x i8] c"less_i8_signext_sext_0_zext\00"

@s105 = private constant [28 x i8] c"less_i8_signext_sext_0_sext\00"

@s106 = private constant [28 x i8] c"less_i8_signext_sext_1_zext\00"

@s107 = private constant [28 x i8] c"less_i8_signext_sext_1_sext\00"

@s108 = private constant [23 x i8] c"dirty_i16_plain_0_zext\00"

@s109 = private constant [23 x i8] c"dirty_i16_plain_0_sext\00"

@s110 = private constant [23 x i8] c"dirty_i16_plain_1_zext\00"

@s111 = private constant [23 x i8] c"dirty_i16_plain_1_sext\00"

@s112 = private constant [23 x i8] c"dirty_i16_plain_2_zext\00"

@s113 = private constant [23 x i8] c"dirty_i16_plain_2_sext\00"

@s114 = private constant [28 x i8] c"dirty_i16_plain_fast_0_zext\00"

@s115 = private constant [28 x i8] c"dirty_i16_plain_fast_0_sext\00"

@s116 = private constant [28 x i8] c"dirty_i16_plain_fast_1_zext\00"

@s117 = private constant [28 x i8] c"dirty_i16_plain_fast_1_sext\00"

@s118 = private constant [28 x i8] c"dirty_i16_plain_fast_2_zext\00"

@s119 = private constant [28 x i8] c"dirty_i16_plain_fast_2_sext\00"

@s120 = private constant [27 x i8] c"less_i16_plain_zext_0_zext\00"

@s121 = private constant [27 x i8] c"less_i16_plain_zext_0_sext\00"

@s122 = private constant [27 x i8] c"less_i16_plain_zext_1_zext\00"

@s123 = private constant [27 x i8] c"less_i16_plain_zext_1_sext\00"

@s124 = private constant [27 x i8] c"less_i16_plain_sext_0_zext\00"

@s125 = private constant [27 x i8] c"less_i16_plain_sext_0_sext\00"

@s126 = private constant [27 x i8] c"less_i16_plain_sext_1_zext\00"

@s127 = private constant [27 x i8] c"less_i16_plain_sext_1_sext\00"

@s128 = private constant [25 x i8] c"dirty_i16_zeroext_0_zext\00"

@s129 = private constant [25 x i8] c"dirty_i16_zeroext_0_sext\00"

@s130 = private constant [25 x i8] c"dirty_i16_zeroext_1_zext\00"

@s131 = private constant [25 x i8] c"dirty_i16_zeroext_1_sext\00"

@s132 = private constant [25 x i8] c"dirty_i16_zeroext_2_zext\00"

@s133 = private constant [25 x i8] c"dirty_i16_zeroext_2_sext\00"

@s134 = private constant [30 x i8] c"dirty_i16_zeroext_fast_0_zext\00"

@s135 = private constant [30 x i8] c"dirty_i16_zeroext_fast_0_sext\00"

@s136 = private constant [30 x i8] c"dirty_i16_zeroext_fast_1_zext\00"

@s137 = private constant [30 x i8] c"dirty_i16_zeroext_fast_1_sext\00"

@s138 = private constant [30 x i8] c"dirty_i16_zeroext_fast_2_zext\00"

@s139 = private constant [30 x i8] c"dirty_i16_zeroext_fast_2_sext\00"

@s140 = private constant [29 x i8] c"less_i16_zeroext_zext_0_zext\00"

@s141 = private constant [29 x i8] c"less_i16_zeroext_zext_0_sext\00"

@s142 = private constant [29 x i8] c"less_i16_zeroext_zext_1_zext\00"

@s143 = private constant [29 x i8] c"less_i16_zeroext_zext_1_sext\00"

@s144 = private constant [29 x i8] c"less_i16_zeroext_sext_0_zext\00"

@s145 = private constant [29 x i8] c"less_i16_zeroext_sext_0_sext\00"

@s146 = private constant [29 x i8] c"less_i16_zeroext_sext_1_zext\00"

@s147 = private constant [29 x i8] c"less_i16_zeroext_sext_1_sext\00"

@s148 = private constant [25 x i8] c"dirty_i16_signext_0_zext\00"

@s149 = private constant [25 x i8] c"dirty_i16_signext_0_sext\00"

@s150 = private constant [25 x i8] c"dirty_i16_signext_1_zext\00"

@s151 = private constant [25 x i8] c"dirty_i16_signext_1_sext\00"

@s152 = private constant [25 x i8] c"dirty_i16_signext_2_zext\00"

@s153 = private constant [25 x i8] c"dirty_i16_signext_2_sext\00"

@s154 = private constant [30 x i8] c"dirty_i16_signext_fast_0_zext\00"

@s155 = private constant [30 x i8] c"dirty_i16_signext_fast_0_sext\00"

@s156 = private constant [30 x i8] c"dirty_i16_signext_fast_1_zext\00"

@s157 = private constant [30 x i8] c"dirty_i16_signext_fast_1_sext\00"

@s158 = private constant [30 x i8] c"dirty_i16_signext_fast_2_zext\00"

@s159 = private constant [30 x i8] c"dirty_i16_signext_fast_2_sext\00"

@s160 = private constant [29 x i8] c"less_i16_signext_zext_0_zext\00"

@s161 = private constant [29 x i8] c"less_i16_signext_zext_0_sext\00"

@s162 = private constant [29 x i8] c"less_i16_signext_zext_1_zext\00"

@s163 = private constant [29 x i8] c"less_i16_signext_zext_1_sext\00"

@s164 = private constant [29 x i8] c"less_i16_signext_sext_0_zext\00"

@s165 = private constant [29 x i8] c"less_i16_signext_sext_0_sext\00"

@s166 = private constant [29 x i8] c"less_i16_signext_sext_1_zext\00"

@s167 = private constant [29 x i8] c"less_i16_signext_sext_1_sext\00"

@s168 = private constant [26 x i8] c"double_ogt_zeroext_0_zext\00"

@s169 = private constant [26 x i8] c"double_ogt_zeroext_0_sext\00"

@s170 = private constant [26 x i8] c"double_ogt_zeroext_1_zext\00"

@s171 = private constant [26 x i8] c"double_ogt_zeroext_1_sext\00"

@s172 = private constant [26 x i8] c"double_ogt_zeroext_2_zext\00"

@s173 = private constant [26 x i8] c"double_ogt_zeroext_2_sext\00"

@s174 = private constant [26 x i8] c"double_ogt_signext_0_zext\00"

@s175 = private constant [26 x i8] c"double_ogt_signext_0_sext\00"

@s176 = private constant [26 x i8] c"double_ogt_signext_1_zext\00"

@s177 = private constant [26 x i8] c"double_ogt_signext_1_sext\00"

@s178 = private constant [26 x i8] c"double_ogt_signext_2_zext\00"

@s179 = private constant [26 x i8] c"double_ogt_signext_2_sext\00"

@s180 = private constant [26 x i8] c"double_oeq_zeroext_0_zext\00"

@s181 = private constant [26 x i8] c"double_oeq_zeroext_0_sext\00"

@s182 = private constant [26 x i8] c"double_oeq_zeroext_1_zext\00"

@s183 = private constant [26 x i8] c"double_oeq_zeroext_1_sext\00"

@s184 = private constant [26 x i8] c"double_oeq_zeroext_2_zext\00"

@s185 = private constant [26 x i8] c"double_oeq_zeroext_2_sext\00"

@s186 = private constant [26 x i8] c"double_oeq_signext_0_zext\00"

@s187 = private constant [26 x i8] c"double_oeq_signext_0_sext\00"

@s188 = private constant [26 x i8] c"double_oeq_signext_1_zext\00"

@s189 = private constant [26 x i8] c"double_oeq_signext_1_sext\00"

@s190 = private constant [26 x i8] c"double_oeq_signext_2_zext\00"

@s191 = private constant [26 x i8] c"double_oeq_signext_2_sext\00"

@s192 = private constant [26 x i8] c"double_une_zeroext_0_zext\00"

@s193 = private constant [26 x i8] c"double_une_zeroext_0_sext\00"

@s194 = private constant [26 x i8] c"double_une_zeroext_1_zext\00"

@s195 = private constant [26 x i8] c"double_une_zeroext_1_sext\00"

@s196 = private constant [26 x i8] c"double_une_zeroext_2_zext\00"

@s197 = private constant [26 x i8] c"double_une_zeroext_2_sext\00"

@s198 = private constant [26 x i8] c"double_une_signext_0_zext\00"

@s199 = private constant [26 x i8] c"double_une_signext_0_sext\00"

@s200 = private constant [26 x i8] c"double_une_signext_1_zext\00"

@s201 = private constant [26 x i8] c"double_une_signext_1_sext\00"

@s202 = private constant [26 x i8] c"double_une_signext_2_zext\00"

@s203 = private constant [26 x i8] c"double_une_signext_2_sext\00"

@s204 = private constant [27 x i8] c"tail_dirty_i8_plain_0_zext\00"

@s205 = private constant [27 x i8] c"tail_dirty_i8_plain_0_sext\00"

@s206 = private constant [27 x i8] c"tail_dirty_i8_plain_1_zext\00"

@s207 = private constant [27 x i8] c"tail_dirty_i8_plain_1_sext\00"

@s208 = private constant [27 x i8] c"tail_dirty_i8_plain_2_zext\00"

@s209 = private constant [27 x i8] c"tail_dirty_i8_plain_2_sext\00"

@s210 = private constant [29 x i8] c"tail_dirty_i1_zeroext_0_zext\00"

@s211 = private constant [29 x i8] c"tail_dirty_i1_zeroext_0_sext\00"

@s212 = private constant [29 x i8] c"tail_dirty_i1_zeroext_1_zext\00"

@s213 = private constant [29 x i8] c"tail_dirty_i1_zeroext_1_sext\00"

@s214 = private constant [29 x i8] c"tail_dirty_i1_zeroext_2_zext\00"

@s215 = private constant [29 x i8] c"tail_dirty_i1_zeroext_2_sext\00"

@s216 = private constant [30 x i8] c"tail_dirty_i16_signext_0_zext\00"

@s217 = private constant [30 x i8] c"tail_dirty_i16_signext_0_sext\00"

@s218 = private constant [30 x i8] c"tail_dirty_i16_signext_1_zext\00"

@s219 = private constant [30 x i8] c"tail_dirty_i16_signext_1_sext\00"

@s220 = private constant [30 x i8] c"tail_dirty_i16_signext_2_zext\00"

@s221 = private constant [30 x i8] c"tail_dirty_i16_signext_2_sext\00"

@s222 = private constant [32 x i8] c"tail_less_i1_zeroext_cmp_0_zext\00"

@s223 = private constant [32 x i8] c"tail_less_i1_zeroext_cmp_0_sext\00"

@s224 = private constant [32 x i8] c"tail_less_i1_zeroext_cmp_1_zext\00"

@s225 = private constant [32 x i8] c"tail_less_i1_zeroext_cmp_1_sext\00"

@v0 = private constant [22 x i8] c"invoke_dirty_i1_plain\00"

@v1 = private constant [27 x i8] c"invoke_dirty_i1_plain_fast\00"

@v2 = private constant [25 x i8] c"invoke_less_i1_plain_cmp\00"

@v3 = private constant [24 x i8] c"invoke_dirty_i1_zeroext\00"

@v4 = private constant [29 x i8] c"invoke_dirty_i1_zeroext_fast\00"

@v5 = private constant [27 x i8] c"invoke_less_i1_zeroext_cmp\00"

@v6 = private constant [24 x i8] c"invoke_dirty_i1_signext\00"

@v7 = private constant [29 x i8] c"invoke_dirty_i1_signext_fast\00"

@v8 = private constant [27 x i8] c"invoke_less_i1_signext_cmp\00"

@v9 = private constant [22 x i8] c"invoke_dirty_i8_plain\00"

@v10 = private constant [27 x i8] c"invoke_dirty_i8_plain_fast\00"

@v11 = private constant [26 x i8] c"invoke_less_i8_plain_zext\00"

@v12 = private constant [26 x i8] c"invoke_less_i8_plain_sext\00"

@v13 = private constant [24 x i8] c"invoke_dirty_i8_zeroext\00"

@v14 = private constant [29 x i8] c"invoke_dirty_i8_zeroext_fast\00"

@v15 = private constant [28 x i8] c"invoke_less_i8_zeroext_zext\00"

@v16 = private constant [28 x i8] c"invoke_less_i8_zeroext_sext\00"

@v17 = private constant [24 x i8] c"invoke_dirty_i8_signext\00"

@v18 = private constant [29 x i8] c"invoke_dirty_i8_signext_fast\00"

@v19 = private constant [28 x i8] c"invoke_less_i8_signext_zext\00"

@v20 = private constant [28 x i8] c"invoke_less_i8_signext_sext\00"

@v21 = private constant [23 x i8] c"invoke_dirty_i16_plain\00"

@v22 = private constant [28 x i8] c"invoke_dirty_i16_plain_fast\00"

@v23 = private constant [27 x i8] c"invoke_less_i16_plain_zext\00"

@v24 = private constant [27 x i8] c"invoke_less_i16_plain_sext\00"

@v25 = private constant [25 x i8] c"invoke_dirty_i16_zeroext\00"

@v26 = private constant [30 x i8] c"invoke_dirty_i16_zeroext_fast\00"

@v27 = private constant [29 x i8] c"invoke_less_i16_zeroext_zext\00"

@v28 = private constant [29 x i8] c"invoke_less_i16_zeroext_sext\00"

@v29 = private constant [25 x i8] c"invoke_dirty_i16_signext\00"

@v30 = private constant [30 x i8] c"invoke_dirty_i16_signext_fast\00"

@v31 = private constant [29 x i8] c"invoke_less_i16_signext_zext\00"

@v32 = private constant [29 x i8] c"invoke_less_i16_signext_sext\00"

@v33 = private constant [26 x i8] c"invoke_double_ogt_zeroext\00"

@v34 = private constant [26 x i8] c"invoke_double_ogt_signext\00"

@v35 = private constant [26 x i8] c"invoke_double_oeq_zeroext\00"

@v36 = private constant [26 x i8] c"invoke_double_oeq_signext\00"

@v37 = private constant [26 x i8] c"invoke_double_une_zeroext\00"

@v38 = private constant [26 x i8] c"invoke_double_une_signext\00"

@v39 = private constant [27 x i8] c"invoke_tail_dirty_i8_plain\00"

@v40 = private constant [29 x i8] c"invoke_tail_dirty_i1_zeroext\00"

@v41 = private constant [30 x i8] c"invoke_tail_dirty_i16_signext\00"

@v42 = private constant [32 x i8] c"invoke_tail_less_i1_zeroext_cmp\00"

define i32 @invokes(i32 %failures) personality ptr @__gxx_personality_v0 {
entry:
  br label %i0
i0:
  %vr0 = invoke   i1 @dirty_i1_plain(i32 2052865665) to label %n0 unwind label %pad
n0:
  %vz0 = zext i1 %vr0 to i32
  %vs0 = sext i1 %vr0 to i32
  %vok0 = icmp eq i32 %vz0, 1
  %vsok0 = icmp eq i32 %vs0, -1
  %vb0 = and i1 %vok0, %vsok0
  %vf0 = call i32 @check(ptr @v0, i1 %vb0, i32 %failures)
  br label %i1
i1:
  %vr1 = invoke fastcc  i1 @dirty_i1_plain_fast(i32 2052865665) to label %n1 unwind label %pad
n1:
  %vz1 = zext i1 %vr1 to i32
  %vs1 = sext i1 %vr1 to i32
  %vok1 = icmp eq i32 %vz1, 1
  %vsok1 = icmp eq i32 %vs1, -1
  %vb1 = and i1 %vok1, %vsok1
  %vf1 = call i32 @check(ptr @v1, i1 %vb1, i32 %vf0)
  br label %i2
i2:
  %vr2 = invoke   i1 @less_i1_plain_cmp(i32 1, i32 2) to label %n2 unwind label %pad
n2:
  %vz2 = zext i1 %vr2 to i32
  %vs2 = sext i1 %vr2 to i32
  %vok2 = icmp eq i32 %vz2, 1
  %vsok2 = icmp eq i32 %vs2, -1
  %vb2 = and i1 %vok2, %vsok2
  %vf2 = call i32 @check(ptr @v2, i1 %vb2, i32 %vf1)
  br label %i3
i3:
  %vr3 = invoke  zeroext i1 @dirty_i1_zeroext(i32 2052865665) to label %n3 unwind label %pad
n3:
  %vz3 = zext i1 %vr3 to i32
  %vs3 = sext i1 %vr3 to i32
  %vok3 = icmp eq i32 %vz3, 1
  %vsok3 = icmp eq i32 %vs3, -1
  %vb3 = and i1 %vok3, %vsok3
  %vf3 = call i32 @check(ptr @v3, i1 %vb3, i32 %vf2)
  br label %i4
i4:
  %vr4 = invoke fastcc zeroext i1 @dirty_i1_zeroext_fast(i32 2052865665) to label %n4 unwind label %pad
n4:
  %vz4 = zext i1 %vr4 to i32
  %vs4 = sext i1 %vr4 to i32
  %vok4 = icmp eq i32 %vz4, 1
  %vsok4 = icmp eq i32 %vs4, -1
  %vb4 = and i1 %vok4, %vsok4
  %vf4 = call i32 @check(ptr @v4, i1 %vb4, i32 %vf3)
  br label %i5
i5:
  %vr5 = invoke  zeroext i1 @less_i1_zeroext_cmp(i32 1, i32 2) to label %n5 unwind label %pad
n5:
  %vz5 = zext i1 %vr5 to i32
  %vs5 = sext i1 %vr5 to i32
  %vok5 = icmp eq i32 %vz5, 1
  %vsok5 = icmp eq i32 %vs5, -1
  %vb5 = and i1 %vok5, %vsok5
  %vf5 = call i32 @check(ptr @v5, i1 %vb5, i32 %vf4)
  br label %i6
i6:
  %vr6 = invoke  signext i1 @dirty_i1_signext(i32 2052865665) to label %n6 unwind label %pad
n6:
  %vz6 = zext i1 %vr6 to i32
  %vs6 = sext i1 %vr6 to i32
  %vok6 = icmp eq i32 %vz6, 1
  %vsok6 = icmp eq i32 %vs6, -1
  %vb6 = and i1 %vok6, %vsok6
  %vf6 = call i32 @check(ptr @v6, i1 %vb6, i32 %vf5)
  br label %i7
i7:
  %vr7 = invoke fastcc signext i1 @dirty_i1_signext_fast(i32 2052865665) to label %n7 unwind label %pad
n7:
  %vz7 = zext i1 %vr7 to i32
  %vs7 = sext i1 %vr7 to i32
  %vok7 = icmp eq i32 %vz7, 1
  %vsok7 = icmp eq i32 %vs7, -1
  %vb7 = and i1 %vok7, %vsok7
  %vf7 = call i32 @check(ptr @v7, i1 %vb7, i32 %vf6)
  br label %i8
i8:
  %vr8 = invoke  signext i1 @less_i1_signext_cmp(i32 1, i32 2) to label %n8 unwind label %pad
n8:
  %vz8 = zext i1 %vr8 to i32
  %vs8 = sext i1 %vr8 to i32
  %vok8 = icmp eq i32 %vz8, 1
  %vsok8 = icmp eq i32 %vs8, -1
  %vb8 = and i1 %vok8, %vsok8
  %vf8 = call i32 @check(ptr @v8, i1 %vb8, i32 %vf7)
  br label %i9
i9:
  %vr9 = invoke   i8 @dirty_i8_plain(i32 2052865665) to label %n9 unwind label %pad
n9:
  %vz9 = zext i8 %vr9 to i32
  %vs9 = sext i8 %vr9 to i32
  %vok9 = icmp eq i32 %vz9, 129
  %vsok9 = icmp eq i32 %vs9, -127
  %vb9 = and i1 %vok9, %vsok9
  %vf9 = call i32 @check(ptr @v9, i1 %vb9, i32 %vf8)
  br label %i10
i10:
  %vr10 = invoke fastcc  i8 @dirty_i8_plain_fast(i32 2052865665) to label %n10 unwind label %pad
n10:
  %vz10 = zext i8 %vr10 to i32
  %vs10 = sext i8 %vr10 to i32
  %vok10 = icmp eq i32 %vz10, 129
  %vsok10 = icmp eq i32 %vs10, -127
  %vb10 = and i1 %vok10, %vsok10
  %vf10 = call i32 @check(ptr @v10, i1 %vb10, i32 %vf9)
  br label %i11
i11:
  %vr11 = invoke   i8 @less_i8_plain_zext(i32 1, i32 2) to label %n11 unwind label %pad
n11:
  %vz11 = zext i8 %vr11 to i32
  %vs11 = sext i8 %vr11 to i32
  %vok11 = icmp eq i32 %vz11, 1
  %vsok11 = icmp eq i32 %vs11, 1
  %vb11 = and i1 %vok11, %vsok11
  %vf11 = call i32 @check(ptr @v11, i1 %vb11, i32 %vf10)
  br label %i12
i12:
  %vr12 = invoke   i8 @less_i8_plain_sext(i32 1, i32 2) to label %n12 unwind label %pad
n12:
  %vz12 = zext i8 %vr12 to i32
  %vs12 = sext i8 %vr12 to i32
  %vok12 = icmp eq i32 %vz12, 255
  %vsok12 = icmp eq i32 %vs12, -1
  %vb12 = and i1 %vok12, %vsok12
  %vf12 = call i32 @check(ptr @v12, i1 %vb12, i32 %vf11)
  br label %i13
i13:
  %vr13 = invoke  zeroext i8 @dirty_i8_zeroext(i32 2052865665) to label %n13 unwind label %pad
n13:
  %vz13 = zext i8 %vr13 to i32
  %vs13 = sext i8 %vr13 to i32
  %vok13 = icmp eq i32 %vz13, 129
  %vsok13 = icmp eq i32 %vs13, -127
  %vb13 = and i1 %vok13, %vsok13
  %vf13 = call i32 @check(ptr @v13, i1 %vb13, i32 %vf12)
  br label %i14
i14:
  %vr14 = invoke fastcc zeroext i8 @dirty_i8_zeroext_fast(i32 2052865665) to label %n14 unwind label %pad
n14:
  %vz14 = zext i8 %vr14 to i32
  %vs14 = sext i8 %vr14 to i32
  %vok14 = icmp eq i32 %vz14, 129
  %vsok14 = icmp eq i32 %vs14, -127
  %vb14 = and i1 %vok14, %vsok14
  %vf14 = call i32 @check(ptr @v14, i1 %vb14, i32 %vf13)
  br label %i15
i15:
  %vr15 = invoke  zeroext i8 @less_i8_zeroext_zext(i32 1, i32 2) to label %n15 unwind label %pad
n15:
  %vz15 = zext i8 %vr15 to i32
  %vs15 = sext i8 %vr15 to i32
  %vok15 = icmp eq i32 %vz15, 1
  %vsok15 = icmp eq i32 %vs15, 1
  %vb15 = and i1 %vok15, %vsok15
  %vf15 = call i32 @check(ptr @v15, i1 %vb15, i32 %vf14)
  br label %i16
i16:
  %vr16 = invoke  zeroext i8 @less_i8_zeroext_sext(i32 1, i32 2) to label %n16 unwind label %pad
n16:
  %vz16 = zext i8 %vr16 to i32
  %vs16 = sext i8 %vr16 to i32
  %vok16 = icmp eq i32 %vz16, 255
  %vsok16 = icmp eq i32 %vs16, -1
  %vb16 = and i1 %vok16, %vsok16
  %vf16 = call i32 @check(ptr @v16, i1 %vb16, i32 %vf15)
  br label %i17
i17:
  %vr17 = invoke  signext i8 @dirty_i8_signext(i32 2052865665) to label %n17 unwind label %pad
n17:
  %vz17 = zext i8 %vr17 to i32
  %vs17 = sext i8 %vr17 to i32
  %vok17 = icmp eq i32 %vz17, 129
  %vsok17 = icmp eq i32 %vs17, -127
  %vb17 = and i1 %vok17, %vsok17
  %vf17 = call i32 @check(ptr @v17, i1 %vb17, i32 %vf16)
  br label %i18
i18:
  %vr18 = invoke fastcc signext i8 @dirty_i8_signext_fast(i32 2052865665) to label %n18 unwind label %pad
n18:
  %vz18 = zext i8 %vr18 to i32
  %vs18 = sext i8 %vr18 to i32
  %vok18 = icmp eq i32 %vz18, 129
  %vsok18 = icmp eq i32 %vs18, -127
  %vb18 = and i1 %vok18, %vsok18
  %vf18 = call i32 @check(ptr @v18, i1 %vb18, i32 %vf17)
  br label %i19
i19:
  %vr19 = invoke  signext i8 @less_i8_signext_zext(i32 1, i32 2) to label %n19 unwind label %pad
n19:
  %vz19 = zext i8 %vr19 to i32
  %vs19 = sext i8 %vr19 to i32
  %vok19 = icmp eq i32 %vz19, 1
  %vsok19 = icmp eq i32 %vs19, 1
  %vb19 = and i1 %vok19, %vsok19
  %vf19 = call i32 @check(ptr @v19, i1 %vb19, i32 %vf18)
  br label %i20
i20:
  %vr20 = invoke  signext i8 @less_i8_signext_sext(i32 1, i32 2) to label %n20 unwind label %pad
n20:
  %vz20 = zext i8 %vr20 to i32
  %vs20 = sext i8 %vr20 to i32
  %vok20 = icmp eq i32 %vz20, 255
  %vsok20 = icmp eq i32 %vs20, -1
  %vb20 = and i1 %vok20, %vsok20
  %vf20 = call i32 @check(ptr @v20, i1 %vb20, i32 %vf19)
  br label %i21
i21:
  %vr21 = invoke   i16 @dirty_i16_plain(i32 2052865665) to label %n21 unwind label %pad
n21:
  %vz21 = zext i16 %vr21 to i32
  %vs21 = sext i16 %vr21 to i32
  %vok21 = icmp eq i32 %vz21, 16001
  %vsok21 = icmp eq i32 %vs21, 16001
  %vb21 = and i1 %vok21, %vsok21
  %vf21 = call i32 @check(ptr @v21, i1 %vb21, i32 %vf20)
  br label %i22
i22:
  %vr22 = invoke fastcc  i16 @dirty_i16_plain_fast(i32 2052865665) to label %n22 unwind label %pad
n22:
  %vz22 = zext i16 %vr22 to i32
  %vs22 = sext i16 %vr22 to i32
  %vok22 = icmp eq i32 %vz22, 16001
  %vsok22 = icmp eq i32 %vs22, 16001
  %vb22 = and i1 %vok22, %vsok22
  %vf22 = call i32 @check(ptr @v22, i1 %vb22, i32 %vf21)
  br label %i23
i23:
  %vr23 = invoke   i16 @less_i16_plain_zext(i32 1, i32 2) to label %n23 unwind label %pad
n23:
  %vz23 = zext i16 %vr23 to i32
  %vs23 = sext i16 %vr23 to i32
  %vok23 = icmp eq i32 %vz23, 1
  %vsok23 = icmp eq i32 %vs23, 1
  %vb23 = and i1 %vok23, %vsok23
  %vf23 = call i32 @check(ptr @v23, i1 %vb23, i32 %vf22)
  br label %i24
i24:
  %vr24 = invoke   i16 @less_i16_plain_sext(i32 1, i32 2) to label %n24 unwind label %pad
n24:
  %vz24 = zext i16 %vr24 to i32
  %vs24 = sext i16 %vr24 to i32
  %vok24 = icmp eq i32 %vz24, 65535
  %vsok24 = icmp eq i32 %vs24, -1
  %vb24 = and i1 %vok24, %vsok24
  %vf24 = call i32 @check(ptr @v24, i1 %vb24, i32 %vf23)
  br label %i25
i25:
  %vr25 = invoke  zeroext i16 @dirty_i16_zeroext(i32 2052865665) to label %n25 unwind label %pad
n25:
  %vz25 = zext i16 %vr25 to i32
  %vs25 = sext i16 %vr25 to i32
  %vok25 = icmp eq i32 %vz25, 16001
  %vsok25 = icmp eq i32 %vs25, 16001
  %vb25 = and i1 %vok25, %vsok25
  %vf25 = call i32 @check(ptr @v25, i1 %vb25, i32 %vf24)
  br label %i26
i26:
  %vr26 = invoke fastcc zeroext i16 @dirty_i16_zeroext_fast(i32 2052865665) to label %n26 unwind label %pad
n26:
  %vz26 = zext i16 %vr26 to i32
  %vs26 = sext i16 %vr26 to i32
  %vok26 = icmp eq i32 %vz26, 16001
  %vsok26 = icmp eq i32 %vs26, 16001
  %vb26 = and i1 %vok26, %vsok26
  %vf26 = call i32 @check(ptr @v26, i1 %vb26, i32 %vf25)
  br label %i27
i27:
  %vr27 = invoke  zeroext i16 @less_i16_zeroext_zext(i32 1, i32 2) to label %n27 unwind label %pad
n27:
  %vz27 = zext i16 %vr27 to i32
  %vs27 = sext i16 %vr27 to i32
  %vok27 = icmp eq i32 %vz27, 1
  %vsok27 = icmp eq i32 %vs27, 1
  %vb27 = and i1 %vok27, %vsok27
  %vf27 = call i32 @check(ptr @v27, i1 %vb27, i32 %vf26)
  br label %i28
i28:
  %vr28 = invoke  zeroext i16 @less_i16_zeroext_sext(i32 1, i32 2) to label %n28 unwind label %pad
n28:
  %vz28 = zext i16 %vr28 to i32
  %vs28 = sext i16 %vr28 to i32
  %vok28 = icmp eq i32 %vz28, 65535
  %vsok28 = icmp eq i32 %vs28, -1
  %vb28 = and i1 %vok28, %vsok28
  %vf28 = call i32 @check(ptr @v28, i1 %vb28, i32 %vf27)
  br label %i29
i29:
  %vr29 = invoke  signext i16 @dirty_i16_signext(i32 2052865665) to label %n29 unwind label %pad
n29:
  %vz29 = zext i16 %vr29 to i32
  %vs29 = sext i16 %vr29 to i32
  %vok29 = icmp eq i32 %vz29, 16001
  %vsok29 = icmp eq i32 %vs29, 16001
  %vb29 = and i1 %vok29, %vsok29
  %vf29 = call i32 @check(ptr @v29, i1 %vb29, i32 %vf28)
  br label %i30
i30:
  %vr30 = invoke fastcc signext i16 @dirty_i16_signext_fast(i32 2052865665) to label %n30 unwind label %pad
n30:
  %vz30 = zext i16 %vr30 to i32
  %vs30 = sext i16 %vr30 to i32
  %vok30 = icmp eq i32 %vz30, 16001
  %vsok30 = icmp eq i32 %vs30, 16001
  %vb30 = and i1 %vok30, %vsok30
  %vf30 = call i32 @check(ptr @v30, i1 %vb30, i32 %vf29)
  br label %i31
i31:
  %vr31 = invoke  signext i16 @less_i16_signext_zext(i32 1, i32 2) to label %n31 unwind label %pad
n31:
  %vz31 = zext i16 %vr31 to i32
  %vs31 = sext i16 %vr31 to i32
  %vok31 = icmp eq i32 %vz31, 1
  %vsok31 = icmp eq i32 %vs31, 1
  %vb31 = and i1 %vok31, %vsok31
  %vf31 = call i32 @check(ptr @v31, i1 %vb31, i32 %vf30)
  br label %i32
i32:
  %vr32 = invoke  signext i16 @less_i16_signext_sext(i32 1, i32 2) to label %n32 unwind label %pad
n32:
  %vz32 = zext i16 %vr32 to i32
  %vs32 = sext i16 %vr32 to i32
  %vok32 = icmp eq i32 %vz32, 65535
  %vsok32 = icmp eq i32 %vs32, -1
  %vb32 = and i1 %vok32, %vsok32
  %vf32 = call i32 @check(ptr @v32, i1 %vb32, i32 %vf31)
  br label %i33
i33:
  %vr33 = invoke  zeroext i1 @double_ogt_zeroext(double 2.000000e+00, double 1.000000e+00) to label %n33 unwind label %pad
n33:
  %vz33 = zext i1 %vr33 to i32
  %vs33 = sext i1 %vr33 to i32
  %vok33 = icmp eq i32 %vz33, 1
  %vsok33 = icmp eq i32 %vs33, -1
  %vb33 = and i1 %vok33, %vsok33
  %vf33 = call i32 @check(ptr @v33, i1 %vb33, i32 %vf32)
  br label %i34
i34:
  %vr34 = invoke  signext i1 @double_ogt_signext(double 2.000000e+00, double 1.000000e+00) to label %n34 unwind label %pad
n34:
  %vz34 = zext i1 %vr34 to i32
  %vs34 = sext i1 %vr34 to i32
  %vok34 = icmp eq i32 %vz34, 1
  %vsok34 = icmp eq i32 %vs34, -1
  %vb34 = and i1 %vok34, %vsok34
  %vf34 = call i32 @check(ptr @v34, i1 %vb34, i32 %vf33)
  br label %i35
i35:
  %vr35 = invoke  zeroext i1 @double_oeq_zeroext(double 2.000000e+00, double 1.000000e+00) to label %n35 unwind label %pad
n35:
  %vz35 = zext i1 %vr35 to i32
  %vs35 = sext i1 %vr35 to i32
  %vok35 = icmp eq i32 %vz35, 0
  %vsok35 = icmp eq i32 %vs35, 0
  %vb35 = and i1 %vok35, %vsok35
  %vf35 = call i32 @check(ptr @v35, i1 %vb35, i32 %vf34)
  br label %i36
i36:
  %vr36 = invoke  signext i1 @double_oeq_signext(double 2.000000e+00, double 1.000000e+00) to label %n36 unwind label %pad
n36:
  %vz36 = zext i1 %vr36 to i32
  %vs36 = sext i1 %vr36 to i32
  %vok36 = icmp eq i32 %vz36, 0
  %vsok36 = icmp eq i32 %vs36, 0
  %vb36 = and i1 %vok36, %vsok36
  %vf36 = call i32 @check(ptr @v36, i1 %vb36, i32 %vf35)
  br label %i37
i37:
  %vr37 = invoke  zeroext i1 @double_une_zeroext(double 2.000000e+00, double 1.000000e+00) to label %n37 unwind label %pad
n37:
  %vz37 = zext i1 %vr37 to i32
  %vs37 = sext i1 %vr37 to i32
  %vok37 = icmp eq i32 %vz37, 1
  %vsok37 = icmp eq i32 %vs37, -1
  %vb37 = and i1 %vok37, %vsok37
  %vf37 = call i32 @check(ptr @v37, i1 %vb37, i32 %vf36)
  br label %i38
i38:
  %vr38 = invoke  signext i1 @double_une_signext(double 2.000000e+00, double 1.000000e+00) to label %n38 unwind label %pad
n38:
  %vz38 = zext i1 %vr38 to i32
  %vs38 = sext i1 %vr38 to i32
  %vok38 = icmp eq i32 %vz38, 1
  %vsok38 = icmp eq i32 %vs38, -1
  %vb38 = and i1 %vok38, %vsok38
  %vf38 = call i32 @check(ptr @v38, i1 %vb38, i32 %vf37)
  br label %i39
i39:
  %vr39 = invoke   i8 @tail_dirty_i8_plain(i32 2052865665) to label %n39 unwind label %pad
n39:
  %vz39 = zext i8 %vr39 to i32
  %vs39 = sext i8 %vr39 to i32
  %vok39 = icmp eq i32 %vz39, 129
  %vsok39 = icmp eq i32 %vs39, -127
  %vb39 = and i1 %vok39, %vsok39
  %vf39 = call i32 @check(ptr @v39, i1 %vb39, i32 %vf38)
  br label %i40
i40:
  %vr40 = invoke  zeroext i1 @tail_dirty_i1_zeroext(i32 2052865665) to label %n40 unwind label %pad
n40:
  %vz40 = zext i1 %vr40 to i32
  %vs40 = sext i1 %vr40 to i32
  %vok40 = icmp eq i32 %vz40, 1
  %vsok40 = icmp eq i32 %vs40, -1
  %vb40 = and i1 %vok40, %vsok40
  %vf40 = call i32 @check(ptr @v40, i1 %vb40, i32 %vf39)
  br label %i41
i41:
  %vr41 = invoke  signext i16 @tail_dirty_i16_signext(i32 2052865665) to label %n41 unwind label %pad
n41:
  %vz41 = zext i16 %vr41 to i32
  %vs41 = sext i16 %vr41 to i32
  %vok41 = icmp eq i32 %vz41, 16001
  %vsok41 = icmp eq i32 %vs41, 16001
  %vb41 = and i1 %vok41, %vsok41
  %vf41 = call i32 @check(ptr @v41, i1 %vb41, i32 %vf40)
  br label %i42
i42:
  %vr42 = invoke  zeroext i1 @tail_less_i1_zeroext_cmp(i32 1, i32 2) to label %n42 unwind label %pad
n42:
  %vz42 = zext i1 %vr42 to i32
  %vs42 = sext i1 %vr42 to i32
  %vok42 = icmp eq i32 %vz42, 1
  %vsok42 = icmp eq i32 %vs42, -1
  %vb42 = and i1 %vok42, %vsok42
  %vf42 = call i32 @check(ptr @v42, i1 %vb42, i32 %vf41)
  br label %i43
i43:
  ret i32 %vf42
pad:
  %lp = landingpad { ptr, i32 } cleanup
  ret i32 -1000
}

define i32 @main() {
  %r0 = call   i1 @dirty_i1_plain(i32 2052865665)
  %z0 = zext i1 %r0 to i32
  %x0 = sext i1 %r0 to i32
  %ok0 = icmp eq i32 %z0, 1
  %f0 = call i32 @check(ptr @s0, i1 %ok0, i32 0)
  %ok1 = icmp eq i32 %x0, -1
  %f1 = call i32 @check(ptr @s1, i1 %ok1, i32 %f0)
  %r2 = call   i1 @dirty_i1_plain(i32 305430529)
  %z2 = zext i1 %r2 to i32
  %x2 = sext i1 %r2 to i32
  %ok2 = icmp eq i32 %z2, 1
  %f2 = call i32 @check(ptr @s2, i1 %ok2, i32 %f1)
  %ok3 = icmp eq i32 %x2, -1
  %f3 = call i32 @check(ptr @s3, i1 %ok3, i32 %f2)
  %r4 = call   i1 @dirty_i1_plain(i32 2052865664)
  %z4 = zext i1 %r4 to i32
  %x4 = sext i1 %r4 to i32
  %ok4 = icmp eq i32 %z4, 0
  %f4 = call i32 @check(ptr @s4, i1 %ok4, i32 %f3)
  %ok5 = icmp eq i32 %x4, 0
  %f5 = call i32 @check(ptr @s5, i1 %ok5, i32 %f4)
  %r6 = call fastcc  i1 @dirty_i1_plain_fast(i32 2052865665)
  %z6 = zext i1 %r6 to i32
  %x6 = sext i1 %r6 to i32
  %ok6 = icmp eq i32 %z6, 1
  %f6 = call i32 @check(ptr @s6, i1 %ok6, i32 %f5)
  %ok7 = icmp eq i32 %x6, -1
  %f7 = call i32 @check(ptr @s7, i1 %ok7, i32 %f6)
  %r8 = call fastcc  i1 @dirty_i1_plain_fast(i32 305430529)
  %z8 = zext i1 %r8 to i32
  %x8 = sext i1 %r8 to i32
  %ok8 = icmp eq i32 %z8, 1
  %f8 = call i32 @check(ptr @s8, i1 %ok8, i32 %f7)
  %ok9 = icmp eq i32 %x8, -1
  %f9 = call i32 @check(ptr @s9, i1 %ok9, i32 %f8)
  %r10 = call fastcc  i1 @dirty_i1_plain_fast(i32 2052865664)
  %z10 = zext i1 %r10 to i32
  %x10 = sext i1 %r10 to i32
  %ok10 = icmp eq i32 %z10, 0
  %f10 = call i32 @check(ptr @s10, i1 %ok10, i32 %f9)
  %ok11 = icmp eq i32 %x10, 0
  %f11 = call i32 @check(ptr @s11, i1 %ok11, i32 %f10)
  %r12 = call   i1 @less_i1_plain_cmp(i32 1, i32 2)
  %z12 = zext i1 %r12 to i32
  %x12 = sext i1 %r12 to i32
  %ok12 = icmp eq i32 %z12, 1
  %f12 = call i32 @check(ptr @s12, i1 %ok12, i32 %f11)
  %ok13 = icmp eq i32 %x12, -1
  %f13 = call i32 @check(ptr @s13, i1 %ok13, i32 %f12)
  %r14 = call   i1 @less_i1_plain_cmp(i32 2, i32 1)
  %z14 = zext i1 %r14 to i32
  %x14 = sext i1 %r14 to i32
  %ok14 = icmp eq i32 %z14, 0
  %f14 = call i32 @check(ptr @s14, i1 %ok14, i32 %f13)
  %ok15 = icmp eq i32 %x14, 0
  %f15 = call i32 @check(ptr @s15, i1 %ok15, i32 %f14)
  %r16 = call  zeroext i1 @dirty_i1_zeroext(i32 2052865665)
  %z16 = zext i1 %r16 to i32
  %x16 = sext i1 %r16 to i32
  %ok16 = icmp eq i32 %z16, 1
  %f16 = call i32 @check(ptr @s16, i1 %ok16, i32 %f15)
  %ok17 = icmp eq i32 %x16, -1
  %f17 = call i32 @check(ptr @s17, i1 %ok17, i32 %f16)
  %r18 = call  zeroext i1 @dirty_i1_zeroext(i32 305430529)
  %z18 = zext i1 %r18 to i32
  %x18 = sext i1 %r18 to i32
  %ok18 = icmp eq i32 %z18, 1
  %f18 = call i32 @check(ptr @s18, i1 %ok18, i32 %f17)
  %ok19 = icmp eq i32 %x18, -1
  %f19 = call i32 @check(ptr @s19, i1 %ok19, i32 %f18)
  %r20 = call  zeroext i1 @dirty_i1_zeroext(i32 2052865664)
  %z20 = zext i1 %r20 to i32
  %x20 = sext i1 %r20 to i32
  %ok20 = icmp eq i32 %z20, 0
  %f20 = call i32 @check(ptr @s20, i1 %ok20, i32 %f19)
  %ok21 = icmp eq i32 %x20, 0
  %f21 = call i32 @check(ptr @s21, i1 %ok21, i32 %f20)
  %r22 = call fastcc zeroext i1 @dirty_i1_zeroext_fast(i32 2052865665)
  %z22 = zext i1 %r22 to i32
  %x22 = sext i1 %r22 to i32
  %ok22 = icmp eq i32 %z22, 1
  %f22 = call i32 @check(ptr @s22, i1 %ok22, i32 %f21)
  %ok23 = icmp eq i32 %x22, -1
  %f23 = call i32 @check(ptr @s23, i1 %ok23, i32 %f22)
  %r24 = call fastcc zeroext i1 @dirty_i1_zeroext_fast(i32 305430529)
  %z24 = zext i1 %r24 to i32
  %x24 = sext i1 %r24 to i32
  %ok24 = icmp eq i32 %z24, 1
  %f24 = call i32 @check(ptr @s24, i1 %ok24, i32 %f23)
  %ok25 = icmp eq i32 %x24, -1
  %f25 = call i32 @check(ptr @s25, i1 %ok25, i32 %f24)
  %r26 = call fastcc zeroext i1 @dirty_i1_zeroext_fast(i32 2052865664)
  %z26 = zext i1 %r26 to i32
  %x26 = sext i1 %r26 to i32
  %ok26 = icmp eq i32 %z26, 0
  %f26 = call i32 @check(ptr @s26, i1 %ok26, i32 %f25)
  %ok27 = icmp eq i32 %x26, 0
  %f27 = call i32 @check(ptr @s27, i1 %ok27, i32 %f26)
  %r28 = call  zeroext i1 @less_i1_zeroext_cmp(i32 1, i32 2)
  %z28 = zext i1 %r28 to i32
  %x28 = sext i1 %r28 to i32
  %ok28 = icmp eq i32 %z28, 1
  %f28 = call i32 @check(ptr @s28, i1 %ok28, i32 %f27)
  %ok29 = icmp eq i32 %x28, -1
  %f29 = call i32 @check(ptr @s29, i1 %ok29, i32 %f28)
  %r30 = call  zeroext i1 @less_i1_zeroext_cmp(i32 2, i32 1)
  %z30 = zext i1 %r30 to i32
  %x30 = sext i1 %r30 to i32
  %ok30 = icmp eq i32 %z30, 0
  %f30 = call i32 @check(ptr @s30, i1 %ok30, i32 %f29)
  %ok31 = icmp eq i32 %x30, 0
  %f31 = call i32 @check(ptr @s31, i1 %ok31, i32 %f30)
  %r32 = call  signext i1 @dirty_i1_signext(i32 2052865665)
  %z32 = zext i1 %r32 to i32
  %x32 = sext i1 %r32 to i32
  %ok32 = icmp eq i32 %z32, 1
  %f32 = call i32 @check(ptr @s32, i1 %ok32, i32 %f31)
  %ok33 = icmp eq i32 %x32, -1
  %f33 = call i32 @check(ptr @s33, i1 %ok33, i32 %f32)
  %r34 = call  signext i1 @dirty_i1_signext(i32 305430529)
  %z34 = zext i1 %r34 to i32
  %x34 = sext i1 %r34 to i32
  %ok34 = icmp eq i32 %z34, 1
  %f34 = call i32 @check(ptr @s34, i1 %ok34, i32 %f33)
  %ok35 = icmp eq i32 %x34, -1
  %f35 = call i32 @check(ptr @s35, i1 %ok35, i32 %f34)
  %r36 = call  signext i1 @dirty_i1_signext(i32 2052865664)
  %z36 = zext i1 %r36 to i32
  %x36 = sext i1 %r36 to i32
  %ok36 = icmp eq i32 %z36, 0
  %f36 = call i32 @check(ptr @s36, i1 %ok36, i32 %f35)
  %ok37 = icmp eq i32 %x36, 0
  %f37 = call i32 @check(ptr @s37, i1 %ok37, i32 %f36)
  %r38 = call fastcc signext i1 @dirty_i1_signext_fast(i32 2052865665)
  %z38 = zext i1 %r38 to i32
  %x38 = sext i1 %r38 to i32
  %ok38 = icmp eq i32 %z38, 1
  %f38 = call i32 @check(ptr @s38, i1 %ok38, i32 %f37)
  %ok39 = icmp eq i32 %x38, -1
  %f39 = call i32 @check(ptr @s39, i1 %ok39, i32 %f38)
  %r40 = call fastcc signext i1 @dirty_i1_signext_fast(i32 305430529)
  %z40 = zext i1 %r40 to i32
  %x40 = sext i1 %r40 to i32
  %ok40 = icmp eq i32 %z40, 1
  %f40 = call i32 @check(ptr @s40, i1 %ok40, i32 %f39)
  %ok41 = icmp eq i32 %x40, -1
  %f41 = call i32 @check(ptr @s41, i1 %ok41, i32 %f40)
  %r42 = call fastcc signext i1 @dirty_i1_signext_fast(i32 2052865664)
  %z42 = zext i1 %r42 to i32
  %x42 = sext i1 %r42 to i32
  %ok42 = icmp eq i32 %z42, 0
  %f42 = call i32 @check(ptr @s42, i1 %ok42, i32 %f41)
  %ok43 = icmp eq i32 %x42, 0
  %f43 = call i32 @check(ptr @s43, i1 %ok43, i32 %f42)
  %r44 = call  signext i1 @less_i1_signext_cmp(i32 1, i32 2)
  %z44 = zext i1 %r44 to i32
  %x44 = sext i1 %r44 to i32
  %ok44 = icmp eq i32 %z44, 1
  %f44 = call i32 @check(ptr @s44, i1 %ok44, i32 %f43)
  %ok45 = icmp eq i32 %x44, -1
  %f45 = call i32 @check(ptr @s45, i1 %ok45, i32 %f44)
  %r46 = call  signext i1 @less_i1_signext_cmp(i32 2, i32 1)
  %z46 = zext i1 %r46 to i32
  %x46 = sext i1 %r46 to i32
  %ok46 = icmp eq i32 %z46, 0
  %f46 = call i32 @check(ptr @s46, i1 %ok46, i32 %f45)
  %ok47 = icmp eq i32 %x46, 0
  %f47 = call i32 @check(ptr @s47, i1 %ok47, i32 %f46)
  %r48 = call   i8 @dirty_i8_plain(i32 2052865665)
  %z48 = zext i8 %r48 to i32
  %x48 = sext i8 %r48 to i32
  %ok48 = icmp eq i32 %z48, 129
  %f48 = call i32 @check(ptr @s48, i1 %ok48, i32 %f47)
  %ok49 = icmp eq i32 %x48, -127
  %f49 = call i32 @check(ptr @s49, i1 %ok49, i32 %f48)
  %r50 = call   i8 @dirty_i8_plain(i32 305430529)
  %z50 = zext i8 %r50 to i32
  %x50 = sext i8 %r50 to i32
  %ok50 = icmp eq i32 %z50, 1
  %f50 = call i32 @check(ptr @s50, i1 %ok50, i32 %f49)
  %ok51 = icmp eq i32 %x50, 1
  %f51 = call i32 @check(ptr @s51, i1 %ok51, i32 %f50)
  %r52 = call   i8 @dirty_i8_plain(i32 2052865664)
  %z52 = zext i8 %r52 to i32
  %x52 = sext i8 %r52 to i32
  %ok52 = icmp eq i32 %z52, 128
  %f52 = call i32 @check(ptr @s52, i1 %ok52, i32 %f51)
  %ok53 = icmp eq i32 %x52, -128
  %f53 = call i32 @check(ptr @s53, i1 %ok53, i32 %f52)
  %r54 = call fastcc  i8 @dirty_i8_plain_fast(i32 2052865665)
  %z54 = zext i8 %r54 to i32
  %x54 = sext i8 %r54 to i32
  %ok54 = icmp eq i32 %z54, 129
  %f54 = call i32 @check(ptr @s54, i1 %ok54, i32 %f53)
  %ok55 = icmp eq i32 %x54, -127
  %f55 = call i32 @check(ptr @s55, i1 %ok55, i32 %f54)
  %r56 = call fastcc  i8 @dirty_i8_plain_fast(i32 305430529)
  %z56 = zext i8 %r56 to i32
  %x56 = sext i8 %r56 to i32
  %ok56 = icmp eq i32 %z56, 1
  %f56 = call i32 @check(ptr @s56, i1 %ok56, i32 %f55)
  %ok57 = icmp eq i32 %x56, 1
  %f57 = call i32 @check(ptr @s57, i1 %ok57, i32 %f56)
  %r58 = call fastcc  i8 @dirty_i8_plain_fast(i32 2052865664)
  %z58 = zext i8 %r58 to i32
  %x58 = sext i8 %r58 to i32
  %ok58 = icmp eq i32 %z58, 128
  %f58 = call i32 @check(ptr @s58, i1 %ok58, i32 %f57)
  %ok59 = icmp eq i32 %x58, -128
  %f59 = call i32 @check(ptr @s59, i1 %ok59, i32 %f58)
  %r60 = call   i8 @less_i8_plain_zext(i32 1, i32 2)
  %z60 = zext i8 %r60 to i32
  %x60 = sext i8 %r60 to i32
  %ok60 = icmp eq i32 %z60, 1
  %f60 = call i32 @check(ptr @s60, i1 %ok60, i32 %f59)
  %ok61 = icmp eq i32 %x60, 1
  %f61 = call i32 @check(ptr @s61, i1 %ok61, i32 %f60)
  %r62 = call   i8 @less_i8_plain_zext(i32 2, i32 1)
  %z62 = zext i8 %r62 to i32
  %x62 = sext i8 %r62 to i32
  %ok62 = icmp eq i32 %z62, 0
  %f62 = call i32 @check(ptr @s62, i1 %ok62, i32 %f61)
  %ok63 = icmp eq i32 %x62, 0
  %f63 = call i32 @check(ptr @s63, i1 %ok63, i32 %f62)
  %r64 = call   i8 @less_i8_plain_sext(i32 1, i32 2)
  %z64 = zext i8 %r64 to i32
  %x64 = sext i8 %r64 to i32
  %ok64 = icmp eq i32 %z64, 255
  %f64 = call i32 @check(ptr @s64, i1 %ok64, i32 %f63)
  %ok65 = icmp eq i32 %x64, -1
  %f65 = call i32 @check(ptr @s65, i1 %ok65, i32 %f64)
  %r66 = call   i8 @less_i8_plain_sext(i32 2, i32 1)
  %z66 = zext i8 %r66 to i32
  %x66 = sext i8 %r66 to i32
  %ok66 = icmp eq i32 %z66, 0
  %f66 = call i32 @check(ptr @s66, i1 %ok66, i32 %f65)
  %ok67 = icmp eq i32 %x66, 0
  %f67 = call i32 @check(ptr @s67, i1 %ok67, i32 %f66)
  %r68 = call  zeroext i8 @dirty_i8_zeroext(i32 2052865665)
  %z68 = zext i8 %r68 to i32
  %x68 = sext i8 %r68 to i32
  %ok68 = icmp eq i32 %z68, 129
  %f68 = call i32 @check(ptr @s68, i1 %ok68, i32 %f67)
  %ok69 = icmp eq i32 %x68, -127
  %f69 = call i32 @check(ptr @s69, i1 %ok69, i32 %f68)
  %r70 = call  zeroext i8 @dirty_i8_zeroext(i32 305430529)
  %z70 = zext i8 %r70 to i32
  %x70 = sext i8 %r70 to i32
  %ok70 = icmp eq i32 %z70, 1
  %f70 = call i32 @check(ptr @s70, i1 %ok70, i32 %f69)
  %ok71 = icmp eq i32 %x70, 1
  %f71 = call i32 @check(ptr @s71, i1 %ok71, i32 %f70)
  %r72 = call  zeroext i8 @dirty_i8_zeroext(i32 2052865664)
  %z72 = zext i8 %r72 to i32
  %x72 = sext i8 %r72 to i32
  %ok72 = icmp eq i32 %z72, 128
  %f72 = call i32 @check(ptr @s72, i1 %ok72, i32 %f71)
  %ok73 = icmp eq i32 %x72, -128
  %f73 = call i32 @check(ptr @s73, i1 %ok73, i32 %f72)
  %r74 = call fastcc zeroext i8 @dirty_i8_zeroext_fast(i32 2052865665)
  %z74 = zext i8 %r74 to i32
  %x74 = sext i8 %r74 to i32
  %ok74 = icmp eq i32 %z74, 129
  %f74 = call i32 @check(ptr @s74, i1 %ok74, i32 %f73)
  %ok75 = icmp eq i32 %x74, -127
  %f75 = call i32 @check(ptr @s75, i1 %ok75, i32 %f74)
  %r76 = call fastcc zeroext i8 @dirty_i8_zeroext_fast(i32 305430529)
  %z76 = zext i8 %r76 to i32
  %x76 = sext i8 %r76 to i32
  %ok76 = icmp eq i32 %z76, 1
  %f76 = call i32 @check(ptr @s76, i1 %ok76, i32 %f75)
  %ok77 = icmp eq i32 %x76, 1
  %f77 = call i32 @check(ptr @s77, i1 %ok77, i32 %f76)
  %r78 = call fastcc zeroext i8 @dirty_i8_zeroext_fast(i32 2052865664)
  %z78 = zext i8 %r78 to i32
  %x78 = sext i8 %r78 to i32
  %ok78 = icmp eq i32 %z78, 128
  %f78 = call i32 @check(ptr @s78, i1 %ok78, i32 %f77)
  %ok79 = icmp eq i32 %x78, -128
  %f79 = call i32 @check(ptr @s79, i1 %ok79, i32 %f78)
  %r80 = call  zeroext i8 @less_i8_zeroext_zext(i32 1, i32 2)
  %z80 = zext i8 %r80 to i32
  %x80 = sext i8 %r80 to i32
  %ok80 = icmp eq i32 %z80, 1
  %f80 = call i32 @check(ptr @s80, i1 %ok80, i32 %f79)
  %ok81 = icmp eq i32 %x80, 1
  %f81 = call i32 @check(ptr @s81, i1 %ok81, i32 %f80)
  %r82 = call  zeroext i8 @less_i8_zeroext_zext(i32 2, i32 1)
  %z82 = zext i8 %r82 to i32
  %x82 = sext i8 %r82 to i32
  %ok82 = icmp eq i32 %z82, 0
  %f82 = call i32 @check(ptr @s82, i1 %ok82, i32 %f81)
  %ok83 = icmp eq i32 %x82, 0
  %f83 = call i32 @check(ptr @s83, i1 %ok83, i32 %f82)
  %r84 = call  zeroext i8 @less_i8_zeroext_sext(i32 1, i32 2)
  %z84 = zext i8 %r84 to i32
  %x84 = sext i8 %r84 to i32
  %ok84 = icmp eq i32 %z84, 255
  %f84 = call i32 @check(ptr @s84, i1 %ok84, i32 %f83)
  %ok85 = icmp eq i32 %x84, -1
  %f85 = call i32 @check(ptr @s85, i1 %ok85, i32 %f84)
  %r86 = call  zeroext i8 @less_i8_zeroext_sext(i32 2, i32 1)
  %z86 = zext i8 %r86 to i32
  %x86 = sext i8 %r86 to i32
  %ok86 = icmp eq i32 %z86, 0
  %f86 = call i32 @check(ptr @s86, i1 %ok86, i32 %f85)
  %ok87 = icmp eq i32 %x86, 0
  %f87 = call i32 @check(ptr @s87, i1 %ok87, i32 %f86)
  %r88 = call  signext i8 @dirty_i8_signext(i32 2052865665)
  %z88 = zext i8 %r88 to i32
  %x88 = sext i8 %r88 to i32
  %ok88 = icmp eq i32 %z88, 129
  %f88 = call i32 @check(ptr @s88, i1 %ok88, i32 %f87)
  %ok89 = icmp eq i32 %x88, -127
  %f89 = call i32 @check(ptr @s89, i1 %ok89, i32 %f88)
  %r90 = call  signext i8 @dirty_i8_signext(i32 305430529)
  %z90 = zext i8 %r90 to i32
  %x90 = sext i8 %r90 to i32
  %ok90 = icmp eq i32 %z90, 1
  %f90 = call i32 @check(ptr @s90, i1 %ok90, i32 %f89)
  %ok91 = icmp eq i32 %x90, 1
  %f91 = call i32 @check(ptr @s91, i1 %ok91, i32 %f90)
  %r92 = call  signext i8 @dirty_i8_signext(i32 2052865664)
  %z92 = zext i8 %r92 to i32
  %x92 = sext i8 %r92 to i32
  %ok92 = icmp eq i32 %z92, 128
  %f92 = call i32 @check(ptr @s92, i1 %ok92, i32 %f91)
  %ok93 = icmp eq i32 %x92, -128
  %f93 = call i32 @check(ptr @s93, i1 %ok93, i32 %f92)
  %r94 = call fastcc signext i8 @dirty_i8_signext_fast(i32 2052865665)
  %z94 = zext i8 %r94 to i32
  %x94 = sext i8 %r94 to i32
  %ok94 = icmp eq i32 %z94, 129
  %f94 = call i32 @check(ptr @s94, i1 %ok94, i32 %f93)
  %ok95 = icmp eq i32 %x94, -127
  %f95 = call i32 @check(ptr @s95, i1 %ok95, i32 %f94)
  %r96 = call fastcc signext i8 @dirty_i8_signext_fast(i32 305430529)
  %z96 = zext i8 %r96 to i32
  %x96 = sext i8 %r96 to i32
  %ok96 = icmp eq i32 %z96, 1
  %f96 = call i32 @check(ptr @s96, i1 %ok96, i32 %f95)
  %ok97 = icmp eq i32 %x96, 1
  %f97 = call i32 @check(ptr @s97, i1 %ok97, i32 %f96)
  %r98 = call fastcc signext i8 @dirty_i8_signext_fast(i32 2052865664)
  %z98 = zext i8 %r98 to i32
  %x98 = sext i8 %r98 to i32
  %ok98 = icmp eq i32 %z98, 128
  %f98 = call i32 @check(ptr @s98, i1 %ok98, i32 %f97)
  %ok99 = icmp eq i32 %x98, -128
  %f99 = call i32 @check(ptr @s99, i1 %ok99, i32 %f98)
  %r100 = call  signext i8 @less_i8_signext_zext(i32 1, i32 2)
  %z100 = zext i8 %r100 to i32
  %x100 = sext i8 %r100 to i32
  %ok100 = icmp eq i32 %z100, 1
  %f100 = call i32 @check(ptr @s100, i1 %ok100, i32 %f99)
  %ok101 = icmp eq i32 %x100, 1
  %f101 = call i32 @check(ptr @s101, i1 %ok101, i32 %f100)
  %r102 = call  signext i8 @less_i8_signext_zext(i32 2, i32 1)
  %z102 = zext i8 %r102 to i32
  %x102 = sext i8 %r102 to i32
  %ok102 = icmp eq i32 %z102, 0
  %f102 = call i32 @check(ptr @s102, i1 %ok102, i32 %f101)
  %ok103 = icmp eq i32 %x102, 0
  %f103 = call i32 @check(ptr @s103, i1 %ok103, i32 %f102)
  %r104 = call  signext i8 @less_i8_signext_sext(i32 1, i32 2)
  %z104 = zext i8 %r104 to i32
  %x104 = sext i8 %r104 to i32
  %ok104 = icmp eq i32 %z104, 255
  %f104 = call i32 @check(ptr @s104, i1 %ok104, i32 %f103)
  %ok105 = icmp eq i32 %x104, -1
  %f105 = call i32 @check(ptr @s105, i1 %ok105, i32 %f104)
  %r106 = call  signext i8 @less_i8_signext_sext(i32 2, i32 1)
  %z106 = zext i8 %r106 to i32
  %x106 = sext i8 %r106 to i32
  %ok106 = icmp eq i32 %z106, 0
  %f106 = call i32 @check(ptr @s106, i1 %ok106, i32 %f105)
  %ok107 = icmp eq i32 %x106, 0
  %f107 = call i32 @check(ptr @s107, i1 %ok107, i32 %f106)
  %r108 = call   i16 @dirty_i16_plain(i32 2052865665)
  %z108 = zext i16 %r108 to i32
  %x108 = sext i16 %r108 to i32
  %ok108 = icmp eq i32 %z108, 16001
  %f108 = call i32 @check(ptr @s108, i1 %ok108, i32 %f107)
  %ok109 = icmp eq i32 %x108, 16001
  %f109 = call i32 @check(ptr @s109, i1 %ok109, i32 %f108)
  %r110 = call   i16 @dirty_i16_plain(i32 305430529)
  %z110 = zext i16 %r110 to i32
  %x110 = sext i16 %r110 to i32
  %ok110 = icmp eq i32 %z110, 32769
  %f110 = call i32 @check(ptr @s110, i1 %ok110, i32 %f109)
  %ok111 = icmp eq i32 %x110, -32767
  %f111 = call i32 @check(ptr @s111, i1 %ok111, i32 %f110)
  %r112 = call   i16 @dirty_i16_plain(i32 2052865664)
  %z112 = zext i16 %r112 to i32
  %x112 = sext i16 %r112 to i32
  %ok112 = icmp eq i32 %z112, 16000
  %f112 = call i32 @check(ptr @s112, i1 %ok112, i32 %f111)
  %ok113 = icmp eq i32 %x112, 16000
  %f113 = call i32 @check(ptr @s113, i1 %ok113, i32 %f112)
  %r114 = call fastcc  i16 @dirty_i16_plain_fast(i32 2052865665)
  %z114 = zext i16 %r114 to i32
  %x114 = sext i16 %r114 to i32
  %ok114 = icmp eq i32 %z114, 16001
  %f114 = call i32 @check(ptr @s114, i1 %ok114, i32 %f113)
  %ok115 = icmp eq i32 %x114, 16001
  %f115 = call i32 @check(ptr @s115, i1 %ok115, i32 %f114)
  %r116 = call fastcc  i16 @dirty_i16_plain_fast(i32 305430529)
  %z116 = zext i16 %r116 to i32
  %x116 = sext i16 %r116 to i32
  %ok116 = icmp eq i32 %z116, 32769
  %f116 = call i32 @check(ptr @s116, i1 %ok116, i32 %f115)
  %ok117 = icmp eq i32 %x116, -32767
  %f117 = call i32 @check(ptr @s117, i1 %ok117, i32 %f116)
  %r118 = call fastcc  i16 @dirty_i16_plain_fast(i32 2052865664)
  %z118 = zext i16 %r118 to i32
  %x118 = sext i16 %r118 to i32
  %ok118 = icmp eq i32 %z118, 16000
  %f118 = call i32 @check(ptr @s118, i1 %ok118, i32 %f117)
  %ok119 = icmp eq i32 %x118, 16000
  %f119 = call i32 @check(ptr @s119, i1 %ok119, i32 %f118)
  %r120 = call   i16 @less_i16_plain_zext(i32 1, i32 2)
  %z120 = zext i16 %r120 to i32
  %x120 = sext i16 %r120 to i32
  %ok120 = icmp eq i32 %z120, 1
  %f120 = call i32 @check(ptr @s120, i1 %ok120, i32 %f119)
  %ok121 = icmp eq i32 %x120, 1
  %f121 = call i32 @check(ptr @s121, i1 %ok121, i32 %f120)
  %r122 = call   i16 @less_i16_plain_zext(i32 2, i32 1)
  %z122 = zext i16 %r122 to i32
  %x122 = sext i16 %r122 to i32
  %ok122 = icmp eq i32 %z122, 0
  %f122 = call i32 @check(ptr @s122, i1 %ok122, i32 %f121)
  %ok123 = icmp eq i32 %x122, 0
  %f123 = call i32 @check(ptr @s123, i1 %ok123, i32 %f122)
  %r124 = call   i16 @less_i16_plain_sext(i32 1, i32 2)
  %z124 = zext i16 %r124 to i32
  %x124 = sext i16 %r124 to i32
  %ok124 = icmp eq i32 %z124, 65535
  %f124 = call i32 @check(ptr @s124, i1 %ok124, i32 %f123)
  %ok125 = icmp eq i32 %x124, -1
  %f125 = call i32 @check(ptr @s125, i1 %ok125, i32 %f124)
  %r126 = call   i16 @less_i16_plain_sext(i32 2, i32 1)
  %z126 = zext i16 %r126 to i32
  %x126 = sext i16 %r126 to i32
  %ok126 = icmp eq i32 %z126, 0
  %f126 = call i32 @check(ptr @s126, i1 %ok126, i32 %f125)
  %ok127 = icmp eq i32 %x126, 0
  %f127 = call i32 @check(ptr @s127, i1 %ok127, i32 %f126)
  %r128 = call  zeroext i16 @dirty_i16_zeroext(i32 2052865665)
  %z128 = zext i16 %r128 to i32
  %x128 = sext i16 %r128 to i32
  %ok128 = icmp eq i32 %z128, 16001
  %f128 = call i32 @check(ptr @s128, i1 %ok128, i32 %f127)
  %ok129 = icmp eq i32 %x128, 16001
  %f129 = call i32 @check(ptr @s129, i1 %ok129, i32 %f128)
  %r130 = call  zeroext i16 @dirty_i16_zeroext(i32 305430529)
  %z130 = zext i16 %r130 to i32
  %x130 = sext i16 %r130 to i32
  %ok130 = icmp eq i32 %z130, 32769
  %f130 = call i32 @check(ptr @s130, i1 %ok130, i32 %f129)
  %ok131 = icmp eq i32 %x130, -32767
  %f131 = call i32 @check(ptr @s131, i1 %ok131, i32 %f130)
  %r132 = call  zeroext i16 @dirty_i16_zeroext(i32 2052865664)
  %z132 = zext i16 %r132 to i32
  %x132 = sext i16 %r132 to i32
  %ok132 = icmp eq i32 %z132, 16000
  %f132 = call i32 @check(ptr @s132, i1 %ok132, i32 %f131)
  %ok133 = icmp eq i32 %x132, 16000
  %f133 = call i32 @check(ptr @s133, i1 %ok133, i32 %f132)
  %r134 = call fastcc zeroext i16 @dirty_i16_zeroext_fast(i32 2052865665)
  %z134 = zext i16 %r134 to i32
  %x134 = sext i16 %r134 to i32
  %ok134 = icmp eq i32 %z134, 16001
  %f134 = call i32 @check(ptr @s134, i1 %ok134, i32 %f133)
  %ok135 = icmp eq i32 %x134, 16001
  %f135 = call i32 @check(ptr @s135, i1 %ok135, i32 %f134)
  %r136 = call fastcc zeroext i16 @dirty_i16_zeroext_fast(i32 305430529)
  %z136 = zext i16 %r136 to i32
  %x136 = sext i16 %r136 to i32
  %ok136 = icmp eq i32 %z136, 32769
  %f136 = call i32 @check(ptr @s136, i1 %ok136, i32 %f135)
  %ok137 = icmp eq i32 %x136, -32767
  %f137 = call i32 @check(ptr @s137, i1 %ok137, i32 %f136)
  %r138 = call fastcc zeroext i16 @dirty_i16_zeroext_fast(i32 2052865664)
  %z138 = zext i16 %r138 to i32
  %x138 = sext i16 %r138 to i32
  %ok138 = icmp eq i32 %z138, 16000
  %f138 = call i32 @check(ptr @s138, i1 %ok138, i32 %f137)
  %ok139 = icmp eq i32 %x138, 16000
  %f139 = call i32 @check(ptr @s139, i1 %ok139, i32 %f138)
  %r140 = call  zeroext i16 @less_i16_zeroext_zext(i32 1, i32 2)
  %z140 = zext i16 %r140 to i32
  %x140 = sext i16 %r140 to i32
  %ok140 = icmp eq i32 %z140, 1
  %f140 = call i32 @check(ptr @s140, i1 %ok140, i32 %f139)
  %ok141 = icmp eq i32 %x140, 1
  %f141 = call i32 @check(ptr @s141, i1 %ok141, i32 %f140)
  %r142 = call  zeroext i16 @less_i16_zeroext_zext(i32 2, i32 1)
  %z142 = zext i16 %r142 to i32
  %x142 = sext i16 %r142 to i32
  %ok142 = icmp eq i32 %z142, 0
  %f142 = call i32 @check(ptr @s142, i1 %ok142, i32 %f141)
  %ok143 = icmp eq i32 %x142, 0
  %f143 = call i32 @check(ptr @s143, i1 %ok143, i32 %f142)
  %r144 = call  zeroext i16 @less_i16_zeroext_sext(i32 1, i32 2)
  %z144 = zext i16 %r144 to i32
  %x144 = sext i16 %r144 to i32
  %ok144 = icmp eq i32 %z144, 65535
  %f144 = call i32 @check(ptr @s144, i1 %ok144, i32 %f143)
  %ok145 = icmp eq i32 %x144, -1
  %f145 = call i32 @check(ptr @s145, i1 %ok145, i32 %f144)
  %r146 = call  zeroext i16 @less_i16_zeroext_sext(i32 2, i32 1)
  %z146 = zext i16 %r146 to i32
  %x146 = sext i16 %r146 to i32
  %ok146 = icmp eq i32 %z146, 0
  %f146 = call i32 @check(ptr @s146, i1 %ok146, i32 %f145)
  %ok147 = icmp eq i32 %x146, 0
  %f147 = call i32 @check(ptr @s147, i1 %ok147, i32 %f146)
  %r148 = call  signext i16 @dirty_i16_signext(i32 2052865665)
  %z148 = zext i16 %r148 to i32
  %x148 = sext i16 %r148 to i32
  %ok148 = icmp eq i32 %z148, 16001
  %f148 = call i32 @check(ptr @s148, i1 %ok148, i32 %f147)
  %ok149 = icmp eq i32 %x148, 16001
  %f149 = call i32 @check(ptr @s149, i1 %ok149, i32 %f148)
  %r150 = call  signext i16 @dirty_i16_signext(i32 305430529)
  %z150 = zext i16 %r150 to i32
  %x150 = sext i16 %r150 to i32
  %ok150 = icmp eq i32 %z150, 32769
  %f150 = call i32 @check(ptr @s150, i1 %ok150, i32 %f149)
  %ok151 = icmp eq i32 %x150, -32767
  %f151 = call i32 @check(ptr @s151, i1 %ok151, i32 %f150)
  %r152 = call  signext i16 @dirty_i16_signext(i32 2052865664)
  %z152 = zext i16 %r152 to i32
  %x152 = sext i16 %r152 to i32
  %ok152 = icmp eq i32 %z152, 16000
  %f152 = call i32 @check(ptr @s152, i1 %ok152, i32 %f151)
  %ok153 = icmp eq i32 %x152, 16000
  %f153 = call i32 @check(ptr @s153, i1 %ok153, i32 %f152)
  %r154 = call fastcc signext i16 @dirty_i16_signext_fast(i32 2052865665)
  %z154 = zext i16 %r154 to i32
  %x154 = sext i16 %r154 to i32
  %ok154 = icmp eq i32 %z154, 16001
  %f154 = call i32 @check(ptr @s154, i1 %ok154, i32 %f153)
  %ok155 = icmp eq i32 %x154, 16001
  %f155 = call i32 @check(ptr @s155, i1 %ok155, i32 %f154)
  %r156 = call fastcc signext i16 @dirty_i16_signext_fast(i32 305430529)
  %z156 = zext i16 %r156 to i32
  %x156 = sext i16 %r156 to i32
  %ok156 = icmp eq i32 %z156, 32769
  %f156 = call i32 @check(ptr @s156, i1 %ok156, i32 %f155)
  %ok157 = icmp eq i32 %x156, -32767
  %f157 = call i32 @check(ptr @s157, i1 %ok157, i32 %f156)
  %r158 = call fastcc signext i16 @dirty_i16_signext_fast(i32 2052865664)
  %z158 = zext i16 %r158 to i32
  %x158 = sext i16 %r158 to i32
  %ok158 = icmp eq i32 %z158, 16000
  %f158 = call i32 @check(ptr @s158, i1 %ok158, i32 %f157)
  %ok159 = icmp eq i32 %x158, 16000
  %f159 = call i32 @check(ptr @s159, i1 %ok159, i32 %f158)
  %r160 = call  signext i16 @less_i16_signext_zext(i32 1, i32 2)
  %z160 = zext i16 %r160 to i32
  %x160 = sext i16 %r160 to i32
  %ok160 = icmp eq i32 %z160, 1
  %f160 = call i32 @check(ptr @s160, i1 %ok160, i32 %f159)
  %ok161 = icmp eq i32 %x160, 1
  %f161 = call i32 @check(ptr @s161, i1 %ok161, i32 %f160)
  %r162 = call  signext i16 @less_i16_signext_zext(i32 2, i32 1)
  %z162 = zext i16 %r162 to i32
  %x162 = sext i16 %r162 to i32
  %ok162 = icmp eq i32 %z162, 0
  %f162 = call i32 @check(ptr @s162, i1 %ok162, i32 %f161)
  %ok163 = icmp eq i32 %x162, 0
  %f163 = call i32 @check(ptr @s163, i1 %ok163, i32 %f162)
  %r164 = call  signext i16 @less_i16_signext_sext(i32 1, i32 2)
  %z164 = zext i16 %r164 to i32
  %x164 = sext i16 %r164 to i32
  %ok164 = icmp eq i32 %z164, 65535
  %f164 = call i32 @check(ptr @s164, i1 %ok164, i32 %f163)
  %ok165 = icmp eq i32 %x164, -1
  %f165 = call i32 @check(ptr @s165, i1 %ok165, i32 %f164)
  %r166 = call  signext i16 @less_i16_signext_sext(i32 2, i32 1)
  %z166 = zext i16 %r166 to i32
  %x166 = sext i16 %r166 to i32
  %ok166 = icmp eq i32 %z166, 0
  %f166 = call i32 @check(ptr @s166, i1 %ok166, i32 %f165)
  %ok167 = icmp eq i32 %x166, 0
  %f167 = call i32 @check(ptr @s167, i1 %ok167, i32 %f166)
  %r168 = call  zeroext i1 @double_ogt_zeroext(double 2.000000e+00, double 1.000000e+00)
  %z168 = zext i1 %r168 to i32
  %x168 = sext i1 %r168 to i32
  %ok168 = icmp eq i32 %z168, 1
  %f168 = call i32 @check(ptr @s168, i1 %ok168, i32 %f167)
  %ok169 = icmp eq i32 %x168, -1
  %f169 = call i32 @check(ptr @s169, i1 %ok169, i32 %f168)
  %r170 = call  zeroext i1 @double_ogt_zeroext(double 1.000000e+00, double 2.000000e+00)
  %z170 = zext i1 %r170 to i32
  %x170 = sext i1 %r170 to i32
  %ok170 = icmp eq i32 %z170, 0
  %f170 = call i32 @check(ptr @s170, i1 %ok170, i32 %f169)
  %ok171 = icmp eq i32 %x170, 0
  %f171 = call i32 @check(ptr @s171, i1 %ok171, i32 %f170)
  %r172 = call  zeroext i1 @double_ogt_zeroext(double 1.500000e+00, double 1.500000e+00)
  %z172 = zext i1 %r172 to i32
  %x172 = sext i1 %r172 to i32
  %ok172 = icmp eq i32 %z172, 0
  %f172 = call i32 @check(ptr @s172, i1 %ok172, i32 %f171)
  %ok173 = icmp eq i32 %x172, 0
  %f173 = call i32 @check(ptr @s173, i1 %ok173, i32 %f172)
  %r174 = call  signext i1 @double_ogt_signext(double 2.000000e+00, double 1.000000e+00)
  %z174 = zext i1 %r174 to i32
  %x174 = sext i1 %r174 to i32
  %ok174 = icmp eq i32 %z174, 1
  %f174 = call i32 @check(ptr @s174, i1 %ok174, i32 %f173)
  %ok175 = icmp eq i32 %x174, -1
  %f175 = call i32 @check(ptr @s175, i1 %ok175, i32 %f174)
  %r176 = call  signext i1 @double_ogt_signext(double 1.000000e+00, double 2.000000e+00)
  %z176 = zext i1 %r176 to i32
  %x176 = sext i1 %r176 to i32
  %ok176 = icmp eq i32 %z176, 0
  %f176 = call i32 @check(ptr @s176, i1 %ok176, i32 %f175)
  %ok177 = icmp eq i32 %x176, 0
  %f177 = call i32 @check(ptr @s177, i1 %ok177, i32 %f176)
  %r178 = call  signext i1 @double_ogt_signext(double 1.500000e+00, double 1.500000e+00)
  %z178 = zext i1 %r178 to i32
  %x178 = sext i1 %r178 to i32
  %ok178 = icmp eq i32 %z178, 0
  %f178 = call i32 @check(ptr @s178, i1 %ok178, i32 %f177)
  %ok179 = icmp eq i32 %x178, 0
  %f179 = call i32 @check(ptr @s179, i1 %ok179, i32 %f178)
  %r180 = call  zeroext i1 @double_oeq_zeroext(double 2.000000e+00, double 1.000000e+00)
  %z180 = zext i1 %r180 to i32
  %x180 = sext i1 %r180 to i32
  %ok180 = icmp eq i32 %z180, 0
  %f180 = call i32 @check(ptr @s180, i1 %ok180, i32 %f179)
  %ok181 = icmp eq i32 %x180, 0
  %f181 = call i32 @check(ptr @s181, i1 %ok181, i32 %f180)
  %r182 = call  zeroext i1 @double_oeq_zeroext(double 1.000000e+00, double 2.000000e+00)
  %z182 = zext i1 %r182 to i32
  %x182 = sext i1 %r182 to i32
  %ok182 = icmp eq i32 %z182, 0
  %f182 = call i32 @check(ptr @s182, i1 %ok182, i32 %f181)
  %ok183 = icmp eq i32 %x182, 0
  %f183 = call i32 @check(ptr @s183, i1 %ok183, i32 %f182)
  %r184 = call  zeroext i1 @double_oeq_zeroext(double 1.500000e+00, double 1.500000e+00)
  %z184 = zext i1 %r184 to i32
  %x184 = sext i1 %r184 to i32
  %ok184 = icmp eq i32 %z184, 1
  %f184 = call i32 @check(ptr @s184, i1 %ok184, i32 %f183)
  %ok185 = icmp eq i32 %x184, -1
  %f185 = call i32 @check(ptr @s185, i1 %ok185, i32 %f184)
  %r186 = call  signext i1 @double_oeq_signext(double 2.000000e+00, double 1.000000e+00)
  %z186 = zext i1 %r186 to i32
  %x186 = sext i1 %r186 to i32
  %ok186 = icmp eq i32 %z186, 0
  %f186 = call i32 @check(ptr @s186, i1 %ok186, i32 %f185)
  %ok187 = icmp eq i32 %x186, 0
  %f187 = call i32 @check(ptr @s187, i1 %ok187, i32 %f186)
  %r188 = call  signext i1 @double_oeq_signext(double 1.000000e+00, double 2.000000e+00)
  %z188 = zext i1 %r188 to i32
  %x188 = sext i1 %r188 to i32
  %ok188 = icmp eq i32 %z188, 0
  %f188 = call i32 @check(ptr @s188, i1 %ok188, i32 %f187)
  %ok189 = icmp eq i32 %x188, 0
  %f189 = call i32 @check(ptr @s189, i1 %ok189, i32 %f188)
  %r190 = call  signext i1 @double_oeq_signext(double 1.500000e+00, double 1.500000e+00)
  %z190 = zext i1 %r190 to i32
  %x190 = sext i1 %r190 to i32
  %ok190 = icmp eq i32 %z190, 1
  %f190 = call i32 @check(ptr @s190, i1 %ok190, i32 %f189)
  %ok191 = icmp eq i32 %x190, -1
  %f191 = call i32 @check(ptr @s191, i1 %ok191, i32 %f190)
  %r192 = call  zeroext i1 @double_une_zeroext(double 2.000000e+00, double 1.000000e+00)
  %z192 = zext i1 %r192 to i32
  %x192 = sext i1 %r192 to i32
  %ok192 = icmp eq i32 %z192, 1
  %f192 = call i32 @check(ptr @s192, i1 %ok192, i32 %f191)
  %ok193 = icmp eq i32 %x192, -1
  %f193 = call i32 @check(ptr @s193, i1 %ok193, i32 %f192)
  %r194 = call  zeroext i1 @double_une_zeroext(double 1.000000e+00, double 2.000000e+00)
  %z194 = zext i1 %r194 to i32
  %x194 = sext i1 %r194 to i32
  %ok194 = icmp eq i32 %z194, 1
  %f194 = call i32 @check(ptr @s194, i1 %ok194, i32 %f193)
  %ok195 = icmp eq i32 %x194, -1
  %f195 = call i32 @check(ptr @s195, i1 %ok195, i32 %f194)
  %r196 = call  zeroext i1 @double_une_zeroext(double 1.500000e+00, double 1.500000e+00)
  %z196 = zext i1 %r196 to i32
  %x196 = sext i1 %r196 to i32
  %ok196 = icmp eq i32 %z196, 0
  %f196 = call i32 @check(ptr @s196, i1 %ok196, i32 %f195)
  %ok197 = icmp eq i32 %x196, 0
  %f197 = call i32 @check(ptr @s197, i1 %ok197, i32 %f196)
  %r198 = call  signext i1 @double_une_signext(double 2.000000e+00, double 1.000000e+00)
  %z198 = zext i1 %r198 to i32
  %x198 = sext i1 %r198 to i32
  %ok198 = icmp eq i32 %z198, 1
  %f198 = call i32 @check(ptr @s198, i1 %ok198, i32 %f197)
  %ok199 = icmp eq i32 %x198, -1
  %f199 = call i32 @check(ptr @s199, i1 %ok199, i32 %f198)
  %r200 = call  signext i1 @double_une_signext(double 1.000000e+00, double 2.000000e+00)
  %z200 = zext i1 %r200 to i32
  %x200 = sext i1 %r200 to i32
  %ok200 = icmp eq i32 %z200, 1
  %f200 = call i32 @check(ptr @s200, i1 %ok200, i32 %f199)
  %ok201 = icmp eq i32 %x200, -1
  %f201 = call i32 @check(ptr @s201, i1 %ok201, i32 %f200)
  %r202 = call  signext i1 @double_une_signext(double 1.500000e+00, double 1.500000e+00)
  %z202 = zext i1 %r202 to i32
  %x202 = sext i1 %r202 to i32
  %ok202 = icmp eq i32 %z202, 0
  %f202 = call i32 @check(ptr @s202, i1 %ok202, i32 %f201)
  %ok203 = icmp eq i32 %x202, 0
  %f203 = call i32 @check(ptr @s203, i1 %ok203, i32 %f202)
  %r204 = call   i8 @tail_dirty_i8_plain(i32 2052865665)
  %z204 = zext i8 %r204 to i32
  %x204 = sext i8 %r204 to i32
  %ok204 = icmp eq i32 %z204, 129
  %f204 = call i32 @check(ptr @s204, i1 %ok204, i32 %f203)
  %ok205 = icmp eq i32 %x204, -127
  %f205 = call i32 @check(ptr @s205, i1 %ok205, i32 %f204)
  %r206 = call   i8 @tail_dirty_i8_plain(i32 305430529)
  %z206 = zext i8 %r206 to i32
  %x206 = sext i8 %r206 to i32
  %ok206 = icmp eq i32 %z206, 1
  %f206 = call i32 @check(ptr @s206, i1 %ok206, i32 %f205)
  %ok207 = icmp eq i32 %x206, 1
  %f207 = call i32 @check(ptr @s207, i1 %ok207, i32 %f206)
  %r208 = call   i8 @tail_dirty_i8_plain(i32 2052865664)
  %z208 = zext i8 %r208 to i32
  %x208 = sext i8 %r208 to i32
  %ok208 = icmp eq i32 %z208, 128
  %f208 = call i32 @check(ptr @s208, i1 %ok208, i32 %f207)
  %ok209 = icmp eq i32 %x208, -128
  %f209 = call i32 @check(ptr @s209, i1 %ok209, i32 %f208)
  %r210 = call  zeroext i1 @tail_dirty_i1_zeroext(i32 2052865665)
  %z210 = zext i1 %r210 to i32
  %x210 = sext i1 %r210 to i32
  %ok210 = icmp eq i32 %z210, 1
  %f210 = call i32 @check(ptr @s210, i1 %ok210, i32 %f209)
  %ok211 = icmp eq i32 %x210, -1
  %f211 = call i32 @check(ptr @s211, i1 %ok211, i32 %f210)
  %r212 = call  zeroext i1 @tail_dirty_i1_zeroext(i32 305430529)
  %z212 = zext i1 %r212 to i32
  %x212 = sext i1 %r212 to i32
  %ok212 = icmp eq i32 %z212, 1
  %f212 = call i32 @check(ptr @s212, i1 %ok212, i32 %f211)
  %ok213 = icmp eq i32 %x212, -1
  %f213 = call i32 @check(ptr @s213, i1 %ok213, i32 %f212)
  %r214 = call  zeroext i1 @tail_dirty_i1_zeroext(i32 2052865664)
  %z214 = zext i1 %r214 to i32
  %x214 = sext i1 %r214 to i32
  %ok214 = icmp eq i32 %z214, 0
  %f214 = call i32 @check(ptr @s214, i1 %ok214, i32 %f213)
  %ok215 = icmp eq i32 %x214, 0
  %f215 = call i32 @check(ptr @s215, i1 %ok215, i32 %f214)
  %r216 = call  signext i16 @tail_dirty_i16_signext(i32 2052865665)
  %z216 = zext i16 %r216 to i32
  %x216 = sext i16 %r216 to i32
  %ok216 = icmp eq i32 %z216, 16001
  %f216 = call i32 @check(ptr @s216, i1 %ok216, i32 %f215)
  %ok217 = icmp eq i32 %x216, 16001
  %f217 = call i32 @check(ptr @s217, i1 %ok217, i32 %f216)
  %r218 = call  signext i16 @tail_dirty_i16_signext(i32 305430529)
  %z218 = zext i16 %r218 to i32
  %x218 = sext i16 %r218 to i32
  %ok218 = icmp eq i32 %z218, 32769
  %f218 = call i32 @check(ptr @s218, i1 %ok218, i32 %f217)
  %ok219 = icmp eq i32 %x218, -32767
  %f219 = call i32 @check(ptr @s219, i1 %ok219, i32 %f218)
  %r220 = call  signext i16 @tail_dirty_i16_signext(i32 2052865664)
  %z220 = zext i16 %r220 to i32
  %x220 = sext i16 %r220 to i32
  %ok220 = icmp eq i32 %z220, 16000
  %f220 = call i32 @check(ptr @s220, i1 %ok220, i32 %f219)
  %ok221 = icmp eq i32 %x220, 16000
  %f221 = call i32 @check(ptr @s221, i1 %ok221, i32 %f220)
  %r222 = call  zeroext i1 @tail_less_i1_zeroext_cmp(i32 1, i32 2)
  %z222 = zext i1 %r222 to i32
  %x222 = sext i1 %r222 to i32
  %ok222 = icmp eq i32 %z222, 1
  %f222 = call i32 @check(ptr @s222, i1 %ok222, i32 %f221)
  %ok223 = icmp eq i32 %x222, -1
  %f223 = call i32 @check(ptr @s223, i1 %ok223, i32 %f222)
  %r224 = call  zeroext i1 @tail_less_i1_zeroext_cmp(i32 2, i32 1)
  %z224 = zext i1 %r224 to i32
  %x224 = sext i1 %r224 to i32
  %ok224 = icmp eq i32 %z224, 0
  %f224 = call i32 @check(ptr @s224, i1 %ok224, i32 %f223)
  %ok225 = icmp eq i32 %x224, 0
  %f225 = call i32 @check(ptr @s225, i1 %ok225, i32 %f224)
  %all = call i32 @invokes(i32 %f225)
  ret i32 %all
}
