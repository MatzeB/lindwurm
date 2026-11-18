target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

; Lanes of a truncated vector read one by one are narrow lanes of the
; source (isel/truncated_lanes.py): the top bytes of OpenSSL's last AES
; round (`top_bytes`), the per-lane shifts of its decryption
; (`lane_shifts`), words of qwords (`words`). A shift by no multiple of
; the narrow width keeps the truncation (`odd_shift`). A truncation that
; stays a vector packs unsigned where the lanes fit (`trunc_nuw`,
; `trunc_nuw_words`). Each function comes for SSE2 and, with suffix `_v2`,
; for x86-64-v2 (SSE4.1's pextrb and packusdw). The byte functions return
; lane k of the truncation in byte k.

define i64 @top_bytes(<4 x i32> %v) {
  %s = lshr <4 x i32> %v, splat (i32 24)
  %t = trunc nuw <4 x i32> %s to <4 x i8>
  %a = extractelement <4 x i8> %t, i64 0
  %za = zext i8 %a to i64
  %b = extractelement <4 x i8> %t, i64 1
  %zb = zext i8 %b to i64
  %c = extractelement <4 x i8> %t, i64 2
  %zc = zext i8 %c to i64
  %d = extractelement <4 x i8> %t, i64 3
  %zd = zext i8 %d to i64
  %hb = shl i64 %zb, 8
  %hc = shl i64 %zc, 16
  %hd = shl i64 %zd, 24
  %ab = or i64 %za, %hb
  %abc = or i64 %ab, %hc
  %r = or i64 %abc, %hd
  ret i64 %r
}

define i64 @lane_shifts(<4 x i32> %v) {
  %s = lshr <4 x i32> %v, <i32 24, i32 0, i32 8, i32 16>
  %t = trunc <4 x i32> %s to <4 x i8>
  %a = extractelement <4 x i8> %t, i64 0
  %za = zext i8 %a to i64
  %b = extractelement <4 x i8> %t, i64 1
  %zb = zext i8 %b to i64
  %c = extractelement <4 x i8> %t, i64 2
  %zc = zext i8 %c to i64
  %d = extractelement <4 x i8> %t, i64 3
  %zd = zext i8 %d to i64
  %hb = shl i64 %zb, 8
  %hc = shl i64 %zc, 16
  %hd = shl i64 %zd, 24
  %ab = or i64 %za, %hb
  %abc = or i64 %ab, %hc
  %r = or i64 %abc, %hd
  ret i64 %r
}

define i64 @words(<2 x i64> %v) {
  %s = lshr <2 x i64> %v, <i64 16, i64 48>
  %t = trunc <2 x i64> %s to <2 x i16>
  %a = extractelement <2 x i16> %t, i64 0
  %b = extractelement <2 x i16> %t, i64 1
  %za = zext i16 %a to i64
  %zb = zext i16 %b to i64
  %hb = shl i64 %zb, 16
  %r = or i64 %za, %hb
  ret i64 %r
}

define i64 @odd_shift(<4 x i32> %v) {
  %s = lshr <4 x i32> %v, splat (i32 12)
  %t = trunc <4 x i32> %s to <4 x i8>
  %a = extractelement <4 x i8> %t, i64 0
  %za = zext i8 %a to i64
  %b = extractelement <4 x i8> %t, i64 1
  %zb = zext i8 %b to i64
  %c = extractelement <4 x i8> %t, i64 2
  %zc = zext i8 %c to i64
  %d = extractelement <4 x i8> %t, i64 3
  %zd = zext i8 %d to i64
  %hb = shl i64 %zb, 8
  %hc = shl i64 %zc, 16
  %hd = shl i64 %zd, 24
  %ab = or i64 %za, %hb
  %abc = or i64 %ab, %hc
  %r = or i64 %abc, %hd
  ret i64 %r
}

define <4 x i8> @trunc_nuw(<4 x i32> %v) {
  %s = lshr <4 x i32> %v, splat (i32 24)
  %t = trunc nuw <4 x i32> %s to <4 x i8>
  ret <4 x i8> %t
}

define <4 x i16> @trunc_nuw_words(<4 x i32> %v) {
  %s = lshr <4 x i32> %v, splat (i32 16)
  %t = trunc nuw <4 x i32> %s to <4 x i16>
  ret <4 x i16> %t
}

define i64 @top_bytes_v2(<4 x i32> %v) #0 {
  %s = lshr <4 x i32> %v, splat (i32 24)
  %t = trunc nuw <4 x i32> %s to <4 x i8>
  %a = extractelement <4 x i8> %t, i64 0
  %za = zext i8 %a to i64
  %b = extractelement <4 x i8> %t, i64 1
  %zb = zext i8 %b to i64
  %c = extractelement <4 x i8> %t, i64 2
  %zc = zext i8 %c to i64
  %d = extractelement <4 x i8> %t, i64 3
  %zd = zext i8 %d to i64
  %hb = shl i64 %zb, 8
  %hc = shl i64 %zc, 16
  %hd = shl i64 %zd, 24
  %ab = or i64 %za, %hb
  %abc = or i64 %ab, %hc
  %r = or i64 %abc, %hd
  ret i64 %r
}

