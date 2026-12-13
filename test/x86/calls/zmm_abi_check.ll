; The checker of zmm_abi.ll: each function on fixed operands against what
; llc's build of it computes, and the ext_* functions it calls; the exit
; status is the number of failures.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare <16 x i32> @sub_i32(<16 x i32>, <16 x i32>) #0
declare <8 x double> @fdiv_double(<8 x double>, <8 x double>) #0
declare <64 x i8> @add_i8(<64 x i8>, <64 x i8>) #0
declare <32 x half> @fma_half(<32 x half>, <32 x half>, <32 x half>) #0
declare <16 x i32> @call_i32(<16 x i32>, <16 x i32>) #0
declare <8 x double> @call_double(<8 x double>, <8 x double>) #0
declare <64 x i8> @call_i8(<64 x i8>, <64 x i8>) #0
declare <32 x i16> @insert1_i16(<32 x i16>, i16) #0
declare <64 x i8> @insertv_i8(<64 x i8>, i8, i64) #0
declare <16 x float> @phi_float(<16 x float>, ptr, i1) #0
declare <8 x i64> @select_one_i64(<8 x i64>, <8 x i64>, i1) #0
declare <64 x i8> @select_i8(<64 x i8>, <64 x i8>, <64 x i1>) #0
declare <16 x i32> @select_i32(<16 x i32>, <16 x i32>, <16 x i1>) #0
declare <8 x i64> @select_i64(<8 x i64>, <8 x i64>, <8 x i1>) #0
declare <64 x i8> @select_bits_i8(<64 x i8>, <64 x i8>, i64) #0
declare <32 x i16> @zext_i8_i16(<32 x i8>) #0
declare <16 x i16> @trunc_i32_i16(<16 x i32>) #0
declare <16 x i32> @shcat_i32(<8 x i32>, <8 x i32>) #0
declare <32 x i8> @shhi_i8(<64 x i8>, <64 x i8>) #0
declare <64 x i8> @mul_i8(<64 x i8>, <64 x i8>) #0
declare <64 x i8> @shl3_i8(<64 x i8>) #0
declare <16 x i32> @bswap_i32(<16 x i32>) #0
declare <64 x i8> @bitreverse_i8(<64 x i8>) #0
declare <32 x i16> @ctpop_i16(<32 x i16>) #0
declare i8 @redumax_i8(<64 x i8>) #0
declare i16 @redadd_i16(<32 x i16>) #0
declare <16 x i32> @uadd_sat_i32(<16 x i32>, <16 x i32>) #0
declare <64 x i8> @shrand2_i8(<64 x i8>, <64 x i8>) #0
declare <2 x i1> @mask_2(<2 x i1>, <2 x i1>) #0
declare <4 x i1> @mask_4(<4 x i1>, <4 x i1>) #0
declare <8 x i1> @mask_8(<8 x i1>, <8 x i1>) #0
declare <16 x i1> @mask_16(<16 x i1>, <16 x i1>) #0
declare <32 x i1> @mask_32(<32 x i1>, <32 x i1>) #0
declare <64 x i1> @mask_64(<64 x i1>, <64 x i1>) #0
declare i32 @memcmp(ptr, ptr, i64)
declare i32 @puts(ptr)

