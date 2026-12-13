; The checker of evex_permutes.ll: each function on fixed operands against
; what llc's build of it computes; the exit status is the number of failures.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare <16 x i8> @two_i8_128(<16 x i8>, <16 x i8>, <16 x i8>) #0
declare <8 x i16> @two_i16_128(<8 x i16>, <8 x i16>, <8 x i16>) #0
declare <4 x i32> @two_i32_128(<4 x i32>, <4 x i32>, <4 x i32>) #0
declare <2 x i64> @two_i64_128(<2 x i64>, <2 x i64>, <2 x i64>) #0
declare <4 x float> @two_float_128(<4 x float>, <4 x i32>, <4 x float>) #0
declare <2 x double> @two_double_128(<2 x double>, <2 x i64>, <2 x double>) #0
declare <32 x i8> @two_i8_256(<32 x i8>, <32 x i8>, <32 x i8>) #0
declare <16 x i16> @two_i16_256(<16 x i16>, <16 x i16>, <16 x i16>) #0
declare <8 x i32> @two_i32_256(<8 x i32>, <8 x i32>, <8 x i32>) #0
declare <4 x i64> @two_i64_256(<4 x i64>, <4 x i64>, <4 x i64>) #0
declare <8 x float> @two_float_256(<8 x float>, <8 x i32>, <8 x float>) #0
declare <4 x double> @two_double_256(<4 x double>, <4 x i64>, <4 x double>) #0
declare <64 x i8> @two_i8_512(<64 x i8>, <64 x i8>, <64 x i8>) #0
declare <32 x i16> @two_i16_512(<32 x i16>, <32 x i16>, <32 x i16>) #0
declare <16 x i32> @two_i32_512(<16 x i32>, <16 x i32>, <16 x i32>) #0
declare <8 x i64> @two_i64_512(<8 x i64>, <8 x i64>, <8 x i64>) #0
declare <16 x float> @two_float_512(<16 x float>, <16 x i32>, <16 x float>) #0
declare <8 x double> @two_double_512(<8 x double>, <8 x i64>, <8 x double>) #0
declare <16 x i32> @two_i32_512_load(<16 x i32>, <16 x i32>, ptr) #0
declare <16 x i16> @two_i16_256_load(<16 x i16>, <16 x i16>, ptr) #0
declare <16 x i32> @two_i32_512_first_live(<16 x i32>, <16 x i32>, <16 x i32>) #0
declare <4 x double> @two_double_256_first_live(<4 x double>, <4 x i64>, <4 x double>) #0
declare <64 x i8> @two_i8_512_first_live_load(<64 x i8>, <64 x i8>, ptr) #0
declare <16 x float> @two_float_512_masked(<16 x float>, <16 x i32>, <16 x float>, i16) #0
declare <16 x i8> @permute_i8_128(<16 x i8>, <16 x i8>) #0
declare <32 x i8> @permute_i8_256(<32 x i8>, <32 x i8>) #0
declare <8 x i16> @permute_i16_128(<8 x i16>, <8 x i16>) #0
declare <16 x i16> @permute_i16_256(<16 x i16>, <16 x i16>) #0
declare <16 x i16> @permute_load_i16_256(<16 x i16>, ptr) #0
declare <4 x i64> @permute_i64_256(<4 x i64>, <4 x i64>) #0
declare <4 x double> @permute_load_double_256(<4 x i64>, ptr) #0
declare <8 x bfloat> @convert_128(<4 x float>) #0
declare <8 x bfloat> @convert_256(<8 x float>) #0
declare <16 x bfloat> @convert_512(<16 x float>) #0
declare <8 x bfloat> @convert_load_256(ptr) #0
declare <16 x bfloat> @convert_load_512(ptr) #0
declare <8 x bfloat> @convert_old_name_256(<8 x float>) #0
declare <8 x bfloat> @convert_masked_128(<4 x float>, <8 x bfloat>, <4 x i1>) #0
declare <8 x bfloat> @convert_zeroed_128(<4 x float>, i8) #0
declare <8 x bfloat> @convert_all_128(<4 x float>) #0
declare <8 x bfloat> @convert_two_128(<4 x float>, <4 x float>) #0
declare <16 x bfloat> @convert_two_256(<8 x float>, <8 x float>) #0
declare <32 x bfloat> @convert_two_512(<16 x float>, <16 x float>) #0
declare <32 x bfloat> @convert_two_load_512(<16 x float>, ptr) #0
declare <4 x float> @dot_128(<4 x float>, <8 x bfloat>, <8 x bfloat>) #0
declare <8 x float> @dot_256(<8 x float>, <16 x bfloat>, <16 x bfloat>) #0
declare <16 x float> @dot_512(<16 x float>, <32 x bfloat>, <32 x bfloat>) #0
declare <16 x float> @dot_512_load(<16 x float>, <32 x bfloat>, ptr) #0
declare <8 x float> @dot_256_first_live(<8 x float>, <16 x bfloat>, <16 x bfloat>) #0
declare <8 x double> @compressv_double_512(<8 x double>, <8 x double>, <8 x i1>) #0
declare <8 x double> @compressc_double_512(<8 x double>, <8 x i64>) #0
declare <16 x float> @expandv_float_512(<16 x float>, <16 x float>, <16 x i1>) #0
declare <32 x i16> @compressv_i16_512(<32 x i16>, <32 x i16>, <32 x i1>) #0
declare <8 x i64> @expandc_i64_512(<8 x i64>, <8 x i64>) #0
declare i32 @memcmp(ptr, ptr, i64)
declare i32 @puts(ptr)

