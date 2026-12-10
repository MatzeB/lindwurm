; Tests the original width separately from the widened carrier.
target triple = "x86_64-unknown-linux-gnu"

%case = type { ptr, i128, i128, i128, i8, ptr }

@sadd33_failure = private unnamed_addr constant [23 x i8] c"sadd.with.overflow.i33\00"
@uadd33_failure = private unnamed_addr constant [23 x i8] c"uadd.with.overflow.i33\00"
@ssub33_failure = private unnamed_addr constant [23 x i8] c"ssub.with.overflow.i33\00"
@usub33_failure = private unnamed_addr constant [23 x i8] c"usub.with.overflow.i33\00"
@smul33_failure = private unnamed_addr constant [23 x i8] c"smul.with.overflow.i33\00"
@umul33_failure = private unnamed_addr constant [23 x i8] c"umul.with.overflow.i33\00"
@smul47_failure = private unnamed_addr constant [23 x i8] c"smul.with.overflow.i47\00"
@umul47_failure = private unnamed_addr constant [23 x i8] c"umul.with.overflow.i47\00"
@sadd63_failure = private unnamed_addr constant [23 x i8] c"sadd.with.overflow.i63\00"
@uadd63_failure = private unnamed_addr constant [23 x i8] c"uadd.with.overflow.i63\00"
@ssub63_failure = private unnamed_addr constant [23 x i8] c"ssub.with.overflow.i63\00"
@usub63_failure = private unnamed_addr constant [23 x i8] c"usub.with.overflow.i63\00"
@smul63_failure = private unnamed_addr constant [23 x i8] c"smul.with.overflow.i63\00"
@umul63_failure = private unnamed_addr constant [23 x i8] c"umul.with.overflow.i63\00"
@sadd65_failure = private unnamed_addr constant [23 x i8] c"sadd.with.overflow.i65\00"
@uadd65_failure = private unnamed_addr constant [23 x i8] c"uadd.with.overflow.i65\00"
@ssub65_failure = private unnamed_addr constant [23 x i8] c"ssub.with.overflow.i65\00"
@usub65_failure = private unnamed_addr constant [23 x i8] c"usub.with.overflow.i65\00"
@smul65_failure = private unnamed_addr constant [23 x i8] c"smul.with.overflow.i65\00"
@umul65_failure = private unnamed_addr constant [23 x i8] c"umul.with.overflow.i65\00"
@sadd80_failure = private unnamed_addr constant [23 x i8] c"sadd.with.overflow.i80\00"
@uadd80_failure = private unnamed_addr constant [23 x i8] c"uadd.with.overflow.i80\00"
@ssub80_failure = private unnamed_addr constant [23 x i8] c"ssub.with.overflow.i80\00"
@usub80_failure = private unnamed_addr constant [23 x i8] c"usub.with.overflow.i80\00"
@smul80_failure = private unnamed_addr constant [23 x i8] c"smul.with.overflow.i80\00"
@umul80_failure = private unnamed_addr constant [23 x i8] c"umul.with.overflow.i80\00"
@sadd100_failure = private unnamed_addr constant [24 x i8] c"sadd.with.overflow.i100\00"
@uadd100_failure = private unnamed_addr constant [24 x i8] c"uadd.with.overflow.i100\00"
@ssub100_failure = private unnamed_addr constant [24 x i8] c"ssub.with.overflow.i100\00"
@usub100_failure = private unnamed_addr constant [24 x i8] c"usub.with.overflow.i100\00"
@smul100_failure = private unnamed_addr constant [24 x i8] c"smul.with.overflow.i100\00"
@umul100_failure = private unnamed_addr constant [24 x i8] c"umul.with.overflow.i100\00"
@sadd127_failure = private unnamed_addr constant [24 x i8] c"sadd.with.overflow.i127\00"
@uadd127_failure = private unnamed_addr constant [24 x i8] c"uadd.with.overflow.i127\00"
@ssub127_failure = private unnamed_addr constant [24 x i8] c"ssub.with.overflow.i127\00"
@usub127_failure = private unnamed_addr constant [24 x i8] c"usub.with.overflow.i127\00"
@smul127_failure = private unnamed_addr constant [24 x i8] c"smul.with.overflow.i127\00"
@umul127_failure = private unnamed_addr constant [24 x i8] c"umul.with.overflow.i127\00"