@failures = internal global i32 0
@float.0 = private constant [64 x i8] c"\00\00\80>\00\00\A8\C0\00\00 @\00\00\08\C1\00\00\F8\C0\00\00\E0@\00\00\E0\C0\00\00\C0?\00\00\08A\00\00\04\C1\00\00\C0@\00\00P\C0\00\00\10\C1\00\00\E8\C0\00\00p@\00\00P@"
@double.0 = private constant [64 x i8] c"\00\00\00\00\00\00\D0?\00\00\00\00\00\00\15\C0\00\00\00\00\00\00\04@\00\00\00\00\00\00!\C0\00\00\00\00\00\00\1F\C0\00\00\00\00\00\00\1C@\00\00\00\00\00\00\1C\C0\00\00\00\00\00\00\F8?"
@half.0 = private constant [64 x i8] c"\004@\C5\00A@\C8\C0\C7\00G\00\C7\00>@H \C8\00F\80\C2\80\C8@\C7\80C\80B\00\C8\00\C1@\C7\80G\00C \C8\00H@\C6\00\C2@H \C8 H@H\00A@\C8\00\C2"
@int.0 = private constant [64 x i8] c"\B0\D7\EC\0B>\97\81\8E\CB\96\C4\DB\AD\BE\17\22\96\D5#JB\B2Lk\A4\E6\ED$\ECcj\8A\C0\A1'\1EXf'\928\AA\F8NX\05m\8F/\A8\ED\D0\94\BA\97\AE\8B\15D.\E2\DBa\1A"
@float.1 = private constant [64 x i8] c"\00\00\08A\00\00\04A\00\00\80\C0\00\00\E0?\00\00\E0\C0\00\00\F0@\00\00\00\C1\00\00\00A\00\00\04\C1\00\00\1CA\00\00`\C0\00\00\B8@\00\00\E0@\00\00`@\00\00\00\00\00\00\98@"
@double.1 = private constant [64 x i8] c"\00\00\00\00\00\00!@\00\00\00\00\00\80 @\00\00\00\00\00\00\10\C0\00\00\00\00\00\00\FC?\00\00\00\00\00\00\1C\C0\00\00\00\00\00\00\1E@\00\00\00\00\00\00 \C0\00\00\00\00\00\00 @"
@half.1 = private constant [64 x i8] c"@H H\00\C4\00?\00\C7\80G\00\C8\00H \C8\E0H\00\C3\C0E\00G\00C\00\00\C0D@H\80D\00>\00\B8\80\C0@\C4\80\C0\80\C7 H\00\B8\C0F\C0E\00:@D\00\BC\A0H"
@int.1 = private constant [64 x i8] c"8\BD\EC\FA\CEJ\BD\12\10\8F9\1E\BC\07\0E\83\E8\18\0Ak\D4\F4:*\FF\FC\D3\C1.\F8\90WUu\E8&\E2\CB\EA\EE\82\AF,}il\F4k\97|\09\0A\F4\E1F\F6\D01\10\AB\86\EF\DE\13"
@half.2 = private constant [64 x i8] c"\C0G H\00\00\00:\00<\80H\C0E@H\80D\00\C8@\C7\00\BE\00E\00\C8 \C8\00\B4 H@D\00\BC\80@\00<\C0\C8\C0D\00=\C0\C4\C0H\80\C6\C0E \C8\80\C2\00\BC\00\C6"
@int.2 = private constant [64 x i8] c"\E6a\05\BD\83\AFc?P\9F\DCe\9CG\15d\D2w\B4\EA\B0\82\15\DF<\10\1B\7F\E7\F9\A0\14\1A\FB\96*\02\F2\FDrv(\D2f\11\18\A8\8C\1Fw GYq%\E2~\97\0D#\D9R\BC\D1"

