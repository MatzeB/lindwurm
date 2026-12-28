target triple = "x86_64-unknown-linux-gnu"
@failures = internal global i32 0
declare i32 @puts(ptr)

define internal void @check(i128 %actual, i128 %expected, ptr %name) {
  %ok = icmp eq i128 %actual, %expected
  br i1 %ok, label %done, label %failed
failed:
  %unused = call i32 @puts(ptr %name)
  %old = load i32, ptr @failures
  %next = add i32 %old, 1
  store i32 %next, ptr @failures
  br label %done
done:
  ret void
}

declare <4 x i32> @reverse_words(<16 x i8>, <16 x i8>, ptr)
@name_reverse_words = private constant [14 x i8] c"reverse_words\00"
declare <4 x i32> @zero_bytes(<16 x i8>, <16 x i8>, ptr)
@name_zero_bytes = private constant [11 x i8] c"zero_bytes\00"
declare <4 x i32> @duplicate(<16 x i8>, <16 x i8>, ptr)
@name_duplicate = private constant [10 x i8] c"duplicate\00"
declare <4 x i32> @shared(<16 x i8>, <16 x i8>, ptr)
@name_shared = private constant [7 x i8] c"shared\00"
declare <4 x i32> @two_sources(<16 x i8>, <16 x i8>, ptr)
@name_two_sources = private constant [12 x i8] c"two_sources\00"
declare <4 x i32> @without_ssse3(<16 x i8>, <16 x i8>, ptr)
@name_without_ssse3 = private constant [14 x i8] c"without_ssse3\00"

define <16 x i8> @record(ptr %out, <16 x i8> %v) {
  store <16 x i8> %v, ptr %out, align 1
  ret <16 x i8> %v
}

declare <8 x i16> @arg(<16 x i8>, <16 x i8>)
@name_arg = private constant [4 x i8] c"arg\00"
declare <8 x i16> @op(<16 x i8>, <16 x i8>, <16 x i8>)
@name_op = private constant [3 x i8] c"op\00"
declare <8 x i16> @drop_call(<16 x i8>, <16 x i8>, ptr)
@name_drop_call = private constant [10 x i8] c"drop_call\00"
declare <8 x i16> @drop_shared(<16 x i8>, <16 x i8>, ptr)
@name_drop_shared = private constant [12 x i8] c"drop_shared\00"

define i32 @main() {
  %a = freeze <16 x i8> <i8 129, i8 130, i8 131, i8 132, i8 133, i8 134, i8 135, i8 136, i8 137, i8 138, i8 139, i8 140, i8 141, i8 142, i8 143, i8 144>
  %b = freeze <16 x i8> <i8 1, i8 2, i8 3, i8 4, i8 5, i8 6, i8 7, i8 8, i8 9, i8 10, i8 11, i8 12, i8 13, i8 14, i8 15, i8 16>
  %out = alloca <4 x i32>, align 16
  %reverse_words = call <4 x i32> @reverse_words(<16 x i8> %a, <16 x i8> %b, ptr %out)
  %bits_reverse_words = bitcast <4 x i32> %reverse_words to i128
  call void @check(i128 %bits_reverse_words, i128 188161365395580744955361273021248734084, ptr @name_reverse_words)
  %zero_bytes = call <4 x i32> @zero_bytes(<16 x i8> %a, <16 x i8> %b, ptr %out)
  %bits_zero_bytes = bitcast <4 x i32> %zero_bytes to i128
  call void @check(i128 %bits_zero_bytes, i128 747701918969181831768259511844077697, ptr @name_zero_bytes)
  %duplicate = call <4 x i32> @duplicate(<16 x i8> %a, <16 x i8> %b, ptr %out)
  %bits_duplicate = bitcast <4 x i32> %duplicate to i128
  call void @check(i128 %bits_duplicate, i128 2891352563449794961604885964948098, ptr @name_duplicate)
  %shared = call <4 x i32> @shared(<16 x i8> %a, <16 x i8> %b, ptr %out)
  %bits_shared = bitcast <4 x i32> %shared to i128
  call void @check(i128 %bits_shared, i128 2891273335287262250523214416478849, ptr @name_shared)
  %stored = load i128, ptr %out, align 16
  call void @check(i128 %stored, i128 2880102164370223774983855280259584, ptr @name_shared)
  %two_sources = call <4 x i32> @two_sources(<16 x i8> %a, <16 x i8> %b, ptr %out)
  %bits_two_sources = bitcast <4 x i32> %two_sources to i128
  call void @check(i128 %bits_two_sources, i128 295124905415385526309914176127617, ptr @name_two_sources)
  %without_ssse3 = call <4 x i32> @without_ssse3(<16 x i8> %a, <16 x i8> %b, ptr %out)
  %bits_without_ssse3 = bitcast <4 x i32> %without_ssse3 to i128
  call void @check(i128 %bits_without_ssse3, i128 2911634973058168998512802373075842, ptr @name_without_ssse3)
  %arg = call <8 x i16> @arg(<16 x i8> %a, <16 x i8> %b)
  %bits_arg = bitcast <8 x i16> %arg to i128
  call void @check(i128 %bits_arg, i128 190830165258213492414356566492416606594, ptr @name_arg)
  %op = call <8 x i16> @op(<16 x i8> %a, <16 x i8> %b, <16 x i8> %a)
  %bits_op = bitcast <8 x i16> %op to i128
  call void @check(i128 %bits_op, i128 190830165258213492414356566492416606594, ptr @name_op)
  %drop_call = call <8 x i16> @drop_call(<16 x i8> %a, <16 x i8> %b, ptr %out)
  %bits_drop_call = bitcast <8 x i16> %drop_call to i128
  call void @check(i128 %bits_drop_call, i128 190830165258213492414356566492416606594, ptr @name_drop_call)
  %saved_drop_call = load i128, ptr %out, align 16
  call void @check(i128 %saved_drop_call, i128 21345817372864405881847059188222722561, ptr @name_drop_call)
  %drop_shared = call <8 x i16> @drop_shared(<16 x i8> %a, <16 x i8> %b, ptr %out)
  %bits_drop_shared = bitcast <8 x i16> %drop_shared to i128
  call void @check(i128 %bits_drop_shared, i128 190830165258213492414356566492416606594, ptr @name_drop_shared)
  %saved_drop_shared = load i128, ptr %out, align 16
  call void @check(i128 %saved_drop_shared, i128 170808403787765189503184116671632670848, ptr @name_drop_shared)
  %r = load i32, ptr @failures
  ret i32 %r
}