@cases = private constant [128 x %case] [
  %case { ptr @sadd33, i128 4294967295, i128 1, i128 4294967296, i8 1, ptr @sadd33_failure },
  %case { ptr @sadd33, i128 -4294967296, i128 -1, i128 4294967295, i8 1, ptr @sadd33_failure },
  %case { ptr @sadd33, i128 -9, i128 12, i128 3, i8 0, ptr @sadd33_failure },
  %case { ptr @uadd33, i128 8589934591, i128 1, i128 0, i8 1, ptr @uadd33_failure },
  %case { ptr @uadd33, i128 4294967295, i128 9, i128 4294967304, i8 0, ptr @uadd33_failure },
  %case { ptr @uadd33, i128 5, i128 6, i128 11, i8 0, ptr @uadd33_failure },
  %case { ptr @ssub33, i128 -4294967296, i128 1, i128 4294967295, i8 1, ptr @ssub33_failure },
  %case { ptr @ssub33, i128 4294967295, i128 -1, i128 4294967296, i8 1, ptr @ssub33_failure },
  %case { ptr @ssub33, i128 3, i128 6, i128 8589934589, i8 0, ptr @ssub33_failure },
  %case { ptr @usub33, i128 0, i128 1, i128 8589934591, i8 1, ptr @usub33_failure },
  %case { ptr @usub33, i128 8589934591, i128 2, i128 8589934589, i8 0, ptr @usub33_failure },
  %case { ptr @usub33, i128 12, i128 12, i128 0, i8 0, ptr @usub33_failure },
  %case { ptr @smul33, i128 -4294967296, i128 1, i128 4294967296, i8 0, ptr @smul33_failure },
  %case { ptr @smul33, i128 -4294967296, i128 -1, i128 4294967296, i8 1, ptr @smul33_failure },
  %case { ptr @smul33, i128 -4294967296, i128 -4294967296, i128 0, i8 1, ptr @smul33_failure },
  %case { ptr @smul33, i128 -9, i128 6, i128 8589934538, i8 0, ptr @smul33_failure },
  %case { ptr @smul33, i128 4294967295, i128 2, i128 8589934590, i8 1, ptr @smul33_failure },
  %case { ptr @umul33, i128 4294967296, i128 4294967296, i128 0, i8 1, ptr @umul33_failure },
  %case { ptr @umul33, i128 8589934591, i128 2, i128 8589934590, i8 1, ptr @umul33_failure },
  %case { ptr @umul33, i128 8589934591, i128 1, i128 8589934591, i8 0, ptr @umul33_failure },
  %case { ptr @smul47, i128 -70368744177664, i128 1, i128 70368744177664, i8 0, ptr @smul47_failure },
  %case { ptr @smul47, i128 -70368744177664, i128 -1, i128 70368744177664, i8 1, ptr @smul47_failure },
  %case { ptr @smul47, i128 -70368744177664, i128 -70368744177664, i128 0, i8 1, ptr @smul47_failure },
  %case { ptr @smul47, i128 -9, i128 6, i128 140737488355274, i8 0, ptr @smul47_failure },
  %case { ptr @smul47, i128 70368744177663, i128 2, i128 140737488355326, i8 1, ptr @smul47_failure },
  %case { ptr @umul47, i128 70368744177664, i128 70368744177664, i128 0, i8 1, ptr @umul47_failure },
  %case { ptr @umul47, i128 140737488355327, i128 2, i128 140737488355326, i8 1, ptr @umul47_failure },
  %case { ptr @umul47, i128 140737488355327, i128 1, i128 140737488355327, i8 0, ptr @umul47_failure },
  %case { ptr @sadd63, i128 4611686018427387903, i128 1, i128 4611686018427387904, i8 1, ptr @sadd63_failure },
  %case { ptr @sadd63, i128 -4611686018427387904, i128 -1, i128 4611686018427387903, i8 1, ptr @sadd63_failure },
  %case { ptr @sadd63, i128 -9, i128 12, i128 3, i8 0, ptr @sadd63_failure },
  %case { ptr @uadd63, i128 9223372036854775807, i128 1, i128 0, i8 1, ptr @uadd63_failure },
  %case { ptr @uadd63, i128 4611686018427387903, i128 9, i128 4611686018427387912, i8 0, ptr @uadd63_failure },
  %case { ptr @uadd63, i128 5, i128 6, i128 11, i8 0, ptr @uadd63_failure },
  %case { ptr @ssub63, i128 -4611686018427387904, i128 1, i128 4611686018427387903, i8 1, ptr @ssub63_failure },
  %case { ptr @ssub63, i128 4611686018427387903, i128 -1, i128 4611686018427387904, i8 1, ptr @ssub63_failure },
  %case { ptr @ssub63, i128 3, i128 6, i128 9223372036854775805, i8 0, ptr @ssub63_failure },
  %case { ptr @usub63, i128 0, i128 1, i128 9223372036854775807, i8 1, ptr @usub63_failure },
  %case { ptr @usub63, i128 9223372036854775807, i128 2, i128 9223372036854775805, i8 0, ptr @usub63_failure },
  %case { ptr @usub63, i128 12, i128 12, i128 0, i8 0, ptr @usub63_failure },
  %case { ptr @smul63, i128 -4611686018427387904, i128 1, i128 4611686018427387904, i8 0, ptr @smul63_failure },
  %case { ptr @smul63, i128 -4611686018427387904, i128 -1, i128 4611686018427387904, i8 1, ptr @smul63_failure },
  %case { ptr @smul63, i128 -4611686018427387904, i128 -4611686018427387904, i128 0, i8 1, ptr @smul63_failure },
  %case { ptr @smul63, i128 -9, i128 6, i128 9223372036854775754, i8 0, ptr @smul63_failure },
  %case { ptr @smul63, i128 4611686018427387903, i128 2, i128 9223372036854775806, i8 1, ptr @smul63_failure },
  %case { ptr @umul63, i128 4611686018427387904, i128 4611686018427387904, i128 0, i8 1, ptr @umul63_failure },
  %case { ptr @umul63, i128 9223372036854775807, i128 2, i128 9223372036854775806, i8 1, ptr @umul63_failure },
  %case { ptr @umul63, i128 9223372036854775807, i128 1, i128 9223372036854775807, i8 0, ptr @umul63_failure },
  %case { ptr @sadd65, i128 18446744073709551615, i128 1, i128 18446744073709551616, i8 1, ptr @sadd65_failure },
  %case { ptr @sadd65, i128 -18446744073709551616, i128 -1, i128 18446744073709551615, i8 1, ptr @sadd65_failure },
  %case { ptr @sadd65, i128 -9, i128 12, i128 3, i8 0, ptr @sadd65_failure },
  %case { ptr @uadd65, i128 36893488147419103231, i128 1, i128 0, i8 1, ptr @uadd65_failure },
  %case { ptr @uadd65, i128 18446744073709551615, i128 9, i128 18446744073709551624, i8 0, ptr @uadd65_failure },
  %case { ptr @uadd65, i128 5, i128 6, i128 11, i8 0, ptr @uadd65_failure },
  %case { ptr @ssub65, i128 -18446744073709551616, i128 1, i128 18446744073709551615, i8 1, ptr @ssub65_failure },
  %case { ptr @ssub65, i128 18446744073709551615, i128 -1, i128 18446744073709551616, i8 1, ptr @ssub65_failure },
  %case { ptr @ssub65, i128 3, i128 6, i128 36893488147419103229, i8 0, ptr @ssub65_failure },
  %case { ptr @usub65, i128 0, i128 1, i128 36893488147419103231, i8 1, ptr @usub65_failure },
  %case { ptr @usub65, i128 36893488147419103231, i128 2, i128 36893488147419103229, i8 0, ptr @usub65_failure },
  %case { ptr @usub65, i128 12, i128 12, i128 0, i8 0, ptr @usub65_failure },
  %case { ptr @smul65, i128 -18446744073709551616, i128 1, i128 18446744073709551616, i8 0, ptr @smul65_failure },
  %case { ptr @smul65, i128 -18446744073709551616, i128 -1, i128 18446744073709551616, i8 1, ptr @smul65_failure },
  %case { ptr @smul65, i128 -18446744073709551616, i128 -18446744073709551616, i128 0, i8 1, ptr @smul65_failure },
  %case { ptr @smul65, i128 -9, i128 6, i128 36893488147419103178, i8 0, ptr @smul65_failure },
  %case { ptr @smul65, i128 18446744073709551615, i128 2, i128 36893488147419103230, i8 1, ptr @smul65_failure },
  %case { ptr @umul65, i128 18446744073709551616, i128 18446744073709551616, i128 0, i8 1, ptr @umul65_failure },
  %case { ptr @umul65, i128 36893488147419103231, i128 2, i128 36893488147419103230, i8 1, ptr @umul65_failure },
  %case { ptr @umul65, i128 36893488147419103231, i128 1, i128 36893488147419103231, i8 0, ptr @umul65_failure },
  %case { ptr @sadd80, i128 604462909807314587353087, i128 1, i128 604462909807314587353088, i8 1, ptr @sadd80_failure },
  %case { ptr @sadd80, i128 -604462909807314587353088, i128 -1, i128 604462909807314587353087, i8 1, ptr @sadd80_failure },
  %case { ptr @sadd80, i128 -9, i128 12, i128 3, i8 0, ptr @sadd80_failure },
  %case { ptr @uadd80, i128 1208925819614629174706175, i128 1, i128 0, i8 1, ptr @uadd80_failure },
  %case { ptr @uadd80, i128 604462909807314587353087, i128 9, i128 604462909807314587353096, i8 0, ptr @uadd80_failure },
  %case { ptr @uadd80, i128 5, i128 6, i128 11, i8 0, ptr @uadd80_failure },
  %case { ptr @ssub80, i128 -604462909807314587353088, i128 1, i128 604462909807314587353087, i8 1, ptr @ssub80_failure },
  %case { ptr @ssub80, i128 604462909807314587353087, i128 -1, i128 604462909807314587353088, i8 1, ptr @ssub80_failure },
  %case { ptr @ssub80, i128 3, i128 6, i128 1208925819614629174706173, i8 0, ptr @ssub80_failure },
  %case { ptr @usub80, i128 0, i128 1, i128 1208925819614629174706175, i8 1, ptr @usub80_failure },
  %case { ptr @usub80, i128 1208925819614629174706175, i128 2, i128 1208925819614629174706173, i8 0, ptr @usub80_failure },
  %case { ptr @usub80, i128 12, i128 12, i128 0, i8 0, ptr @usub80_failure },
  %case { ptr @smul80, i128 -604462909807314587353088, i128 1, i128 604462909807314587353088, i8 0, ptr @smul80_failure },
  %case { ptr @smul80, i128 -604462909807314587353088, i128 -1, i128 604462909807314587353088, i8 1, ptr @smul80_failure },
  %case { ptr @smul80, i128 -604462909807314587353088, i128 -604462909807314587353088, i128 0, i8 1, ptr @smul80_failure },
  %case { ptr @smul80, i128 -9, i128 6, i128 1208925819614629174706122, i8 0, ptr @smul80_failure },
  %case { ptr @smul80, i128 604462909807314587353087, i128 2, i128 1208925819614629174706174, i8 1, ptr @smul80_failure },
  %case { ptr @umul80, i128 604462909807314587353088, i128 604462909807314587353088, i128 0, i8 1, ptr @umul80_failure },
  %case { ptr @umul80, i128 1208925819614629174706175, i128 2, i128 1208925819614629174706174, i8 1, ptr @umul80_failure },
  %case { ptr @umul80, i128 1208925819614629174706175, i128 1, i128 1208925819614629174706175, i8 0, ptr @umul80_failure },
  %case { ptr @sadd100, i128 633825300114114700748351602687, i128 1, i128 633825300114114700748351602688, i8 1, ptr @sadd100_failure },
  %case { ptr @sadd100, i128 -633825300114114700748351602688, i128 -1, i128 633825300114114700748351602687, i8 1, ptr @sadd100_failure },
  %case { ptr @sadd100, i128 -9, i128 12, i128 3, i8 0, ptr @sadd100_failure },
  %case { ptr @uadd100, i128 1267650600228229401496703205375, i128 1, i128 0, i8 1, ptr @uadd100_failure },
  %case { ptr @uadd100, i128 633825300114114700748351602687, i128 9, i128 633825300114114700748351602696, i8 0, ptr @uadd100_failure },
  %case { ptr @uadd100, i128 5, i128 6, i128 11, i8 0, ptr @uadd100_failure },
  %case { ptr @ssub100, i128 -633825300114114700748351602688, i128 1, i128 633825300114114700748351602687, i8 1, ptr @ssub100_failure },
  %case { ptr @ssub100, i128 633825300114114700748351602687, i128 -1, i128 633825300114114700748351602688, i8 1, ptr @ssub100_failure },
  %case { ptr @ssub100, i128 3, i128 6, i128 1267650600228229401496703205373, i8 0, ptr @ssub100_failure },
  %case { ptr @usub100, i128 0, i128 1, i128 1267650600228229401496703205375, i8 1, ptr @usub100_failure },
  %case { ptr @usub100, i128 1267650600228229401496703205375, i128 2, i128 1267650600228229401496703205373, i8 0, ptr @usub100_failure },
  %case { ptr @usub100, i128 12, i128 12, i128 0, i8 0, ptr @usub100_failure },
  %case { ptr @smul100, i128 -633825300114114700748351602688, i128 1, i128 633825300114114700748351602688, i8 0, ptr @smul100_failure },
  %case { ptr @smul100, i128 -633825300114114700748351602688, i128 -1, i128 633825300114114700748351602688, i8 1, ptr @smul100_failure },
  %case { ptr @smul100, i128 -633825300114114700748351602688, i128 -633825300114114700748351602688, i128 0, i8 1, ptr @smul100_failure },
  %case { ptr @smul100, i128 -9, i128 6, i128 1267650600228229401496703205322, i8 0, ptr @smul100_failure },
  %case { ptr @smul100, i128 633825300114114700748351602687, i128 2, i128 1267650600228229401496703205374, i8 1, ptr @smul100_failure },
  %case { ptr @umul100, i128 633825300114114700748351602688, i128 633825300114114700748351602688, i128 0, i8 1, ptr @umul100_failure },
  %case { ptr @umul100, i128 1267650600228229401496703205375, i128 2, i128 1267650600228229401496703205374, i8 1, ptr @umul100_failure },
  %case { ptr @umul100, i128 1267650600228229401496703205375, i128 1, i128 1267650600228229401496703205375, i8 0, ptr @umul100_failure },
  %case { ptr @sadd127, i128 85070591730234615865843651857942052863, i128 1, i128 85070591730234615865843651857942052864, i8 1, ptr @sadd127_failure },
  %case { ptr @sadd127, i128 -85070591730234615865843651857942052864, i128 -1, i128 85070591730234615865843651857942052863, i8 1, ptr @sadd127_failure },
  %case { ptr @sadd127, i128 -9, i128 12, i128 3, i8 0, ptr @sadd127_failure },
  %case { ptr @uadd127, i128 170141183460469231731687303715884105727, i128 1, i128 0, i8 1, ptr @uadd127_failure },
  %case { ptr @uadd127, i128 85070591730234615865843651857942052863, i128 9, i128 85070591730234615865843651857942052872, i8 0, ptr @uadd127_failure },
  %case { ptr @uadd127, i128 5, i128 6, i128 11, i8 0, ptr @uadd127_failure },
  %case { ptr @ssub127, i128 -85070591730234615865843651857942052864, i128 1, i128 85070591730234615865843651857942052863, i8 1, ptr @ssub127_failure },
  %case { ptr @ssub127, i128 85070591730234615865843651857942052863, i128 -1, i128 85070591730234615865843651857942052864, i8 1, ptr @ssub127_failure },
  %case { ptr @ssub127, i128 3, i128 6, i128 170141183460469231731687303715884105725, i8 0, ptr @ssub127_failure },
  %case { ptr @usub127, i128 0, i128 1, i128 170141183460469231731687303715884105727, i8 1, ptr @usub127_failure },
  %case { ptr @usub127, i128 170141183460469231731687303715884105727, i128 2, i128 170141183460469231731687303715884105725, i8 0, ptr @usub127_failure },
  %case { ptr @usub127, i128 12, i128 12, i128 0, i8 0, ptr @usub127_failure },
  %case { ptr @smul127, i128 -85070591730234615865843651857942052864, i128 1, i128 85070591730234615865843651857942052864, i8 0, ptr @smul127_failure },
  %case { ptr @smul127, i128 -85070591730234615865843651857942052864, i128 -1, i128 85070591730234615865843651857942052864, i8 1, ptr @smul127_failure },
  %case { ptr @smul127, i128 -85070591730234615865843651857942052864, i128 -85070591730234615865843651857942052864, i128 0, i8 1, ptr @smul127_failure },
  %case { ptr @smul127, i128 -9, i128 6, i128 170141183460469231731687303715884105674, i8 0, ptr @smul127_failure },
  %case { ptr @smul127, i128 85070591730234615865843651857942052863, i128 2, i128 170141183460469231731687303715884105726, i8 1, ptr @smul127_failure },
  %case { ptr @umul127, i128 85070591730234615865843651857942052864, i128 85070591730234615865843651857942052864, i128 0, i8 1, ptr @umul127_failure },
  %case { ptr @umul127, i128 170141183460469231731687303715884105727, i128 2, i128 170141183460469231731687303715884105726, i8 1, ptr @umul127_failure },
  %case { ptr @umul127, i128 170141183460469231731687303715884105727, i128 1, i128 170141183460469231731687303715884105727, i8 0, ptr @umul127_failure }
]

