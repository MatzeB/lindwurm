; Calls the functions of boundary_members.ll and counts wrong bytes. A result
; in memory also goes to a buffer passed as the hidden pointer it is, behind
; whose result no byte may change.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@failures = internal global i32 0
@wanted = internal global [256 x i8] zeroinitializer, align 64
@got = internal global [256 x i8] zeroinitializer, align 64

declare i32 @puts(ptr)
declare i32 @memcmp(ptr, ptr, i64)
declare ptr @memset(ptr, i32, i64)
declare void @take_short({ <2 x float>, i32 }, ptr)
declare { <2 x float>, i32 } @give_short(ptr)
@value_short = internal global { <2 x float>, i32 } { <2 x float> <float 0x473CD68700000000, float 0x3E63C1A6E0000000>, i32 -1499225008 }, align 16
@name_short = private constant [6 x i8] c"short\00"

define internal void @test_short() {
  %x = load { <2 x float>, i32 }, ptr @value_short, align 16
  %c0 = call ptr @memset(ptr @wanted, i32 0, i64 256)
  store { <2 x float>, i32 } %x, ptr @wanted, align 16
  %c1 = call ptr @memset(ptr @got, i32 0, i64 256)
  call void @take_short({ <2 x float>, i32 } %x, ptr @got)
  call void @check(ptr @name_short)
  %c2 = call ptr @memset(ptr @got, i32 0, i64 256)
  %y = call { <2 x float>, i32 } @give_short(ptr @value_short)
  store { <2 x float>, i32 } %y, ptr @got, align 16
  call void @check(ptr @name_short)
  ret void
}

declare void @take_lanes({ <3 x i8>, <1 x i64> }, ptr)
declare { <3 x i8>, <1 x i64> } @give_lanes(ptr)
@value_lanes = internal global { <3 x i8>, <1 x i64> } { <3 x i8> <i8 12, i8 18, i8 -46>, <1 x i64> <i64 1736392818365009963> }, align 16
@name_lanes = private constant [6 x i8] c"lanes\00"

define internal void @test_lanes() {
  %x = load { <3 x i8>, <1 x i64> }, ptr @value_lanes, align 16
  %c0 = call ptr @memset(ptr @wanted, i32 0, i64 256)
  store { <3 x i8>, <1 x i64> } %x, ptr @wanted, align 16
  %c1 = call ptr @memset(ptr @got, i32 0, i64 256)
  call void @take_lanes({ <3 x i8>, <1 x i64> } %x, ptr @got)
  call void @check(ptr @name_lanes)
  %c2 = call ptr @memset(ptr @got, i32 0, i64 256)
  %y = call { <3 x i8>, <1 x i64> } @give_lanes(ptr @value_lanes)
  store { <3 x i8>, <1 x i64> } %y, ptr @got, align 16
  call void @check(ptr @name_lanes)
  ret void
}

declare void @take_masks({ <4 x i1>, <2 x i8>, half }, ptr)
declare { <4 x i1>, <2 x i8>, half } @give_masks(ptr)
@value_masks = internal global { <4 x i1>, <2 x i8>, half } { <4 x i1> <i1 false, i1 true, i1 false, i1 true>, <2 x i8> <i8 -127, i8 54>, half 0xH0D99 }, align 16
@name_masks = private constant [6 x i8] c"masks\00"

define internal void @test_masks() {
  %x = load { <4 x i1>, <2 x i8>, half }, ptr @value_masks, align 16
  %c0 = call ptr @memset(ptr @wanted, i32 0, i64 256)
  store { <4 x i1>, <2 x i8>, half } %x, ptr @wanted, align 16
  %c1 = call ptr @memset(ptr @got, i32 0, i64 256)
  call void @take_masks({ <4 x i1>, <2 x i8>, half } %x, ptr @got)
  call void @check(ptr @name_masks)
  %c2 = call ptr @memset(ptr @got, i32 0, i64 256)
  %y = call { <4 x i1>, <2 x i8>, half } @give_masks(ptr @value_masks)
  store { <4 x i1>, <2 x i8>, half } %y, ptr @got, align 16
  call void @check(ptr @name_masks)
  ret void
}

declare void @take_threes({ <3 x float>, <3 x i32> }, ptr)
declare { <3 x float>, <3 x i32> } @give_threes(ptr)
@value_threes = internal global { <3 x float>, <3 x i32> } { <3 x float> <float 0x3EC06CEB40000000, float 0x3BEC4171E0000000, float 0x40E71EFB20000000>, <3 x i32> <i32 1823296038, i32 253877686, i32 -743664465> }, align 16
@name_threes = private constant [7 x i8] c"threes\00"

