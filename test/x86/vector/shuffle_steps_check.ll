; The checker of shuffle_steps.ll: each shuffle of two vectors of labelled bytes
; against the bytes its mask names. Prints the functions that fail; the exit
; status is their number.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@a = private constant [64 x i8] c"\01\02\03\04\05\06\07\08\09\0A\0B\0C\0D\0E\0F\10\11\12\13\14\15\16\17\18\19\1A\1B\1C\1D\1E\1F\20\21\22\23\24\25\26\27\28\29\2A\2B\2C\2D\2E\2F\30\31\32\33\34\35\36\37\38\39\3A\3B\3C\3D\3E\3F\40", align 64
@b = private constant [64 x i8] c"\81\82\83\84\85\86\87\88\89\8A\8B\8C\8D\8E\8F\90\91\92\93\94\95\96\97\98\99\9A\9B\9C\9D\9E\9F\A0\A1\A2\A3\A4\A5\A6\A7\A8\A9\AA\AB\AC\AD\AE\AF\B0\B1\B2\B3\B4\B5\B6\B7\B8\B9\BA\BB\BC\BD\BE\BF\C0", align 64
@want.unpack_low_bytes_128_v3 = private constant [16 x i8] c"\01\81\02\82\03\83\04\84\05\85\06\86\07\87\08\88"
@name.unpack_low_bytes_128_v3 = private constant [24 x i8] c"unpack_low_bytes_128_v3\00"
@want.unpack_high_words_swapped_128_v3 = private constant [16 x i8] c"\89\8A\09\0A\8B\8C\0B\0C\8D\8E\0D\0E\8F\90\0F\10"
@name.unpack_high_words_swapped_128_v3 = private constant [33 x i8] c"unpack_high_words_swapped_128_v3\00"
@want.unpack_low_floats_128_v3 = private constant [16 x i8] c"\01\02\03\04\81\82\83\84\05\06\07\08\85\86\87\88"
@name.unpack_low_floats_128_v3 = private constant [25 x i8] c"unpack_low_floats_128_v3\00"
@want.unpack_high_doubles_128_v3 = private constant [16 x i8] c"\09\0A\0B\0C\0D\0E\0F\10\89\8A\8B\8C\8D\8E\8F\90"
@name.unpack_high_doubles_128_v3 = private constant [27 x i8] c"unpack_high_doubles_128_v3\00"
@want.align_bytes_128_v3 = private constant [16 x i8] c"\06\07\08\09\0A\0B\0C\0D\0E\0F\10\81\82\83\84\85"
@name.align_bytes_128_v3 = private constant [19 x i8] c"align_bytes_128_v3\00"
@want.low_words_128_v3 = private constant [16 x i8] c"\05\06\01\02\07\08\03\04\09\0A\0B\0C\0D\0E\0F\10"
@name.low_words_128_v3 = private constant [17 x i8] c"low_words_128_v3\00"
@want.bytes_one_input_128_v3 = private constant [16 x i8] c"\0B\05\0D\02\03\04\0C\02\07\02\03\0E\0E\03\08\03"
@name.bytes_one_input_128_v3 = private constant [23 x i8] c"bytes_one_input_128_v3\00"
@want.bytes_two_inputs_128_v3 = private constant [16 x i8] c"\0E\04\82\02\02\8A\05\0A\04\0C\03\87\8E\8F\8C\08"
@name.bytes_two_inputs_128_v3 = private constant [24 x i8] c"bytes_two_inputs_128_v3\00"
@want.shufps_128_v3 = private constant [16 x i8] c"\05\06\07\08\0D\0E\0F\10\89\8A\8B\8C\81\82\83\84"
@name.shufps_128_v3 = private constant [14 x i8] c"shufps_128_v3\00"
@want.bytes_in_place_128_v3 = private constant [16 x i8] c"\01\02\83\84\85\86\87\08\09\8A\0B\8C\0D\8E\8F\10"
@name.bytes_in_place_128_v3 = private constant [22 x i8] c"bytes_in_place_128_v3\00"
@want.dwords_twice_128_v3 = private constant [16 x i8] c"\01\02\03\04\01\02\03\04\05\06\07\08\05\06\07\08"
@name.dwords_twice_128_v3 = private constant [20 x i8] c"dwords_twice_128_v3\00"
@want.qwords_reversed_128_v3 = private constant [16 x i8] c"\09\0A\0B\0C\0D\0E\0F\10\01\02\03\04\05\06\07\08"
@name.qwords_reversed_128_v3 = private constant [23 x i8] c"qwords_reversed_128_v3\00"
@want.unpack_low_bytes_256_v3 = private constant [32 x i8] c"\01\81\02\82\03\83\04\84\05\85\06\86\07\87\08\88\11\91\12\92\13\93\14\94\15\95\16\96\17\97\18\98"
@name.unpack_low_bytes_256_v3 = private constant [24 x i8] c"unpack_low_bytes_256_v3\00"
@want.unpack_high_words_swapped_256_v3 = private constant [32 x i8] c"\89\8A\09\0A\8B\8C\0B\0C\8D\8E\0D\0E\8F\90\0F\10\99\9A\19\1A\9B\9C\1B\1C\9D\9E\1D\1E\9F\A0\1F\20"
@name.unpack_high_words_swapped_256_v3 = private constant [33 x i8] c"unpack_high_words_swapped_256_v3\00"
@want.unpack_low_floats_256_v3 = private constant [32 x i8] c"\01\02\03\04\81\82\83\84\05\06\07\08\85\86\87\88\11\12\13\14\91\92\93\94\15\16\17\18\95\96\97\98"
@name.unpack_low_floats_256_v3 = private constant [25 x i8] c"unpack_low_floats_256_v3\00"
@want.unpack_high_doubles_256_v3 = private constant [32 x i8] c"\09\0A\0B\0C\0D\0E\0F\10\89\8A\8B\8C\8D\8E\8F\90\19\1A\1B\1C\1D\1E\1F\20\99\9A\9B\9C\9D\9E\9F\A0"
@name.unpack_high_doubles_256_v3 = private constant [27 x i8] c"unpack_high_doubles_256_v3\00"
@want.align_bytes_256_v3 = private constant [32 x i8] c"\06\07\08\09\0A\0B\0C\0D\0E\0F\10\81\82\83\84\85\16\17\18\19\1A\1B\1C\1D\1E\1F\20\91\92\93\94\95"
@name.align_bytes_256_v3 = private constant [19 x i8] c"align_bytes_256_v3\00"
@want.low_words_256_v3 = private constant [32 x i8] c"\05\06\01\02\07\08\03\04\09\0A\0B\0C\0D\0E\0F\10\15\16\11\12\17\18\13\14\19\1A\1B\1C\1D\1E\1F\20"
@name.low_words_256_v3 = private constant [17 x i8] c"low_words_256_v3\00"
@want.bytes_one_input_256_v3 = private constant [32 x i8] c"\03\0B\0B\0C\10\0F\03\03\09\10\03\02\0A\0F\0A\0D\1C\11\1F\1C\16\14\20\12\17\1A\15\18\1D\1D\20\13"
@name.bytes_one_input_256_v3 = private constant [23 x i8] c"bytes_one_input_256_v3\00"
@want.bytes_two_inputs_256_v3 = private constant [32 x i8] c"\86\8D\85\89\8C\08\03\05\08\10\89\01\8E\0B\82\8D\9D\94\1D\17\97\16\1B\14\15\1C\13\1D\99\9C\14\A0"
@name.bytes_two_inputs_256_v3 = private constant [24 x i8] c"bytes_two_inputs_256_v3\00"
@want.shufps_256_v3 = private constant [32 x i8] c"\05\06\07\08\0D\0E\0F\10\89\8A\8B\8C\81\82\83\84\15\16\17\18\1D\1E\1F\20\99\9A\9B\9C\91\92\93\94"
@name.shufps_256_v3 = private constant [14 x i8] c"shufps_256_v3\00"
@want.bytes_in_place_256_v3 = private constant [32 x i8] c"\81\82\83\04\05\06\87\88\89\0A\0B\0C\8D\0E\0F\90\11\92\93\14\95\16\97\18\19\1A\9B\1C\1D\9E\9F\20"
@name.bytes_in_place_256_v3 = private constant [22 x i8] c"bytes_in_place_256_v3\00"
@want.dwords_twice_256_v3 = private constant [32 x i8] c"\01\02\03\04\01\02\03\04\05\06\07\08\05\06\07\08\11\12\13\14\11\12\13\14\15\16\17\18\15\16\17\18"
@name.dwords_twice_256_v3 = private constant [20 x i8] c"dwords_twice_256_v3\00"
@want.qwords_reversed_256_v3 = private constant [32 x i8] c"\09\0A\0B\0C\0D\0E\0F\10\01\02\03\04\05\06\07\08\19\1A\1B\1C\1D\1E\1F\20\11\12\13\14\15\16\17\18"
@name.qwords_reversed_256_v3 = private constant [23 x i8] c"qwords_reversed_256_v3\00"
@want.unpack_low_bytes_512_skx = private constant [64 x i8] c"\01\81\02\82\03\83\04\84\05\85\06\86\07\87\08\88\11\91\12\92\13\93\14\94\15\95\16\96\17\97\18\98\21\A1\22\A2\23\A3\24\A4\25\A5\26\A6\27\A7\28\A8\31\B1\32\B2\33\B3\34\B4\35\B5\36\B6\37\B7\38\B8"
@name.unpack_low_bytes_512_skx = private constant [25 x i8] c"unpack_low_bytes_512_skx\00"
@want.unpack_high_words_swapped_512_skx = private constant [64 x i8] c"\89\8A\09\0A\8B\8C\0B\0C\8D\8E\0D\0E\8F\90\0F\10\99\9A\19\1A\9B\9C\1B\1C\9D\9E\1D\1E\9F\A0\1F\20\A9\AA\29\2A\AB\AC\2B\2C\AD\AE\2D\2E\AF\B0\2F\30\B9\BA\39\3A\BB\BC\3B\3C\BD\BE\3D\3E\BF\C0\3F\40"
@name.unpack_high_words_swapped_512_skx = private constant [34 x i8] c"unpack_high_words_swapped_512_skx\00"
@want.unpack_low_floats_512_skx = private constant [64 x i8] c"\01\02\03\04\81\82\83\84\05\06\07\08\85\86\87\88\11\12\13\14\91\92\93\94\15\16\17\18\95\96\97\98\21\22\23\24\A1\A2\A3\A4\25\26\27\28\A5\A6\A7\A8\31\32\33\34\B1\B2\B3\B4\35\36\37\38\B5\B6\B7\B8"
@name.unpack_low_floats_512_skx = private constant [26 x i8] c"unpack_low_floats_512_skx\00"
@want.unpack_high_doubles_512_skx = private constant [64 x i8] c"\09\0A\0B\0C\0D\0E\0F\10\89\8A\8B\8C\8D\8E\8F\90\19\1A\1B\1C\1D\1E\1F\20\99\9A\9B\9C\9D\9E\9F\A0\29\2A\2B\2C\2D\2E\2F\30\A9\AA\AB\AC\AD\AE\AF\B0\39\3A\3B\3C\3D\3E\3F\40\B9\BA\BB\BC\BD\BE\BF\C0"
@name.unpack_high_doubles_512_skx = private constant [28 x i8] c"unpack_high_doubles_512_skx\00"
@want.align_bytes_512_skx = private constant [64 x i8] c"\06\07\08\09\0A\0B\0C\0D\0E\0F\10\81\82\83\84\85\16\17\18\19\1A\1B\1C\1D\1E\1F\20\91\92\93\94\95\26\27\28\29\2A\2B\2C\2D\2E\2F\30\A1\A2\A3\A4\A5\36\37\38\39\3A\3B\3C\3D\3E\3F\40\B1\B2\B3\B4\B5"
@name.align_bytes_512_skx = private constant [20 x i8] c"align_bytes_512_skx\00"
@want.low_words_512_skx = private constant [64 x i8] c"\05\06\01\02\07\08\03\04\09\0A\0B\0C\0D\0E\0F\10\15\16\11\12\17\18\13\14\19\1A\1B\1C\1D\1E\1F\20\25\26\21\22\27\28\23\24\29\2A\2B\2C\2D\2E\2F\30\35\36\31\32\37\38\33\34\39\3A\3B\3C\3D\3E\3F\40"
@name.low_words_512_skx = private constant [18 x i8] c"low_words_512_skx\00"
@want.bytes_one_input_512_skx = private constant [64 x i8] c"\01\09\10\09\07\0C\0F\0C\0C\03\08\04\08\10\07\0B\17\20\11\20\1C\13\14\1D\17\20\16\1E\1B\13\1D\1F\2D\23\26\26\25\21\25\2F\25\30\2C\25\25\21\21\24\35\3E\37\37\31\39\37\3A\38\3B\39\3E\35\32\3C\3F"
@name.bytes_one_input_512_skx = private constant [24 x i8] c"bytes_one_input_512_skx\00"
@want.bytes_two_inputs_512_skx = private constant [64 x i8] c"\0E\05\0F\01\06\10\82\10\02\87\02\0F\83\0B\89\10\19\1F\1E\9D\1B\98\13\1A\95\95\95\18\9D\16\96\9D\2E\AC\A3\A1\AF\A1\AB\23\28\A3\29\A6\A5\A9\A5\2B\39\B6\B3\31\39\38\39\3F\BB\39\32\34\39\36\BA\B7"
@name.bytes_two_inputs_512_skx = private constant [25 x i8] c"bytes_two_inputs_512_skx\00"
@want.shufps_512_skx = private constant [64 x i8] c"\05\06\07\08\0D\0E\0F\10\89\8A\8B\8C\81\82\83\84\15\16\17\18\1D\1E\1F\20\99\9A\9B\9C\91\92\93\94\25\26\27\28\2D\2E\2F\30\A9\AA\AB\AC\A1\A2\A3\A4\35\36\37\38\3D\3E\3F\40\B9\BA\BB\BC\B1\B2\B3\B4"
@name.shufps_512_skx = private constant [15 x i8] c"shufps_512_skx\00"
@want.bytes_in_place_512_skx = private constant [64 x i8] c"\81\02\83\84\05\86\07\08\09\0A\8B\0C\8D\0E\8F\90\91\92\13\14\95\16\17\98\99\1A\1B\1C\1D\9E\9F\20\21\22\A3\A4\25\A6\27\A8\29\2A\AB\AC\2D\AE\AF\B0\B1\32\33\B4\35\B6\37\38\B9\BA\3B\BC\BD\3E\3F\40"
@name.bytes_in_place_512_skx = private constant [23 x i8] c"bytes_in_place_512_skx\00"
@want.dwords_twice_512_skx = private constant [64 x i8] c"\01\02\03\04\01\02\03\04\05\06\07\08\05\06\07\08\11\12\13\14\11\12\13\14\15\16\17\18\15\16\17\18\21\22\23\24\21\22\23\24\25\26\27\28\25\26\27\28\31\32\33\34\31\32\33\34\35\36\37\38\35\36\37\38"
@name.dwords_twice_512_skx = private constant [21 x i8] c"dwords_twice_512_skx\00"
@want.qwords_reversed_512_skx = private constant [64 x i8] c"\09\0A\0B\0C\0D\0E\0F\10\01\02\03\04\05\06\07\08\19\1A\1B\1C\1D\1E\1F\20\11\12\13\14\15\16\17\18\29\2A\2B\2C\2D\2E\2F\30\21\22\23\24\25\26\27\28\39\3A\3B\3C\3D\3E\3F\40\31\32\33\34\35\36\37\38"
@name.qwords_reversed_512_skx = private constant [24 x i8] c"qwords_reversed_512_skx\00"
@want.lanes_one_512_skx = private constant [64 x i8] c"\31\32\33\34\35\36\37\38\39\3A\3B\3C\3D\3E\3F\40\11\12\13\14\15\16\17\18\19\1A\1B\1C\1D\1E\1F\20\01\02\03\04\05\06\07\08\09\0A\0B\0C\0D\0E\0F\10\21\22\23\24\25\26\27\28\29\2A\2B\2C\2D\2E\2F\30"
@name.lanes_one_512_skx = private constant [18 x i8] c"lanes_one_512_skx\00"
@want.lanes_two_512_skx = private constant [64 x i8] c"\21\22\23\24\25\26\27\28\29\2A\2B\2C\2D\2E\2F\30\01\02\03\04\05\06\07\08\09\0A\0B\0C\0D\0E\0F\10\91\92\93\94\95\96\97\98\99\9A\9B\9C\9D\9E\9F\A0\B1\B2\B3\B4\B5\B6\B7\B8\B9\BA\BB\BC\BD\BE\BF\C0"
@name.lanes_two_512_skx = private constant [18 x i8] c"lanes_two_512_skx\00"
@want.rotate_dwords_512_skx = private constant [64 x i8] c"\15\16\17\18\19\1A\1B\1C\1D\1E\1F\20\21\22\23\24\25\26\27\28\29\2A\2B\2C\2D\2E\2F\30\31\32\33\34\35\36\37\38\39\3A\3B\3C\3D\3E\3F\40\81\82\83\84\85\86\87\88\89\8A\8B\8C\8D\8E\8F\90\91\92\93\94"
@name.rotate_dwords_512_skx = private constant [22 x i8] c"rotate_dwords_512_skx\00"
@want.rotate_bytes_512_skx = private constant [64 x i8] c"\16\17\18\19\1A\1B\1C\1D\1E\1F\20\21\22\23\24\25\26\27\28\29\2A\2B\2C\2D\2E\2F\30\31\32\33\34\35\36\37\38\39\3A\3B\3C\3D\3E\3F\40\81\82\83\84\85\86\87\88\89\8A\8B\8C\8D\8E\8F\90\91\92\93\94\95"
@name.rotate_bytes_512_skx = private constant [21 x i8] c"rotate_bytes_512_skx\00"
@want.rotate_one_bytes_512_skx = private constant [64 x i8] c"\36\37\38\39\3A\3B\3C\3D\3E\3F\40\01\02\03\04\05\06\07\08\09\0A\0B\0C\0D\0E\0F\10\11\12\13\14\15\16\17\18\19\1A\1B\1C\1D\1E\1F\20\21\22\23\24\25\26\27\28\29\2A\2B\2C\2D\2E\2F\30\31\32\33\34\35"
@name.rotate_one_bytes_512_skx = private constant [25 x i8] c"rotate_one_bytes_512_skx\00"
@want.reverse_bytes_512_skx = private constant [64 x i8] c"\40\3F\3E\3D\3C\3B\3A\39\38\37\36\35\34\33\32\31\30\2F\2E\2D\2C\2B\2A\29\28\27\26\25\24\23\22\21\20\1F\1E\1D\1C\1B\1A\19\18\17\16\15\14\13\12\11\10\0F\0E\0D\0C\0B\0A\09\08\07\06\05\04\03\02\01"
@name.reverse_bytes_512_skx = private constant [22 x i8] c"reverse_bytes_512_skx\00"
@want.even_bytes_512_skx = private constant [64 x i8] c"\01\03\05\07\09\0B\0D\0F\11\13\15\17\19\1B\1D\1F\21\23\25\27\29\2B\2D\2F\31\33\35\37\39\3B\3D\3F\81\83\85\87\89\8B\8D\8F\91\93\95\97\99\9B\9D\9F\A1\A3\A5\A7\A9\AB\AD\AF\B1\B3\B5\B7\B9\BB\BD\BF"
@name.even_bytes_512_skx = private constant [19 x i8] c"even_bytes_512_skx\00"
@want.any_bytes_512_skx = private constant [64 x i8] c"\18\84\17\25\A7\0B\A5\06\8D\8E\3C\16\28\A4\94\BF\27\89\26\0C\AE\24\05\3B\16\08\0B\23\9D\1B\A1\B4\0D\05\3F\BE\84\01\B5\12\18\11\BA\81\14\84\3D\35\3C\B6\BF\A2\14\BB\8A\0C\33\14\26\95\82\8E\23\04"
@name.any_bytes_512_skx = private constant [18 x i8] c"any_bytes_512_skx\00"
@want.any_bytes_one_512_skx = private constant [64 x i8] c"\3E\08\3F\23\0D\1C\3F\26\25\3C\3C\3C\10\1A\28\0B\3D\03\26\3B\0A\3A\23\32\1B\1B\0A\0C\13\22\2F\11\24\0F\2F\1E\40\3F\33\04\15\01\3F\3A\34\27\13\36\2D\31\29\10\2B\01\2A\2C\33\10\1A\02\26\21\30\09"
@name.any_bytes_one_512_skx = private constant [22 x i8] c"any_bytes_one_512_skx\00"
@want.any_bytes_512_zn4 = private constant [64 x i8] c"\A5\A4\14\9D\AE\87\0D\88\1B\0E\8A\27\40\85\B0\91\31\A0\AE\08\A7\35\15\0D\AA\B4\24\8A\BD\0D\21\2C\B9\AB\98\89\8D\82\83\A8\3E\8E\BC\A5\1F\2B\2A\14\36\C0\39\B4\96\B4\AE\24\32\3F\18\2D\98\18\92\3E"
@name.any_bytes_512_zn4 = private constant [18 x i8] c"any_bytes_512_zn4\00"
@want.any_words_512_skx = private constant [64 x i8] c"\9F\A0\83\84\33\34\05\06\A9\AA\A3\A4\A9\AA\35\36\A1\A2\85\86\97\98\0F\10\BF\C0\87\88\9D\9E\21\22\37\38\17\18\85\86\3F\40\A3\A4\A7\A8\B3\B4\AF\B0\8F\90\05\06\21\22\09\0A\AD\AE\B9\BA\BD\BE\01\02"
@name.any_words_512_skx = private constant [18 x i8] c"any_words_512_skx\00"
@want.splat_word_512_skx = private constant [64 x i8] c"\01\02\01\02\01\02\01\02\01\02\01\02\01\02\01\02\01\02\01\02\01\02\01\02\01\02\01\02\01\02\01\02\01\02\01\02\01\02\01\02\01\02\01\02\01\02\01\02\01\02\01\02\01\02\01\02\01\02\01\02\01\02\01\02"
@name.splat_word_512_skx = private constant [19 x i8] c"splat_word_512_skx\00"
@want.qwords_by_immediate_512_skx = private constant [64 x i8] c"\11\12\13\14\15\16\17\18\01\02\03\04\05\06\07\08\19\1A\1B\1C\1D\1E\1F\20\19\1A\1B\1C\1D\1E\1F\20\31\32\33\34\35\36\37\38\21\22\23\24\25\26\27\28\39\3A\3B\3C\3D\3E\3F\40\39\3A\3B\3C\3D\3E\3F\40"
@name.qwords_by_immediate_512_skx = private constant [28 x i8] c"qwords_by_immediate_512_skx\00"
@want.halves_one_256_v3 = private constant [32 x i8] c"\11\12\13\14\15\16\17\18\19\1A\1B\1C\1D\1E\1F\20\11\12\13\14\15\16\17\18\19\1A\1B\1C\1D\1E\1F\20"
@name.halves_one_256_v3 = private constant [18 x i8] c"halves_one_256_v3\00"
@want.halves_two_256_v3 = private constant [32 x i8] c"\91\92\93\94\95\96\97\98\99\9A\9B\9C\9D\9E\9F\A0\01\02\03\04\05\06\07\08\09\0A\0B\0C\0D\0E\0F\10"
@name.halves_two_256_v3 = private constant [18 x i8] c"halves_two_256_v3\00"
@want.halves_two_swapped_256_v3 = private constant [32 x i8] c"\11\12\13\14\15\16\17\18\19\1A\1B\1C\1D\1E\1F\20\81\82\83\84\85\86\87\88\89\8A\8B\8C\8D\8E\8F\90"
@name.halves_two_swapped_256_v3 = private constant [26 x i8] c"halves_two_swapped_256_v3\00"
@want.any_bytes_256_v3 = private constant [32 x i8] c"\0A\93\9C\9A\20\0E\1D\14\14\0E\9B\0B\06\01\11\1E\05\87\11\81\98\0F\0D\0A\87\19\92\82\1D\01\02\87"
@name.any_bytes_256_v3 = private constant [17 x i8] c"any_bytes_256_v3\00"
@want.any_bytes_256_zn4 = private constant [32 x i8] c"\9B\84\89\20\9D\1F\20\04\95\88\08\03\19\A0\96\0B\81\1E\97\90\1E\A0\05\8C\96\8F\93\1A\01\86\09\1B"
@name.any_bytes_256_zn4 = private constant [18 x i8] c"any_bytes_256_zn4\00"
@want.any_words_256_skx = private constant [32 x i8] c"\9F\A0\19\1A\87\88\19\1A\1D\1E\9B\9C\1D\1E\81\82\85\86\0D\0E\9F\A0\17\18\1D\1E\9F\A0\95\96\07\08"
@name.any_words_256_skx = private constant [18 x i8] c"any_words_256_skx\00"
@want.any_words_one_256_v3 = private constant [32 x i8] c"\09\0A\19\1A\03\04\0D\0E\01\02\09\0A\1B\1C\03\04\03\04\0B\0C\19\1A\1D\1E\15\16\07\08\05\06\0B\0C"
@name.any_words_one_256_v3 = private constant [21 x i8] c"any_words_one_256_v3\00"
@want.words_in_place_256_v3 = private constant [32 x i8] c"\01\02\83\84\85\86\07\08\89\8A\0B\0C\0D\0E\8F\90\11\12\93\94\95\96\17\18\99\9A\1B\1C\1D\1E\9F\A0"
@name.words_in_place_256_v3 = private constant [22 x i8] c"words_in_place_256_v3\00"
@want.interleave_dwords_256_v3 = private constant [32 x i8] c"\01\02\03\04\81\82\83\84\05\06\07\08\85\86\87\88\09\0A\0B\0C\89\8A\8B\8C\0D\0E\0F\10\8D\8E\8F\90"
@name.interleave_dwords_256_v3 = private constant [25 x i8] c"interleave_dwords_256_v3\00"
@want.insert_float_128_v2 = private constant [16 x i8] c"\01\02\03\04\05\06\07\08\8D\8E\8F\90\0D\0E\0F\10"
@name.insert_float_128_v2 = private constant [20 x i8] c"insert_float_128_v2\00"
@want.words_in_place_128_v2 = private constant [16 x i8] c"\01\02\83\84\85\86\07\08\89\8A\0B\0C\0D\0E\8F\90"
@name.words_in_place_128_v2 = private constant [22 x i8] c"words_in_place_128_v2\00"
@want.insert_float_128_v3 = private constant [16 x i8] c"\01\02\03\04\05\06\07\08\8D\8E\8F\90\0D\0E\0F\10"
@name.insert_float_128_v3 = private constant [20 x i8] c"insert_float_128_v3\00"
@want.words_in_place_128_v3 = private constant [16 x i8] c"\01\02\83\84\85\86\07\08\89\8A\0B\0C\0D\0E\8F\90"
@name.words_in_place_128_v3 = private constant [22 x i8] c"words_in_place_128_v3\00"
@want.any_words_128_zn4 = private constant [16 x i8] c"\85\86\0D\0E\0B\0C\8D\8E\03\04\83\84\89\8A\87\88"
@name.any_words_128_zn4 = private constant [18 x i8] c"any_words_128_zn4\00"
@want.align_words_128_v2 = private constant [16 x i8] c"\07\08\09\0A\0B\0C\0D\0E\0F\10\81\82\83\84\85\86"
@name.align_words_128_v2 = private constant [19 x i8] c"align_words_128_v2\00"
@want.align_words_unaligned_128_v2 = private constant [16 x i8] c"\07\08\09\0A\0B\0C\0D\0E\0F\10\81\82\83\84\85\86"
@name.align_words_unaligned_128_v2 = private constant [29 x i8] c"align_words_unaligned_128_v2\00"
@want.bytes_in_place_128_sse2 = private constant [16 x i8] c"\81\82\03\04\05\06\87\08\89\8A\0B\0C\8D\8E\8F\90"
@name.bytes_in_place_128_sse2 = private constant [24 x i8] c"bytes_in_place_128_sse2\00"
@want.words_two_inputs_128_sse2 = private constant [16 x i8] c"\03\04\0F\10\8B\8C\87\88\8B\8C\81\82\87\88\81\82"
@name.words_two_inputs_128_sse2 = private constant [26 x i8] c"words_two_inputs_128_sse2\00"
@want.unpack_low_bytes_128_sse2 = private constant [16 x i8] c"\01\81\02\82\03\83\04\84\05\85\06\86\07\87\08\88"
@name.unpack_low_bytes_128_sse2 = private constant [26 x i8] c"unpack_low_bytes_128_sse2\00"
declare void @unpack_low_bytes_128_v3(ptr, ptr, ptr)
declare void @unpack_high_words_swapped_128_v3(ptr, ptr, ptr)
declare void @unpack_low_floats_128_v3(ptr, ptr, ptr)
declare void @unpack_high_doubles_128_v3(ptr, ptr, ptr)
declare void @align_bytes_128_v3(ptr, ptr, ptr)
declare void @low_words_128_v3(ptr, ptr, ptr)
declare void @bytes_one_input_128_v3(ptr, ptr, ptr)
declare void @bytes_two_inputs_128_v3(ptr, ptr, ptr)
declare void @shufps_128_v3(ptr, ptr, ptr)
declare void @bytes_in_place_128_v3(ptr, ptr, ptr)
declare void @dwords_twice_128_v3(ptr, ptr, ptr)
declare void @qwords_reversed_128_v3(ptr, ptr, ptr)
declare void @unpack_low_bytes_256_v3(ptr, ptr, ptr)
declare void @unpack_high_words_swapped_256_v3(ptr, ptr, ptr)
declare void @unpack_low_floats_256_v3(ptr, ptr, ptr)
declare void @unpack_high_doubles_256_v3(ptr, ptr, ptr)
declare void @align_bytes_256_v3(ptr, ptr, ptr)
declare void @low_words_256_v3(ptr, ptr, ptr)
declare void @bytes_one_input_256_v3(ptr, ptr, ptr)
declare void @bytes_two_inputs_256_v3(ptr, ptr, ptr)
declare void @shufps_256_v3(ptr, ptr, ptr)
declare void @bytes_in_place_256_v3(ptr, ptr, ptr)
declare void @dwords_twice_256_v3(ptr, ptr, ptr)
declare void @qwords_reversed_256_v3(ptr, ptr, ptr)
declare void @unpack_low_bytes_512_skx(ptr, ptr, ptr)
declare void @unpack_high_words_swapped_512_skx(ptr, ptr, ptr)
declare void @unpack_low_floats_512_skx(ptr, ptr, ptr)
declare void @unpack_high_doubles_512_skx(ptr, ptr, ptr)
declare void @align_bytes_512_skx(ptr, ptr, ptr)
declare void @low_words_512_skx(ptr, ptr, ptr)
declare void @bytes_one_input_512_skx(ptr, ptr, ptr)
declare void @bytes_two_inputs_512_skx(ptr, ptr, ptr)
declare void @shufps_512_skx(ptr, ptr, ptr)
declare void @bytes_in_place_512_skx(ptr, ptr, ptr)
declare void @dwords_twice_512_skx(ptr, ptr, ptr)
declare void @qwords_reversed_512_skx(ptr, ptr, ptr)
declare void @lanes_one_512_skx(ptr, ptr, ptr)
declare void @lanes_two_512_skx(ptr, ptr, ptr)
declare void @rotate_dwords_512_skx(ptr, ptr, ptr)
declare void @rotate_bytes_512_skx(ptr, ptr, ptr)
declare void @rotate_one_bytes_512_skx(ptr, ptr, ptr)
declare void @reverse_bytes_512_skx(ptr, ptr, ptr)
declare void @even_bytes_512_skx(ptr, ptr, ptr)
declare void @any_bytes_512_skx(ptr, ptr, ptr)
declare void @any_bytes_one_512_skx(ptr, ptr, ptr)
declare void @any_bytes_512_zn4(ptr, ptr, ptr)
declare void @any_words_512_skx(ptr, ptr, ptr)
declare void @splat_word_512_skx(ptr, ptr, ptr)
declare void @qwords_by_immediate_512_skx(ptr, ptr, ptr)
declare void @halves_one_256_v3(ptr, ptr, ptr)
declare void @halves_two_256_v3(ptr, ptr, ptr)
declare void @halves_two_swapped_256_v3(ptr, ptr, ptr)
declare void @any_bytes_256_v3(ptr, ptr, ptr)
declare void @any_bytes_256_zn4(ptr, ptr, ptr)
declare void @any_words_256_skx(ptr, ptr, ptr)
declare void @any_words_one_256_v3(ptr, ptr, ptr)
declare void @words_in_place_256_v3(ptr, ptr, ptr)
declare void @interleave_dwords_256_v3(ptr, ptr, ptr)
declare void @insert_float_128_v2(ptr, ptr, ptr)
declare void @words_in_place_128_v2(ptr, ptr, ptr)
declare void @insert_float_128_v3(ptr, ptr, ptr)
declare void @words_in_place_128_v3(ptr, ptr, ptr)
declare void @any_words_128_zn4(ptr, ptr, ptr)
declare void @align_words_128_v2(ptr, ptr, ptr)
declare void @align_words_unaligned_128_v2(ptr, ptr, ptr)
declare void @bytes_in_place_128_sse2(ptr, ptr, ptr)
declare void @words_two_inputs_128_sse2(ptr, ptr, ptr)
declare void @unpack_low_bytes_128_sse2(ptr, ptr, ptr)
declare i32 @memcmp(ptr, ptr, i64)
declare i32 @puts(ptr)