declare { i33, i1 } @llvm.sadd.with.overflow.i33(i33, i33)
define internal i1 @sadd33(i128 %a, i128 %b, i128 %expected, i1 %flag) {
  %left = trunc i128 %a to i33
  %right = trunc i128 %b to i33
  %pair = call { i33, i1 } @llvm.sadd.with.overflow.i33(i33 %left, i33 %right)
  %result = extractvalue { i33, i1 } %pair, 0
  %overflow = extractvalue { i33, i1 } %pair, 1
  %received = zext i33 %result to i128
  %value_ok = icmp eq i128 %received, %expected
  %flag_ok = icmp eq i1 %overflow, %flag
  %ok = and i1 %value_ok, %flag_ok
  ret i1 %ok
}

declare { i33, i1 } @llvm.uadd.with.overflow.i33(i33, i33)
define internal i1 @uadd33(i128 %a, i128 %b, i128 %expected, i1 %flag) {
  %left = trunc i128 %a to i33
  %right = trunc i128 %b to i33
  %pair = call { i33, i1 } @llvm.uadd.with.overflow.i33(i33 %left, i33 %right)
  %result = extractvalue { i33, i1 } %pair, 0
  %overflow = extractvalue { i33, i1 } %pair, 1
  %received = zext i33 %result to i128
  %value_ok = icmp eq i128 %received, %expected
  %flag_ok = icmp eq i1 %overflow, %flag
  %ok = and i1 %value_ok, %flag_ok
  ret i1 %ok
}