@failures = internal global i32 0
@float.0 = private constant [64 x i8] c"\00\00\80>\00\00\A8\C0\00\00 @\00\00\08\C1\00\00\F8\C0\00\00\E0@\00\00\E0\C0\00\00\C0?\00\00\08A\00\00\04\C1\00\00\C0@\00\00P\C0\00\00\10\C1\00\00\E8\C0\00\00p@\00\00P@"
@double.0 = private constant [64 x i8] c"\00\00\00\00\00\00\D0?\00\00\00\00\00\00\15\C0\00\00\00\00\00\00\04@\00\00\00\00\00\00!\C0\00\00\00\00\00\00\1F\C0\00\00\00\00\00\00\1C@\00\00\00\00\00\00\1C\C0\00\00\00\00\00\00\F8?"
@int.0 = private constant [64 x i8] c"\B0\D7\EC\0B>\97\81\8E\CB\96\C4\DB\AD\BE\17\22\96\D5#JB\B2Lk\A4\E6\ED$\ECcj\8A\C0\A1'\1EXf'\928\AA\F8NX\05m\8F/\A8\ED\D0\94\BA\97\AE\8B\15D.\E2\DBa\1A"
@float.1 = private constant [64 x i8] c"\00\00\08A\00\00\04A\00\00\80\C0\00\00\E0?\00\00\E0\C0\00\00\F0@\00\00\00\C1\00\00\00A\00\00\04\C1\00\00\1CA\00\00`\C0\00\00\B8@\00\00\E0@\00\00`@\00\00\00\00\00\00\98@"
@double.1 = private constant [64 x i8] c"\00\00\00\00\00\00!@\00\00\00\00\00\80 @\00\00\00\00\00\00\10\C0\00\00\00\00\00\00\FC?\00\00\00\00\00\00\1C\C0\00\00\00\00\00\00\1E@\00\00\00\00\00\00 \C0\00\00\00\00\00\00 @"
@bfloat.1 = private constant [64 x i8] c"\08A\04A\80\C0\E0?\E0\C0\F0@\00\C1\00A\04\C1\1CA`\C0\B8@\E0@`@\00\00\98@\08A\90@\C0?\00\BF\10\C0\88\C0\10\C0\F0\C0\04A\00\BF\D8@\B8@@?\88@\80\BF\14A"
@int.1 = private constant [64 x i8] c"8\BD\EC\FA\CEJ\BD\12\10\8F9\1E\BC\07\0E\83\E8\18\0Ak\D4\F4:*\FF\FC\D3\C1.\F8\90WUu\E8&\E2\CB\EA\EE\82\AF,}il\F4k\97|\09\0A\F4\E1F\F6\D01\10\AB\86\EF\DE\13"
@float.2 = private constant [64 x i8] c"\00\00\F8@\00\00\04A\00\00\00\00\00\00@?\00\00\80?\00\00\10A\00\00\B8@\00\00\08A\00\00\90@\00\00\00\C1\00\00\E8\C0\00\00\C0\BF\00\00\A0@\00\00\00\C1\00\00\04\C1\00\00\80\BE"
@double.2 = private constant [64 x i8] c"\00\00\00\00\00\00\1F@\00\00\00\00\00\80 @\00\00\00\00\00\00\00\00\00\00\00\00\00\00\E8?\00\00\00\00\00\00\F0?\00\00\00\00\00\00\22@\00\00\00\00\00\00\17@\00\00\00\00\00\00!@"
@bfloat.2 = private constant [64 x i8] c"\F8@\04A\00\00@?\80?\10A\B8@\08A\90@\00\C1\E8\C0\C0\BF\A0@\00\C1\04\C1\80\BE\04A\88@\80\BF\10@\80?\18\C1\98@\A0?\98\C0\18A\D0\C0\B8@\04\C1P\C0\80\BF\C0\C0"
@int.2 = private constant [64 x i8] c"\E6a\05\BD\83\AFc?P\9F\DCe\9CG\15d\D2w\B4\EA\B0\82\15\DF<\10\1B\7F\E7\F9\A0\14\1A\FB\96*\02\F2\FDrv(\D2f\11\18\A8\8C\1Fw GYq%\E2~\97\0D#\D9R\BC\D1"
@int.3 = private constant [64 x i8] c"\8F\CBG\E64\83\F8\DE\91\14\AC\C7\B6\D0\AE\F3\93\18\E0\DF\7F+:\AE\A3iA\CC\C8n,\8F\A3\F1rd#\E4\E7e\04z#f\AD\0C\E5d,h\81\1A\5C\14E{\0B\CD`\A2\86h\83f"