define internal void @test_threes() {
  %x = load { <3 x float>, <3 x i32> }, ptr @value_threes, align 16
  %c0 = call ptr @memset(ptr @wanted, i32 0, i64 256)
  store { <3 x float>, <3 x i32> } %x, ptr @wanted, align 16
  %c1 = call ptr @memset(ptr @got, i32 0, i64 256)
  call void @take_threes({ <3 x float>, <3 x i32> } %x, ptr @got)
  call void @check(ptr @name_threes)
  %c2 = call ptr @memset(ptr @got, i32 0, i64 256)
  %y = call { <3 x float>, <3 x i32> } @give_threes(ptr @value_threes)
  store { <3 x float>, <3 x i32> } %y, ptr @got, align 16
  call void @check(ptr @name_threes)
  ret void
}

declare void @take_words({ <6 x i16>, bfloat, i24 }, ptr)
declare { <6 x i16>, bfloat, i24 } @give_words(ptr)
@value_words = internal global { <6 x i16>, bfloat, i24 } { <6 x i16> <i16 -28479, i16 8113, i16 -3444, i16 14630, i16 -24208, i16 -24417>, bfloat 0xRF9BF, i24 1037872 }, align 16
@name_words = private constant [6 x i8] c"words\00"

define internal void @test_words() {
  %x = load { <6 x i16>, bfloat, i24 }, ptr @value_words, align 16
  %c0 = call ptr @memset(ptr @wanted, i32 0, i64 256)
  store { <6 x i16>, bfloat, i24 } %x, ptr @wanted, align 16
  %c1 = call ptr @memset(ptr @got, i32 0, i64 256)
  call void @take_words({ <6 x i16>, bfloat, i24 } %x, ptr @got)
  call void @check(ptr @name_words)
  %c2 = call ptr @memset(ptr @got, i32 0, i64 256)
  %y = call { <6 x i16>, bfloat, i24 } @give_words(ptr @value_words)
  store { <6 x i16>, bfloat, i24 } %y, ptr @got, align 16
  call void @check(ptr @name_words)
  ret void
}

declare void @take_nested({ [2 x <2 x float>], i1 }, ptr)
declare { [2 x <2 x float>], i1 } @give_nested(ptr)
@value_nested = internal global { [2 x <2 x float>], i1 } { [2 x <2 x float>] [<2 x float> <float 0xC167A099E0000000, float 0x38D19B4280000000>, <2 x float> <float 0xBB9D7B5980000000, float 0x40FD9AF600000000>], i1 true }, align 16
@name_nested = private constant [7 x i8] c"nested\00"

define internal void @test_nested() {
  %x = load { [2 x <2 x float>], i1 }, ptr @value_nested, align 16
  %c0 = call ptr @memset(ptr @wanted, i32 0, i64 256)
  store { [2 x <2 x float>], i1 } %x, ptr @wanted, align 16
  %c1 = call ptr @memset(ptr @got, i32 0, i64 256)
  call void @take_nested({ [2 x <2 x float>], i1 } %x, ptr @got)
  call void @check(ptr @name_nested)
  %c2 = call ptr @memset(ptr @got, i32 0, i64 256)
  %y = call { [2 x <2 x float>], i1 } @give_nested(ptr @value_nested)
  store { [2 x <2 x float>], i1 } %y, ptr @got, align 16
  call void @check(ptr @name_nested)
  ret void
}

declare void @take_wide({ <8 x float>, i32 }, ptr)
declare { <8 x float>, i32 } @give_wide(ptr)
@value_wide = internal global { <8 x float>, i32 } { <8 x float> <float 0x3CB2F7D5A0000000, float 0x3A59964840000000, float 0xB9FD4C7D80000000, float 0xBCF4ECCB00000000, float 0xC51DA0AB00000000, float 0xBAF2F75280000000, float 0x415C3B7C40000000, float 0xC2474E6D20000000>, i32 806899909 }, align 16
@name_wide = private constant [5 x i8] c"wide\00"

define internal void @test_wide() {
  %x = load { <8 x float>, i32 }, ptr @value_wide, align 16
  %c0 = call ptr @memset(ptr @wanted, i32 0, i64 256)
  store { <8 x float>, i32 } %x, ptr @wanted, align 16
  %c1 = call ptr @memset(ptr @got, i32 0, i64 256)
  call void @take_wide({ <8 x float>, i32 } %x, ptr @got)
  call void @check(ptr @name_wide)
  %c2 = call ptr @memset(ptr @got, i32 0, i64 256)
  %y = call { <8 x float>, i32 } @give_wide(ptr @value_wide)
  store { <8 x float>, i32 } %y, ptr @got, align 16
  call void @check(ptr @name_wide)
  ret void
}

declare void @take_doubles({ <3 x double>, i8 }, ptr)
declare { <3 x double>, i8 } @give_doubles(ptr)
@value_doubles = internal global { <3 x double>, i8 } { <3 x double> <double 0x462135D25F557203, double 0x4842F037B64CE422, double 0x9A6769B10F4205B4>, i8 127 }, align 16
@name_doubles = private constant [8 x i8] c"doubles\00"