declare { i33, i1 } @llvm.ssub.with.overflow.i33(i33, i33)
define internal i1 @ssub33(i128 %a, i128 %b, i128 %expected, i1 %flag) {
  %left = trunc i128 %a to i33
  %right = trunc i128 %b to i33
  %pair = call { i33, i1 } @llvm.ssub.with.overflow.i33(i33 %left, i33 %right)
  %result = extractvalue { i33, i1 } %pair, 0
  %overflow = extractvalue { i33, i1 } %pair, 1
  %received = zext i33 %result to i128
  %value_ok = icmp eq i128 %received, %expected
  %flag_ok = icmp eq i1 %overflow, %flag
  %ok = and i1 %value_ok, %flag_ok
  ret i1 %ok
}

declare { i33, i1 } @llvm.usub.with.overflow.i33(i33, i33)
define internal i1 @usub33(i128 %a, i128 %b, i128 %expected, i1 %flag) {
  %left = trunc i128 %a to i33
  %right = trunc i128 %b to i33
  %pair = call { i33, i1 } @llvm.usub.with.overflow.i33(i33 %left, i33 %right)
  %result = extractvalue { i33, i1 } %pair, 0
  %overflow = extractvalue { i33, i1 } %pair, 1
  %received = zext i33 %result to i128
  %value_ok = icmp eq i128 %received, %expected
  %flag_ok = icmp eq i1 %overflow, %flag
  %ok = and i1 %value_ok, %flag_ok
  ret i1 %ok
}

declare { i33, i1 } @llvm.smul.with.overflow.i33(i33, i33)
define internal i1 @smul33(i128 %a, i128 %b, i128 %expected, i1 %flag) {
  %left = trunc i128 %a to i33
  %right = trunc i128 %b to i33
  %pair = call { i33, i1 } @llvm.smul.with.overflow.i33(i33 %left, i33 %right)
  %result = extractvalue { i33, i1 } %pair, 0
  %overflow = extractvalue { i33, i1 } %pair, 1
  %received = zext i33 %result to i128
  %value_ok = icmp eq i128 %received, %expected
  %flag_ok = icmp eq i1 %overflow, %flag
  %ok = and i1 %value_ok, %flag_ok
  ret i1 %ok
}