@want.two_i8_128 = private constant [16 x i8] c"PG\AD\DC\17\C4G\05\E6\22\9F\15\9C\8E\17\0B"
@want.two_i16_128 = private constant [16 x i8] c"\E6aP\9F\9CG\DCe\B0\D7\05\BDP\9F\9CG"
@want.two_i32_128 = private constant [16 x i8] c"\B0\D7\EC\0BP\9F\DCe\B0\D7\EC\0B\E6a\05\BD"
@want.two_i64_128 = private constant [16 x i8] c"\B0\D7\EC\0B>\97\81\8E\B0\D7\EC\0B>\97\81\8E"
@want.two_float_128 = private constant [16 x i8] c"\00\00\80>\00\00\00\00\00\00\80>\00\00\F8@"
@want.two_double_128 = private constant [16 x i8] c"\00\00\00\00\00\00\D0?\00\00\00\00\00\00\D0?"
@want.two_i8_256 = private constant [32 x i8] c"<\F9\9C\1B\17\C4\F9#\96\22\10j\E7\8E\17\0BP\A4\C4eB\B0\1B\DC\14\E7J\D7\15<\96k"
@want.two_i16_256 = private constant [32 x i8] c"\D2w\A4\E6\ECc\1B\7F\E6a\B4\EA<\10\ECc\96\D5B\B2P\9F\B0\82\A0\14c?\ECc\E6a"
@want.two_i32_256 = private constant [32 x i8] c"\E6a\05\BD<\10\1B\7F\B0\D7\EC\0B\D2w\B4\EA\E6a\05\BD\96\D5#J\E7\F9\A0\14<\10\1B\7F"
@want.two_i64_256 = private constant [32 x i8] c"\B0\D7\EC\0B>\97\81\8E\B0\D7\EC\0B>\97\81\8E\B0\D7\EC\0B>\97\81\8E<\10\1B\7F\E7\F9\A0\14"
@want.two_float_256 = private constant [32 x i8] c"\00\00\F8@\00\00\B8@\00\00\80>\00\00\80?\00\00\F8@\00\00\F8\C0\00\00\08A\00\00\B8@"
@want.two_double_256 = private constant [32 x i8] c"\00\00\00\00\00\00\D0?\00\00\00\00\00\00\D0?\00\00\00\00\00\00\D0?\00\00\00\00\00\00\E8?"
@want.two_i8_512 = private constant [64 x i8] c"\8B\DB\11\0D\15\DC\DB#\96\22\15j\E2\8E\17\0Bv\A4\C4f\B0YD\F8\D1\D9\EAam~\96\DF\82qv'\96e\D2\A8\EC\8FXR(\11Yfk\D9\96\C4Y\FBc%\D2\A8\96N\81\8C\A0J"
@want.two_i16_512 = private constant [64 x i8] c"\1Fw<\10\ECc\0D#\C0\A1 G~\97\ECc\D2wB\B28\AAYq\BC\D1'\92\E7\F9\C0\A1\F8N\D2w\83\AF\B0\82>\97<\10\B4\EAv(m\8F#Jv(\AD\BE\C0\A1\C0\A1\AD\BE\E2\DB"
@want.two_i32_512 = private constant [64 x i8] c"\1A\FB\96*\8B\15D.\E6a\05\BD\1Fw G\C0\A1'\1E\D2w\B4\EA\D9R\BC\D1\8B\15D.\B0\82\15\DF\CB\96\C4\DB\CB\96\C4\DBXf'\92\E7\F9\A0\14\D2w\B4\EA\E6a\05\BD\A4\E6\ED$"
@want.two_i64_512 = private constant [64 x i8] c"\E6a\05\BD\83\AFc?\B0\D7\EC\0B>\97\81\8E\E6a\05\BD\83\AFc?~\97\0D#\D9R\BC\D18\AA\F8NX\05m\8F\96\D5#JB\B2Lk\8B\15D.\E2\DBa\1A\B0\D7\EC\0B>\97\81\8E"
@want.two_float_512 = private constant [64 x i8] c"\00\00\90@\00\00p@\00\00\F8@\00\00\A0@\00\00\08A\00\00\80?\00\00\80\BE\00\00p@\00\00\10A\00\00 @\00\00 @\00\00\04\C1\00\00\08A\00\00\80?\00\00\F8@\00\00\E0\C0"
@want.two_double_512 = private constant [64 x i8] c"\00\00\00\00\00\00\1F@\00\00\00\00\00\00\D0?\00\00\00\00\00\00\1F@\00\00\00\00\00\00!@\00\00\00\00\00\00\1C@\00\00\00\00\00\00\04@\00\00\00\00\00\00\F8?\00\00\00\00\00\00\D0?"
@want.two_i32_512_load = private constant [64 x i8] c"\1A\FB\96*\8B\15D.\E6a\05\BD\1Fw G\C0\A1'\1E\D2w\B4\EA\D9R\BC\D1\8B\15D.\B0\82\15\DF\CB\96\C4\DB\CB\96\C4\DBXf'\92\E7\F9\A0\14\D2w\B4\EA\E6a\05\BD\A4\E6\ED$"
@want.two_i16_256_load = private constant [32 x i8] c"\D2w\A4\E6\ECc\1B\7F\E6a\B4\EA<\10\ECc\96\D5B\B2P\9F\B0\82\A0\14c?\ECc\E6a"
@want.two_i32_512_first_live = private constant [64 x i8] c"\CA\D2\836\C9\AC\C5\BC\B1\F8\C9\98\CC58iVwKh\14*\01V}9\AA\F6wy\AE\B8p$=\FD#\FD\EBm\03A\BD*\B0k\94!\16\A2\8E\E5f2L\99qwI\EB\86\C2O?"
@want.two_double_256_first_live = private constant [32 x i8] c"\00\00\00\00\00\00\E0?\00\00\00\00\00\00\14\C0\00\00\00\00\00\00\06@\00\00\00\00\00\00\1F\C0"
@want.two_i8_512_first_live_load = private constant [64 x i8] c";\B2\FD\18Ss\5C\B1a\B8\D9E\8FL.-\0Cy\E7\B0\F2\0B\90cu\BF\D7\85Y\E1\00iB\12\9DE\EE\CB\F9:$9P\A0\80\16\C6\F5\9A\81\83\94\ED\B5\FA\D3]\BD\DA|cg\01d"
@want.two_float_512_masked = private constant [64 x i8] c"\00\00\90@\00\00p@\00\00\F8@\00\00\A0@\00\00\F8\C0\00\00\E0@\00\00\E0\C0\00\00p@\00\00\10A\00\00 @\00\00\C0@\00\00\04\C1\00\00\10\C1\00\00\E8\C0\00\00\F8@\00\00\E0\C0"
@want.permute_i8_128 = private constant [16 x i8] c"\CB\BE\AD\C4\17\C4\BE\EC\B0\22\96\17\AD\8E\17\0B"
@want.permute_i8_256 = private constant [32 x i8] c"\A4c\AD\ED\17\C4c#\96\22\E6j\EC\8E\17\0B\CB\A4\C4\DBBB\ED\C4\8A\ECJ\D7\17\A4\96k"
@want.permute_i16_128 = private constant [16 x i8] c"\B0\D7\CB\96\AD\BE\C4\DB\B0\D7\EC\0B\CB\96\AD\BE"
@want.permute_i16_256 = private constant [32 x i8] c"\96\D5\A4\E6\ECc\ED$\B0\D7#J\A4\E6\ECc\96\D5B\B2\CB\96B\B2j\8A\81\8E\ECc\B0\D7"
@want.permute_load_i16_256 = private constant [32 x i8] c"8\BD\FF\FC.\F8\EC\FA:*\10\8F\D3\C1\0E\83\BC\07\BD\12\CEJ\FF\FC\10\8F\D3\C1\FF\FC\D4\F4"
@want.permute_i64_256 = private constant [32 x i8] c"\B0\D7\EC\0B>\97\81\8E\B0\D7\EC\0B>\97\81\8E\B0\D7\EC\0B>\97\81\8E\A4\E6\ED$\ECcj\8A"
@want.permute_load_double_256 = private constant [32 x i8] c"\00\00\00\00\00\00!@\00\00\00\00\00\00\FC?\00\00\00\00\00\00\10\C0\00\00\00\00\00\00!@"
@want.convert_128 = private constant [16 x i8] c"\80>\A8\C0 @\08\C1\00\00\00\00\00\00\00\00"
@want.convert_256 = private constant [16 x i8] c"\80>\A8\C0 @\08\C1\F8\C0\E0@\E0\C0\C0?"
@want.convert_512 = private constant [32 x i8] c"\80>\A8\C0 @\08\C1\F8\C0\E0@\E0\C0\C0?\08A\04\C1\C0@P\C0\10\C1\E8\C0p@P@"
@want.convert_load_256 = private constant [16 x i8] c"\80>\A8\C0 @\08\C1\F8\C0\E0@\E0\C0\C0?"
@want.convert_load_512 = private constant [32 x i8] c"\80>\A8\C0 @\08\C1\F8\C0\E0@\E0\C0\C0?\08A\04\C1\C0@P\C0\10\C1\E8\C0p@P@"
@want.convert_old_name_256 = private constant [16 x i8] c"\80>\A8\C0 @\08\C1\F8\C0\E0@\E0\C0\C0?"
@want.convert_masked_128 = private constant [16 x i8] c"\08A\A8\C0 @\E0?\00\00\00\00\00\00\00\00"
@want.convert_zeroed_128 = private constant [16 x i8] c"\00\00\00\00\00\00\08\C1\00\00\00\00\00\00\00\00"
@want.convert_all_128 = private constant [16 x i8] c"\80>\A8\C0 @\08\C1\00\00\00\00\00\00\00\00"
@want.convert_two_128 = private constant [16 x i8] c"\08A\04A\80\C0\E0?\80>\A8\C0 @\08\C1"
@want.convert_two_256 = private constant [32 x i8] c"\08A\04A\80\C0\E0?\E0\C0\F0@\00\C1\00A\80>\A8\C0 @\08\C1\F8\C0\E0@\E0\C0\C0?"
@want.convert_two_512 = private constant [64 x i8] c"\08A\04A\80\C0\E0?\E0\C0\F0@\00\C1\00A\04\C1\1CA`\C0\B8@\E0@`@\00\00\98@\80>\A8\C0 @\08\C1\F8\C0\E0@\E0\C0\C0?\08A\04\C1\C0@P\C0\10\C1\E8\C0p@P@"
@want.convert_two_load_512 = private constant [64 x i8] c"\08A\04A\80\C0\E0?\E0\C0\F0@\00\C1\00A\04\C1\1CA`\C0\B8@\E0@`@\00\00\98@\80>\A8\C0 @\08\C1\F8\C0\E0@\E0\C0\C0?\08A\04\C1\C0@P\C0\10\C1\E8\C0p@P@"
@want.dot_128 = private constant [16 x i8] c"\000\06C\00\00|\C0\00\00|B\00\00XA"
@want.dot_256 = private constant [32 x i8] c"\000\06C\00\00|\C0\00\00|B\00\00XA\00\C0\F5\C2\00\00\BEA\00\00\00\00\00\00\A0>"
@want.dot_512 = private constant [64 x i8] c"\000\06C\00\00|\C0\00\00|B\00\00XA\00\C0\F5\C2\00\00\BEA\00\00\00\00\00\00\A0>\00\80\C3B\00\00.\C1\00\800B\00\80\BA\C1\00\C0S\C2\00\80\90\C1\00\00\82\C1\00\00M\C2"
@want.dot_512_load = private constant [64 x i8] c"\000\06C\00\00|\C0\00\00|B\00\00XA\00\C0\F5\C2\00\00\BEA\00\00\00\00\00\00\A0>\00\80\C3B\00\00.\C1\00\800B\00\80\BA\C1\00\C0S\C2\00\80\90\C1\00\00\82\C1\00\00M\C2"
@want.dot_256_first_live = private constant [32 x i8] c"\00p\06C\00\00\13\C1\00\00\83B\00\00\A0@\00\A0\02\C3\00\00\F6A\00\00\E0\C0\00\00\E8?"
@want.compressv_double_512 = private constant [64 x i8] c"\00\00\00\00\00\00\15\C0\00\00\00\00\00\00\04@\00\00\00\00\00\00\1C@\00\00\00\00\00\00\1C\C0\00\00\00\00\00\00\F8?\00\00\00\00\00\00\1E@\00\00\00\00\00\00 \C0\00\00\00\00\00\00 @"
@want.compressc_double_512 = private constant [64 x i8] c"\00\00\00\00\00\00\D0?\00\00\00\00\00\00\04@\00\00\00\00\00\00!\C0\00\00\00\00\00\00\1C@\00\00\00\00\00\00\F8?\00\00\00\00\00\00\1C@\00\00\00\00\00\00\1C\C0\00\00\00\00\00\00\F8?"
@want.expandv_float_512 = private constant [64 x i8] c"\00\00\08A\00\00\80>\00\00\A8\C0\00\00\E0?\00\00\E0\C0\00\00 @\00\00\08\C1\00\00\F8\C0\00\00\E0@\00\00\1CA\00\00`\C0\00\00\B8@\00\00\E0@\00\00\E0\C0\00\00\C0?\00\00\98@"
@want.compressv_i16_512 = private constant [64 x i8] c"\EC\0B>\97\C4\DB\AD\BE\17\22\96\D5\ED$\ECc\C0\A1Xf/\A8\94\BA\97\AE\8B\15D.a\1AUu\E8&\E2\CB\EA\EE\82\AF,}il\F4k\97|\09\0A\F4\E1F\F6\D01\10\AB\86\EF\DE\13"
@want.expandc_i64_512 = private constant [64 x i8] c"\B0\D7\EC\0B>\97\81\8E\CB\96\C4\DB\AD\BE\17\22\CB\96\C4\DB\AD\BE\17\22\96\D5#JB\B2Lk\C0\A1'\1EXf'\92\A4\E6\ED$\ECcj\8A/\A8\ED\D0\94\BA\97\AE\C0\A1'\1EXf'\92"