@want.sub_i32 = private constant [64 x i8] c"x\1A\00\11pL\C4{\BB\07\8B\BD\F1\B6\09\9F\AE\BC\19\DFn\BD\11A\A5\E9\19c\BEk\D92k,?\F7v\9A<\A3\B6\FA\CB\D1\EF\98x#\98+\E4\C6\A0\D8P\B8\BB\E33\83\5C\EC\82\06"
@want.fdiv_double = private constant [64 x i8] c"\1E\1E\1E\1E\1E\1E\9E?]t\D1E\17]\E4\BF\00\00\00\00\00\00\E4\BF\DB\B6m\DB\B6m\13\C0n\DB\B6m\DB\B6\F1?\DE\DD\DD\DD\DD\DD\ED?\00\00\00\00\00\00\EC?\00\00\00\00\00\00\C8?"
@want.add_i8 = private constant [64 x i8] c"\E8\94\D8\05\0C\E1>\A0\DB%\FD\F9i\C5%\A5~\ED-\B5\16\A6\86\95\A3\E2\C0\E5\1A[\FA\E1\15\16\0FD:1\11\80\BAY$\CB\C1qa\FA\C6$\F6\DA\88\9B\DD\A4[FT\D9h\CA?-"
@want.fma_half = private constant [64 x i8] c"\F0Hb\D0\00\C9\10\CB\E8R\B0S\B8S M\1A\D4\87\D5\10\CF\0C\CD@\D3,\D0 \C8\98Kx\D3\00\C7\F0\C9\00\BE\E0\C6dN\A0\CA\04R`\CF@E\C6\D3\A6R\80\BF`G\80G8\D0"
@want.call_i32 = private constant [64 x i8] c"8\BD\EC\FA\CEJ\BD\12\10\8F9\1E\BC\07\0E\83\E8\18\0Ak\D4\F4:*\FF\FC\D3\C1.\F8\90WUu\E8&\E2\CB\EA\EE\82\AF,}il\F4k\97|\09\0A\F4\E1F\F6\D01\10\AB\86\EF\DE\13"
@want.call_double = private constant [64 x i8] c"\00\00\00\00\00\00!@\00\00\00\00\00\80 @\00\00\00\00\00\00\10\C0\00\00\00\00\00\00\FC?\00\00\00\00\00\00\1C\C0\00\00\00\00\00\00\1E@\00\00\00\00\00\00 \C0\00\00\00\00\00\00 @"
@want.call_i8 = private constant [64 x i8] c"8\BD\EC\FA\CEJ\BD\12\10\8F9\1E\BC\07\0E\83\E8\18\0Ak\D4\F4:*\FF\FC\D3\C1.\F8\90WUu\E8&\E2\CB\EA\EE\82\AF,}il\F4k\97|\09\0A\F4\E1F\F6\D01\10\AB\86\EF\DE\13"
@want.insert1_i16 = private constant [64 x i8] c"\B0\D78\BD>\97\81\8E\CB\96\C4\DB\AD\BE\17\22\96\D5#JB\B2Lk\A4\E6\ED$\ECcj\8A\C0\A1'\1EXf'\928\AA\F8NX\05m\8F/\A8\ED\D0\94\BA\97\AE\8B\15D.\E2\DBa\1A"
@want.insertv_i8 = private constant [64 x i8] c"\B0\D7\EC\0B>8\81\8E\CB\96\C4\DB\AD\BE\17\22\96\D5#JB\B2Lk\A4\E6\ED$\ECcj\8A\C0\A1'\1EXf'\928\AA\F8NX\05m\8F/\A8\ED\D0\94\BA\97\AE\8B\15D.\E2\DBa\1A"
@want.phi_float = private constant [64 x i8] c"\00\00\08A\00\00\04A\00\00\80\C0\00\00\E0?\00\00\E0\C0\00\00\F0@\00\00\00\C1\00\00\00A\00\00\04\C1\00\00\1CA\00\00`\C0\00\00\B8@\00\00\E0@\00\00`@\00\00\00\00\00\00\98@"
@want.select_one_i64 = private constant [64 x i8] c"\B0\D7\EC\0B>\97\81\8E\CB\96\C4\DB\AD\BE\17\22\96\D5#JB\B2Lk\A4\E6\ED$\ECcj\8A\C0\A1'\1EXf'\928\AA\F8NX\05m\8F/\A8\ED\D0\94\BA\97\AE\8B\15D.\E2\DBa\1A"
@want.select_i8 = private constant [64 x i8] c"8\D7\EC\FA\CE\97\81\8E\CB\8F9\1E\BC\BE\17\83\96\18#k\D4\F4:*\A4\FC\ED$\ECc\90\8A\C0\A1\E8&\E2\CB\EA\928\AA\F8Ni\05\F4\8F/\A8\09\0A\F4\BA\97\F6\8B\15D.\E2\DB\DE\13"
@want.select_i32 = private constant [64 x i8] c"8\BD\EC\FA>\97\81\8E\CB\96\C4\DB\BC\07\0E\83\E8\18\0AkB\B2Lk\A4\E6\ED$\ECcj\8A\C0\A1'\1E\E2\CB\EA\EE\82\AF,}il\F4k\97|\09\0A\94\BA\97\AE\8B\15D.\86\EF\DE\13"
@want.select_i64 = private constant [64 x i8] c"8\BD\EC\FA\CEJ\BD\12\CB\96\C4\DB\AD\BE\17\22\96\D5#JB\B2Lk\FF\FC\D3\C1.\F8\90WUu\E8&\E2\CB\EA\EE8\AA\F8NX\05m\8F/\A8\ED\D0\94\BA\97\AE\8B\15D.\E2\DBa\1A"
@want.select_bits_i8 = private constant [64 x i8] c"8\D7\EC\FA\CE\97\81\8E\CB\8F9\1E\BC\BE\17\83\96\18#k\D4\F4:*\A4\FC\ED$\ECc\90\8A\C0\A1\E8&\E2\CB\EA\928\AA\F8Ni\05\F4\8F/\A8\09\0A\F4\BA\97\F6\8B\15D.\E2\DB\DE\13"
@want.zext_i8_i16 = private constant [64 x i8] c"\B0\00\D7\00\EC\00\0B\00>\00\97\00\81\00\8E\00\CB\00\96\00\C4\00\DB\00\AD\00\BE\00\17\00\22\00\96\00\D5\00#\00J\00B\00\B2\00L\00k\00\A4\00\E6\00\ED\00$\00\EC\00c\00j\00\8A\00"
@want.trunc_i32_i16 = private constant [32 x i8] c"\B0\D7>\97\CB\96\AD\BE\96\D5B\B2\A4\E6\ECc\C0\A1Xf8\AAX\05/\A8\94\BA\8B\15\E2\DB"
@want.shcat_i32 = private constant [64 x i8] c"\B0\D7\EC\0B>\97\81\8E\CB\96\C4\DB\AD\BE\17\22\96\D5#JB\B2Lk\A4\E6\ED$\ECcj\8A8\BD\EC\FA\CEJ\BD\12\10\8F9\1E\BC\07\0E\83\E8\18\0Ak\D4\F4:*\FF\FC\D3\C1.\F8\90W"
@want.shhi_i8 = private constant [32 x i8] c"\C0\A1'\1EXf'\928\AA\F8NX\05m\8F/\A8\ED\D0\94\BA\97\AE\8B\15D.\E2\DBa\1A"
@want.mul_i8 = private constant [64 x i8] c"\80\BB\90\BE\E4\A6=\FC\B0\CA\A4\AA\0C2Bf\F0\F8^\EE\A8\A88\8E\5ChW$h\E8\A0\E6\C0\95Xt\B0\E2\A6\BCp6\A0\16\18\1C\E4\C5\B9`U \10zJ4\F0\05@\BALu\1E\EE"
@want.shl3_i8 = private constant [64 x i8] c"\80\B8`X\F0\B8\08pX\B0 \D8h\F0\B8\10\B0\A8\18P\10\90`X 0h `\18PP\00\088\F0\C008\90\C0P\C0p\C0(hxx@h\80\A0\D0\B8pX\A8 p\10\D8\08\D0"
@want.bswap_i32 = private constant [64 x i8] c"\0B\EC\D7\B0\8E\81\97>\DB\C4\96\CB\22\17\BE\ADJ#\D5\96kL\B2B$\ED\E6\A4\8Ajc\EC\1E'\A1\C0\92'fXN\F8\AA8\8Fm\05X\D0\ED\A8/\AE\97\BA\94.D\15\8B\1Aa\DB\E2"
@want.bitreverse_i8 = private constant [64 x i8] c"\0D\EB7\D0|\E9\81q\D3i#\DB\B5}\E8Di\AB\C4RBM2\D6%g\B7$7\C6VQ\03\85\E4x\1Af\E4I\1CU\1Fr\1A\A0\B6\F1\F4\15\B7\0B)]\E9u\D1\A8\22tG\DB\86X"
@want.ctpop_i16 = private constant [64 x i8] c"\09\00\08\00\0A\00\06\00\09\00\09\00\0B\00\06\00\09\00\06\00\06\00\08\00\08\00\08\00\09\00\07\00\05\00\08\00\07\00\07\00\07\00\09\00\05\00\0A\00\08\00\09\00\08\00\0A\00\07\00\06\00\0A\00\06\00"
@want.redumax_i8 = private constant [1 x i8] c"\F8"
@want.redadd_i16 = private constant [2 x i8] c"\90\F6"
@want.uadd_sat_i32 = private constant [64 x i8] c"\FF\FF\FF\FF\0C\E2>\A1\DB%\FE\F9i\C6%\A5~\EE-\B5\16\A7\87\95\A3\E3\C1\E6\1A\5C\FB\E1\15\17\10E\FF\FF\FF\FF\BAY%\CC\C1qa\FB\C6$\F7\DA\FF\FF\FF\FF[GT\D9h\CB@."
@want.shrand2_i8 = private constant [64 x i8] c"8\B2\97\BD\D09\97c\FC#|\92\C4\F8\8B8\8E/\18l\92\0A\C1/f\17\F8\F4\F4\10\CB\F41m\D4}\B0\FFf\C4\07\1E\F88f\1E*\10\F4\FCXl\E8kJcB\E88j\C1\C4\86D"
@want.mask_2 = private constant [1 x i8] c"\00"
@want.mask_4 = private constant [1 x i8] c"\08"
@want.mask_8 = private constant [1 x i8] c"\B8"
@want.mask_16 = private constant [2 x i8] c"\B8\FF"
@want.mask_32 = private constant [4 x i8] c"\B8\FF\EC\FB"
@want.mask_64 = private constant [8 x i8] c"\B8\FF\EC\FB\FE\DF\BD\9E"