declare { i33, i1 } @llvm.umul.with.overflow.i33(i33, i33)
define internal i1 @umul33(i128 %a, i128 %b, i128 %expected, i1 %flag) {
  %left = trunc i128 %a to i33
  %right = trunc i128 %b to i33
  %pair = call { i33, i1 } @llvm.umul.with.overflow.i33(i33 %left, i33 %right)
  %result = extractvalue { i33, i1 } %pair, 0
  %overflow = extractvalue { i33, i1 } %pair, 1
  %received = zext i33 %result to i128
  %value_ok = icmp eq i128 %received, %expected
  %flag_ok = icmp eq i1 %overflow, %flag
  %ok = and i1 %value_ok, %flag_ok
  ret i1 %ok
}

declare { i47, i1 } @llvm.smul.with.overflow.i47(i47, i47)
define internal i1 @smul47(i128 %a, i128 %b, i128 %expected, i1 %flag) {
  %left = trunc i128 %a to i47
  %right = trunc i128 %b to i47
  %pair = call { i47, i1 } @llvm.smul.with.overflow.i47(i47 %left, i47 %right)
  %result = extractvalue { i47, i1 } %pair, 0
  %overflow = extractvalue { i47, i1 } %pair, 1
  %received = zext i47 %result to i128
  %value_ok = icmp eq i128 %received, %expected
  %flag_ok = icmp eq i1 %overflow, %flag
  %ok = and i1 %value_ok, %flag_ok
  ret i1 %ok
}

declare { i47, i1 } @llvm.umul.with.overflow.i47(i47, i47)
define internal i1 @umul47(i128 %a, i128 %b, i128 %expected, i1 %flag) {
  %left = trunc i128 %a to i47
  %right = trunc i128 %b to i47
  %pair = call { i47, i1 } @llvm.umul.with.overflow.i47(i47 %left, i47 %right)
  %result = extractvalue { i47, i1 } %pair, 0
  %overflow = extractvalue { i47, i1 } %pair, 1
  %received = zext i47 %result to i128
  %value_ok = icmp eq i128 %received, %expected
  %flag_ok = icmp eq i1 %overflow, %flag
  %ok = and i1 %value_ok, %flag_ok
  ret i1 %ok
}

declare { i63, i1 } @llvm.sadd.with.overflow.i63(i63, i63)
define internal i1 @sadd63(i128 %a, i128 %b, i128 %expected, i1 %flag) {
  %left = trunc i128 %a to i63
  %right = trunc i128 %b to i63
  %pair = call { i63, i1 } @llvm.sadd.with.overflow.i63(i63 %left, i63 %right)
  %result = extractvalue { i63, i1 } %pair, 0
  %overflow = extractvalue { i63, i1 } %pair, 1
  %received = zext i63 %result to i128
  %value_ok = icmp eq i128 %received, %expected
  %flag_ok = icmp eq i1 %overflow, %flag
  %ok = and i1 %value_ok, %flag_ok
  ret i1 %ok
}

declare { i63, i1 } @llvm.uadd.with.overflow.i63(i63, i63)
define internal i1 @uadd63(i128 %a, i128 %b, i128 %expected, i1 %flag) {
  %left = trunc i128 %a to i63
  %right = trunc i128 %b to i63
  %pair = call { i63, i1 } @llvm.uadd.with.overflow.i63(i63 %left, i63 %right)
  %result = extractvalue { i63, i1 } %pair, 0
  %overflow = extractvalue { i63, i1 } %pair, 1
  %received = zext i63 %result to i128
  %value_ok = icmp eq i128 %received, %expected
  %flag_ok = icmp eq i1 %overflow, %flag
  %ok = and i1 %value_ok, %flag_ok
  ret i1 %ok
}

declare { i63, i1 } @llvm.ssub.with.overflow.i63(i63, i63)
define internal i1 @ssub63(i128 %a, i128 %b, i128 %expected, i1 %flag) {
  %left = trunc i128 %a to i63
  %right = trunc i128 %b to i63
  %pair = call { i63, i1 } @llvm.ssub.with.overflow.i63(i63 %left, i63 %right)
  %result = extractvalue { i63, i1 } %pair, 0
  %overflow = extractvalue { i63, i1 } %pair, 1
  %received = zext i63 %result to i128
  %value_ok = icmp eq i128 %received, %expected
  %flag_ok = icmp eq i1 %overflow, %flag
  %ok = and i1 %value_ok, %flag_ok
  ret i1 %ok
}

declare { i63, i1 } @llvm.usub.with.overflow.i63(i63, i63)
define internal i1 @usub63(i128 %a, i128 %b, i128 %expected, i1 %flag) {
  %left = trunc i128 %a to i63
  %right = trunc i128 %b to i63
  %pair = call { i63, i1 } @llvm.usub.with.overflow.i63(i63 %left, i63 %right)
  %result = extractvalue { i63, i1 } %pair, 0
  %overflow = extractvalue { i63, i1 } %pair, 1
  %received = zext i63 %result to i128
  %value_ok = icmp eq i128 %received, %expected
  %flag_ok = icmp eq i1 %overflow, %flag
  %ok = and i1 %value_ok, %flag_ok
  ret i1 %ok
}

declare { i63, i1 } @llvm.smul.with.overflow.i63(i63, i63)
define internal i1 @smul63(i128 %a, i128 %b, i128 %expected, i1 %flag) {
  %left = trunc i128 %a to i63
  %right = trunc i128 %b to i63
  %pair = call { i63, i1 } @llvm.smul.with.overflow.i63(i63 %left, i63 %right)
  %result = extractvalue { i63, i1 } %pair, 0
  %overflow = extractvalue { i63, i1 } %pair, 1
  %received = zext i63 %result to i128
  %value_ok = icmp eq i128 %received, %expected
  %flag_ok = icmp eq i1 %overflow, %flag
  %ok = and i1 %value_ok, %flag_ok
  ret i1 %ok
}

declare { i63, i1 } @llvm.umul.with.overflow.i63(i63, i63)
define internal i1 @umul63(i128 %a, i128 %b, i128 %expected, i1 %flag) {
  %left = trunc i128 %a to i63
  %right = trunc i128 %b to i63
  %pair = call { i63, i1 } @llvm.umul.with.overflow.i63(i63 %left, i63 %right)
  %result = extractvalue { i63, i1 } %pair, 0
  %overflow = extractvalue { i63, i1 } %pair, 1
  %received = zext i63 %result to i128
  %value_ok = icmp eq i128 %received, %expected
  %flag_ok = icmp eq i1 %overflow, %flag
  %ok = and i1 %value_ok, %flag_ok
  ret i1 %ok
}

