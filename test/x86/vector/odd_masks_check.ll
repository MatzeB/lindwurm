; Runs the functions of odd_masks_lanes.ll on every pair of 256 values per
; lane (all of them for i8, the extremes and a spread for i16 and i32),
; each lane shifted through the table differently, against a scalar
; compare and select. The operands and the result end right in front of
; a page without access, so that a load or store past them faults. The
; x86-64-v2 and -v3 functions run when the first argument is "sse41"
; or "avx2".
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

%case = type { ptr, i64, i32, i32, i32, ptr }

@pages = internal global [3 x ptr] zeroinitializer
@failures = internal global i32 0
@s.sse41 = private constant [6 x i8] c"sse41\00"
@s.avx2 = private constant [5 x i8] c"avx2\00"
@t8 = private constant [256 x i8] [i8 -128, i8 -127, i8 -126, i8 -125, i8 -124, i8 -123, i8 -122, i8 -121, i8 -120, i8 -119, i8 -118, i8 -117, i8 -116, i8 -115, i8 -114, i8 -113, i8 -112, i8 -111, i8 -110, i8 -109, i8 -108, i8 -107, i8 -106, i8 -105, i8 -104, i8 -103, i8 -102, i8 -101, i8 -100, i8 -99, i8 -98, i8 -97, i8 -96, i8 -95, i8 -94, i8 -93, i8 -92, i8 -91, i8 -90, i8 -89, i8 -88, i8 -87, i8 -86, i8 -85, i8 -84, i8 -83, i8 -82, i8 -81, i8 -80, i8 -79, i8 -78, i8 -77, i8 -76, i8 -75, i8 -74, i8 -73, i8 -72, i8 -71, i8 -70, i8 -69, i8 -68, i8 -67, i8 -66, i8 -65, i8 -64, i8 -63, i8 -62, i8 -61, i8 -60, i8 -59, i8 -58, i8 -57, i8 -56, i8 -55, i8 -54, i8 -53, i8 -52, i8 -51, i8 -50, i8 -49, i8 -48, i8 -47, i8 -46, i8 -45, i8 -44, i8 -43, i8 -42, i8 -41, i8 -40, i8 -39, i8 -38, i8 -37, i8 -36, i8 -35, i8 -34, i8 -33, i8 -32, i8 -31, i8 -30, i8 -29, i8 -28, i8 -27, i8 -26, i8 -25, i8 -24, i8 -23, i8 -22, i8 -21, i8 -20, i8 -19, i8 -18, i8 -17, i8 -16, i8 -15, i8 -14, i8 -13, i8 -12, i8 -11, i8 -10, i8 -9, i8 -8, i8 -7, i8 -6, i8 -5, i8 -4, i8 -3, i8 -2, i8 -1, i8 0, i8 1, i8 2, i8 3, i8 4, i8 5, i8 6, i8 7, i8 8, i8 9, i8 10, i8 11, i8 12, i8 13, i8 14, i8 15, i8 16, i8 17, i8 18, i8 19, i8 20, i8 21, i8 22, i8 23, i8 24, i8 25, i8 26, i8 27, i8 28, i8 29, i8 30, i8 31, i8 32, i8 33, i8 34, i8 35, i8 36, i8 37, i8 38, i8 39, i8 40, i8 41, i8 42, i8 43, i8 44, i8 45, i8 46, i8 47, i8 48, i8 49, i8 50, i8 51, i8 52, i8 53, i8 54, i8 55, i8 56, i8 57, i8 58, i8 59, i8 60, i8 61, i8 62, i8 63, i8 64, i8 65, i8 66, i8 67, i8 68, i8 69, i8 70, i8 71, i8 72, i8 73, i8 74, i8 75, i8 76, i8 77, i8 78, i8 79, i8 80, i8 81, i8 82, i8 83, i8 84, i8 85, i8 86, i8 87, i8 88, i8 89, i8 90, i8 91, i8 92, i8 93, i8 94, i8 95, i8 96, i8 97, i8 98, i8 99, i8 100, i8 101, i8 102, i8 103, i8 104, i8 105, i8 106, i8 107, i8 108, i8 109, i8 110, i8 111, i8 112, i8 113, i8 114, i8 115, i8 116, i8 117, i8 118, i8 119, i8 120, i8 121, i8 122, i8 123, i8 124, i8 125, i8 126, i8 127]
@t16 = private constant [256 x i16] [i16 0, i16 1, i16 -1, i16 -32768, i16 32767, i16 -32767, i16 32766, i16 2, i16 -32049, i16 -31493, i16 -23675, i16 21214, i16 -7279, i16 -21409, i16 -17949, i16 21934, i16 20202, i16 -22918, i16 -26472, i16 30197, i16 -10660, i16 -6450, i16 27942, i16 4917, i16 9061, i16 -26407, i16 -17141, i16 1260, i16 -2169, i16 8221, i16 -6711, i16 6812, i16 -21440, i16 -26600, i16 -25378, i16 -25661, i16 -19694, i16 21580, i16 28620, i16 -14365, i16 5499, i16 24631, i16 17425, i16 22138, i16 -2819, i16 -165, i16 -10449, i16 -2294, i16 2838, i16 11574, i16 16036, i16 -12015, i16 10568, i16 7498, i16 26610, i16 1041, i16 -18159, i16 -17643, i16 -26473, i16 10120, i16 15347, i16 10777, i16 -4587, i16 -13576, i16 -13460, i16 17876, i16 -8726, i16 -2593, i16 -26370, i16 8648, i16 -19048, i16 -22593, i16 28199, i16 -30349, i16 6813, i16 22550, i16 11369, i16 -32681, i16 -30085, i16 30310, i16 19778, i16 -15886, i16 -9552, i16 -5587, i16 25140, i16 16838, i16 -18242, i16 -27923, i16 -27459, i16 -21679, i16 10787, i16 -14300, i16 9823, i16 -7659, i16 3169, i16 -9900, i16 -3944, i16 -32368, i16 -27402, i16 -29189, i16 -6934, i16 23876, i16 -11932, i16 -23141, i16 -29485, i16 175, i16 10025, i16 22450, i16 -30251, i16 12115, i16 -11321, i16 -11326, i16 5486, i16 25774, i16 27836, i16 -16055, i16 -32480, i16 21570, i16 24458, i16 -16439, i16 -18839, i16 27021, i16 29103, i16 -6464, i16 -18741, i16 18449, i16 16557, i16 17840, i16 7108, i16 19276, i16 -15870, i16 25623, i16 -26922, i16 1728, i16 -15568, i16 -16009, i16 29055, i16 -14869, i16 27061, i16 21838, i16 3393, i16 3151, i16 -19693, i16 3870, i16 25498, i16 5482, i16 -2872, i16 22117, i16 -31220, i16 21694, i16 23638, i16 -30043, i16 7701, i16 -2615, i16 28475, i16 -31908, i16 -4809, i16 23565, i16 -29959, i16 4108, i16 19696, i16 -23800, i16 25870, i16 30771, i16 -20798, i16 7740, i16 -29956, i16 -1197, i16 7211, i16 -9945, i16 -7615, i16 20714, i16 -18771, i16 5963, i16 10335, i16 10362, i16 14278, i16 -11226, i16 29396, i16 -22143, i16 28920, i16 17210, i16 -20702, i16 -3199, i16 -13375, i16 20485, i16 8903, i16 -25096, i16 -13917, i16 7689, i16 -5307, i16 14440, i16 -31716, i16 -30524, i16 32282, i16 -13745, i16 11438, i16 -23624, i16 10440, i16 21295, i16 -29481, i16 14947, i16 -28467, i16 19078, i16 -31207, i16 20551, i16 13227, i16 8150, i16 -28174, i16 -24350, i16 -6432, i16 -17763, i16 16868, i16 8118, i16 22510, i16 -1443, i16 -16531, i16 30785, i16 -29613, i16 13972, i16 19471, i16 -29179, i16 24977, i16 -16700, i16 -16056, i16 -896, i16 3366, i16 23147, i16 4250, i16 -26828, i16 -25452, i16 -14069, i16 -15485, i16 -5729, i16 30041, i16 16930, i16 31621, i16 -18621, i16 -11017, i16 -2766, i16 29214, i16 31646, i16 20716, i16 -30279, i16 -1840, i16 -5582, i16 22202, i16 -24775, i16 -1767, i16 28285, i16 -21537, i16 19760, i16 29819, i16 -21503, i16 -4643, i16 -23776]
@t32 = private constant [256 x i32] [i32 0, i32 1, i32 -1, i32 -2147483648, i32 2147483647, i32 -2147483647, i32 2147483646, i32 2, i32 175866575, i32 81822971, i32 181183365, i32 28660446, i32 138666897, i32 131443807, i32 161724899, i32 99308974, i32 68898538, i32 100443770, i32 221616280, i32 46364149, i32 79943260, i32 172746446, i32 211971366, i32 265163573, i32 214901605, i32 124623065, i32 144686347, i32 167904492, i32 67106695, i32 188948509, i32 192275913, i32 262937244, i32 88321088, i32 119576600, i32 190160094, i32 198613955, i32 46379794, i32 4215884, i32 210071500, i32 11061219, i32 160372091, i32 65953847, i32 149373969, i32 138303098, i32 106689789, i32 49020763, i32 173397807, i32 192345866, i32 81857302, i32 260779318, i32 224018084, i32 104714513, i32 189213000, i32 33693002, i32 163145714, i32 147391505, i32 187873553, i32 242662165, i32 106535063, i32 223422344, i32 166018035, i32 4336153, i32 100658709, i32 29412088, i32 150391660, i32 99370452, i32 40230378, i32 215741919, i32 19372286, i32 23011784, i32 52868504, i32 241149887, i32 147418663, i32 131238259, i32 100997789, i32 26826774, i32 121711721, i32 82804823, i32 101223035, i32 32929382, i32 253775170, i32 212582898, i32 116578992, i32 151775789, i32 5661236, i32 257769926, i32 42842302, i32 93688557, i32 200971453, i32 193309521, i32 223357475, i32 49137700, i32 187508319, i32 14017045, i32 266079329, i32 8182100, i32 43053208, i32 266961296, i32 181638390, i32 10522107, i32 64808170, i32 171597124, i32 42389860, i32 244032923, i32 117804243, i32 231473327, i32 133769001, i32 43866034, i32 209619413, i32 995155, i32 213832647, i32 78697410, i32 34870638, i32 58549422, i32 120745148, i32 65323337, i32 199000352, i32 191648834, i32 75653002, i32 56278985, i32 180467305, i32 161048973, i32 236351919, i32 57599680, i32 35829451, i32 149768209, i32 265109677, i32 115819952, i32 101522372, i32 16206668, i32 76661250, i32 194733079, i32 59676374, i32 94439104, i32 113820464, i32 101958007, i32 211710335, i32 244958699, i32 169241013, i32 128013646, i32 153029953, i32 167382095, i32 201044755, i32 242028318, i32 108487578, i32 94311786, i32 13366472, i32 117397093, i32 121931276, i32 46027966, i32 175791190, i32 247433893, i32 212016661, i32 254866889, i32 247426875, i32 250315612, i32 177270071, i32 133651469, i32 169249529, i32 260509708, i32 15092976, i32 7643912, i32 85157134, i32 163805235, i32 174567106, i32 31596092, i32 160402172, i32 157219667, i32 191831083, i32 242932007, i32 221241921, i32 75256042, i32 28161709, i32 199169867, i32 247605343, i32 158476410, i32 243611590, i32 3134502, i32 200438484, i32 168995201, i32 226062584, i32 90325818, i32 215527202, i32 65729409, i32 3787713, i32 239816709, i32 182330055, i32 217751032, i32 29542819, i32 14884361, i32 8055621, i32 73611368, i32 169313308, i32 21006532, i32 122387994, i32 244304463, i32 68365486, i32 13411256, i32 33433800, i32 206852911, i32 248679639, i32 221133411, i32 127439053, i32 75844230, i32 204834329, i32 40718407, i32 227881899, i32 260513750, i32 100176370, i32 198090978, i32 106489568, i32 206944925, i32 182862308, i32 115810230, i32 25188334, i32 243530333, i32 228638573, i32 73889857, i32 59083859, i32 213071508, i32 109267983, i32 169840133, i32 37577105, i32 251838148, i32 35373384, i32 28966016, i32 195890470, i32 83319403, i32 230428826, i32 128948020, i32 79142036, i32 39504139, i32 195281795, i32 99805599, i32 86209881, i32 177422882, i32 4291461, i32 231978819, i32 242734327, i32 166917426, i32 34370078, i32 211450782, i32 53629164, i32 75467193, i32 225835216, i32 240904754, i32 198465210, i32 162635577, i32 108198169, i32 176451197, i32 256420831, i32 78400816, i32 152925307, i32 228305921, i32 203484637, i32 141337376]
@n.slt_3xi16_sse2 = private constant [15 x i8] c"slt_3xi16_sse2\00"
@n.ugt_3xi16_sse2 = private constant [15 x i8] c"ugt_3xi16_sse2\00"
@n.smin_3xi16_sse2 = private constant [16 x i8] c"smin_3xi16_sse2\00"
@n.umax_3xi16_sse2 = private constant [16 x i8] c"umax_3xi16_sse2\00"
@n.slt_3xi32_sse2 = private constant [15 x i8] c"slt_3xi32_sse2\00"
@n.ugt_3xi32_sse2 = private constant [15 x i8] c"ugt_3xi32_sse2\00"
@n.smin_3xi32_sse2 = private constant [16 x i8] c"smin_3xi32_sse2\00"
@n.umax_3xi32_sse2 = private constant [16 x i8] c"umax_3xi32_sse2\00"
@n.slt_5xi8_sse2 = private constant [14 x i8] c"slt_5xi8_sse2\00"
@n.ugt_5xi8_sse2 = private constant [14 x i8] c"ugt_5xi8_sse2\00"
@n.smin_5xi8_sse2 = private constant [15 x i8] c"smin_5xi8_sse2\00"
@n.umax_5xi8_sse2 = private constant [15 x i8] c"umax_5xi8_sse2\00"
@n.slt_5xi16_sse2 = private constant [15 x i8] c"slt_5xi16_sse2\00"
@n.ugt_5xi16_sse2 = private constant [15 x i8] c"ugt_5xi16_sse2\00"
@n.smin_5xi16_sse2 = private constant [16 x i8] c"smin_5xi16_sse2\00"
@n.umax_5xi16_sse2 = private constant [16 x i8] c"umax_5xi16_sse2\00"
@n.slt_6xi8_sse2 = private constant [14 x i8] c"slt_6xi8_sse2\00"
@n.ugt_6xi8_sse2 = private constant [14 x i8] c"ugt_6xi8_sse2\00"
@n.smin_6xi8_sse2 = private constant [15 x i8] c"smin_6xi8_sse2\00"
@n.umax_6xi8_sse2 = private constant [15 x i8] c"umax_6xi8_sse2\00"
@n.slt_6xi16_sse2 = private constant [15 x i8] c"slt_6xi16_sse2\00"
@n.ugt_6xi16_sse2 = private constant [15 x i8] c"ugt_6xi16_sse2\00"
@n.smin_6xi16_sse2 = private constant [16 x i8] c"smin_6xi16_sse2\00"
@n.umax_6xi16_sse2 = private constant [16 x i8] c"umax_6xi16_sse2\00"
@n.slt_7xi8_sse2 = private constant [14 x i8] c"slt_7xi8_sse2\00"
@n.ugt_7xi8_sse2 = private constant [14 x i8] c"ugt_7xi8_sse2\00"
@n.smin_7xi8_sse2 = private constant [15 x i8] c"smin_7xi8_sse2\00"
@n.umax_7xi8_sse2 = private constant [15 x i8] c"umax_7xi8_sse2\00"
@n.slt_7xi16_sse2 = private constant [15 x i8] c"slt_7xi16_sse2\00"
@n.ugt_7xi16_sse2 = private constant [15 x i8] c"ugt_7xi16_sse2\00"
@n.smin_7xi16_sse2 = private constant [16 x i8] c"smin_7xi16_sse2\00"
@n.umax_7xi16_sse2 = private constant [16 x i8] c"umax_7xi16_sse2\00"
@n.slt_12xi8_sse2 = private constant [15 x i8] c"slt_12xi8_sse2\00"
@n.ugt_12xi8_sse2 = private constant [15 x i8] c"ugt_12xi8_sse2\00"
@n.smin_12xi8_sse2 = private constant [16 x i8] c"smin_12xi8_sse2\00"
@n.umax_12xi8_sse2 = private constant [16 x i8] c"umax_12xi8_sse2\00"
@n.slt_3xi16_sse41 = private constant [16 x i8] c"slt_3xi16_sse41\00"
@n.ugt_3xi16_sse41 = private constant [16 x i8] c"ugt_3xi16_sse41\00"
@n.smin_3xi16_sse41 = private constant [17 x i8] c"smin_3xi16_sse41\00"
@n.umax_3xi16_sse41 = private constant [17 x i8] c"umax_3xi16_sse41\00"
@n.slt_3xi32_sse41 = private constant [16 x i8] c"slt_3xi32_sse41\00"
@n.ugt_3xi32_sse41 = private constant [16 x i8] c"ugt_3xi32_sse41\00"
@n.smin_3xi32_sse41 = private constant [17 x i8] c"smin_3xi32_sse41\00"
@n.umax_3xi32_sse41 = private constant [17 x i8] c"umax_3xi32_sse41\00"
@n.slt_5xi8_sse41 = private constant [15 x i8] c"slt_5xi8_sse41\00"
@n.ugt_5xi8_sse41 = private constant [15 x i8] c"ugt_5xi8_sse41\00"
@n.smin_5xi8_sse41 = private constant [16 x i8] c"smin_5xi8_sse41\00"
@n.umax_5xi8_sse41 = private constant [16 x i8] c"umax_5xi8_sse41\00"
@n.slt_5xi16_sse41 = private constant [16 x i8] c"slt_5xi16_sse41\00"
@n.ugt_5xi16_sse41 = private constant [16 x i8] c"ugt_5xi16_sse41\00"
@n.smin_5xi16_sse41 = private constant [17 x i8] c"smin_5xi16_sse41\00"
@n.umax_5xi16_sse41 = private constant [17 x i8] c"umax_5xi16_sse41\00"
@n.slt_6xi8_sse41 = private constant [15 x i8] c"slt_6xi8_sse41\00"
@n.ugt_6xi8_sse41 = private constant [15 x i8] c"ugt_6xi8_sse41\00"
@n.smin_6xi8_sse41 = private constant [16 x i8] c"smin_6xi8_sse41\00"
@n.umax_6xi8_sse41 = private constant [16 x i8] c"umax_6xi8_sse41\00"
@n.slt_6xi16_sse41 = private constant [16 x i8] c"slt_6xi16_sse41\00"
@n.ugt_6xi16_sse41 = private constant [16 x i8] c"ugt_6xi16_sse41\00"
@n.smin_6xi16_sse41 = private constant [17 x i8] c"smin_6xi16_sse41\00"
@n.umax_6xi16_sse41 = private constant [17 x i8] c"umax_6xi16_sse41\00"
@n.slt_7xi8_sse41 = private constant [15 x i8] c"slt_7xi8_sse41\00"
@n.ugt_7xi8_sse41 = private constant [15 x i8] c"ugt_7xi8_sse41\00"
@n.smin_7xi8_sse41 = private constant [16 x i8] c"smin_7xi8_sse41\00"
@n.umax_7xi8_sse41 = private constant [16 x i8] c"umax_7xi8_sse41\00"
@n.slt_7xi16_sse41 = private constant [16 x i8] c"slt_7xi16_sse41\00"
@n.ugt_7xi16_sse41 = private constant [16 x i8] c"ugt_7xi16_sse41\00"
@n.smin_7xi16_sse41 = private constant [17 x i8] c"smin_7xi16_sse41\00"
@n.umax_7xi16_sse41 = private constant [17 x i8] c"umax_7xi16_sse41\00"
@n.slt_12xi8_sse41 = private constant [16 x i8] c"slt_12xi8_sse41\00"
@n.ugt_12xi8_sse41 = private constant [16 x i8] c"ugt_12xi8_sse41\00"
@n.smin_12xi8_sse41 = private constant [17 x i8] c"smin_12xi8_sse41\00"
@n.umax_12xi8_sse41 = private constant [17 x i8] c"umax_12xi8_sse41\00"
@n.slt_3xi16_avx2 = private constant [15 x i8] c"slt_3xi16_avx2\00"
@n.ugt_3xi16_avx2 = private constant [15 x i8] c"ugt_3xi16_avx2\00"
@n.smin_3xi16_avx2 = private constant [16 x i8] c"smin_3xi16_avx2\00"
@n.umax_3xi16_avx2 = private constant [16 x i8] c"umax_3xi16_avx2\00"
@n.slt_3xi32_avx2 = private constant [15 x i8] c"slt_3xi32_avx2\00"
@n.ugt_3xi32_avx2 = private constant [15 x i8] c"ugt_3xi32_avx2\00"
@n.smin_3xi32_avx2 = private constant [16 x i8] c"smin_3xi32_avx2\00"
@n.umax_3xi32_avx2 = private constant [16 x i8] c"umax_3xi32_avx2\00"
@n.slt_5xi8_avx2 = private constant [14 x i8] c"slt_5xi8_avx2\00"
@n.ugt_5xi8_avx2 = private constant [14 x i8] c"ugt_5xi8_avx2\00"
@n.smin_5xi8_avx2 = private constant [15 x i8] c"smin_5xi8_avx2\00"
@n.umax_5xi8_avx2 = private constant [15 x i8] c"umax_5xi8_avx2\00"
@n.slt_5xi16_avx2 = private constant [15 x i8] c"slt_5xi16_avx2\00"
@n.ugt_5xi16_avx2 = private constant [15 x i8] c"ugt_5xi16_avx2\00"
@n.smin_5xi16_avx2 = private constant [16 x i8] c"smin_5xi16_avx2\00"
@n.umax_5xi16_avx2 = private constant [16 x i8] c"umax_5xi16_avx2\00"
@n.slt_6xi8_avx2 = private constant [14 x i8] c"slt_6xi8_avx2\00"
@n.ugt_6xi8_avx2 = private constant [14 x i8] c"ugt_6xi8_avx2\00"
@n.smin_6xi8_avx2 = private constant [15 x i8] c"smin_6xi8_avx2\00"
@n.umax_6xi8_avx2 = private constant [15 x i8] c"umax_6xi8_avx2\00"
@n.slt_6xi16_avx2 = private constant [15 x i8] c"slt_6xi16_avx2\00"
@n.ugt_6xi16_avx2 = private constant [15 x i8] c"ugt_6xi16_avx2\00"
@n.smin_6xi16_avx2 = private constant [16 x i8] c"smin_6xi16_avx2\00"
@n.umax_6xi16_avx2 = private constant [16 x i8] c"umax_6xi16_avx2\00"
@n.slt_7xi8_avx2 = private constant [14 x i8] c"slt_7xi8_avx2\00"
@n.ugt_7xi8_avx2 = private constant [14 x i8] c"ugt_7xi8_avx2\00"
@n.smin_7xi8_avx2 = private constant [15 x i8] c"smin_7xi8_avx2\00"
@n.umax_7xi8_avx2 = private constant [15 x i8] c"umax_7xi8_avx2\00"
@n.slt_7xi16_avx2 = private constant [15 x i8] c"slt_7xi16_avx2\00"
@n.ugt_7xi16_avx2 = private constant [15 x i8] c"ugt_7xi16_avx2\00"
@n.smin_7xi16_avx2 = private constant [16 x i8] c"smin_7xi16_avx2\00"
@n.umax_7xi16_avx2 = private constant [16 x i8] c"umax_7xi16_avx2\00"
@n.slt_12xi8_avx2 = private constant [15 x i8] c"slt_12xi8_avx2\00"
@n.ugt_12xi8_avx2 = private constant [15 x i8] c"ugt_12xi8_avx2\00"
@n.smin_12xi8_avx2 = private constant [16 x i8] c"smin_12xi8_avx2\00"
@n.umax_12xi8_avx2 = private constant [16 x i8] c"umax_12xi8_avx2\00"

