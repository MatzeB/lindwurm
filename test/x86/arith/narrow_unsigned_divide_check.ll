target triple = "x86_64-unknown-linux-gnu"

@.word = private unnamed_addr constant [12 x i8] c"word divrem\00"
@.wordmem = private unnamed_addr constant [9 x i8] c"word mem\00"
@.bytemem = private unnamed_addr constant [9 x i8] c"byte mem\00"
@.bytereg = private unnamed_addr constant [9 x i8] c"byte reg\00"
@.signed = private unnamed_addr constant [12 x i8] c"signed word\00"
@.wide = private unnamed_addr constant [9 x i8] c"wide i24\00"
@word = internal global i16 32768
@byte = internal global i8 16

declare i32 @puts(ptr)
declare i32 @unsigned_word(i16, i16)
declare i32 @unsigned_word_mem(i16, ptr)
declare i32 @unsigned_byte(i8, ptr)
declare i32 @unsigned_byte_regs(i8, i8)
declare i16 @signed_word(i16, i16)
declare i32 @unsigned_i24(i24, i24)

define internal i32 @check(i1 %correct, ptr %message) {
  br i1 %correct, label %pass, label %fail
fail:
  call i32 @puts(ptr %message)
  ret i32 1
pass:
  ret i32 0
}

define i32 @main() {
  %word = call i32 @unsigned_word(i16 -1, i16 256)
  %okword = icmp eq i32 %word, 16711935
  %a = call i32 @check(i1 %okword, ptr @.word)
  %wordmem = call i32 @unsigned_word_mem(i16 -1, ptr @word)
  %okwordmem = icmp eq i32 %wordmem, 32767
  %b = call i32 @check(i1 %okwordmem, ptr @.wordmem)
  %bytemem = call i32 @unsigned_byte(i8 -1, ptr @byte)
  %okbytemem = icmp eq i32 %bytemem, 3855
  %c = call i32 @check(i1 %okbytemem, ptr @.bytemem)
  %bytereg = call i32 @unsigned_byte_regs(i8 -1, i8 -128)
  %okbytereg = icmp eq i32 %bytereg, 127
  %d = call i32 @check(i1 %okbytereg, ptr @.bytereg)
  %signed = call i16 @signed_word(i16 -32768, i16 7)
  %oksigned = icmp eq i16 %signed, -1
  %e = call i32 @check(i1 %oksigned, ptr @.signed)
  %wide = call i32 @unsigned_i24(i24 -1, i24 65536)
  %okwide = icmp eq i32 %wide, 65535
  %f = call i32 @check(i1 %okwide, ptr @.wide)
  %ab = add i32 %a, %b
  %cd = add i32 %c, %d
  %ef = add i32 %e, %f
  %abcd = add i32 %ab, %cd
  %failed = add i32 %abcd, %ef
  ret i32 %failed
}