declare { i65, i1 } @llvm.sadd.with.overflow.i65(i65, i65)
define internal i1 @sadd65(i128 %a, i128 %b, i128 %expected, i1 %flag) {
  %left = trunc i128 %a to i65
  %right = trunc i128 %b to i65
  %pair = call { i65, i1 } @llvm.sadd.with.overflow.i65(i65 %left, i65 %right)
  %result = extractvalue { i65, i1 } %pair, 0
  %overflow = extractvalue { i65, i1 } %pair, 1
  %received = zext i65 %result to i128
  %value_ok = icmp eq i128 %received, %expected
  %flag_ok = icmp eq i1 %overflow, %flag
  %ok = and i1 %value_ok, %flag_ok
  ret i1 %ok
}

declare { i65, i1 } @llvm.uadd.with.overflow.i65(i65, i65)
define internal i1 @uadd65(i128 %a, i128 %b, i128 %expected, i1 %flag) {
  %left = trunc i128 %a to i65
  %right = trunc i128 %b to i65
  %pair = call { i65, i1 } @llvm.uadd.with.overflow.i65(i65 %left, i65 %right)
  %result = extractvalue { i65, i1 } %pair, 0
  %overflow = extractvalue { i65, i1 } %pair, 1
  %received = zext i65 %result to i128
  %value_ok = icmp eq i128 %received, %expected
  %flag_ok = icmp eq i1 %overflow, %flag
  %ok = and i1 %value_ok, %flag_ok
  ret i1 %ok
}

declare { i65, i1 } @llvm.ssub.with.overflow.i65(i65, i65)
define internal i1 @ssub65(i128 %a, i128 %b, i128 %expected, i1 %flag) {
  %left = trunc i128 %a to i65
  %right = trunc i128 %b to i65
  %pair = call { i65, i1 } @llvm.ssub.with.overflow.i65(i65 %left, i65 %right)
  %result = extractvalue { i65, i1 } %pair, 0
  %overflow = extractvalue { i65, i1 } %pair, 1
  %received = zext i65 %result to i128
  %value_ok = icmp eq i128 %received, %expected
  %flag_ok = icmp eq i1 %overflow, %flag
  %ok = and i1 %value_ok, %flag_ok
  ret i1 %ok
}

declare { i65, i1 } @llvm.usub.with.overflow.i65(i65, i65)
define internal i1 @usub65(i128 %a, i128 %b, i128 %expected, i1 %flag) {
  %left = trunc i128 %a to i65
  %right = trunc i128 %b to i65
  %pair = call { i65, i1 } @llvm.usub.with.overflow.i65(i65 %left, i65 %right)
  %result = extractvalue { i65, i1 } %pair, 0
  %overflow = extractvalue { i65, i1 } %pair, 1
  %received = zext i65 %result to i128
  %value_ok = icmp eq i128 %received, %expected
  %flag_ok = icmp eq i1 %overflow, %flag
  %ok = and i1 %value_ok, %flag_ok
  ret i1 %ok
}

declare { i65, i1 } @llvm.smul.with.overflow.i65(i65, i65)
define internal i1 @smul65(i128 %a, i128 %b, i128 %expected, i1 %flag) {
  %left = trunc i128 %a to i65
  %right = trunc i128 %b to i65
  %pair = call { i65, i1 } @llvm.smul.with.overflow.i65(i65 %left, i65 %right)
  %result = extractvalue { i65, i1 } %pair, 0
  %overflow = extractvalue { i65, i1 } %pair, 1
  %received = zext i65 %result to i128
  %value_ok = icmp eq i128 %received, %expected
  %flag_ok = icmp eq i1 %overflow, %flag
  %ok = and i1 %value_ok, %flag_ok
  ret i1 %ok
}

declare { i65, i1 } @llvm.umul.with.overflow.i65(i65, i65)
define internal i1 @umul65(i128 %a, i128 %b, i128 %expected, i1 %flag) {
  %left = trunc i128 %a to i65
  %right = trunc i128 %b to i65
  %pair = call { i65, i1 } @llvm.umul.with.overflow.i65(i65 %left, i65 %right)
  %result = extractvalue { i65, i1 } %pair, 0
  %overflow = extractvalue { i65, i1 } %pair, 1
  %received = zext i65 %result to i128
  %value_ok = icmp eq i128 %received, %expected
  %flag_ok = icmp eq i1 %overflow, %flag
  %ok = and i1 %value_ok, %flag_ok
  ret i1 %ok
}

declare { i80, i1 } @llvm.sadd.with.overflow.i80(i80, i80)
define internal i1 @sadd80(i128 %a, i128 %b, i128 %expected, i1 %flag) {
  %left = trunc i128 %a to i80
  %right = trunc i128 %b to i80
  %pair = call { i80, i1 } @llvm.sadd.with.overflow.i80(i80 %left, i80 %right)
  %result = extractvalue { i80, i1 } %pair, 0
  %overflow = extractvalue { i80, i1 } %pair, 1
  %received = zext i80 %result to i128
  %value_ok = icmp eq i128 %received, %expected
  %flag_ok = icmp eq i1 %overflow, %flag
  %ok = and i1 %value_ok, %flag_ok
  ret i1 %ok
}

declare { i80, i1 } @llvm.uadd.with.overflow.i80(i80, i80)
define internal i1 @uadd80(i128 %a, i128 %b, i128 %expected, i1 %flag) {
  %left = trunc i128 %a to i80
  %right = trunc i128 %b to i80
  %pair = call { i80, i1 } @llvm.uadd.with.overflow.i80(i80 %left, i80 %right)
  %result = extractvalue { i80, i1 } %pair, 0
  %overflow = extractvalue { i80, i1 } %pair, 1
  %received = zext i80 %result to i128
  %value_ok = icmp eq i128 %received, %expected
  %flag_ok = icmp eq i1 %overflow, %flag
  %ok = and i1 %value_ok, %flag_ok
  ret i1 %ok
}

declare { i80, i1 } @llvm.ssub.with.overflow.i80(i80, i80)
define internal i1 @ssub80(i128 %a, i128 %b, i128 %expected, i1 %flag) {
  %left = trunc i128 %a to i80
  %right = trunc i128 %b to i80
  %pair = call { i80, i1 } @llvm.ssub.with.overflow.i80(i80 %left, i80 %right)
  %result = extractvalue { i80, i1 } %pair, 0
  %overflow = extractvalue { i80, i1 } %pair, 1
  %received = zext i80 %result to i128
  %value_ok = icmp eq i128 %received, %expected
  %flag_ok = icmp eq i1 %overflow, %flag
  %ok = and i1 %value_ok, %flag_ok
  ret i1 %ok
}