define internal void @test_doubles() {
  %x = load { <3 x double>, i8 }, ptr @value_doubles, align 16
  %c0 = call ptr @memset(ptr @wanted, i32 0, i64 256)
  store { <3 x double>, i8 } %x, ptr @wanted, align 16
  %c1 = call ptr @memset(ptr @got, i32 0, i64 256)
  call void @take_doubles({ <3 x double>, i8 } %x, ptr @got)
  call void @check(ptr @name_doubles)
  %c2 = call ptr @memset(ptr @got, i32 0, i64 256)
  %y = call { <3 x double>, i8 } @give_doubles(ptr @value_doubles)
  store { <3 x double>, i8 } %y, ptr @got, align 16
  call void @check(ptr @name_doubles)
  ret void
}

declare void @take_pointers({ <2 x ptr>, <1 x ptr> }, ptr)
declare { <2 x ptr>, <1 x ptr> } @give_pointers(ptr)
@value_pointers = internal global { <2 x ptr>, <1 x ptr> } { <2 x ptr> <ptr inttoptr (i64 9808507260218814804 to ptr), ptr inttoptr (i64 14337340360533389438 to ptr)>, <1 x ptr> <ptr inttoptr (i64 8588838448975835887 to ptr)> }, align 16
@name_pointers = private constant [9 x i8] c"pointers\00"

define internal void @test_pointers() {
  %x = load { <2 x ptr>, <1 x ptr> }, ptr @value_pointers, align 16
  %c0 = call ptr @memset(ptr @wanted, i32 0, i64 256)
  store { <2 x ptr>, <1 x ptr> } %x, ptr @wanted, align 16
  %c1 = call ptr @memset(ptr @got, i32 0, i64 256)
  call void @take_pointers({ <2 x ptr>, <1 x ptr> } %x, ptr @got)
  call void @check(ptr @name_pointers)
  %c2 = call ptr @memset(ptr @got, i32 0, i64 256)
  %y = call { <2 x ptr>, <1 x ptr> } @give_pointers(ptr @value_pointers)
  store { <2 x ptr>, <1 x ptr> } %y, ptr @got, align 16
  call void @check(ptr @name_pointers)
  ret void
}

declare void @take_odd_mask({ <3 x i1>, i96 }, ptr)
declare { <3 x i1>, i96 } @give_odd_mask(ptr)
@value_odd_mask = internal global { <3 x i1>, i96 } { <3 x i1> <i1 true, i1 true, i1 false>, i96 19682381798843561371604396376 }, align 16
@name_odd_mask = private constant [9 x i8] c"odd_mask\00"

define internal void @test_odd_mask() {
  %x = load { <3 x i1>, i96 }, ptr @value_odd_mask, align 16
  %c0 = call ptr @memset(ptr @wanted, i32 0, i64 256)
  store { <3 x i1>, i96 } %x, ptr @wanted, align 16
  %c1 = call ptr @memset(ptr @got, i32 0, i64 256)
  call void @take_odd_mask({ <3 x i1>, i96 } %x, ptr @got)
  call void @check(ptr @name_odd_mask)
  %c2 = call ptr @memset(ptr @got, i32 0, i64 256)
  %y = call { <3 x i1>, i96 } @give_odd_mask(ptr @value_odd_mask)
  store { <3 x i1>, i96 } %y, ptr @got, align 16
  call void @check(ptr @name_odd_mask)
  ret void
}

declare void @take_one(<1 x i64>, ptr)
declare <1 x i64> @give_one(ptr)
@value_one = internal global <1 x i64> <i64 3316111241534796839>, align 16
@name_one = private constant [4 x i8] c"one\00"

define internal void @test_one() {
  %x = load <1 x i64>, ptr @value_one, align 16
  %c0 = call ptr @memset(ptr @wanted, i32 0, i64 256)
  store <1 x i64> %x, ptr @wanted, align 16
  %c1 = call ptr @memset(ptr @got, i32 0, i64 256)
  call void @take_one(<1 x i64> %x, ptr @got)
  call void @check(ptr @name_one)
  %c2 = call ptr @memset(ptr @got, i32 0, i64 256)
  %y = call <1 x i64> @give_one(ptr @value_one)
  store <1 x i64> %y, ptr @got, align 16
  call void @check(ptr @name_one)
  ret void
}

declare void @take_bytes(<5 x i8>, ptr)
declare <5 x i8> @give_bytes(ptr)
@value_bytes = internal global <5 x i8> <i8 -78, i8 -57, i8 62, i8 20, i8 -109>, align 16
@name_bytes = private constant [6 x i8] c"bytes\00"