declare i32 @puts(ptr)
declare i32 @strcmp(ptr, ptr)
declare ptr @mmap(ptr, i64, i32, i32, i32, i64)
declare i32 @mprotect(ptr, i64, i32)
declare void @slt_3xi16_sse2(ptr, ptr, ptr)
declare void @ugt_3xi16_sse2(ptr, ptr, ptr)
declare void @smin_3xi16_sse2(ptr, ptr, ptr)
declare void @umax_3xi16_sse2(ptr, ptr, ptr)
declare void @slt_3xi32_sse2(ptr, ptr, ptr)
declare void @ugt_3xi32_sse2(ptr, ptr, ptr)
declare void @smin_3xi32_sse2(ptr, ptr, ptr)
declare void @umax_3xi32_sse2(ptr, ptr, ptr)
declare void @slt_5xi8_sse2(ptr, ptr, ptr)
declare void @ugt_5xi8_sse2(ptr, ptr, ptr)
declare void @smin_5xi8_sse2(ptr, ptr, ptr)
declare void @umax_5xi8_sse2(ptr, ptr, ptr)
declare void @slt_5xi16_sse2(ptr, ptr, ptr)
declare void @ugt_5xi16_sse2(ptr, ptr, ptr)
declare void @smin_5xi16_sse2(ptr, ptr, ptr)
declare void @umax_5xi16_sse2(ptr, ptr, ptr)
declare void @slt_6xi8_sse2(ptr, ptr, ptr)
declare void @ugt_6xi8_sse2(ptr, ptr, ptr)
declare void @smin_6xi8_sse2(ptr, ptr, ptr)
declare void @umax_6xi8_sse2(ptr, ptr, ptr)
declare void @slt_6xi16_sse2(ptr, ptr, ptr)
declare void @ugt_6xi16_sse2(ptr, ptr, ptr)
declare void @smin_6xi16_sse2(ptr, ptr, ptr)
declare void @umax_6xi16_sse2(ptr, ptr, ptr)
declare void @slt_7xi8_sse2(ptr, ptr, ptr)
declare void @ugt_7xi8_sse2(ptr, ptr, ptr)
declare void @smin_7xi8_sse2(ptr, ptr, ptr)
declare void @umax_7xi8_sse2(ptr, ptr, ptr)
declare void @slt_7xi16_sse2(ptr, ptr, ptr)
declare void @ugt_7xi16_sse2(ptr, ptr, ptr)
declare void @smin_7xi16_sse2(ptr, ptr, ptr)
declare void @umax_7xi16_sse2(ptr, ptr, ptr)
declare void @slt_12xi8_sse2(ptr, ptr, ptr)
declare void @ugt_12xi8_sse2(ptr, ptr, ptr)
declare void @smin_12xi8_sse2(ptr, ptr, ptr)
declare void @umax_12xi8_sse2(ptr, ptr, ptr)
declare void @slt_3xi16_sse41(ptr, ptr, ptr)
declare void @ugt_3xi16_sse41(ptr, ptr, ptr)
declare void @smin_3xi16_sse41(ptr, ptr, ptr)
declare void @umax_3xi16_sse41(ptr, ptr, ptr)
declare void @slt_3xi32_sse41(ptr, ptr, ptr)
declare void @ugt_3xi32_sse41(ptr, ptr, ptr)
declare void @smin_3xi32_sse41(ptr, ptr, ptr)
declare void @umax_3xi32_sse41(ptr, ptr, ptr)
declare void @slt_5xi8_sse41(ptr, ptr, ptr)
declare void @ugt_5xi8_sse41(ptr, ptr, ptr)
declare void @smin_5xi8_sse41(ptr, ptr, ptr)
declare void @umax_5xi8_sse41(ptr, ptr, ptr)
declare void @slt_5xi16_sse41(ptr, ptr, ptr)
declare void @ugt_5xi16_sse41(ptr, ptr, ptr)
declare void @smin_5xi16_sse41(ptr, ptr, ptr)
declare void @umax_5xi16_sse41(ptr, ptr, ptr)
declare void @slt_6xi8_sse41(ptr, ptr, ptr)
declare void @ugt_6xi8_sse41(ptr, ptr, ptr)
declare void @smin_6xi8_sse41(ptr, ptr, ptr)
declare void @umax_6xi8_sse41(ptr, ptr, ptr)
declare void @slt_6xi16_sse41(ptr, ptr, ptr)
declare void @ugt_6xi16_sse41(ptr, ptr, ptr)
declare void @smin_6xi16_sse41(ptr, ptr, ptr)
declare void @umax_6xi16_sse41(ptr, ptr, ptr)
declare void @slt_7xi8_sse41(ptr, ptr, ptr)
declare void @ugt_7xi8_sse41(ptr, ptr, ptr)
declare void @smin_7xi8_sse41(ptr, ptr, ptr)
declare void @umax_7xi8_sse41(ptr, ptr, ptr)
declare void @slt_7xi16_sse41(ptr, ptr, ptr)
declare void @ugt_7xi16_sse41(ptr, ptr, ptr)
declare void @smin_7xi16_sse41(ptr, ptr, ptr)
declare void @umax_7xi16_sse41(ptr, ptr, ptr)
declare void @slt_12xi8_sse41(ptr, ptr, ptr)
declare void @ugt_12xi8_sse41(ptr, ptr, ptr)
declare void @smin_12xi8_sse41(ptr, ptr, ptr)
declare void @umax_12xi8_sse41(ptr, ptr, ptr)
declare void @slt_3xi16_avx2(ptr, ptr, ptr)
declare void @ugt_3xi16_avx2(ptr, ptr, ptr)
declare void @smin_3xi16_avx2(ptr, ptr, ptr)
declare void @umax_3xi16_avx2(ptr, ptr, ptr)
declare void @slt_3xi32_avx2(ptr, ptr, ptr)
declare void @ugt_3xi32_avx2(ptr, ptr, ptr)
declare void @smin_3xi32_avx2(ptr, ptr, ptr)
declare void @umax_3xi32_avx2(ptr, ptr, ptr)
declare void @slt_5xi8_avx2(ptr, ptr, ptr)
declare void @ugt_5xi8_avx2(ptr, ptr, ptr)
declare void @smin_5xi8_avx2(ptr, ptr, ptr)
declare void @umax_5xi8_avx2(ptr, ptr, ptr)
declare void @slt_5xi16_avx2(ptr, ptr, ptr)
declare void @ugt_5xi16_avx2(ptr, ptr, ptr)
declare void @smin_5xi16_avx2(ptr, ptr, ptr)
declare void @umax_5xi16_avx2(ptr, ptr, ptr)
declare void @slt_6xi8_avx2(ptr, ptr, ptr)
declare void @ugt_6xi8_avx2(ptr, ptr, ptr)
declare void @smin_6xi8_avx2(ptr, ptr, ptr)
declare void @umax_6xi8_avx2(ptr, ptr, ptr)
declare void @slt_6xi16_avx2(ptr, ptr, ptr)
declare void @ugt_6xi16_avx2(ptr, ptr, ptr)
declare void @smin_6xi16_avx2(ptr, ptr, ptr)
declare void @umax_6xi16_avx2(ptr, ptr, ptr)
declare void @slt_7xi8_avx2(ptr, ptr, ptr)
declare void @ugt_7xi8_avx2(ptr, ptr, ptr)
declare void @smin_7xi8_avx2(ptr, ptr, ptr)
declare void @umax_7xi8_avx2(ptr, ptr, ptr)
declare void @slt_7xi16_avx2(ptr, ptr, ptr)
declare void @ugt_7xi16_avx2(ptr, ptr, ptr)
declare void @smin_7xi16_avx2(ptr, ptr, ptr)
declare void @umax_7xi16_avx2(ptr, ptr, ptr)
declare void @slt_12xi8_avx2(ptr, ptr, ptr)
declare void @ugt_12xi8_avx2(ptr, ptr, ptr)
declare void @smin_12xi8_avx2(ptr, ptr, ptr)
declare void @umax_12xi8_avx2(ptr, ptr, ptr)

