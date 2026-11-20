; Checks the AES-128 of aes.ll against FIPS-197 Appendix C.1: key
; 000102...0f, plaintext 00112233...ff, ciphertext 69c4e0d8...b4c55a, and
; the last round key of Appendix A.1, 13111d7f...2b30c5. The argument names
; the group: `sse`, `avx` or `vaes`, each for a CPU that has it. `vaes`
; encrypts two blocks at once, the plaintext and the ciphertext, against
; the AVX rounds. A failed check prints its name; the exit status counts
; the failures.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare void @expand_key_sse(ptr, <2 x i64>)
declare <2 x i64> @encrypt_sse(ptr, <2 x i64>)
declare void @decrypt_keys_sse(ptr, ptr)
declare <2 x i64> @decrypt_sse(ptr, <2 x i64>)
declare <2 x i64> @keygen_sse(<2 x i64>)
declare <2 x i64> @keygen_load_sse(ptr)
declare <2 x i64> @encrypt_unaligned_sse(<2 x i64>, ptr)
declare <2 x i64> @encrypt_state_load_sse(ptr, <2 x i64>)
declare void @expand_key_avx(ptr, <2 x i64>)
declare <2 x i64> @encrypt_avx(ptr, <2 x i64>)
declare void @decrypt_keys_avx(ptr, ptr)
declare <2 x i64> @decrypt_avx(ptr, <2 x i64>)
declare void @encrypt2_vaes(ptr, ptr, ptr)
declare void @decrypt2_vaes(ptr, ptr, ptr)
declare i32 @puts(ptr)

@failures = internal global i32 0
@name_key_schedule = private constant [13 x i8] c"key schedule\00"
@name_encrypt = private constant [8 x i8] c"encrypt\00"
@name_decrypt = private constant [8 x i8] c"decrypt\00"
@name_keygen_load = private constant [12 x i8] c"keygen load\00"
@name_unaligned = private constant [26 x i8] c"unaligned key, state load\00"
@name_encrypt2 = private constant [9 x i8] c"encrypt2\00"
@name_decrypt2 = private constant [9 x i8] c"decrypt2\00"

; FIPS-197's key, plaintext, ciphertext and last round key, as qwords.
@key = private constant <2 x i64> <i64 506097522914230528, i64 1084818905618843912>
@plaintext = private constant <2 x i64> <i64 8603657889541918976, i64 -4822678189205112>
@ciphertext = private constant <2 x i64> <i64 3460026112562742377, i64 6540832429114379736>
@round10 = private constant <2 x i64> <i64 1678317515960029459, i64 -4237839637300181005>

define internal void @check(i1 %ok, ptr %name) {
entry:
  br i1 %ok, label %done, label %failed

failed:
  %puts = call i32 @puts(ptr %name)
  %count = load i32, ptr @failures
  %more = add i32 %count, 1
  store i32 %more, ptr @failures
  br label %done

done:
  ret void
}

define internal i1 @same(<2 x i64> %a, <2 x i64> %b) {
  %ne = icmp ne <2 x i64> %a, %b
  %bits = bitcast <2 x i1> %ne to i2
  %ok = icmp eq i2 %bits, 0
  ret i1 %ok
}

define internal void @check_sse(ptr %enc, ptr %dec, ptr %unaligned) {
  %key = load <2 x i64>, ptr @key
  %plaintext = load <2 x i64>, ptr @plaintext
  %ciphertext = load <2 x i64>, ptr @ciphertext
  %round10 = load <2 x i64>, ptr @round10
  call void @expand_key_sse(ptr %enc, <2 x i64> %key)
  %last.p = getelementptr <2 x i64>, ptr %enc, i64 10
  %last = load <2 x i64>, ptr %last.p
  %ok.k = call i1 @same(<2 x i64> %last, <2 x i64> %round10)
  call void @check(i1 %ok.k, ptr @name_key_schedule)
  %c = call <2 x i64> @encrypt_sse(ptr %enc, <2 x i64> %plaintext)
  %ok.c = call i1 @same(<2 x i64> %c, <2 x i64> %ciphertext)
  call void @check(i1 %ok.c, ptr @name_encrypt)
  call void @decrypt_keys_sse(ptr %dec, ptr %enc)
  %p = call <2 x i64> @decrypt_sse(ptr %dec, <2 x i64> %ciphertext)
  %ok.p = call i1 @same(<2 x i64> %p, <2 x i64> %plaintext)
  call void @check(i1 %ok.p, ptr @name_decrypt)
  %g = call <2 x i64> @keygen_sse(<2 x i64> %last)
  %gl = call <2 x i64> @keygen_load_sse(ptr %last.p)
  %ok.g = call i1 @same(<2 x i64> %g, <2 x i64> %gl)
  call void @check(i1 %ok.g, ptr @name_keygen_load)
  ; One round with the first round key: from an unaligned copy of it,
  ; against one with the state from memory, the two forms not folded.
  %k1.p = getelementptr <2 x i64>, ptr %enc, i64 1
  %k1 = load <2 x i64>, ptr %k1.p
  store <2 x i64> %k1, ptr %unaligned, align 1
  %u = call <2 x i64> @encrypt_unaligned_sse(<2 x i64> %plaintext, ptr %unaligned)
  store <2 x i64> %plaintext, ptr %dec
  %s = call <2 x i64> @encrypt_state_load_sse(ptr %dec, <2 x i64> %k1)
  %ok.u = call i1 @same(<2 x i64> %u, <2 x i64> %s)
  call void @check(i1 %ok.u, ptr @name_unaligned)
  ret void
}