@name.sub_i32 = private constant [8 x i8] c"sub_i32\00"
@name.fdiv_double = private constant [12 x i8] c"fdiv_double\00"
@name.add_i8 = private constant [7 x i8] c"add_i8\00"
@name.fma_half = private constant [9 x i8] c"fma_half\00"
@name.call_i32 = private constant [9 x i8] c"call_i32\00"
@name.call_double = private constant [12 x i8] c"call_double\00"
@name.call_i8 = private constant [8 x i8] c"call_i8\00"
@name.insert1_i16 = private constant [12 x i8] c"insert1_i16\00"
@name.insertv_i8 = private constant [11 x i8] c"insertv_i8\00"
@name.phi_float = private constant [10 x i8] c"phi_float\00"
@name.select_one_i64 = private constant [15 x i8] c"select_one_i64\00"
@name.select_i8 = private constant [10 x i8] c"select_i8\00"
@name.select_i32 = private constant [11 x i8] c"select_i32\00"
@name.select_i64 = private constant [11 x i8] c"select_i64\00"
@name.select_bits_i8 = private constant [15 x i8] c"select_bits_i8\00"
@name.zext_i8_i16 = private constant [12 x i8] c"zext_i8_i16\00"
@name.trunc_i32_i16 = private constant [14 x i8] c"trunc_i32_i16\00"
@name.shcat_i32 = private constant [10 x i8] c"shcat_i32\00"
@name.shhi_i8 = private constant [8 x i8] c"shhi_i8\00"
@name.mul_i8 = private constant [7 x i8] c"mul_i8\00"
@name.shl3_i8 = private constant [8 x i8] c"shl3_i8\00"
@name.bswap_i32 = private constant [10 x i8] c"bswap_i32\00"
@name.bitreverse_i8 = private constant [14 x i8] c"bitreverse_i8\00"
@name.ctpop_i16 = private constant [10 x i8] c"ctpop_i16\00"
@name.redumax_i8 = private constant [11 x i8] c"redumax_i8\00"
@name.redadd_i16 = private constant [11 x i8] c"redadd_i16\00"
@name.uadd_sat_i32 = private constant [13 x i8] c"uadd_sat_i32\00"
@name.shrand2_i8 = private constant [11 x i8] c"shrand2_i8\00"
@name.mask_2 = private constant [7 x i8] c"mask_2\00"
@name.mask_4 = private constant [7 x i8] c"mask_4\00"
@name.mask_8 = private constant [7 x i8] c"mask_8\00"
@name.mask_16 = private constant [8 x i8] c"mask_16\00"
@name.mask_32 = private constant [8 x i8] c"mask_32\00"
@name.mask_64 = private constant [8 x i8] c"mask_64\00"