@cases = private constant [108 x %case] [
  %case { ptr @slt_3xi16_sse2, i64 3, i32 16, i32 0, i32 0, ptr @n.slt_3xi16_sse2 },
  %case { ptr @ugt_3xi16_sse2, i64 3, i32 16, i32 1, i32 0, ptr @n.ugt_3xi16_sse2 },
  %case { ptr @smin_3xi16_sse2, i64 3, i32 16, i32 0, i32 0, ptr @n.smin_3xi16_sse2 },
  %case { ptr @umax_3xi16_sse2, i64 3, i32 16, i32 1, i32 0, ptr @n.umax_3xi16_sse2 },
  %case { ptr @slt_3xi32_sse2, i64 3, i32 32, i32 0, i32 0, ptr @n.slt_3xi32_sse2 },
  %case { ptr @ugt_3xi32_sse2, i64 3, i32 32, i32 1, i32 0, ptr @n.ugt_3xi32_sse2 },
  %case { ptr @smin_3xi32_sse2, i64 3, i32 32, i32 0, i32 0, ptr @n.smin_3xi32_sse2 },
  %case { ptr @umax_3xi32_sse2, i64 3, i32 32, i32 1, i32 0, ptr @n.umax_3xi32_sse2 },
  %case { ptr @slt_5xi8_sse2, i64 5, i32 8, i32 0, i32 0, ptr @n.slt_5xi8_sse2 },
  %case { ptr @ugt_5xi8_sse2, i64 5, i32 8, i32 1, i32 0, ptr @n.ugt_5xi8_sse2 },
  %case { ptr @smin_5xi8_sse2, i64 5, i32 8, i32 0, i32 0, ptr @n.smin_5xi8_sse2 },
  %case { ptr @umax_5xi8_sse2, i64 5, i32 8, i32 1, i32 0, ptr @n.umax_5xi8_sse2 },
  %case { ptr @slt_5xi16_sse2, i64 5, i32 16, i32 0, i32 0, ptr @n.slt_5xi16_sse2 },
  %case { ptr @ugt_5xi16_sse2, i64 5, i32 16, i32 1, i32 0, ptr @n.ugt_5xi16_sse2 },
  %case { ptr @smin_5xi16_sse2, i64 5, i32 16, i32 0, i32 0, ptr @n.smin_5xi16_sse2 },
  %case { ptr @umax_5xi16_sse2, i64 5, i32 16, i32 1, i32 0, ptr @n.umax_5xi16_sse2 },
  %case { ptr @slt_6xi8_sse2, i64 6, i32 8, i32 0, i32 0, ptr @n.slt_6xi8_sse2 },
  %case { ptr @ugt_6xi8_sse2, i64 6, i32 8, i32 1, i32 0, ptr @n.ugt_6xi8_sse2 },
  %case { ptr @smin_6xi8_sse2, i64 6, i32 8, i32 0, i32 0, ptr @n.smin_6xi8_sse2 },
  %case { ptr @umax_6xi8_sse2, i64 6, i32 8, i32 1, i32 0, ptr @n.umax_6xi8_sse2 },
  %case { ptr @slt_6xi16_sse2, i64 6, i32 16, i32 0, i32 0, ptr @n.slt_6xi16_sse2 },
  %case { ptr @ugt_6xi16_sse2, i64 6, i32 16, i32 1, i32 0, ptr @n.ugt_6xi16_sse2 },
  %case { ptr @smin_6xi16_sse2, i64 6, i32 16, i32 0, i32 0, ptr @n.smin_6xi16_sse2 },
  %case { ptr @umax_6xi16_sse2, i64 6, i32 16, i32 1, i32 0, ptr @n.umax_6xi16_sse2 },
  %case { ptr @slt_7xi8_sse2, i64 7, i32 8, i32 0, i32 0, ptr @n.slt_7xi8_sse2 },
  %case { ptr @ugt_7xi8_sse2, i64 7, i32 8, i32 1, i32 0, ptr @n.ugt_7xi8_sse2 },
  %case { ptr @smin_7xi8_sse2, i64 7, i32 8, i32 0, i32 0, ptr @n.smin_7xi8_sse2 },
  %case { ptr @umax_7xi8_sse2, i64 7, i32 8, i32 1, i32 0, ptr @n.umax_7xi8_sse2 },
  %case { ptr @slt_7xi16_sse2, i64 7, i32 16, i32 0, i32 0, ptr @n.slt_7xi16_sse2 },
  %case { ptr @ugt_7xi16_sse2, i64 7, i32 16, i32 1, i32 0, ptr @n.ugt_7xi16_sse2 },
  %case { ptr @smin_7xi16_sse2, i64 7, i32 16, i32 0, i32 0, ptr @n.smin_7xi16_sse2 },
  %case { ptr @umax_7xi16_sse2, i64 7, i32 16, i32 1, i32 0, ptr @n.umax_7xi16_sse2 },
  %case { ptr @slt_12xi8_sse2, i64 12, i32 8, i32 0, i32 0, ptr @n.slt_12xi8_sse2 },
  %case { ptr @ugt_12xi8_sse2, i64 12, i32 8, i32 1, i32 0, ptr @n.ugt_12xi8_sse2 },
  %case { ptr @smin_12xi8_sse2, i64 12, i32 8, i32 0, i32 0, ptr @n.smin_12xi8_sse2 },
  %case { ptr @umax_12xi8_sse2, i64 12, i32 8, i32 1, i32 0, ptr @n.umax_12xi8_sse2 },
  %case { ptr @slt_3xi16_sse41, i64 3, i32 16, i32 0, i32 1, ptr @n.slt_3xi16_sse41 },
  %case { ptr @ugt_3xi16_sse41, i64 3, i32 16, i32 1, i32 1, ptr @n.ugt_3xi16_sse41 },
  %case { ptr @smin_3xi16_sse41, i64 3, i32 16, i32 0, i32 1, ptr @n.smin_3xi16_sse41 },
  %case { ptr @umax_3xi16_sse41, i64 3, i32 16, i32 1, i32 1, ptr @n.umax_3xi16_sse41 },
  %case { ptr @slt_3xi32_sse41, i64 3, i32 32, i32 0, i32 1, ptr @n.slt_3xi32_sse41 },
  %case { ptr @ugt_3xi32_sse41, i64 3, i32 32, i32 1, i32 1, ptr @n.ugt_3xi32_sse41 },
  %case { ptr @smin_3xi32_sse41, i64 3, i32 32, i32 0, i32 1, ptr @n.smin_3xi32_sse41 },
  %case { ptr @umax_3xi32_sse41, i64 3, i32 32, i32 1, i32 1, ptr @n.umax_3xi32_sse41 },
  %case { ptr @slt_5xi8_sse41, i64 5, i32 8, i32 0, i32 1, ptr @n.slt_5xi8_sse41 },
  %case { ptr @ugt_5xi8_sse41, i64 5, i32 8, i32 1, i32 1, ptr @n.ugt_5xi8_sse41 },
  %case { ptr @smin_5xi8_sse41, i64 5, i32 8, i32 0, i32 1, ptr @n.smin_5xi8_sse41 },
  %case { ptr @umax_5xi8_sse41, i64 5, i32 8, i32 1, i32 1, ptr @n.umax_5xi8_sse41 },
  %case { ptr @slt_5xi16_sse41, i64 5, i32 16, i32 0, i32 1, ptr @n.slt_5xi16_sse41 },
  %case { ptr @ugt_5xi16_sse41, i64 5, i32 16, i32 1, i32 1, ptr @n.ugt_5xi16_sse41 },
  %case { ptr @smin_5xi16_sse41, i64 5, i32 16, i32 0, i32 1, ptr @n.smin_5xi16_sse41 },
  %case { ptr @umax_5xi16_sse41, i64 5, i32 16, i32 1, i32 1, ptr @n.umax_5xi16_sse41 },
  %case { ptr @slt_6xi8_sse41, i64 6, i32 8, i32 0, i32 1, ptr @n.slt_6xi8_sse41 },
  %case { ptr @ugt_6xi8_sse41, i64 6, i32 8, i32 1, i32 1, ptr @n.ugt_6xi8_sse41 },
  %case { ptr @smin_6xi8_sse41, i64 6, i32 8, i32 0, i32 1, ptr @n.smin_6xi8_sse41 },
  %case { ptr @umax_6xi8_sse41, i64 6, i32 8, i32 1, i32 1, ptr @n.umax_6xi8_sse41 },
  %case { ptr @slt_6xi16_sse41, i64 6, i32 16, i32 0, i32 1, ptr @n.slt_6xi16_sse41 },
  %case { ptr @ugt_6xi16_sse41, i64 6, i32 16, i32 1, i32 1, ptr @n.ugt_6xi16_sse41 },
  %case { ptr @smin_6xi16_sse41, i64 6, i32 16, i32 0, i32 1, ptr @n.smin_6xi16_sse41 },
  %case { ptr @umax_6xi16_sse41, i64 6, i32 16, i32 1, i32 1, ptr @n.umax_6xi16_sse41 },
  %case { ptr @slt_7xi8_sse41, i64 7, i32 8, i32 0, i32 1, ptr @n.slt_7xi8_sse41 },
  %case { ptr @ugt_7xi8_sse41, i64 7, i32 8, i32 1, i32 1, ptr @n.ugt_7xi8_sse41 },
  %case { ptr @smin_7xi8_sse41, i64 7, i32 8, i32 0, i32 1, ptr @n.smin_7xi8_sse41 },
  %case { ptr @umax_7xi8_sse41, i64 7, i32 8, i32 1, i32 1, ptr @n.umax_7xi8_sse41 },
  %case { ptr @slt_7xi16_sse41, i64 7, i32 16, i32 0, i32 1, ptr @n.slt_7xi16_sse41 },
  %case { ptr @ugt_7xi16_sse41, i64 7, i32 16, i32 1, i32 1, ptr @n.ugt_7xi16_sse41 },
  %case { ptr @smin_7xi16_sse41, i64 7, i32 16, i32 0, i32 1, ptr @n.smin_7xi16_sse41 },
  %case { ptr @umax_7xi16_sse41, i64 7, i32 16, i32 1, i32 1, ptr @n.umax_7xi16_sse41 },
  %case { ptr @slt_12xi8_sse41, i64 12, i32 8, i32 0, i32 1, ptr @n.slt_12xi8_sse41 },
  %case { ptr @ugt_12xi8_sse41, i64 12, i32 8, i32 1, i32 1, ptr @n.ugt_12xi8_sse41 },
  %case { ptr @smin_12xi8_sse41, i64 12, i32 8, i32 0, i32 1, ptr @n.smin_12xi8_sse41 },
  %case { ptr @umax_12xi8_sse41, i64 12, i32 8, i32 1, i32 1, ptr @n.umax_12xi8_sse41 },
  %case { ptr @slt_3xi16_avx2, i64 3, i32 16, i32 0, i32 2, ptr @n.slt_3xi16_avx2 },
  %case { ptr @ugt_3xi16_avx2, i64 3, i32 16, i32 1, i32 2, ptr @n.ugt_3xi16_avx2 },
  %case { ptr @smin_3xi16_avx2, i64 3, i32 16, i32 0, i32 2, ptr @n.smin_3xi16_avx2 },
  %case { ptr @umax_3xi16_avx2, i64 3, i32 16, i32 1, i32 2, ptr @n.umax_3xi16_avx2 },
  %case { ptr @slt_3xi32_avx2, i64 3, i32 32, i32 0, i32 2, ptr @n.slt_3xi32_avx2 },
  %case { ptr @ugt_3xi32_avx2, i64 3, i32 32, i32 1, i32 2, ptr @n.ugt_3xi32_avx2 },
  %case { ptr @smin_3xi32_avx2, i64 3, i32 32, i32 0, i32 2, ptr @n.smin_3xi32_avx2 },
  %case { ptr @umax_3xi32_avx2, i64 3, i32 32, i32 1, i32 2, ptr @n.umax_3xi32_avx2 },
  %case { ptr @slt_5xi8_avx2, i64 5, i32 8, i32 0, i32 2, ptr @n.slt_5xi8_avx2 },
  %case { ptr @ugt_5xi8_avx2, i64 5, i32 8, i32 1, i32 2, ptr @n.ugt_5xi8_avx2 },
  %case { ptr @smin_5xi8_avx2, i64 5, i32 8, i32 0, i32 2, ptr @n.smin_5xi8_avx2 },
  %case { ptr @umax_5xi8_avx2, i64 5, i32 8, i32 1, i32 2, ptr @n.umax_5xi8_avx2 },
  %case { ptr @slt_5xi16_avx2, i64 5, i32 16, i32 0, i32 2, ptr @n.slt_5xi16_avx2 },
  %case { ptr @ugt_5xi16_avx2, i64 5, i32 16, i32 1, i32 2, ptr @n.ugt_5xi16_avx2 },
  %case { ptr @smin_5xi16_avx2, i64 5, i32 16, i32 0, i32 2, ptr @n.smin_5xi16_avx2 },
  %case { ptr @umax_5xi16_avx2, i64 5, i32 16, i32 1, i32 2, ptr @n.umax_5xi16_avx2 },
  %case { ptr @slt_6xi8_avx2, i64 6, i32 8, i32 0, i32 2, ptr @n.slt_6xi8_avx2 },
  %case { ptr @ugt_6xi8_avx2, i64 6, i32 8, i32 1, i32 2, ptr @n.ugt_6xi8_avx2 },
  %case { ptr @smin_6xi8_avx2, i64 6, i32 8, i32 0, i32 2, ptr @n.smin_6xi8_avx2 },
  %case { ptr @umax_6xi8_avx2, i64 6, i32 8, i32 1, i32 2, ptr @n.umax_6xi8_avx2 },
  %case { ptr @slt_6xi16_avx2, i64 6, i32 16, i32 0, i32 2, ptr @n.slt_6xi16_avx2 },
  %case { ptr @ugt_6xi16_avx2, i64 6, i32 16, i32 1, i32 2, ptr @n.ugt_6xi16_avx2 },
  %case { ptr @smin_6xi16_avx2, i64 6, i32 16, i32 0, i32 2, ptr @n.smin_6xi16_avx2 },
  %case { ptr @umax_6xi16_avx2, i64 6, i32 16, i32 1, i32 2, ptr @n.umax_6xi16_avx2 },
  %case { ptr @slt_7xi8_avx2, i64 7, i32 8, i32 0, i32 2, ptr @n.slt_7xi8_avx2 },
  %case { ptr @ugt_7xi8_avx2, i64 7, i32 8, i32 1, i32 2, ptr @n.ugt_7xi8_avx2 },
  %case { ptr @smin_7xi8_avx2, i64 7, i32 8, i32 0, i32 2, ptr @n.smin_7xi8_avx2 },
  %case { ptr @umax_7xi8_avx2, i64 7, i32 8, i32 1, i32 2, ptr @n.umax_7xi8_avx2 },
  %case { ptr @slt_7xi16_avx2, i64 7, i32 16, i32 0, i32 2, ptr @n.slt_7xi16_avx2 },
  %case { ptr @ugt_7xi16_avx2, i64 7, i32 16, i32 1, i32 2, ptr @n.ugt_7xi16_avx2 },
  %case { ptr @smin_7xi16_avx2, i64 7, i32 16, i32 0, i32 2, ptr @n.smin_7xi16_avx2 },
  %case { ptr @umax_7xi16_avx2, i64 7, i32 16, i32 1, i32 2, ptr @n.umax_7xi16_avx2 },
  %case { ptr @slt_12xi8_avx2, i64 12, i32 8, i32 0, i32 2, ptr @n.slt_12xi8_avx2 },
  %case { ptr @ugt_12xi8_avx2, i64 12, i32 8, i32 1, i32 2, ptr @n.ugt_12xi8_avx2 },
  %case { ptr @smin_12xi8_avx2, i64 12, i32 8, i32 0, i32 2, ptr @n.smin_12xi8_avx2 },
  %case { ptr @umax_12xi8_avx2, i64 12, i32 8, i32 1, i32 2, ptr @n.umax_12xi8_avx2 }
]