declare { i80, i1 } @llvm.usub.with.overflow.i80(i80, i80)
define internal i1 @usub80(i128 %a, i128 %b, i128 %expected, i1 %flag) {
  %left = trunc i128 %a to i80
  %right = trunc i128 %b to i80
  %pair = call { i80, i1 } @llvm.usub.with.overflow.i80(i80 %left, i80 %right)
  %result = extractvalue { i80, i1 } %pair, 0
  %overflow = extractvalue { i80, i1 } %pair, 1
  %received = zext i80 %result to i128
  %value_ok = icmp eq i128 %received, %expected
  %flag_ok = icmp eq i1 %overflow, %flag
  %ok = and i1 %value_ok, %flag_ok
  ret i1 %ok
}

declare { i80, i1 } @llvm.smul.with.overflow.i80(i80, i80)
define internal i1 @smul80(i128 %a, i128 %b, i128 %expected, i1 %flag) {
  %left = trunc i128 %a to i80
  %right = trunc i128 %b to i80
  %pair = call { i80, i1 } @llvm.smul.with.overflow.i80(i80 %left, i80 %right)
  %result = extractvalue { i80, i1 } %pair, 0
  %overflow = extractvalue { i80, i1 } %pair, 1
  %received = zext i80 %result to i128
  %value_ok = icmp eq i128 %received, %expected
  %flag_ok = icmp eq i1 %overflow, %flag
  %ok = and i1 %value_ok, %flag_ok
  ret i1 %ok
}

declare { i80, i1 } @llvm.umul.with.overflow.i80(i80, i80)
define internal i1 @umul80(i128 %a, i128 %b, i128 %expected, i1 %flag) {
  %left = trunc i128 %a to i80
  %right = trunc i128 %b to i80
  %pair = call { i80, i1 } @llvm.umul.with.overflow.i80(i80 %left, i80 %right)
  %result = extractvalue { i80, i1 } %pair, 0
  %overflow = extractvalue { i80, i1 } %pair, 1
  %received = zext i80 %result to i128
  %value_ok = icmp eq i128 %received, %expected
  %flag_ok = icmp eq i1 %overflow, %flag
  %ok = and i1 %value_ok, %flag_ok
  ret i1 %ok
}

declare { i100, i1 } @llvm.sadd.with.overflow.i100(i100, i100)
define internal i1 @sadd100(i128 %a, i128 %b, i128 %expected, i1 %flag) {
  %left = trunc i128 %a to i100
  %right = trunc i128 %b to i100
  %pair = call { i100, i1 } @llvm.sadd.with.overflow.i100(i100 %left, i100 %right)
  %result = extractvalue { i100, i1 } %pair, 0
  %overflow = extractvalue { i100, i1 } %pair, 1
  %received = zext i100 %result to i128
  %value_ok = icmp eq i128 %received, %expected
  %flag_ok = icmp eq i1 %overflow, %flag
  %ok = and i1 %value_ok, %flag_ok
  ret i1 %ok
}

declare { i100, i1 } @llvm.uadd.with.overflow.i100(i100, i100)
define internal i1 @uadd100(i128 %a, i128 %b, i128 %expected, i1 %flag) {
  %left = trunc i128 %a to i100
  %right = trunc i128 %b to i100
  %pair = call { i100, i1 } @llvm.uadd.with.overflow.i100(i100 %left, i100 %right)
  %result = extractvalue { i100, i1 } %pair, 0
  %overflow = extractvalue { i100, i1 } %pair, 1
  %received = zext i100 %result to i128
  %value_ok = icmp eq i128 %received, %expected
  %flag_ok = icmp eq i1 %overflow, %flag
  %ok = and i1 %value_ok, %flag_ok
  ret i1 %ok
}

declare { i100, i1 } @llvm.ssub.with.overflow.i100(i100, i100)
define internal i1 @ssub100(i128 %a, i128 %b, i128 %expected, i1 %flag) {
  %left = trunc i128 %a to i100
  %right = trunc i128 %b to i100
  %pair = call { i100, i1 } @llvm.ssub.with.overflow.i100(i100 %left, i100 %right)
  %result = extractvalue { i100, i1 } %pair, 0
  %overflow = extractvalue { i100, i1 } %pair, 1
  %received = zext i100 %result to i128
  %value_ok = icmp eq i128 %received, %expected
  %flag_ok = icmp eq i1 %overflow, %flag
  %ok = and i1 %value_ok, %flag_ok
  ret i1 %ok
}

declare { i100, i1 } @llvm.usub.with.overflow.i100(i100, i100)
define internal i1 @usub100(i128 %a, i128 %b, i128 %expected, i1 %flag) {
  %left = trunc i128 %a to i100
  %right = trunc i128 %b to i100
  %pair = call { i100, i1 } @llvm.usub.with.overflow.i100(i100 %left, i100 %right)
  %result = extractvalue { i100, i1 } %pair, 0
  %overflow = extractvalue { i100, i1 } %pair, 1
  %received = zext i100 %result to i128
  %value_ok = icmp eq i128 %received, %expected
  %flag_ok = icmp eq i1 %overflow, %flag
  %ok = and i1 %value_ok, %flag_ok
  ret i1 %ok
}

declare { i100, i1 } @llvm.smul.with.overflow.i100(i100, i100)
define internal i1 @smul100(i128 %a, i128 %b, i128 %expected, i1 %flag) {
  %left = trunc i128 %a to i100
  %right = trunc i128 %b to i100
  %pair = call { i100, i1 } @llvm.smul.with.overflow.i100(i100 %left, i100 %right)
  %result = extractvalue { i100, i1 } %pair, 0
  %overflow = extractvalue { i100, i1 } %pair, 1
  %received = zext i100 %result to i128
  %value_ok = icmp eq i128 %received, %expected
  %flag_ok = icmp eq i1 %overflow, %flag
  %ok = and i1 %value_ok, %flag_ok
  ret i1 %ok
}