define i32 @check(ptr %function, ptr %want, i64 %size, ptr %name) {
  %out = alloca [64 x i8], align 64
  call void %function(ptr %out, ptr @a, ptr @b)
  %difference = call i32 @memcmp(ptr %out, ptr %want, i64 %size)
  %good = icmp eq i32 %difference, 0
  br i1 %good, label %done, label %bad
bad:
  %printed = call i32 @puts(ptr %name)
  br label %done
done:
  %failures = phi i32 [ 0, %0 ], [ 1, %bad ]
  ret i32 %failures
}

define i32 @main() {
  %f0 = call i32 @check(ptr @unpack_low_bytes_128_v3, ptr @want.unpack_low_bytes_128_v3, i64 16, ptr @name.unpack_low_bytes_128_v3)
  %s0 = add i32 0, %f0
  %f1 = call i32 @check(ptr @unpack_high_words_swapped_128_v3, ptr @want.unpack_high_words_swapped_128_v3, i64 16, ptr @name.unpack_high_words_swapped_128_v3)
  %s1 = add i32 %s0, %f1
  %f2 = call i32 @check(ptr @unpack_low_floats_128_v3, ptr @want.unpack_low_floats_128_v3, i64 16, ptr @name.unpack_low_floats_128_v3)
  %s2 = add i32 %s1, %f2
  %f3 = call i32 @check(ptr @unpack_high_doubles_128_v3, ptr @want.unpack_high_doubles_128_v3, i64 16, ptr @name.unpack_high_doubles_128_v3)
  %s3 = add i32 %s2, %f3
  %f4 = call i32 @check(ptr @align_bytes_128_v3, ptr @want.align_bytes_128_v3, i64 16, ptr @name.align_bytes_128_v3)
  %s4 = add i32 %s3, %f4
  %f5 = call i32 @check(ptr @low_words_128_v3, ptr @want.low_words_128_v3, i64 16, ptr @name.low_words_128_v3)
  %s5 = add i32 %s4, %f5
  %f6 = call i32 @check(ptr @bytes_one_input_128_v3, ptr @want.bytes_one_input_128_v3, i64 16, ptr @name.bytes_one_input_128_v3)
  %s6 = add i32 %s5, %f6
  %f7 = call i32 @check(ptr @bytes_two_inputs_128_v3, ptr @want.bytes_two_inputs_128_v3, i64 16, ptr @name.bytes_two_inputs_128_v3)
  %s7 = add i32 %s6, %f7
  %f8 = call i32 @check(ptr @shufps_128_v3, ptr @want.shufps_128_v3, i64 16, ptr @name.shufps_128_v3)
  %s8 = add i32 %s7, %f8
  %f9 = call i32 @check(ptr @bytes_in_place_128_v3, ptr @want.bytes_in_place_128_v3, i64 16, ptr @name.bytes_in_place_128_v3)
  %s9 = add i32 %s8, %f9
  %f10 = call i32 @check(ptr @dwords_twice_128_v3, ptr @want.dwords_twice_128_v3, i64 16, ptr @name.dwords_twice_128_v3)
  %s10 = add i32 %s9, %f10
  %f11 = call i32 @check(ptr @qwords_reversed_128_v3, ptr @want.qwords_reversed_128_v3, i64 16, ptr @name.qwords_reversed_128_v3)
  %s11 = add i32 %s10, %f11
  %f12 = call i32 @check(ptr @unpack_low_bytes_256_v3, ptr @want.unpack_low_bytes_256_v3, i64 32, ptr @name.unpack_low_bytes_256_v3)
  %s12 = add i32 %s11, %f12
  %f13 = call i32 @check(ptr @unpack_high_words_swapped_256_v3, ptr @want.unpack_high_words_swapped_256_v3, i64 32, ptr @name.unpack_high_words_swapped_256_v3)
  %s13 = add i32 %s12, %f13
  %f14 = call i32 @check(ptr @unpack_low_floats_256_v3, ptr @want.unpack_low_floats_256_v3, i64 32, ptr @name.unpack_low_floats_256_v3)
  %s14 = add i32 %s13, %f14
  %f15 = call i32 @check(ptr @unpack_high_doubles_256_v3, ptr @want.unpack_high_doubles_256_v3, i64 32, ptr @name.unpack_high_doubles_256_v3)
  %s15 = add i32 %s14, %f15
  %f16 = call i32 @check(ptr @align_bytes_256_v3, ptr @want.align_bytes_256_v3, i64 32, ptr @name.align_bytes_256_v3)
  %s16 = add i32 %s15, %f16
  %f17 = call i32 @check(ptr @low_words_256_v3, ptr @want.low_words_256_v3, i64 32, ptr @name.low_words_256_v3)
  %s17 = add i32 %s16, %f17
  %f18 = call i32 @check(ptr @bytes_one_input_256_v3, ptr @want.bytes_one_input_256_v3, i64 32, ptr @name.bytes_one_input_256_v3)
  %s18 = add i32 %s17, %f18
  %f19 = call i32 @check(ptr @bytes_two_inputs_256_v3, ptr @want.bytes_two_inputs_256_v3, i64 32, ptr @name.bytes_two_inputs_256_v3)
  %s19 = add i32 %s18, %f19
  %f20 = call i32 @check(ptr @shufps_256_v3, ptr @want.shufps_256_v3, i64 32, ptr @name.shufps_256_v3)
  %s20 = add i32 %s19, %f20
  %f21 = call i32 @check(ptr @bytes_in_place_256_v3, ptr @want.bytes_in_place_256_v3, i64 32, ptr @name.bytes_in_place_256_v3)
  %s21 = add i32 %s20, %f21
  %f22 = call i32 @check(ptr @dwords_twice_256_v3, ptr @want.dwords_twice_256_v3, i64 32, ptr @name.dwords_twice_256_v3)
  %s22 = add i32 %s21, %f22
  %f23 = call i32 @check(ptr @qwords_reversed_256_v3, ptr @want.qwords_reversed_256_v3, i64 32, ptr @name.qwords_reversed_256_v3)
  %s23 = add i32 %s22, %f23
  %f24 = call i32 @check(ptr @unpack_low_bytes_512_skx, ptr @want.unpack_low_bytes_512_skx, i64 64, ptr @name.unpack_low_bytes_512_skx)
  %s24 = add i32 %s23, %f24
  %f25 = call i32 @check(ptr @unpack_high_words_swapped_512_skx, ptr @want.unpack_high_words_swapped_512_skx, i64 64, ptr @name.unpack_high_words_swapped_512_skx)
  %s25 = add i32 %s24, %f25
  %f26 = call i32 @check(ptr @unpack_low_floats_512_skx, ptr @want.unpack_low_floats_512_skx, i64 64, ptr @name.unpack_low_floats_512_skx)
  %s26 = add i32 %s25, %f26
  %f27 = call i32 @check(ptr @unpack_high_doubles_512_skx, ptr @want.unpack_high_doubles_512_skx, i64 64, ptr @name.unpack_high_doubles_512_skx)
  %s27 = add i32 %s26, %f27
  %f28 = call i32 @check(ptr @align_bytes_512_skx, ptr @want.align_bytes_512_skx, i64 64, ptr @name.align_bytes_512_skx)
  %s28 = add i32 %s27, %f28
  %f29 = call i32 @check(ptr @low_words_512_skx, ptr @want.low_words_512_skx, i64 64, ptr @name.low_words_512_skx)
  %s29 = add i32 %s28, %f29
  %f30 = call i32 @check(ptr @bytes_one_input_512_skx, ptr @want.bytes_one_input_512_skx, i64 64, ptr @name.bytes_one_input_512_skx)
  %s30 = add i32 %s29, %f30
  %f31 = call i32 @check(ptr @bytes_two_inputs_512_skx, ptr @want.bytes_two_inputs_512_skx, i64 64, ptr @name.bytes_two_inputs_512_skx)
  %s31 = add i32 %s30, %f31
  %f32 = call i32 @check(ptr @shufps_512_skx, ptr @want.shufps_512_skx, i64 64, ptr @name.shufps_512_skx)
  %s32 = add i32 %s31, %f32
  %f33 = call i32 @check(ptr @bytes_in_place_512_skx, ptr @want.bytes_in_place_512_skx, i64 64, ptr @name.bytes_in_place_512_skx)
  %s33 = add i32 %s32, %f33
  %f34 = call i32 @check(ptr @dwords_twice_512_skx, ptr @want.dwords_twice_512_skx, i64 64, ptr @name.dwords_twice_512_skx)
  %s34 = add i32 %s33, %f34
  %f35 = call i32 @check(ptr @qwords_reversed_512_skx, ptr @want.qwords_reversed_512_skx, i64 64, ptr @name.qwords_reversed_512_skx)
  %s35 = add i32 %s34, %f35
  %f36 = call i32 @check(ptr @lanes_one_512_skx, ptr @want.lanes_one_512_skx, i64 64, ptr @name.lanes_one_512_skx)
  %s36 = add i32 %s35, %f36
  %f37 = call i32 @check(ptr @lanes_two_512_skx, ptr @want.lanes_two_512_skx, i64 64, ptr @name.lanes_two_512_skx)
  %s37 = add i32 %s36, %f37
  %f38 = call i32 @check(ptr @rotate_dwords_512_skx, ptr @want.rotate_dwords_512_skx, i64 64, ptr @name.rotate_dwords_512_skx)
  %s38 = add i32 %s37, %f38
  %f39 = call i32 @check(ptr @rotate_bytes_512_skx, ptr @want.rotate_bytes_512_skx, i64 64, ptr @name.rotate_bytes_512_skx)
  %s39 = add i32 %s38, %f39
  %f40 = call i32 @check(ptr @rotate_one_bytes_512_skx, ptr @want.rotate_one_bytes_512_skx, i64 64, ptr @name.rotate_one_bytes_512_skx)
  %s40 = add i32 %s39, %f40
  %f41 = call i32 @check(ptr @reverse_bytes_512_skx, ptr @want.reverse_bytes_512_skx, i64 64, ptr @name.reverse_bytes_512_skx)
  %s41 = add i32 %s40, %f41
  %f42 = call i32 @check(ptr @even_bytes_512_skx, ptr @want.even_bytes_512_skx, i64 64, ptr @name.even_bytes_512_skx)
  %s42 = add i32 %s41, %f42
  %f43 = call i32 @check(ptr @any_bytes_512_skx, ptr @want.any_bytes_512_skx, i64 64, ptr @name.any_bytes_512_skx)
  %s43 = add i32 %s42, %f43
  %f44 = call i32 @check(ptr @any_bytes_one_512_skx, ptr @want.any_bytes_one_512_skx, i64 64, ptr @name.any_bytes_one_512_skx)
  %s44 = add i32 %s43, %f44
  %f45 = call i32 @check(ptr @any_bytes_512_zn4, ptr @want.any_bytes_512_zn4, i64 64, ptr @name.any_bytes_512_zn4)
  %s45 = add i32 %s44, %f45
  %f46 = call i32 @check(ptr @any_words_512_skx, ptr @want.any_words_512_skx, i64 64, ptr @name.any_words_512_skx)
  %s46 = add i32 %s45, %f46
  %f47 = call i32 @check(ptr @splat_word_512_skx, ptr @want.splat_word_512_skx, i64 64, ptr @name.splat_word_512_skx)
  %s47 = add i32 %s46, %f47
  %f48 = call i32 @check(ptr @qwords_by_immediate_512_skx, ptr @want.qwords_by_immediate_512_skx, i64 64, ptr @name.qwords_by_immediate_512_skx)
  %s48 = add i32 %s47, %f48
  %f49 = call i32 @check(ptr @halves_one_256_v3, ptr @want.halves_one_256_v3, i64 32, ptr @name.halves_one_256_v3)
  %s49 = add i32 %s48, %f49
  %f50 = call i32 @check(ptr @halves_two_256_v3, ptr @want.halves_two_256_v3, i64 32, ptr @name.halves_two_256_v3)
  %s50 = add i32 %s49, %f50
  %f51 = call i32 @check(ptr @halves_two_swapped_256_v3, ptr @want.halves_two_swapped_256_v3, i64 32, ptr @name.halves_two_swapped_256_v3)
  %s51 = add i32 %s50, %f51
  %f52 = call i32 @check(ptr @any_bytes_256_v3, ptr @want.any_bytes_256_v3, i64 32, ptr @name.any_bytes_256_v3)
  %s52 = add i32 %s51, %f52
  %f53 = call i32 @check(ptr @any_bytes_256_zn4, ptr @want.any_bytes_256_zn4, i64 32, ptr @name.any_bytes_256_zn4)
  %s53 = add i32 %s52, %f53
  %f54 = call i32 @check(ptr @any_words_256_skx, ptr @want.any_words_256_skx, i64 32, ptr @name.any_words_256_skx)
  %s54 = add i32 %s53, %f54
  %f55 = call i32 @check(ptr @any_words_one_256_v3, ptr @want.any_words_one_256_v3, i64 32, ptr @name.any_words_one_256_v3)
  %s55 = add i32 %s54, %f55
  %f56 = call i32 @check(ptr @words_in_place_256_v3, ptr @want.words_in_place_256_v3, i64 32, ptr @name.words_in_place_256_v3)
  %s56 = add i32 %s55, %f56
  %f57 = call i32 @check(ptr @interleave_dwords_256_v3, ptr @want.interleave_dwords_256_v3, i64 32, ptr @name.interleave_dwords_256_v3)
  %s57 = add i32 %s56, %f57
  %f58 = call i32 @check(ptr @insert_float_128_v2, ptr @want.insert_float_128_v2, i64 16, ptr @name.insert_float_128_v2)
  %s58 = add i32 %s57, %f58
  %f59 = call i32 @check(ptr @words_in_place_128_v2, ptr @want.words_in_place_128_v2, i64 16, ptr @name.words_in_place_128_v2)
  %s59 = add i32 %s58, %f59
  %f60 = call i32 @check(ptr @insert_float_128_v3, ptr @want.insert_float_128_v3, i64 16, ptr @name.insert_float_128_v3)
  %s60 = add i32 %s59, %f60
  %f61 = call i32 @check(ptr @words_in_place_128_v3, ptr @want.words_in_place_128_v3, i64 16, ptr @name.words_in_place_128_v3)
  %s61 = add i32 %s60, %f61
  %f62 = call i32 @check(ptr @any_words_128_zn4, ptr @want.any_words_128_zn4, i64 16, ptr @name.any_words_128_zn4)
  %s62 = add i32 %s61, %f62
  %f63 = call i32 @check(ptr @align_words_128_v2, ptr @want.align_words_128_v2, i64 16, ptr @name.align_words_128_v2)
  %s63 = add i32 %s62, %f63
  %f64 = call i32 @check(ptr @align_words_unaligned_128_v2, ptr @want.align_words_unaligned_128_v2, i64 16, ptr @name.align_words_unaligned_128_v2)
  %s64 = add i32 %s63, %f64
  %f65 = call i32 @check(ptr @bytes_in_place_128_sse2, ptr @want.bytes_in_place_128_sse2, i64 16, ptr @name.bytes_in_place_128_sse2)
  %s65 = add i32 %s64, %f65
  %f66 = call i32 @check(ptr @words_two_inputs_128_sse2, ptr @want.words_two_inputs_128_sse2, i64 16, ptr @name.words_two_inputs_128_sse2)
  %s66 = add i32 %s65, %f66
  %f67 = call i32 @check(ptr @unpack_low_bytes_128_sse2, ptr @want.unpack_low_bytes_128_sse2, i64 16, ptr @name.unpack_low_bytes_128_sse2)
  %s67 = add i32 %s66, %f67
  ret i32 %s67
}