define internal void @test_bytes() {
  %x = load <5 x i8>, ptr @value_bytes, align 16
  %c0 = call ptr @memset(ptr @wanted, i32 0, i64 256)
  store <5 x i8> %x, ptr @wanted, align 16
  %c1 = call ptr @memset(ptr @got, i32 0, i64 256)
  call void @take_bytes(<5 x i8> %x, ptr @got)
  call void @check(ptr @name_bytes)
  %c2 = call ptr @memset(ptr @got, i32 0, i64 256)
  %y = call <5 x i8> @give_bytes(ptr @value_bytes)
  store <5 x i8> %y, ptr @got, align 16
  call void @check(ptr @name_bytes)
  ret void
}

declare void @take_shorts(<3 x i16>, ptr)
declare <3 x i16> @give_shorts(ptr)
@value_shorts = internal global <3 x i16> <i16 19677, i16 -31117, i16 32447>, align 16
@name_shorts = private constant [7 x i8] c"shorts\00"

define internal void @test_shorts() {
  %x = load <3 x i16>, ptr @value_shorts, align 16
  %c0 = call ptr @memset(ptr @wanted, i32 0, i64 256)
  store <3 x i16> %x, ptr @wanted, align 16
  %c1 = call ptr @memset(ptr @got, i32 0, i64 256)
  call void @take_shorts(<3 x i16> %x, ptr @got)
  call void @check(ptr @name_shorts)
  %c2 = call ptr @memset(ptr @got, i32 0, i64 256)
  %y = call <3 x i16> @give_shorts(ptr @value_shorts)
  store <3 x i16> %y, ptr @got, align 16
  call void @check(ptr @name_shorts)
  ret void
}

declare void @take_plain_wide(<8 x i32>, ptr)
declare <8 x i32> @give_plain_wide(ptr)
@value_plain_wide = internal global <8 x i32> <i32 -536280377, i32 1475216845, i32 -1162023648, i32 1927728186, i32 1236683272, i32 -1679508228, i32 -85148360, i32 314395342>, align 16
@name_plain_wide = private constant [11 x i8] c"plain_wide\00"

define internal void @test_plain_wide() {
  %x = load <8 x i32>, ptr @value_plain_wide, align 16
  %c0 = call ptr @memset(ptr @wanted, i32 0, i64 256)
  store <8 x i32> %x, ptr @wanted, align 16
  %c1 = call ptr @memset(ptr @got, i32 0, i64 256)
  call void @take_plain_wide(<8 x i32> %x, ptr @got)
  call void @check(ptr @name_plain_wide)
  %c2 = call ptr @memset(ptr @got, i32 0, i64 256)
  %y = call <8 x i32> @give_plain_wide(ptr @value_plain_wide)
  store <8 x i32> %y, ptr @got, align 16
  call void @check(ptr @name_plain_wide)
  ret void
}

declare void @take_plain_odd(<6 x float>, ptr)
declare <6 x float> @give_plain_odd(ptr)
@value_plain_odd = internal global <6 x float> <float 0x404731E200000000, float 0x3AB1431D00000000, float 0xBD8A7F9FE0000000, float 0x46FD0EAAA0000000, float 0x3EC595F040000000, float 0x47712F92E0000000>, align 16
@name_plain_odd = private constant [10 x i8] c"plain_odd\00"

define internal void @test_plain_odd() {
  %x = load <6 x float>, ptr @value_plain_odd, align 16
  %c0 = call ptr @memset(ptr @wanted, i32 0, i64 256)
  store <6 x float> %x, ptr @wanted, align 16
  %c1 = call ptr @memset(ptr @got, i32 0, i64 256)
  call void @take_plain_odd(<6 x float> %x, ptr @got)
  call void @check(ptr @name_plain_odd)
  %c2 = call ptr @memset(ptr @got, i32 0, i64 256)
  %y = call <6 x float> @give_plain_odd(ptr @value_plain_odd)
  store <6 x float> %y, ptr @got, align 16
  call void @check(ptr @name_plain_odd)
  ret void
}

declare void @take_sixteen(<16 x float>, ptr)
declare <16 x float> @give_sixteen(ptr)
@value_sixteen = internal global <16 x float> <float 0xB942063A00000000, float 0xC0F75D53C0000000, float 0xC4B63A7E40000000, float 0xC523EA0AE0000000, float 0x3D8A383980000000, float 0xBDAFDC11E0000000, float 0xC00513F9A0000000, float 0xC4DE806360000000, float 0x39293BED40000000, float 0xB981041FC0000000, float 0xBC6AD3DAC0000000, float 0x433BD04520000000, float 0xB910BC2340000000, float 0x43C1010160000000, float 0xBD029F66C0000000, float 0xC145479020000000>, align 16
@name_sixteen = private constant [8 x i8] c"sixteen\00"