define <16 x i32> @ext_i32(<16 x i32> %a, <16 x i32> %b) #0 {
  %r = sub <16 x i32> %a, %b
  ret <16 x i32> %r
}

define <8 x double> @ext_double(<8 x double> %a, <8 x double> %b) #0 {
  %r = fsub <8 x double> %a, %b
  ret <8 x double> %r
}

define <64 x i8> @ext_i8(<64 x i8> %a, <64 x i8> %b) #0 {
  %r = sub <64 x i8> %a, %b
  ret <64 x i8> %r
}

define <2 x i1> @ext_mask2(<2 x i1> %a, <2 x i1> %b) #0 {
  %n = xor <2 x i1> %b, splat (i1 true)
  %r = and <2 x i1> %a, %n
  ret <2 x i1> %r
}

define <4 x i1> @ext_mask4(<4 x i1> %a, <4 x i1> %b) #0 {
  %n = xor <4 x i1> %b, splat (i1 true)
  %r = and <4 x i1> %a, %n
  ret <4 x i1> %r
}

define <8 x i1> @ext_mask8(<8 x i1> %a, <8 x i1> %b) #0 {
  %n = xor <8 x i1> %b, splat (i1 true)
  %r = and <8 x i1> %a, %n
  ret <8 x i1> %r
}

define <16 x i1> @ext_mask16(<16 x i1> %a, <16 x i1> %b) #0 {
  %n = xor <16 x i1> %b, splat (i1 true)
  %r = and <16 x i1> %a, %n
  ret <16 x i1> %r
}

define <32 x i1> @ext_mask32(<32 x i1> %a, <32 x i1> %b) #0 {
  %n = xor <32 x i1> %b, splat (i1 true)
  %r = and <32 x i1> %a, %n
  ret <32 x i1> %r
}

define <64 x i1> @ext_mask64(<64 x i1> %a, <64 x i1> %b) #0 {
  %n = xor <64 x i1> %b, splat (i1 true)
  %r = and <64 x i1> %a, %n
  ret <64 x i1> %r
}

; One failure, reported by name, unless the `size` bytes at `got` are `want`.
define internal void @check(ptr %got, ptr %want, i64 %size, ptr %name) {
  %c = call i32 @memcmp(ptr %got, ptr %want, i64 %size)
  %ok = icmp eq i32 %c, 0
  br i1 %ok, label %done, label %failed

failed:
  %p = call i32 @puts(ptr %name)
  %n = load i32, ptr @failures
  %n1 = add i32 %n, 1
  store i32 %n1, ptr @failures
  br label %done

done:
  ret void
}