; Lane %k of a trial with %x and %y: the values from @t8, the select by
; a scalar compare, the result read back.
define internal i1 @lane8(ptr %a, ptr %b, ptr %o, i64 %k, i64 %x, i64 %y, i32 %pred, i1 %write) {
entry:
  %kx = mul i64 %k, 31
  %ky = mul i64 %k, 17
  %ix0 = add i64 %x, %kx
  %iy0 = add i64 %y, %ky
  %ix = and i64 %ix0, 255
  %iy = and i64 %iy0, 255
  %px = getelementptr i8, ptr @t8, i64 %ix
  %py = getelementptr i8, ptr @t8, i64 %iy
  %vx = load i8, ptr %px
  %vy = load i8, ptr %py
  %pa = getelementptr i8, ptr %a, i64 %k
  %pb = getelementptr i8, ptr %b, i64 %k
  %po = getelementptr i8, ptr %o, i64 %k
  br i1 %write, label %store, label %compare
store:
  store i8 %vx, ptr %pa
  store i8 %vy, ptr %pb
  ret i1 true
compare:
  %lt = icmp slt i8 %vx, %vy
  %gt = icmp ugt i8 %vx, %vy
  %is.gt = icmp eq i32 %pred, 1
  %c = select i1 %is.gt, i1 %gt, i1 %lt
  %e = select i1 %c, i8 %vx, i8 %vy
  %r = load i8, ptr %po
  %ok = icmp eq i8 %r, %e
  ret i1 %ok
}