define internal void @test_sixteen() {
  %x = load <16 x float>, ptr @value_sixteen, align 16
  %c0 = call ptr @memset(ptr @wanted, i32 0, i64 256)
  store <16 x float> %x, ptr @wanted, align 16
  %c1 = call ptr @memset(ptr @got, i32 0, i64 256)
  call void @take_sixteen(<16 x float> %x, ptr @got)
  call void @check(ptr @name_sixteen)
  %c2 = call ptr @memset(ptr @got, i32 0, i64 256)
  %y = call <16 x float> @give_sixteen(ptr @value_sixteen)
  store <16 x float> %y, ptr @got, align 16
  call void @check(ptr @name_sixteen)
  ret void
}

declare void @take_plain_mem(<64 x i16>, ptr)
declare <64 x i16> @give_plain_mem(ptr)
@value_plain_mem = internal global <64 x i16> <i16 -453, i16 -20891, i16 -11671, i16 29205, i16 18651, i16 -18572, i16 25283, i16 -7403, i16 -21716, i16 22741, i16 1478, i16 -3890, i16 30257, i16 23295, i16 11013, i16 -25499, i16 7673, i16 32354, i16 3863, i16 14300, i16 -15190, i16 18837, i16 8476, i16 -17147, i16 16227, i16 26076, i16 25621, i16 -5452, i16 -8427, i16 32539, i16 5280, i16 10902, i16 29437, i16 26322, i16 -29528, i16 18208, i16 -7643, i16 8973, i16 -11844, i16 28214, i16 -8914, i16 -29477, i16 18246, i16 -19242, i16 27216, i16 -887, i16 23512, i16 -20794, i16 -7590, i16 24932, i16 -2771, i16 15122, i16 9890, i16 5438, i16 11548, i16 9915, i16 15201, i16 -22380, i16 15291, i16 790, i16 31782, i16 -11070, i16 -26928, i16 11950>, align 16
@name_plain_mem = private constant [10 x i8] c"plain_mem\00"

define internal void @test_plain_mem() {
  %x = load <64 x i16>, ptr @value_plain_mem, align 16
  %c0 = call ptr @memset(ptr @wanted, i32 0, i64 256)
  store <64 x i16> %x, ptr @wanted, align 16
  %c1 = call ptr @memset(ptr @got, i32 0, i64 256)
  call void @take_plain_mem(<64 x i16> %x, ptr @got)
  call void @check(ptr @name_plain_mem)
  %c2 = call ptr @memset(ptr @got, i32 0, i64 256)
  %y = call <64 x i16> @give_plain_mem(ptr @value_plain_mem)
  store <64 x i16> %y, ptr @got, align 16
  call void @check(ptr @name_plain_mem)
  ret void
}

declare void @take_mem_short({ i64, i64, i64, i64, <2 x float> }, ptr)
declare { i64, i64, i64, i64, <2 x float> } @give_mem_short(ptr)
@value_mem_short = internal global { i64, i64, i64, i64, <2 x float> } { i64 5200704002102353093, i64 2687255131821197145, i64 -8585281452696923153, i64 -7197690125025319187, <2 x float> <float 0xBD2F77A220000000, float 0xBA1FC73800000000> }, align 16
@name_mem_short = private constant [10 x i8] c"mem_short\00"

define internal void @test_mem_short() {
  %x = load { i64, i64, i64, i64, <2 x float> }, ptr @value_mem_short, align 16
  %c0 = call ptr @memset(ptr @wanted, i32 0, i64 256)
  store { i64, i64, i64, i64, <2 x float> } %x, ptr @wanted, align 16
  %c1 = call ptr @memset(ptr @got, i32 0, i64 256)
  call void @take_mem_short({ i64, i64, i64, i64, <2 x float> } %x, ptr @got)
  call void @check(ptr @name_mem_short)
  %c2 = call ptr @memset(ptr @got, i32 0, i64 256)
  %y = call { i64, i64, i64, i64, <2 x float> } @give_mem_short(ptr @value_mem_short)
  store { i64, i64, i64, i64, <2 x float> } %y, ptr @got, align 16
  call void @check(ptr @name_mem_short)
  %c3 = call ptr @memset(ptr @got, i32 0, i64 256)
  %z = call ptr @give_mem_short(ptr @got, ptr @value_mem_short)
  call void @check(ptr @name_mem_short)
  ret void
}

declare void @take_mem_odd({ i64, i64, i64, i64, half, i24, i1, i7, i96, bfloat, i48, i65 }, ptr)
declare { i64, i64, i64, i64, half, i24, i1, i7, i96, bfloat, i48, i65 } @give_mem_odd(ptr)
@value_mem_odd = internal global { i64, i64, i64, i64, half, i24, i1, i7, i96, bfloat, i48, i65 } { i64 -2597265599662640851, i64 -918206032202219754, i64 -6364745422365618444, i64 -4800124162287111461, half 0xH3DD2, i24 -1685557, i1 true, i7 -29, i96 -25307447687185465498473148234, bfloat 0xRC841, i48 112044497105315, i65 7270231112342010372 }, align 16
@name_mem_odd = private constant [8 x i8] c"mem_odd\00"