define internal void @check_avx(ptr %enc, ptr %dec) {
  %key = load <2 x i64>, ptr @key
  %plaintext = load <2 x i64>, ptr @plaintext
  %ciphertext = load <2 x i64>, ptr @ciphertext
  %round10 = load <2 x i64>, ptr @round10
  call void @expand_key_avx(ptr %enc, <2 x i64> %key)
  %last.p = getelementptr <2 x i64>, ptr %enc, i64 10
  %last = load <2 x i64>, ptr %last.p
  %ok.k = call i1 @same(<2 x i64> %last, <2 x i64> %round10)
  call void @check(i1 %ok.k, ptr @name_key_schedule)
  %c = call <2 x i64> @encrypt_avx(ptr %enc, <2 x i64> %plaintext)
  %ok.c = call i1 @same(<2 x i64> %c, <2 x i64> %ciphertext)
  call void @check(i1 %ok.c, ptr @name_encrypt)
  call void @decrypt_keys_avx(ptr %dec, ptr %enc)
  %p = call <2 x i64> @decrypt_avx(ptr %dec, <2 x i64> %ciphertext)
  %ok.p = call i1 @same(<2 x i64> %p, <2 x i64> %plaintext)
  call void @check(i1 %ok.p, ptr @name_decrypt)
  ret void
}

; Blocks: the plaintext and the ciphertext; each half against AVX's.
define internal void @check_vaes(ptr %enc, ptr %dec, ptr %blocks, ptr %out) {
  %key = load <2 x i64>, ptr @key
  %plaintext = load <2 x i64>, ptr @plaintext
  %ciphertext = load <2 x i64>, ptr @ciphertext
  call void @expand_key_avx(ptr %enc, <2 x i64> %key)
  call void @decrypt_keys_avx(ptr %dec, ptr %enc)
  %second.p = getelementptr <2 x i64>, ptr %blocks, i64 1
  store <2 x i64> %plaintext, ptr %blocks, align 1
  store <2 x i64> %ciphertext, ptr %second.p, align 1
  call void @encrypt2_vaes(ptr %out, ptr %blocks, ptr %enc)
  %c0 = load <2 x i64>, ptr %out, align 1
  %out1 = getelementptr <2 x i64>, ptr %out, i64 1
  %c1 = load <2 x i64>, ptr %out1, align 1
  %e1 = call <2 x i64> @encrypt_avx(ptr %enc, <2 x i64> %ciphertext)
  %ok.c0 = call i1 @same(<2 x i64> %c0, <2 x i64> %ciphertext)
  %ok.c1 = call i1 @same(<2 x i64> %c1, <2 x i64> %e1)
  %ok.c = and i1 %ok.c0, %ok.c1
  call void @check(i1 %ok.c, ptr @name_encrypt2)
  call void @decrypt2_vaes(ptr %blocks, ptr %out, ptr %dec)
  %p0 = load <2 x i64>, ptr %blocks, align 1
  %p1 = load <2 x i64>, ptr %second.p, align 1
  %ok.p0 = call i1 @same(<2 x i64> %p0, <2 x i64> %plaintext)
  %ok.p1 = call i1 @same(<2 x i64> %p1, <2 x i64> %ciphertext)
  %ok.p = and i1 %ok.p0, %ok.p1
  call void @check(i1 %ok.p, ptr @name_decrypt2)
  ret void
}

define i32 @main(i32 %argc, ptr %argv) {
entry:
  %enc = alloca [11 x <2 x i64>], align 16
  %dec = alloca [11 x <2 x i64>], align 16
  %buffer = alloca [80 x i8], align 16
  %unaligned = getelementptr i8, ptr %buffer, i64 1
  %blocks = getelementptr i8, ptr %buffer, i64 3
  %out = getelementptr i8, ptr %buffer, i64 41
  %has.group = icmp sge i32 %argc, 2
  br i1 %has.group, label %group, label %finish

group:
  %argument = getelementptr ptr, ptr %argv, i64 1
  %name = load ptr, ptr %argument
  %letter = load i8, ptr %name
  switch i8 %letter, label %finish [
    i8 115, label %sse
    i8 97, label %avx
    i8 118, label %vaes
  ]

sse:
  call void @check_sse(ptr %enc, ptr %dec, ptr %unaligned)
  br label %finish

avx:
  call void @check_avx(ptr %enc, ptr %dec)
  br label %finish

vaes:
  call void @check_vaes(ptr %enc, ptr %dec, ptr %blocks, ptr %out)
  br label %finish

finish:
  %failures = load i32, ptr @failures
  ret i32 %failures
}