; Lane %k of a trial with %x and %y: the values from @t16, the select by
; a scalar compare, the result read back.
define internal i1 @lane16(ptr %a, ptr %b, ptr %o, i64 %k, i64 %x, i64 %y, i32 %pred, i1 %write) {
entry:
  %kx = mul i64 %k, 31
  %ky = mul i64 %k, 17
  %ix0 = add i64 %x, %kx
  %iy0 = add i64 %y, %ky
  %ix = and i64 %ix0, 255
  %iy = and i64 %iy0, 255
  %px = getelementptr i16, ptr @t16, i64 %ix
  %py = getelementptr i16, ptr @t16, i64 %iy
  %vx = load i16, ptr %px
  %vy = load i16, ptr %py
  %pa = getelementptr i16, ptr %a, i64 %k
  %pb = getelementptr i16, ptr %b, i64 %k
  %po = getelementptr i16, ptr %o, i64 %k
  br i1 %write, label %store, label %compare
store:
  store i16 %vx, ptr %pa
  store i16 %vy, ptr %pb
  ret i1 true
compare:
  %lt = icmp slt i16 %vx, %vy
  %gt = icmp ugt i16 %vx, %vy
  %is.gt = icmp eq i32 %pred, 1
  %c = select i1 %is.gt, i1 %gt, i1 %lt
  %e = select i1 %c, i16 %vx, i16 %vy
  %r = load i16, ptr %po
  %ok = icmp eq i16 %r, %e
  ret i1 %ok
}