define internal void @test_mem_odd() {
  %x = load { i64, i64, i64, i64, half, i24, i1, i7, i96, bfloat, i48, i65 }, ptr @value_mem_odd, align 16
  %c0 = call ptr @memset(ptr @wanted, i32 0, i64 256)
  store { i64, i64, i64, i64, half, i24, i1, i7, i96, bfloat, i48, i65 } %x, ptr @wanted, align 16
  %c1 = call ptr @memset(ptr @got, i32 0, i64 256)
  call void @take_mem_odd({ i64, i64, i64, i64, half, i24, i1, i7, i96, bfloat, i48, i65 } %x, ptr @got)
  call void @check(ptr @name_mem_odd)
  %c2 = call ptr @memset(ptr @got, i32 0, i64 256)
  %y = call { i64, i64, i64, i64, half, i24, i1, i7, i96, bfloat, i48, i65 } @give_mem_odd(ptr @value_mem_odd)
  store { i64, i64, i64, i64, half, i24, i1, i7, i96, bfloat, i48, i65 } %y, ptr @got, align 16
  call void @check(ptr @name_mem_odd)
  %c3 = call ptr @memset(ptr @got, i32 0, i64 256)
  %z = call ptr @give_mem_odd(ptr @got, ptr @value_mem_odd)
  call void @check(ptr @name_mem_odd)
  ret void
}

declare void @take_mem_vectors({ i64, i64, i64, i64, <3 x float>, <8 x i1>, <3 x i8>, <7 x i16>, <6 x float>, fp128 }, ptr)
declare { i64, i64, i64, i64, <3 x float>, <8 x i1>, <3 x i8>, <7 x i16>, <6 x float>, fp128 } @give_mem_vectors(ptr)
@value_mem_vectors = internal global { i64, i64, i64, i64, <3 x float>, <8 x i1>, <3 x i8>, <7 x i16>, <6 x float>, fp128 } { i64 -6746166792604543908, i64 1148269644428306566, i64 1242344223471815037, i64 3851001040557255949, <3 x float> <float 0x3AA99D8620000000, float 0x3D84885F20000000, float 0xB8E9286120000000>, <8 x i1> <i1 false, i1 false, i1 true, i1 false, i1 true, i1 false, i1 true, i1 false>, <3 x i8> <i8 -99, i8 6, i8 18>, <7 x i16> <i16 -8236, i16 13628, i16 -25293, i16 24656, i16 9735, i16 -23960, i16 16531>, <6 x float> <float 0xBD9331AF80000000, float 0xBDE5DF01E0000000, float 0x3A0C3FB240000000, float 0x45A0F9D860000000, float 0x47BE40E480000000, float 0x3FB962BAE0000000>, fp128 0xL4FD58DBE7BDC968B0D15E25A15FC899E }, align 16
@name_mem_vectors = private constant [12 x i8] c"mem_vectors\00"

define internal void @test_mem_vectors() {
  %x = load { i64, i64, i64, i64, <3 x float>, <8 x i1>, <3 x i8>, <7 x i16>, <6 x float>, fp128 }, ptr @value_mem_vectors, align 16
  %c0 = call ptr @memset(ptr @wanted, i32 0, i64 256)
  store { i64, i64, i64, i64, <3 x float>, <8 x i1>, <3 x i8>, <7 x i16>, <6 x float>, fp128 } %x, ptr @wanted, align 16
  %c1 = call ptr @memset(ptr @got, i32 0, i64 256)
  call void @take_mem_vectors({ i64, i64, i64, i64, <3 x float>, <8 x i1>, <3 x i8>, <7 x i16>, <6 x float>, fp128 } %x, ptr @got)
  call void @check(ptr @name_mem_vectors)
  %c2 = call ptr @memset(ptr @got, i32 0, i64 256)
  %y = call { i64, i64, i64, i64, <3 x float>, <8 x i1>, <3 x i8>, <7 x i16>, <6 x float>, fp128 } @give_mem_vectors(ptr @value_mem_vectors)
  store { i64, i64, i64, i64, <3 x float>, <8 x i1>, <3 x i8>, <7 x i16>, <6 x float>, fp128 } %y, ptr @got, align 16
  call void @check(ptr @name_mem_vectors)
  %c3 = call ptr @memset(ptr @got, i32 0, i64 256)
  %z = call ptr @give_mem_vectors(ptr @got, ptr @value_mem_vectors)
  call void @check(ptr @name_mem_vectors)
  ret void
}