define i32 @main() #0 {
  %out = alloca [64 x i8], align 64
  %sub_i32.0 = load <16 x i32>, ptr @int.0, align 1
  %sub_i32.1 = load <16 x i32>, ptr @int.1, align 1
  %sub_i32.r = call <16 x i32> @sub_i32(<16 x i32> %sub_i32.0, <16 x i32> %sub_i32.1)
  store <16 x i32> %sub_i32.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.sub_i32, i64 64, ptr @name.sub_i32)
  %fdiv_double.0 = load <8 x double>, ptr @double.0, align 1
  %fdiv_double.1 = load <8 x double>, ptr @double.1, align 1
  %fdiv_double.r = call <8 x double> @fdiv_double(<8 x double> %fdiv_double.0, <8 x double> %fdiv_double.1)
  store <8 x double> %fdiv_double.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.fdiv_double, i64 64, ptr @name.fdiv_double)
  %add_i8.0 = load <64 x i8>, ptr @int.0, align 1
  %add_i8.1 = load <64 x i8>, ptr @int.1, align 1
  %add_i8.r = call <64 x i8> @add_i8(<64 x i8> %add_i8.0, <64 x i8> %add_i8.1)
  store <64 x i8> %add_i8.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.add_i8, i64 64, ptr @name.add_i8)
  %fma_half.0 = load <32 x half>, ptr @half.0, align 1
  %fma_half.1 = load <32 x half>, ptr @half.1, align 1
  %fma_half.2 = load <32 x half>, ptr @half.2, align 1
  %fma_half.r = call <32 x half> @fma_half(<32 x half> %fma_half.0, <32 x half> %fma_half.1, <32 x half> %fma_half.2)
  store <32 x half> %fma_half.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.fma_half, i64 64, ptr @name.fma_half)
  %call_i32.0 = load <16 x i32>, ptr @int.0, align 1
  %call_i32.1 = load <16 x i32>, ptr @int.1, align 1
  %call_i32.r = call <16 x i32> @call_i32(<16 x i32> %call_i32.0, <16 x i32> %call_i32.1)
  store <16 x i32> %call_i32.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.call_i32, i64 64, ptr @name.call_i32)
  %call_double.0 = load <8 x double>, ptr @double.0, align 1
  %call_double.1 = load <8 x double>, ptr @double.1, align 1
  %call_double.r = call <8 x double> @call_double(<8 x double> %call_double.0, <8 x double> %call_double.1)
  store <8 x double> %call_double.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.call_double, i64 64, ptr @name.call_double)
  %call_i8.0 = load <64 x i8>, ptr @int.0, align 1
  %call_i8.1 = load <64 x i8>, ptr @int.1, align 1
  %call_i8.r = call <64 x i8> @call_i8(<64 x i8> %call_i8.0, <64 x i8> %call_i8.1)
  store <64 x i8> %call_i8.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.call_i8, i64 64, ptr @name.call_i8)
  %insert1_i16.0 = load <32 x i16>, ptr @int.0, align 1
  %insert1_i16.1 = load i16, ptr @int.1, align 1
  %insert1_i16.r = call <32 x i16> @insert1_i16(<32 x i16> %insert1_i16.0, i16 %insert1_i16.1)
  store <32 x i16> %insert1_i16.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.insert1_i16, i64 64, ptr @name.insert1_i16)
  %insertv_i8.0 = load <64 x i8>, ptr @int.0, align 1
  %insertv_i8.1 = load i8, ptr @int.1, align 1
  %insertv_i8.r = call <64 x i8> @insertv_i8(<64 x i8> %insertv_i8.0, i8 %insertv_i8.1, i64 5)
  store <64 x i8> %insertv_i8.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.insertv_i8, i64 64, ptr @name.insertv_i8)
  %phi_float.0 = load <16 x float>, ptr @float.0, align 1
  %phi_float.r = call <16 x float> @phi_float(<16 x float> %phi_float.0, ptr @float.1, i1 true)
  store <16 x float> %phi_float.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.phi_float, i64 64, ptr @name.phi_float)
  %select_one_i64.0 = load <8 x i64>, ptr @int.0, align 1
  %select_one_i64.1 = load <8 x i64>, ptr @int.1, align 1
  %select_one_i64.r = call <8 x i64> @select_one_i64(<8 x i64> %select_one_i64.0, <8 x i64> %select_one_i64.1, i1 true)
  store <8 x i64> %select_one_i64.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.select_one_i64, i64 64, ptr @name.select_one_i64)
  %select_i8.0 = load <64 x i8>, ptr @int.0, align 1
  %select_i8.1 = load <64 x i8>, ptr @int.1, align 1
  %select_i8.2 = load <64 x i1>, ptr @int.2, align 1
  %select_i8.r = call <64 x i8> @select_i8(<64 x i8> %select_i8.0, <64 x i8> %select_i8.1, <64 x i1> %select_i8.2)
  store <64 x i8> %select_i8.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.select_i8, i64 64, ptr @name.select_i8)
  %select_i32.0 = load <16 x i32>, ptr @int.0, align 1
  %select_i32.1 = load <16 x i32>, ptr @int.1, align 1
  %select_i32.2 = load <16 x i1>, ptr @int.2, align 1
  %select_i32.r = call <16 x i32> @select_i32(<16 x i32> %select_i32.0, <16 x i32> %select_i32.1, <16 x i1> %select_i32.2)
  store <16 x i32> %select_i32.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.select_i32, i64 64, ptr @name.select_i32)
  %select_i64.0 = load <8 x i64>, ptr @int.0, align 1
  %select_i64.1 = load <8 x i64>, ptr @int.1, align 1
  %select_i64.2 = load <8 x i1>, ptr @int.2, align 1
  %select_i64.r = call <8 x i64> @select_i64(<8 x i64> %select_i64.0, <8 x i64> %select_i64.1, <8 x i1> %select_i64.2)
  store <8 x i64> %select_i64.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.select_i64, i64 64, ptr @name.select_i64)
  %select_bits_i8.0 = load <64 x i8>, ptr @int.0, align 1
  %select_bits_i8.1 = load <64 x i8>, ptr @int.1, align 1
  %select_bits_i8.2 = load i64, ptr @int.2, align 1
  %select_bits_i8.r = call <64 x i8> @select_bits_i8(<64 x i8> %select_bits_i8.0, <64 x i8> %select_bits_i8.1, i64 %select_bits_i8.2)
  store <64 x i8> %select_bits_i8.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.select_bits_i8, i64 64, ptr @name.select_bits_i8)
  %zext_i8_i16.0 = load <32 x i8>, ptr @int.0, align 1
  %zext_i8_i16.r = call <32 x i16> @zext_i8_i16(<32 x i8> %zext_i8_i16.0)
  store <32 x i16> %zext_i8_i16.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.zext_i8_i16, i64 64, ptr @name.zext_i8_i16)
  %trunc_i32_i16.0 = load <16 x i32>, ptr @int.0, align 1
  %trunc_i32_i16.r = call <16 x i16> @trunc_i32_i16(<16 x i32> %trunc_i32_i16.0)
  store <16 x i16> %trunc_i32_i16.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.trunc_i32_i16, i64 32, ptr @name.trunc_i32_i16)
  %shcat_i32.0 = load <8 x i32>, ptr @int.0, align 1
  %shcat_i32.1 = load <8 x i32>, ptr @int.1, align 1
  %shcat_i32.r = call <16 x i32> @shcat_i32(<8 x i32> %shcat_i32.0, <8 x i32> %shcat_i32.1)
  store <16 x i32> %shcat_i32.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.shcat_i32, i64 64, ptr @name.shcat_i32)
  %shhi_i8.0 = load <64 x i8>, ptr @int.0, align 1
  %shhi_i8.1 = load <64 x i8>, ptr @int.1, align 1
  %shhi_i8.r = call <32 x i8> @shhi_i8(<64 x i8> %shhi_i8.0, <64 x i8> %shhi_i8.1)
  store <32 x i8> %shhi_i8.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.shhi_i8, i64 32, ptr @name.shhi_i8)
  %mul_i8.0 = load <64 x i8>, ptr @int.0, align 1
  %mul_i8.1 = load <64 x i8>, ptr @int.1, align 1
  %mul_i8.r = call <64 x i8> @mul_i8(<64 x i8> %mul_i8.0, <64 x i8> %mul_i8.1)
  store <64 x i8> %mul_i8.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.mul_i8, i64 64, ptr @name.mul_i8)
  %shl3_i8.0 = load <64 x i8>, ptr @int.0, align 1
  %shl3_i8.r = call <64 x i8> @shl3_i8(<64 x i8> %shl3_i8.0)
  store <64 x i8> %shl3_i8.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.shl3_i8, i64 64, ptr @name.shl3_i8)
  %bswap_i32.0 = load <16 x i32>, ptr @int.0, align 1
  %bswap_i32.r = call <16 x i32> @bswap_i32(<16 x i32> %bswap_i32.0)
  store <16 x i32> %bswap_i32.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.bswap_i32, i64 64, ptr @name.bswap_i32)
  %bitreverse_i8.0 = load <64 x i8>, ptr @int.0, align 1
  %bitreverse_i8.r = call <64 x i8> @bitreverse_i8(<64 x i8> %bitreverse_i8.0)
  store <64 x i8> %bitreverse_i8.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.bitreverse_i8, i64 64, ptr @name.bitreverse_i8)
  %ctpop_i16.0 = load <32 x i16>, ptr @int.0, align 1
  %ctpop_i16.r = call <32 x i16> @ctpop_i16(<32 x i16> %ctpop_i16.0)
  store <32 x i16> %ctpop_i16.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.ctpop_i16, i64 64, ptr @name.ctpop_i16)
  %redumax_i8.0 = load <64 x i8>, ptr @int.0, align 1
  %redumax_i8.r = call i8 @redumax_i8(<64 x i8> %redumax_i8.0)
  store i8 %redumax_i8.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.redumax_i8, i64 1, ptr @name.redumax_i8)
  %redadd_i16.0 = load <32 x i16>, ptr @int.0, align 1
  %redadd_i16.r = call i16 @redadd_i16(<32 x i16> %redadd_i16.0)
  store i16 %redadd_i16.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.redadd_i16, i64 2, ptr @name.redadd_i16)
  %uadd_sat_i32.0 = load <16 x i32>, ptr @int.0, align 1
  %uadd_sat_i32.1 = load <16 x i32>, ptr @int.1, align 1
  %uadd_sat_i32.r = call <16 x i32> @uadd_sat_i32(<16 x i32> %uadd_sat_i32.0, <16 x i32> %uadd_sat_i32.1)
  store <16 x i32> %uadd_sat_i32.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.uadd_sat_i32, i64 64, ptr @name.uadd_sat_i32)
  %shrand2_i8.0 = load <64 x i8>, ptr @int.0, align 1
  %shrand2_i8.1 = load <64 x i8>, ptr @int.1, align 1
  %shrand2_i8.r = call <64 x i8> @shrand2_i8(<64 x i8> %shrand2_i8.0, <64 x i8> %shrand2_i8.1)
  store <64 x i8> %shrand2_i8.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.shrand2_i8, i64 64, ptr @name.shrand2_i8)
  %mask_2.0 = load <2 x i1>, ptr @int.0, align 1
  %mask_2.1 = load <2 x i1>, ptr @int.1, align 1
  %mask_2.r = call <2 x i1> @mask_2(<2 x i1> %mask_2.0, <2 x i1> %mask_2.1)
  store <2 x i1> %mask_2.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.mask_2, i64 1, ptr @name.mask_2)
  %mask_4.0 = load <4 x i1>, ptr @int.0, align 1
  %mask_4.1 = load <4 x i1>, ptr @int.1, align 1
  %mask_4.r = call <4 x i1> @mask_4(<4 x i1> %mask_4.0, <4 x i1> %mask_4.1)
  store <4 x i1> %mask_4.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.mask_4, i64 1, ptr @name.mask_4)
  %mask_8.0 = load <8 x i1>, ptr @int.0, align 1
  %mask_8.1 = load <8 x i1>, ptr @int.1, align 1
  %mask_8.r = call <8 x i1> @mask_8(<8 x i1> %mask_8.0, <8 x i1> %mask_8.1)
  store <8 x i1> %mask_8.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.mask_8, i64 1, ptr @name.mask_8)
  %mask_16.0 = load <16 x i1>, ptr @int.0, align 1
  %mask_16.1 = load <16 x i1>, ptr @int.1, align 1
  %mask_16.r = call <16 x i1> @mask_16(<16 x i1> %mask_16.0, <16 x i1> %mask_16.1)
  store <16 x i1> %mask_16.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.mask_16, i64 2, ptr @name.mask_16)
  %mask_32.0 = load <32 x i1>, ptr @int.0, align 1
  %mask_32.1 = load <32 x i1>, ptr @int.1, align 1
  %mask_32.r = call <32 x i1> @mask_32(<32 x i1> %mask_32.0, <32 x i1> %mask_32.1)
  store <32 x i1> %mask_32.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.mask_32, i64 4, ptr @name.mask_32)
  %mask_64.0 = load <64 x i1>, ptr @int.0, align 1
  %mask_64.1 = load <64 x i1>, ptr @int.1, align 1
  %mask_64.r = call <64 x i1> @mask_64(<64 x i1> %mask_64.0, <64 x i1> %mask_64.1)
  store <64 x i1> %mask_64.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.mask_64, i64 8, ptr @name.mask_64)
  %n = load i32, ptr @failures
  ret i32 %n
}

attributes #0 = { "target-cpu"="znver4" }