; Lane %k of a trial with %x and %y: the values from @t32, the select by
; a scalar compare, the result read back.
define internal i1 @lane32(ptr %a, ptr %b, ptr %o, i64 %k, i64 %x, i64 %y, i32 %pred, i1 %write) {
entry:
  %kx = mul i64 %k, 31
  %ky = mul i64 %k, 17
  %ix0 = add i64 %x, %kx
  %iy0 = add i64 %y, %ky
  %ix = and i64 %ix0, 255
  %iy = and i64 %iy0, 255
  %px = getelementptr i32, ptr @t32, i64 %ix
  %py = getelementptr i32, ptr @t32, i64 %iy
  %vx = load i32, ptr %px
  %vy = load i32, ptr %py
  %pa = getelementptr i32, ptr %a, i64 %k
  %pb = getelementptr i32, ptr %b, i64 %k
  %po = getelementptr i32, ptr %o, i64 %k
  br i1 %write, label %store, label %compare
store:
  store i32 %vx, ptr %pa
  store i32 %vy, ptr %pb
  ret i1 true
compare:
  %lt = icmp slt i32 %vx, %vy
  %gt = icmp ugt i32 %vx, %vy
  %is.gt = icmp eq i32 %pred, 1
  %c = select i1 %is.gt, i1 %gt, i1 %lt
  %e = select i1 %c, i32 %vx, i32 %vy
  %r = load i32, ptr %po
  %ok = icmp eq i32 %r, %e
  ret i1 %ok
}