declare void @take_mem_packed(<{ i8, i64, i64, i64, <3 x i16>, i40, <1 x half> }>, ptr)
declare <{ i8, i64, i64, i64, <3 x i16>, i40, <1 x half> }> @give_mem_packed(ptr)
@value_mem_packed = internal global <{ i8, i64, i64, i64, <3 x i16>, i40, <1 x half> }> <{ i8 -65, i64 -4789674525468460162, i64 8829016395800320922, i64 -5680549898480525893, <3 x i16> <i16 10580, i16 -31698, i16 1513>, i40 -54953183114, <1 x half> <half 0xHC7B7> }>, align 16
@name_mem_packed = private constant [11 x i8] c"mem_packed\00"

define internal void @test_mem_packed() {
  %x = load <{ i8, i64, i64, i64, <3 x i16>, i40, <1 x half> }>, ptr @value_mem_packed, align 16
  %c0 = call ptr @memset(ptr @wanted, i32 0, i64 256)
  store <{ i8, i64, i64, i64, <3 x i16>, i40, <1 x half> }> %x, ptr @wanted, align 16
  %c1 = call ptr @memset(ptr @got, i32 0, i64 256)
  call void @take_mem_packed(<{ i8, i64, i64, i64, <3 x i16>, i40, <1 x half> }> %x, ptr @got)
  call void @check(ptr @name_mem_packed)
  %c2 = call ptr @memset(ptr @got, i32 0, i64 256)
  %y = call <{ i8, i64, i64, i64, <3 x i16>, i40, <1 x half> }> @give_mem_packed(ptr @value_mem_packed)
  store <{ i8, i64, i64, i64, <3 x i16>, i40, <1 x half> }> %y, ptr @got, align 16
  call void @check(ptr @name_mem_packed)
  %c3 = call ptr @memset(ptr @got, i32 0, i64 256)
  %z = call ptr @give_mem_packed(ptr @got, ptr @value_mem_packed)
  call void @check(ptr @name_mem_packed)
  ret void
}

declare void @take_mem_last({ i64, i64, i64, i64, <4 x i8> }, ptr)
declare { i64, i64, i64, i64, <4 x i8> } @give_mem_last(ptr)
@value_mem_last = internal global { i64, i64, i64, i64, <4 x i8> } { i64 2704339469583765301, i64 -8426981420996999963, i64 498845873942656323, i64 -8704844390048880598, <4 x i8> <i8 76, i8 -6, i8 -92, i8 -35> }, align 16
@name_mem_last = private constant [9 x i8] c"mem_last\00"

define internal void @test_mem_last() {
  %x = load { i64, i64, i64, i64, <4 x i8> }, ptr @value_mem_last, align 16
  %c0 = call ptr @memset(ptr @wanted, i32 0, i64 256)
  store { i64, i64, i64, i64, <4 x i8> } %x, ptr @wanted, align 16
  %c1 = call ptr @memset(ptr @got, i32 0, i64 256)
  call void @take_mem_last({ i64, i64, i64, i64, <4 x i8> } %x, ptr @got)
  call void @check(ptr @name_mem_last)
  %c2 = call ptr @memset(ptr @got, i32 0, i64 256)
  %y = call { i64, i64, i64, i64, <4 x i8> } @give_mem_last(ptr @value_mem_last)
  store { i64, i64, i64, i64, <4 x i8> } %y, ptr @got, align 16
  call void @check(ptr @name_mem_last)
  %c3 = call ptr @memset(ptr @got, i32 0, i64 256)
  %z = call ptr @give_mem_last(ptr @got, ptr @value_mem_last)
  call void @check(ptr @name_mem_last)
  ret void
}

declare void @take_mem_wide({ i64, i64, i64, i64, <8 x float>, <5 x i16> }, ptr)
declare { i64, i64, i64, i64, <8 x float>, <5 x i16> } @give_mem_wide(ptr)
@value_mem_wide = internal global { i64, i64, i64, i64, <8 x float>, <5 x i16> } { i64 -5604180224870942814, i64 4816725183789220086, i64 6764417186681694232, i64 3081381641390891476, <8 x float> <float 0x4461DCEDE0000000, float 0x40911E44E0000000, float 0xC484849180000000, float 0xBD56181160000000, float 0xBBADBB77A0000000, float 0xC50F90CA40000000, float 0xC7DA911620000000, float 0xC5B42D6040000000>, <5 x i16> <i16 12789, i16 -12709, i16 15688, i16 -11906, i16 26259> }, align 16
@name_mem_wide = private constant [9 x i8] c"mem_wide\00"