define i64 @lane_shifts_v2(<4 x i32> %v) #0 {
  %s = lshr <4 x i32> %v, <i32 24, i32 0, i32 8, i32 16>
  %t = trunc <4 x i32> %s to <4 x i8>
  %a = extractelement <4 x i8> %t, i64 0
  %za = zext i8 %a to i64
  %b = extractelement <4 x i8> %t, i64 1
  %zb = zext i8 %b to i64
  %c = extractelement <4 x i8> %t, i64 2
  %zc = zext i8 %c to i64
  %d = extractelement <4 x i8> %t, i64 3
  %zd = zext i8 %d to i64
  %hb = shl i64 %zb, 8
  %hc = shl i64 %zc, 16
  %hd = shl i64 %zd, 24
  %ab = or i64 %za, %hb
  %abc = or i64 %ab, %hc
  %r = or i64 %abc, %hd
  ret i64 %r
}

define i64 @words_v2(<2 x i64> %v) #0 {
  %s = lshr <2 x i64> %v, <i64 16, i64 48>
  %t = trunc <2 x i64> %s to <2 x i16>
  %a = extractelement <2 x i16> %t, i64 0
  %b = extractelement <2 x i16> %t, i64 1
  %za = zext i16 %a to i64
  %zb = zext i16 %b to i64
  %hb = shl i64 %zb, 16
  %r = or i64 %za, %hb
  ret i64 %r
}

define i64 @odd_shift_v2(<4 x i32> %v) #0 {
  %s = lshr <4 x i32> %v, splat (i32 12)
  %t = trunc <4 x i32> %s to <4 x i8>
  %a = extractelement <4 x i8> %t, i64 0
  %za = zext i8 %a to i64
  %b = extractelement <4 x i8> %t, i64 1
  %zb = zext i8 %b to i64
  %c = extractelement <4 x i8> %t, i64 2
  %zc = zext i8 %c to i64
  %d = extractelement <4 x i8> %t, i64 3
  %zd = zext i8 %d to i64
  %hb = shl i64 %zb, 8
  %hc = shl i64 %zc, 16
  %hd = shl i64 %zd, 24
  %ab = or i64 %za, %hb
  %abc = or i64 %ab, %hc
  %r = or i64 %abc, %hd
  ret i64 %r
}

define <4 x i8> @trunc_nuw_v2(<4 x i32> %v) #0 {
  %s = lshr <4 x i32> %v, splat (i32 24)
  %t = trunc nuw <4 x i32> %s to <4 x i8>
  ret <4 x i8> %t
}

define <4 x i16> @trunc_nuw_words_v2(<4 x i32> %v) #0 {
  %s = lshr <4 x i32> %v, splat (i32 16)
  %t = trunc nuw <4 x i32> %s to <4 x i16>
  ret <4 x i16> %t
}

attributes #0 = { "target-cpu"="x86-64-v2" }