define internal i1 @lane(ptr %a, ptr %b, ptr %o, i32 %bits, i64 %k, i64 %x, i64 %y, i32 %pred, i1 %write) {
entry:
  switch i32 %bits, label %b32 [
    i32 8, label %b8
    i32 16, label %b16
  ]
b8:
  %r8 = call i1 @lane8(ptr %a, ptr %b, ptr %o, i64 %k, i64 %x, i64 %y, i32 %pred, i1 %write)
  ret i1 %r8
b16:
  %r16 = call i1 @lane16(ptr %a, ptr %b, ptr %o, i64 %k, i64 %x, i64 %y, i32 %pred, i1 %write)
  ret i1 %r16
b32:
  %r32 = call i1 @lane32(ptr %a, ptr %b, ptr %o, i64 %k, i64 %x, i64 %y, i32 %pred, i1 %write)
  ret i1 %r32
}

; One case on every pair of table indices.
define internal void @run(ptr %case) {
entry:
  %fp = getelementptr %case, ptr %case, i64 0, i32 0
  %f = load ptr, ptr %fp
  %np = getelementptr %case, ptr %case, i64 0, i32 1
  %n = load i64, ptr %np
  %bp = getelementptr %case, ptr %case, i64 0, i32 2
  %bits = load i32, ptr %bp
  %pp = getelementptr %case, ptr %case, i64 0, i32 3
  %pred = load i32, ptr %pp
  %namep = getelementptr %case, ptr %case, i64 0, i32 5
  %name = load ptr, ptr %namep
  %bits64 = zext i32 %bits to i64
  %bytes = lshr i64 %bits64, 3
  %size = mul i64 %n, %bytes
  %start = sub i64 0, %size
  %pa.page = load ptr, ptr @pages
  %pb.slot = getelementptr ptr, ptr @pages, i64 1
  %pb.page = load ptr, ptr %pb.slot
  %po.slot = getelementptr ptr, ptr @pages, i64 2
  %po.page = load ptr, ptr %po.slot
  %a = getelementptr i8, ptr %pa.page, i64 %start
  %b = getelementptr i8, ptr %pb.page, i64 %start
  %o = getelementptr i8, ptr %po.page, i64 %start
  br label %xloop
xloop:
  %x = phi i64 [ 0, %entry ], [ %x.next, %xnext ]
  br label %yloop
yloop:
  %y = phi i64 [ 0, %xloop ], [ %y.next, %ynext ]
  br label %fill
fill:
  %kf = phi i64 [ 0, %yloop ], [ %kf.next, %fill ]
  %ignored = call i1 @lane(ptr %a, ptr %b, ptr %o, i32 %bits, i64 %kf, i64 %x, i64 %y, i32 %pred, i1 true)
  %kf.next = add i64 %kf, 1
  %kf.done = icmp eq i64 %kf.next, %n
  br i1 %kf.done, label %call, label %fill
call:
  call void %f(ptr %a, ptr %b, ptr %o)
  br label %verify
verify:
  %kv = phi i64 [ 0, %call ], [ %kv.next, %verify ]
  %all = phi i1 [ true, %call ], [ %all.next, %verify ]
  %ok = call i1 @lane(ptr %a, ptr %b, ptr %o, i32 %bits, i64 %kv, i64 %x, i64 %y, i32 %pred, i1 false)
  %all.next = and i1 %all, %ok
  %kv.next = add i64 %kv, 1
  %kv.done = icmp eq i64 %kv.next, %n
  br i1 %kv.done, label %verified, label %verify
verified:
  br i1 %all.next, label %ynext, label %failed
failed:
  %ignored2 = call i32 @puts(ptr %name)
  %count = load i32, ptr @failures
  %more = add i32 %count, 1
  store i32 %more, ptr @failures
  br label %ynext
ynext:
  %y.next = add i64 %y, 1
  %y.done = icmp eq i64 %y.next, 256
  br i1 %y.done, label %xnext, label %yloop
xnext:
  %x.next = add i64 %x, 1
  %x.done = icmp eq i64 %x.next, 256
  br i1 %x.done, label %exit, label %xloop
exit:
  ret void
}