define internal void @test_mem_wide() {
  %x = load { i64, i64, i64, i64, <8 x float>, <5 x i16> }, ptr @value_mem_wide, align 16
  %c0 = call ptr @memset(ptr @wanted, i32 0, i64 256)
  store { i64, i64, i64, i64, <8 x float>, <5 x i16> } %x, ptr @wanted, align 16
  %c1 = call ptr @memset(ptr @got, i32 0, i64 256)
  call void @take_mem_wide({ i64, i64, i64, i64, <8 x float>, <5 x i16> } %x, ptr @got)
  call void @check(ptr @name_mem_wide)
  %c2 = call ptr @memset(ptr @got, i32 0, i64 256)
  %y = call { i64, i64, i64, i64, <8 x float>, <5 x i16> } @give_mem_wide(ptr @value_mem_wide)
  store { i64, i64, i64, i64, <8 x float>, <5 x i16> } %y, ptr @got, align 16
  call void @check(ptr @name_mem_wide)
  %c3 = call ptr @memset(ptr @got, i32 0, i64 256)
  %z = call ptr @give_mem_wide(ptr @got, ptr @value_mem_wide)
  call void @check(ptr @name_mem_wide)
  ret void
}

declare void @take_mem_pointers({ i64, i64, i64, i64, <3 x ptr>, <7 x ptr>, <1 x ptr> }, ptr)
declare { i64, i64, i64, i64, <3 x ptr>, <7 x ptr>, <1 x ptr> } @give_mem_pointers(ptr)
@value_mem_pointers = internal global { i64, i64, i64, i64, <3 x ptr>, <7 x ptr>, <1 x ptr> } { i64 -3627993656693599897, i64 3687835878267001189, i64 9090220536709249208, i64 -4962100419917109874, <3 x ptr> <ptr inttoptr (i64 18254964120391204406 to ptr), ptr inttoptr (i64 14575033254955901532 to ptr), ptr inttoptr (i64 8711291595683002683 to ptr)>, <7 x ptr> <ptr inttoptr (i64 3572118683379122258 to ptr), ptr inttoptr (i64 11162844756621991460 to ptr), ptr inttoptr (i64 6350862140615568392 to ptr), ptr inttoptr (i64 14915405330450842441 to ptr), ptr inttoptr (i64 13339356320099245831 to ptr), ptr inttoptr (i64 6447499695184941036 to ptr), ptr inttoptr (i64 17976628407973899229 to ptr)>, <1 x ptr> <ptr inttoptr (i64 1485666276295100165 to ptr)> }, align 16
@name_mem_pointers = private constant [13 x i8] c"mem_pointers\00"

define internal void @test_mem_pointers() {
  %x = load { i64, i64, i64, i64, <3 x ptr>, <7 x ptr>, <1 x ptr> }, ptr @value_mem_pointers, align 16
  %c0 = call ptr @memset(ptr @wanted, i32 0, i64 256)
  store { i64, i64, i64, i64, <3 x ptr>, <7 x ptr>, <1 x ptr> } %x, ptr @wanted, align 16
  %c1 = call ptr @memset(ptr @got, i32 0, i64 256)
  call void @take_mem_pointers({ i64, i64, i64, i64, <3 x ptr>, <7 x ptr>, <1 x ptr> } %x, ptr @got)
  call void @check(ptr @name_mem_pointers)
  %c2 = call ptr @memset(ptr @got, i32 0, i64 256)
  %y = call { i64, i64, i64, i64, <3 x ptr>, <7 x ptr>, <1 x ptr> } @give_mem_pointers(ptr @value_mem_pointers)
  store { i64, i64, i64, i64, <3 x ptr>, <7 x ptr>, <1 x ptr> } %y, ptr @got, align 16
  call void @check(ptr @name_mem_pointers)
  %c3 = call ptr @memset(ptr @got, i32 0, i64 256)
  %z = call ptr @give_mem_pointers(ptr @got, ptr @value_mem_pointers)
  call void @check(ptr @name_mem_pointers)
  ret void
}

define internal void @check(ptr %name) {
  %order = call i32 @memcmp(ptr @wanted, ptr @got, i64 256)
  %ok = icmp eq i32 %order, 0
  br i1 %ok, label %done, label %failed

failed:
  %printed = call i32 @puts(ptr %name)
  %count = load i32, ptr @failures
  %more = add i32 %count, 1
  store i32 %more, ptr @failures
  br label %done

done:
  ret void
}

define i32 @main() {
  call void @test_short()
  call void @test_lanes()
  call void @test_masks()
  call void @test_threes()
  call void @test_words()
  call void @test_nested()
  call void @test_wide()
  call void @test_doubles()
  call void @test_pointers()
  call void @test_odd_mask()
  call void @test_one()
  call void @test_bytes()
  call void @test_shorts()
  call void @test_plain_wide()
  call void @test_plain_odd()
  call void @test_sixteen()
  call void @test_plain_mem()
  call void @test_mem_short()
  call void @test_mem_odd()
  call void @test_mem_vectors()
  call void @test_mem_packed()
  call void @test_mem_last()
  call void @test_mem_wide()
  call void @test_mem_pointers()
  %count = load i32, ptr @failures
  ret i32 %count
}