@name.two_i8_128 = private constant [11 x i8] c"two_i8_128\00"
@name.two_i16_128 = private constant [12 x i8] c"two_i16_128\00"
@name.two_i32_128 = private constant [12 x i8] c"two_i32_128\00"
@name.two_i64_128 = private constant [12 x i8] c"two_i64_128\00"
@name.two_float_128 = private constant [14 x i8] c"two_float_128\00"
@name.two_double_128 = private constant [15 x i8] c"two_double_128\00"
@name.two_i8_256 = private constant [11 x i8] c"two_i8_256\00"
@name.two_i16_256 = private constant [12 x i8] c"two_i16_256\00"
@name.two_i32_256 = private constant [12 x i8] c"two_i32_256\00"
@name.two_i64_256 = private constant [12 x i8] c"two_i64_256\00"
@name.two_float_256 = private constant [14 x i8] c"two_float_256\00"
@name.two_double_256 = private constant [15 x i8] c"two_double_256\00"
@name.two_i8_512 = private constant [11 x i8] c"two_i8_512\00"
@name.two_i16_512 = private constant [12 x i8] c"two_i16_512\00"
@name.two_i32_512 = private constant [12 x i8] c"two_i32_512\00"
@name.two_i64_512 = private constant [12 x i8] c"two_i64_512\00"
@name.two_float_512 = private constant [14 x i8] c"two_float_512\00"
@name.two_double_512 = private constant [15 x i8] c"two_double_512\00"
@name.two_i32_512_load = private constant [17 x i8] c"two_i32_512_load\00"
@name.two_i16_256_load = private constant [17 x i8] c"two_i16_256_load\00"
@name.two_i32_512_first_live = private constant [23 x i8] c"two_i32_512_first_live\00"
@name.two_double_256_first_live = private constant [26 x i8] c"two_double_256_first_live\00"
@name.two_i8_512_first_live_load = private constant [27 x i8] c"two_i8_512_first_live_load\00"
@name.two_float_512_masked = private constant [21 x i8] c"two_float_512_masked\00"
@name.permute_i8_128 = private constant [15 x i8] c"permute_i8_128\00"
@name.permute_i8_256 = private constant [15 x i8] c"permute_i8_256\00"
@name.permute_i16_128 = private constant [16 x i8] c"permute_i16_128\00"
@name.permute_i16_256 = private constant [16 x i8] c"permute_i16_256\00"
@name.permute_load_i16_256 = private constant [21 x i8] c"permute_load_i16_256\00"
@name.permute_i64_256 = private constant [16 x i8] c"permute_i64_256\00"
@name.permute_load_double_256 = private constant [24 x i8] c"permute_load_double_256\00"
@name.convert_128 = private constant [12 x i8] c"convert_128\00"
@name.convert_256 = private constant [12 x i8] c"convert_256\00"
@name.convert_512 = private constant [12 x i8] c"convert_512\00"
@name.convert_load_256 = private constant [17 x i8] c"convert_load_256\00"
@name.convert_load_512 = private constant [17 x i8] c"convert_load_512\00"
@name.convert_old_name_256 = private constant [21 x i8] c"convert_old_name_256\00"
@name.convert_masked_128 = private constant [19 x i8] c"convert_masked_128\00"
@name.convert_zeroed_128 = private constant [19 x i8] c"convert_zeroed_128\00"
@name.convert_all_128 = private constant [16 x i8] c"convert_all_128\00"
@name.convert_two_128 = private constant [16 x i8] c"convert_two_128\00"
@name.convert_two_256 = private constant [16 x i8] c"convert_two_256\00"
@name.convert_two_512 = private constant [16 x i8] c"convert_two_512\00"
@name.convert_two_load_512 = private constant [21 x i8] c"convert_two_load_512\00"
@name.dot_128 = private constant [8 x i8] c"dot_128\00"
@name.dot_256 = private constant [8 x i8] c"dot_256\00"
@name.dot_512 = private constant [8 x i8] c"dot_512\00"
@name.dot_512_load = private constant [13 x i8] c"dot_512_load\00"
@name.dot_256_first_live = private constant [19 x i8] c"dot_256_first_live\00"
@name.compressv_double_512 = private constant [21 x i8] c"compressv_double_512\00"
@name.compressc_double_512 = private constant [21 x i8] c"compressc_double_512\00"
@name.expandv_float_512 = private constant [18 x i8] c"expandv_float_512\00"
@name.compressv_i16_512 = private constant [18 x i8] c"compressv_i16_512\00"
@name.expandc_i64_512 = private constant [16 x i8] c"expandc_i64_512\00"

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
  %two_i8_128.0 = load <16 x i8>, ptr @int.0, align 1
  %two_i8_128.1 = load <16 x i8>, ptr @int.1, align 1
  %two_i8_128.2 = load <16 x i8>, ptr @int.2, align 1
  %two_i8_128.r = call <16 x i8> @two_i8_128(<16 x i8> %two_i8_128.0, <16 x i8> %two_i8_128.1, <16 x i8> %two_i8_128.2)
  store <16 x i8> %two_i8_128.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.two_i8_128, i64 16, ptr @name.two_i8_128)
  %two_i16_128.0 = load <8 x i16>, ptr @int.0, align 1
  %two_i16_128.1 = load <8 x i16>, ptr @int.1, align 1
  %two_i16_128.2 = load <8 x i16>, ptr @int.2, align 1
  %two_i16_128.r = call <8 x i16> @two_i16_128(<8 x i16> %two_i16_128.0, <8 x i16> %two_i16_128.1, <8 x i16> %two_i16_128.2)
  store <8 x i16> %two_i16_128.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.two_i16_128, i64 16, ptr @name.two_i16_128)
  %two_i32_128.0 = load <4 x i32>, ptr @int.0, align 1
  %two_i32_128.1 = load <4 x i32>, ptr @int.1, align 1
  %two_i32_128.2 = load <4 x i32>, ptr @int.2, align 1
  %two_i32_128.r = call <4 x i32> @two_i32_128(<4 x i32> %two_i32_128.0, <4 x i32> %two_i32_128.1, <4 x i32> %two_i32_128.2)
  store <4 x i32> %two_i32_128.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.two_i32_128, i64 16, ptr @name.two_i32_128)
  %two_i64_128.0 = load <2 x i64>, ptr @int.0, align 1
  %two_i64_128.1 = load <2 x i64>, ptr @int.1, align 1
  %two_i64_128.2 = load <2 x i64>, ptr @int.2, align 1
  %two_i64_128.r = call <2 x i64> @two_i64_128(<2 x i64> %two_i64_128.0, <2 x i64> %two_i64_128.1, <2 x i64> %two_i64_128.2)
  store <2 x i64> %two_i64_128.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.two_i64_128, i64 16, ptr @name.two_i64_128)
  %two_float_128.0 = load <4 x float>, ptr @float.0, align 1
  %two_float_128.1 = load <4 x i32>, ptr @int.1, align 1
  %two_float_128.2 = load <4 x float>, ptr @float.2, align 1
  %two_float_128.r = call <4 x float> @two_float_128(<4 x float> %two_float_128.0, <4 x i32> %two_float_128.1, <4 x float> %two_float_128.2)
  store <4 x float> %two_float_128.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.two_float_128, i64 16, ptr @name.two_float_128)
  %two_double_128.0 = load <2 x double>, ptr @double.0, align 1
  %two_double_128.1 = load <2 x i64>, ptr @int.1, align 1
  %two_double_128.2 = load <2 x double>, ptr @double.2, align 1
  %two_double_128.r = call <2 x double> @two_double_128(<2 x double> %two_double_128.0, <2 x i64> %two_double_128.1, <2 x double> %two_double_128.2)
  store <2 x double> %two_double_128.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.two_double_128, i64 16, ptr @name.two_double_128)
  %two_i8_256.0 = load <32 x i8>, ptr @int.0, align 1
  %two_i8_256.1 = load <32 x i8>, ptr @int.1, align 1
  %two_i8_256.2 = load <32 x i8>, ptr @int.2, align 1
  %two_i8_256.r = call <32 x i8> @two_i8_256(<32 x i8> %two_i8_256.0, <32 x i8> %two_i8_256.1, <32 x i8> %two_i8_256.2)
  store <32 x i8> %two_i8_256.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.two_i8_256, i64 32, ptr @name.two_i8_256)
  %two_i16_256.0 = load <16 x i16>, ptr @int.0, align 1
  %two_i16_256.1 = load <16 x i16>, ptr @int.1, align 1
  %two_i16_256.2 = load <16 x i16>, ptr @int.2, align 1
  %two_i16_256.r = call <16 x i16> @two_i16_256(<16 x i16> %two_i16_256.0, <16 x i16> %two_i16_256.1, <16 x i16> %two_i16_256.2)
  store <16 x i16> %two_i16_256.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.two_i16_256, i64 32, ptr @name.two_i16_256)
  %two_i32_256.0 = load <8 x i32>, ptr @int.0, align 1
  %two_i32_256.1 = load <8 x i32>, ptr @int.1, align 1
  %two_i32_256.2 = load <8 x i32>, ptr @int.2, align 1
  %two_i32_256.r = call <8 x i32> @two_i32_256(<8 x i32> %two_i32_256.0, <8 x i32> %two_i32_256.1, <8 x i32> %two_i32_256.2)
  store <8 x i32> %two_i32_256.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.two_i32_256, i64 32, ptr @name.two_i32_256)
  %two_i64_256.0 = load <4 x i64>, ptr @int.0, align 1
  %two_i64_256.1 = load <4 x i64>, ptr @int.1, align 1
  %two_i64_256.2 = load <4 x i64>, ptr @int.2, align 1
  %two_i64_256.r = call <4 x i64> @two_i64_256(<4 x i64> %two_i64_256.0, <4 x i64> %two_i64_256.1, <4 x i64> %two_i64_256.2)
  store <4 x i64> %two_i64_256.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.two_i64_256, i64 32, ptr @name.two_i64_256)
  %two_float_256.0 = load <8 x float>, ptr @float.0, align 1
  %two_float_256.1 = load <8 x i32>, ptr @int.1, align 1
  %two_float_256.2 = load <8 x float>, ptr @float.2, align 1
  %two_float_256.r = call <8 x float> @two_float_256(<8 x float> %two_float_256.0, <8 x i32> %two_float_256.1, <8 x float> %two_float_256.2)
  store <8 x float> %two_float_256.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.two_float_256, i64 32, ptr @name.two_float_256)
  %two_double_256.0 = load <4 x double>, ptr @double.0, align 1
  %two_double_256.1 = load <4 x i64>, ptr @int.1, align 1
  %two_double_256.2 = load <4 x double>, ptr @double.2, align 1
  %two_double_256.r = call <4 x double> @two_double_256(<4 x double> %two_double_256.0, <4 x i64> %two_double_256.1, <4 x double> %two_double_256.2)
  store <4 x double> %two_double_256.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.two_double_256, i64 32, ptr @name.two_double_256)
  %two_i8_512.0 = load <64 x i8>, ptr @int.0, align 1
  %two_i8_512.1 = load <64 x i8>, ptr @int.1, align 1
  %two_i8_512.2 = load <64 x i8>, ptr @int.2, align 1
  %two_i8_512.r = call <64 x i8> @two_i8_512(<64 x i8> %two_i8_512.0, <64 x i8> %two_i8_512.1, <64 x i8> %two_i8_512.2)
  store <64 x i8> %two_i8_512.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.two_i8_512, i64 64, ptr @name.two_i8_512)
  %two_i16_512.0 = load <32 x i16>, ptr @int.0, align 1
  %two_i16_512.1 = load <32 x i16>, ptr @int.1, align 1
  %two_i16_512.2 = load <32 x i16>, ptr @int.2, align 1
  %two_i16_512.r = call <32 x i16> @two_i16_512(<32 x i16> %two_i16_512.0, <32 x i16> %two_i16_512.1, <32 x i16> %two_i16_512.2)
  store <32 x i16> %two_i16_512.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.two_i16_512, i64 64, ptr @name.two_i16_512)
  %two_i32_512.0 = load <16 x i32>, ptr @int.0, align 1
  %two_i32_512.1 = load <16 x i32>, ptr @int.1, align 1
  %two_i32_512.2 = load <16 x i32>, ptr @int.2, align 1
  %two_i32_512.r = call <16 x i32> @two_i32_512(<16 x i32> %two_i32_512.0, <16 x i32> %two_i32_512.1, <16 x i32> %two_i32_512.2)
  store <16 x i32> %two_i32_512.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.two_i32_512, i64 64, ptr @name.two_i32_512)
  %two_i64_512.0 = load <8 x i64>, ptr @int.0, align 1
  %two_i64_512.1 = load <8 x i64>, ptr @int.1, align 1
  %two_i64_512.2 = load <8 x i64>, ptr @int.2, align 1
  %two_i64_512.r = call <8 x i64> @two_i64_512(<8 x i64> %two_i64_512.0, <8 x i64> %two_i64_512.1, <8 x i64> %two_i64_512.2)
  store <8 x i64> %two_i64_512.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.two_i64_512, i64 64, ptr @name.two_i64_512)
  %two_float_512.0 = load <16 x float>, ptr @float.0, align 1
  %two_float_512.1 = load <16 x i32>, ptr @int.1, align 1
  %two_float_512.2 = load <16 x float>, ptr @float.2, align 1
  %two_float_512.r = call <16 x float> @two_float_512(<16 x float> %two_float_512.0, <16 x i32> %two_float_512.1, <16 x float> %two_float_512.2)
  store <16 x float> %two_float_512.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.two_float_512, i64 64, ptr @name.two_float_512)
  %two_double_512.0 = load <8 x double>, ptr @double.0, align 1
  %two_double_512.1 = load <8 x i64>, ptr @int.1, align 1
  %two_double_512.2 = load <8 x double>, ptr @double.2, align 1
  %two_double_512.r = call <8 x double> @two_double_512(<8 x double> %two_double_512.0, <8 x i64> %two_double_512.1, <8 x double> %two_double_512.2)
  store <8 x double> %two_double_512.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.two_double_512, i64 64, ptr @name.two_double_512)
  %two_i32_512_load.0 = load <16 x i32>, ptr @int.0, align 1
  %two_i32_512_load.1 = load <16 x i32>, ptr @int.1, align 1
  %two_i32_512_load.r = call <16 x i32> @two_i32_512_load(<16 x i32> %two_i32_512_load.0, <16 x i32> %two_i32_512_load.1, ptr @int.2)
  store <16 x i32> %two_i32_512_load.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.two_i32_512_load, i64 64, ptr @name.two_i32_512_load)
  %two_i16_256_load.0 = load <16 x i16>, ptr @int.0, align 1
  %two_i16_256_load.1 = load <16 x i16>, ptr @int.1, align 1
  %two_i16_256_load.r = call <16 x i16> @two_i16_256_load(<16 x i16> %two_i16_256_load.0, <16 x i16> %two_i16_256_load.1, ptr @int.2)
  store <16 x i16> %two_i16_256_load.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.two_i16_256_load, i64 32, ptr @name.two_i16_256_load)
  %two_i32_512_first_live.0 = load <16 x i32>, ptr @int.0, align 1
  %two_i32_512_first_live.1 = load <16 x i32>, ptr @int.1, align 1
  %two_i32_512_first_live.2 = load <16 x i32>, ptr @int.2, align 1
  %two_i32_512_first_live.r = call <16 x i32> @two_i32_512_first_live(<16 x i32> %two_i32_512_first_live.0, <16 x i32> %two_i32_512_first_live.1, <16 x i32> %two_i32_512_first_live.2)
  store <16 x i32> %two_i32_512_first_live.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.two_i32_512_first_live, i64 64, ptr @name.two_i32_512_first_live)
  %two_double_256_first_live.0 = load <4 x double>, ptr @double.0, align 1
  %two_double_256_first_live.1 = load <4 x i64>, ptr @int.1, align 1
  %two_double_256_first_live.2 = load <4 x double>, ptr @double.2, align 1
  %two_double_256_first_live.r = call <4 x double> @two_double_256_first_live(<4 x double> %two_double_256_first_live.0, <4 x i64> %two_double_256_first_live.1, <4 x double> %two_double_256_first_live.2)
  store <4 x double> %two_double_256_first_live.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.two_double_256_first_live, i64 32, ptr @name.two_double_256_first_live)
  %two_i8_512_first_live_load.0 = load <64 x i8>, ptr @int.0, align 1
  %two_i8_512_first_live_load.1 = load <64 x i8>, ptr @int.1, align 1
  %two_i8_512_first_live_load.r = call <64 x i8> @two_i8_512_first_live_load(<64 x i8> %two_i8_512_first_live_load.0, <64 x i8> %two_i8_512_first_live_load.1, ptr @int.2)
  store <64 x i8> %two_i8_512_first_live_load.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.two_i8_512_first_live_load, i64 64, ptr @name.two_i8_512_first_live_load)
  %two_float_512_masked.0 = load <16 x float>, ptr @float.0, align 1
  %two_float_512_masked.1 = load <16 x i32>, ptr @int.1, align 1
  %two_float_512_masked.2 = load <16 x float>, ptr @float.2, align 1
  %two_float_512_masked.3 = load i16, ptr @int.3, align 1
  %two_float_512_masked.r = call <16 x float> @two_float_512_masked(<16 x float> %two_float_512_masked.0, <16 x i32> %two_float_512_masked.1, <16 x float> %two_float_512_masked.2, i16 %two_float_512_masked.3)
  store <16 x float> %two_float_512_masked.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.two_float_512_masked, i64 64, ptr @name.two_float_512_masked)
  %permute_i8_128.0 = load <16 x i8>, ptr @int.0, align 1
  %permute_i8_128.1 = load <16 x i8>, ptr @int.1, align 1
  %permute_i8_128.r = call <16 x i8> @permute_i8_128(<16 x i8> %permute_i8_128.0, <16 x i8> %permute_i8_128.1)
  store <16 x i8> %permute_i8_128.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.permute_i8_128, i64 16, ptr @name.permute_i8_128)
  %permute_i8_256.0 = load <32 x i8>, ptr @int.0, align 1
  %permute_i8_256.1 = load <32 x i8>, ptr @int.1, align 1
  %permute_i8_256.r = call <32 x i8> @permute_i8_256(<32 x i8> %permute_i8_256.0, <32 x i8> %permute_i8_256.1)
  store <32 x i8> %permute_i8_256.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.permute_i8_256, i64 32, ptr @name.permute_i8_256)
  %permute_i16_128.0 = load <8 x i16>, ptr @int.0, align 1
  %permute_i16_128.1 = load <8 x i16>, ptr @int.1, align 1
  %permute_i16_128.r = call <8 x i16> @permute_i16_128(<8 x i16> %permute_i16_128.0, <8 x i16> %permute_i16_128.1)
  store <8 x i16> %permute_i16_128.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.permute_i16_128, i64 16, ptr @name.permute_i16_128)
  %permute_i16_256.0 = load <16 x i16>, ptr @int.0, align 1
  %permute_i16_256.1 = load <16 x i16>, ptr @int.1, align 1
  %permute_i16_256.r = call <16 x i16> @permute_i16_256(<16 x i16> %permute_i16_256.0, <16 x i16> %permute_i16_256.1)
  store <16 x i16> %permute_i16_256.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.permute_i16_256, i64 32, ptr @name.permute_i16_256)
  %permute_load_i16_256.0 = load <16 x i16>, ptr @int.0, align 1
  %permute_load_i16_256.r = call <16 x i16> @permute_load_i16_256(<16 x i16> %permute_load_i16_256.0, ptr @int.1)
  store <16 x i16> %permute_load_i16_256.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.permute_load_i16_256, i64 32, ptr @name.permute_load_i16_256)
  %permute_i64_256.0 = load <4 x i64>, ptr @int.0, align 1
  %permute_i64_256.1 = load <4 x i64>, ptr @int.1, align 1
  %permute_i64_256.r = call <4 x i64> @permute_i64_256(<4 x i64> %permute_i64_256.0, <4 x i64> %permute_i64_256.1)
  store <4 x i64> %permute_i64_256.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.permute_i64_256, i64 32, ptr @name.permute_i64_256)
  %permute_load_double_256.0 = load <4 x i64>, ptr @int.0, align 1
  %permute_load_double_256.r = call <4 x double> @permute_load_double_256(<4 x i64> %permute_load_double_256.0, ptr @double.1)
  store <4 x double> %permute_load_double_256.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.permute_load_double_256, i64 32, ptr @name.permute_load_double_256)
  %convert_128.0 = load <4 x float>, ptr @float.0, align 1
  %convert_128.r = call <8 x bfloat> @convert_128(<4 x float> %convert_128.0)
  store <8 x bfloat> %convert_128.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.convert_128, i64 16, ptr @name.convert_128)
  %convert_256.0 = load <8 x float>, ptr @float.0, align 1
  %convert_256.r = call <8 x bfloat> @convert_256(<8 x float> %convert_256.0)
  store <8 x bfloat> %convert_256.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.convert_256, i64 16, ptr @name.convert_256)
  %convert_512.0 = load <16 x float>, ptr @float.0, align 1
  %convert_512.r = call <16 x bfloat> @convert_512(<16 x float> %convert_512.0)
  store <16 x bfloat> %convert_512.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.convert_512, i64 32, ptr @name.convert_512)
  %convert_load_256.r = call <8 x bfloat> @convert_load_256(ptr @float.0)
  store <8 x bfloat> %convert_load_256.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.convert_load_256, i64 16, ptr @name.convert_load_256)
  %convert_load_512.r = call <16 x bfloat> @convert_load_512(ptr @float.0)
  store <16 x bfloat> %convert_load_512.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.convert_load_512, i64 32, ptr @name.convert_load_512)
  %convert_old_name_256.0 = load <8 x float>, ptr @float.0, align 1
  %convert_old_name_256.r = call <8 x bfloat> @convert_old_name_256(<8 x float> %convert_old_name_256.0)
  store <8 x bfloat> %convert_old_name_256.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.convert_old_name_256, i64 16, ptr @name.convert_old_name_256)
  %convert_masked_128.0 = load <4 x float>, ptr @float.0, align 1
  %convert_masked_128.1 = load <8 x bfloat>, ptr @bfloat.1, align 1
  %convert_masked_128.2 = load <4 x i1>, ptr @int.2, align 1
  %convert_masked_128.r = call <8 x bfloat> @convert_masked_128(<4 x float> %convert_masked_128.0, <8 x bfloat> %convert_masked_128.1, <4 x i1> %convert_masked_128.2)
  store <8 x bfloat> %convert_masked_128.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.convert_masked_128, i64 16, ptr @name.convert_masked_128)
  %convert_zeroed_128.0 = load <4 x float>, ptr @float.0, align 1
  %convert_zeroed_128.1 = load i8, ptr @int.1, align 1
  %convert_zeroed_128.r = call <8 x bfloat> @convert_zeroed_128(<4 x float> %convert_zeroed_128.0, i8 %convert_zeroed_128.1)
  store <8 x bfloat> %convert_zeroed_128.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.convert_zeroed_128, i64 16, ptr @name.convert_zeroed_128)
  %convert_all_128.0 = load <4 x float>, ptr @float.0, align 1
  %convert_all_128.r = call <8 x bfloat> @convert_all_128(<4 x float> %convert_all_128.0)
  store <8 x bfloat> %convert_all_128.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.convert_all_128, i64 16, ptr @name.convert_all_128)
  %convert_two_128.0 = load <4 x float>, ptr @float.0, align 1
  %convert_two_128.1 = load <4 x float>, ptr @float.1, align 1
  %convert_two_128.r = call <8 x bfloat> @convert_two_128(<4 x float> %convert_two_128.0, <4 x float> %convert_two_128.1)
  store <8 x bfloat> %convert_two_128.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.convert_two_128, i64 16, ptr @name.convert_two_128)
  %convert_two_256.0 = load <8 x float>, ptr @float.0, align 1
  %convert_two_256.1 = load <8 x float>, ptr @float.1, align 1
  %convert_two_256.r = call <16 x bfloat> @convert_two_256(<8 x float> %convert_two_256.0, <8 x float> %convert_two_256.1)
  store <16 x bfloat> %convert_two_256.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.convert_two_256, i64 32, ptr @name.convert_two_256)
  %convert_two_512.0 = load <16 x float>, ptr @float.0, align 1
  %convert_two_512.1 = load <16 x float>, ptr @float.1, align 1
  %convert_two_512.r = call <32 x bfloat> @convert_two_512(<16 x float> %convert_two_512.0, <16 x float> %convert_two_512.1)
  store <32 x bfloat> %convert_two_512.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.convert_two_512, i64 64, ptr @name.convert_two_512)
  %convert_two_load_512.0 = load <16 x float>, ptr @float.0, align 1
  %convert_two_load_512.r = call <32 x bfloat> @convert_two_load_512(<16 x float> %convert_two_load_512.0, ptr @float.1)
  store <32 x bfloat> %convert_two_load_512.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.convert_two_load_512, i64 64, ptr @name.convert_two_load_512)
  %dot_128.0 = load <4 x float>, ptr @float.0, align 1
  %dot_128.1 = load <8 x bfloat>, ptr @bfloat.1, align 1
  %dot_128.2 = load <8 x bfloat>, ptr @bfloat.2, align 1
  %dot_128.r = call <4 x float> @dot_128(<4 x float> %dot_128.0, <8 x bfloat> %dot_128.1, <8 x bfloat> %dot_128.2)
  store <4 x float> %dot_128.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.dot_128, i64 16, ptr @name.dot_128)
  %dot_256.0 = load <8 x float>, ptr @float.0, align 1
  %dot_256.1 = load <16 x bfloat>, ptr @bfloat.1, align 1
  %dot_256.2 = load <16 x bfloat>, ptr @bfloat.2, align 1
  %dot_256.r = call <8 x float> @dot_256(<8 x float> %dot_256.0, <16 x bfloat> %dot_256.1, <16 x bfloat> %dot_256.2)
  store <8 x float> %dot_256.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.dot_256, i64 32, ptr @name.dot_256)
  %dot_512.0 = load <16 x float>, ptr @float.0, align 1
  %dot_512.1 = load <32 x bfloat>, ptr @bfloat.1, align 1
  %dot_512.2 = load <32 x bfloat>, ptr @bfloat.2, align 1
  %dot_512.r = call <16 x float> @dot_512(<16 x float> %dot_512.0, <32 x bfloat> %dot_512.1, <32 x bfloat> %dot_512.2)
  store <16 x float> %dot_512.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.dot_512, i64 64, ptr @name.dot_512)
  %dot_512_load.0 = load <16 x float>, ptr @float.0, align 1
  %dot_512_load.1 = load <32 x bfloat>, ptr @bfloat.1, align 1
  %dot_512_load.r = call <16 x float> @dot_512_load(<16 x float> %dot_512_load.0, <32 x bfloat> %dot_512_load.1, ptr @bfloat.2)
  store <16 x float> %dot_512_load.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.dot_512_load, i64 64, ptr @name.dot_512_load)
  %dot_256_first_live.0 = load <8 x float>, ptr @float.0, align 1
  %dot_256_first_live.1 = load <16 x bfloat>, ptr @bfloat.1, align 1
  %dot_256_first_live.2 = load <16 x bfloat>, ptr @bfloat.2, align 1
  %dot_256_first_live.r = call <8 x float> @dot_256_first_live(<8 x float> %dot_256_first_live.0, <16 x bfloat> %dot_256_first_live.1, <16 x bfloat> %dot_256_first_live.2)
  store <8 x float> %dot_256_first_live.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.dot_256_first_live, i64 32, ptr @name.dot_256_first_live)
  %compressv_double_512.0 = load <8 x double>, ptr @double.0, align 1
  %compressv_double_512.1 = load <8 x double>, ptr @double.1, align 1
  %compressv_double_512.2 = load <8 x i1>, ptr @int.2, align 1
  %compressv_double_512.r = call <8 x double> @compressv_double_512(<8 x double> %compressv_double_512.0, <8 x double> %compressv_double_512.1, <8 x i1> %compressv_double_512.2)
  store <8 x double> %compressv_double_512.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.compressv_double_512, i64 64, ptr @name.compressv_double_512)
  %compressc_double_512.0 = load <8 x double>, ptr @double.0, align 1
  %compressc_double_512.1 = load <8 x i64>, ptr @int.1, align 1
  %compressc_double_512.r = call <8 x double> @compressc_double_512(<8 x double> %compressc_double_512.0, <8 x i64> %compressc_double_512.1)
  store <8 x double> %compressc_double_512.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.compressc_double_512, i64 64, ptr @name.compressc_double_512)
  %expandv_float_512.0 = load <16 x float>, ptr @float.0, align 1
  %expandv_float_512.1 = load <16 x float>, ptr @float.1, align 1
  %expandv_float_512.2 = load <16 x i1>, ptr @int.2, align 1
  %expandv_float_512.r = call <16 x float> @expandv_float_512(<16 x float> %expandv_float_512.0, <16 x float> %expandv_float_512.1, <16 x i1> %expandv_float_512.2)
  store <16 x float> %expandv_float_512.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.expandv_float_512, i64 64, ptr @name.expandv_float_512)
  %compressv_i16_512.0 = load <32 x i16>, ptr @int.0, align 1
  %compressv_i16_512.1 = load <32 x i16>, ptr @int.1, align 1
  %compressv_i16_512.2 = load <32 x i1>, ptr @int.2, align 1
  %compressv_i16_512.r = call <32 x i16> @compressv_i16_512(<32 x i16> %compressv_i16_512.0, <32 x i16> %compressv_i16_512.1, <32 x i1> %compressv_i16_512.2)
  store <32 x i16> %compressv_i16_512.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.compressv_i16_512, i64 64, ptr @name.compressv_i16_512)
  %expandc_i64_512.0 = load <8 x i64>, ptr @int.0, align 1
  %expandc_i64_512.1 = load <8 x i64>, ptr @int.1, align 1
  %expandc_i64_512.r = call <8 x i64> @expandc_i64_512(<8 x i64> %expandc_i64_512.0, <8 x i64> %expandc_i64_512.1)
  store <8 x i64> %expandc_i64_512.r, ptr %out, align 1
  call void @check(ptr %out, ptr @want.expandc_i64_512, i64 64, ptr @name.expandc_i64_512)
  %n = load i32, ptr @failures
  ret i32 %n
}

attributes #0 = { "target-cpu"="znver4" }