; Two pages, the second without access: the end of the first.
define internal ptr @guarded() {
entry:
  %p = call ptr @mmap(ptr null, i64 8192, i32 3, i32 34, i32 -1, i64 0)
  %second = getelementptr i8, ptr %p, i64 4096
  %ignored = call i32 @mprotect(ptr %second, i64 4096, i32 0)
  ret ptr %second
}

define i32 @main(i32 %argc, ptr %argv) {
entry:
  %g0 = call ptr @guarded()
  %g1 = call ptr @guarded()
  %g2 = call ptr @guarded()
  store ptr %g0, ptr @pages
  %s1 = getelementptr ptr, ptr @pages, i64 1
  store ptr %g1, ptr %s1
  %s2 = getelementptr ptr, ptr @pages, i64 2
  store ptr %g2, ptr %s2
  %has = icmp sgt i32 %argc, 1
  br i1 %has, label %argument, label %start
argument:
  %ap = getelementptr ptr, ptr %argv, i64 1
  %arg = load ptr, ptr %ap
  %c1 = call i32 @strcmp(ptr %arg, ptr @s.sse41)
  %is1 = icmp eq i32 %c1, 0
  %c2 = call i32 @strcmp(ptr %arg, ptr @s.avx2)
  %is2 = icmp eq i32 %c2, 0
  %l1 = select i1 %is1, i32 1, i32 0
  %l2 = select i1 %is2, i32 2, i32 %l1
  br label %start
start:
  %level = phi i32 [ 0, %entry ], [ %l2, %argument ]
  br label %loop
loop:
  %i = phi i64 [ 0, %start ], [ %i.next, %loop.next ]
  %case = getelementptr %case, ptr @cases, i64 %i
  %needp = getelementptr %case, ptr %case, i64 0, i32 4
  %need = load i32, ptr %needp
  %runs = icmp sle i32 %need, %level
  br i1 %runs, label %go, label %loop.next
go:
  call void @run(ptr %case)
  br label %loop.next
loop.next:
  %i.next = add i64 %i, 1
  %i.done = icmp eq i64 %i.next, 108
  br i1 %i.done, label %end, label %loop
end:
  %f = load i32, ptr @failures
  ret i32 %f
}