declare { i100, i1 } @llvm.umul.with.overflow.i100(i100, i100)
define internal i1 @umul100(i128 %a, i128 %b, i128 %expected, i1 %flag) {
  %left = trunc i128 %a to i100
  %right = trunc i128 %b to i100
  %pair = call { i100, i1 } @llvm.umul.with.overflow.i100(i100 %left, i100 %right)
  %result = extractvalue { i100, i1 } %pair, 0
  %overflow = extractvalue { i100, i1 } %pair, 1
  %received = zext i100 %result to i128
  %value_ok = icmp eq i128 %received, %expected
  %flag_ok = icmp eq i1 %overflow, %flag
  %ok = and i1 %value_ok, %flag_ok
  ret i1 %ok
}

declare { i127, i1 } @llvm.sadd.with.overflow.i127(i127, i127)
define internal i1 @sadd127(i128 %a, i128 %b, i128 %expected, i1 %flag) {
  %left = trunc i128 %a to i127
  %right = trunc i128 %b to i127
  %pair = call { i127, i1 } @llvm.sadd.with.overflow.i127(i127 %left, i127 %right)
  %result = extractvalue { i127, i1 } %pair, 0
  %overflow = extractvalue { i127, i1 } %pair, 1
  %received = zext i127 %result to i128
  %value_ok = icmp eq i128 %received, %expected
  %flag_ok = icmp eq i1 %overflow, %flag
  %ok = and i1 %value_ok, %flag_ok
  ret i1 %ok
}

declare { i127, i1 } @llvm.uadd.with.overflow.i127(i127, i127)
define internal i1 @uadd127(i128 %a, i128 %b, i128 %expected, i1 %flag) {
  %left = trunc i128 %a to i127
  %right = trunc i128 %b to i127
  %pair = call { i127, i1 } @llvm.uadd.with.overflow.i127(i127 %left, i127 %right)
  %result = extractvalue { i127, i1 } %pair, 0
  %overflow = extractvalue { i127, i1 } %pair, 1
  %received = zext i127 %result to i128
  %value_ok = icmp eq i128 %received, %expected
  %flag_ok = icmp eq i1 %overflow, %flag
  %ok = and i1 %value_ok, %flag_ok
  ret i1 %ok
}

declare { i127, i1 } @llvm.ssub.with.overflow.i127(i127, i127)
define internal i1 @ssub127(i128 %a, i128 %b, i128 %expected, i1 %flag) {
  %left = trunc i128 %a to i127
  %right = trunc i128 %b to i127
  %pair = call { i127, i1 } @llvm.ssub.with.overflow.i127(i127 %left, i127 %right)
  %result = extractvalue { i127, i1 } %pair, 0
  %overflow = extractvalue { i127, i1 } %pair, 1
  %received = zext i127 %result to i128
  %value_ok = icmp eq i128 %received, %expected
  %flag_ok = icmp eq i1 %overflow, %flag
  %ok = and i1 %value_ok, %flag_ok
  ret i1 %ok
}

declare { i127, i1 } @llvm.usub.with.overflow.i127(i127, i127)
define internal i1 @usub127(i128 %a, i128 %b, i128 %expected, i1 %flag) {
  %left = trunc i128 %a to i127
  %right = trunc i128 %b to i127
  %pair = call { i127, i1 } @llvm.usub.with.overflow.i127(i127 %left, i127 %right)
  %result = extractvalue { i127, i1 } %pair, 0
  %overflow = extractvalue { i127, i1 } %pair, 1
  %received = zext i127 %result to i128
  %value_ok = icmp eq i128 %received, %expected
  %flag_ok = icmp eq i1 %overflow, %flag
  %ok = and i1 %value_ok, %flag_ok
  ret i1 %ok
}

declare { i127, i1 } @llvm.smul.with.overflow.i127(i127, i127)
define internal i1 @smul127(i128 %a, i128 %b, i128 %expected, i1 %flag) {
  %left = trunc i128 %a to i127
  %right = trunc i128 %b to i127
  %pair = call { i127, i1 } @llvm.smul.with.overflow.i127(i127 %left, i127 %right)
  %result = extractvalue { i127, i1 } %pair, 0
  %overflow = extractvalue { i127, i1 } %pair, 1
  %received = zext i127 %result to i128
  %value_ok = icmp eq i128 %received, %expected
  %flag_ok = icmp eq i1 %overflow, %flag
  %ok = and i1 %value_ok, %flag_ok
  ret i1 %ok
}

declare { i127, i1 } @llvm.umul.with.overflow.i127(i127, i127)
define internal i1 @umul127(i128 %a, i128 %b, i128 %expected, i1 %flag) {
  %left = trunc i128 %a to i127
  %right = trunc i128 %b to i127
  %pair = call { i127, i1 } @llvm.umul.with.overflow.i127(i127 %left, i127 %right)
  %result = extractvalue { i127, i1 } %pair, 0
  %overflow = extractvalue { i127, i1 } %pair, 1
  %received = zext i127 %result to i128
  %value_ok = icmp eq i128 %received, %expected
  %flag_ok = icmp eq i1 %overflow, %flag
  %ok = and i1 %value_ok, %flag_ok
  ret i1 %ok
}

declare i32 @puts(ptr)

define internal i32 @check(i1 %ok, ptr %message) {
  br i1 %ok, label %pass, label %fail
fail:
  call i32 @puts(ptr %message)
  ret i32 1
pass:
  ret i32 0
}

define i32 @main() {
entry:
  br label %loop

loop:
  %n = phi i64 [ 0, %entry ], [ %next, %loop ]
  %failures = phi i32 [ 0, %entry ], [ %total, %loop ]
  %row = getelementptr [128 x %case], ptr @cases, i64 0, i64 %n
  %fn = load ptr, ptr %row
  %ap = getelementptr %case, ptr %row, i32 0, i32 1
  %bp = getelementptr %case, ptr %row, i32 0, i32 2
  %resultp = getelementptr %case, ptr %row, i32 0, i32 3
  %flagp = getelementptr %case, ptr %row, i32 0, i32 4
  %messagep = getelementptr %case, ptr %row, i32 0, i32 5
  %a = load i128, ptr %ap
  %b = load i128, ptr %bp
  %expected = load i128, ptr %resultp
  %flag8 = load i8, ptr %flagp
  %flag = trunc i8 %flag8 to i1
  %message = load ptr, ptr %messagep
  %ok = call i1 %fn(i128 %a, i128 %b, i128 %expected, i1 %flag)
  %error = call i32 @check(i1 %ok, ptr %message)
  %total = add i32 %failures, %error
  %next = add i64 %n, 1
  %done = icmp eq i64 %next, 128
  br i1 %done, label %exit, label %loop

exit:
  ret i32 %total
}
