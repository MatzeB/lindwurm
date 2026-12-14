; Vectors and struct members that cross a function boundary in another form,
; or return in memory with fewer bytes than a register has: each type is
; taken and stored, and loaded and returned. boundary_members_check.ll calls
; them; cg.boundary_members.t links the two with llc's code both ways.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define void @take_short({ <2 x float>, i32 } %x, ptr %p) {
  store { <2 x float>, i32 } %x, ptr %p, align 16
  ret void
}

define { <2 x float>, i32 } @give_short(ptr %p) {
  %x = load { <2 x float>, i32 }, ptr %p, align 16
  ret { <2 x float>, i32 } %x
}

define void @take_lanes({ <3 x i8>, <1 x i64> } %x, ptr %p) {
  store { <3 x i8>, <1 x i64> } %x, ptr %p, align 16
  ret void
}

define { <3 x i8>, <1 x i64> } @give_lanes(ptr %p) {
  %x = load { <3 x i8>, <1 x i64> }, ptr %p, align 16
  ret { <3 x i8>, <1 x i64> } %x
}

define void @take_masks({ <4 x i1>, <2 x i8>, half } %x, ptr %p) {
  store { <4 x i1>, <2 x i8>, half } %x, ptr %p, align 16
  ret void
}

define { <4 x i1>, <2 x i8>, half } @give_masks(ptr %p) {
  %x = load { <4 x i1>, <2 x i8>, half }, ptr %p, align 16
  ret { <4 x i1>, <2 x i8>, half } %x
}

define void @take_threes({ <3 x float>, <3 x i32> } %x, ptr %p) {
  store { <3 x float>, <3 x i32> } %x, ptr %p, align 16
  ret void
}

define { <3 x float>, <3 x i32> } @give_threes(ptr %p) {
  %x = load { <3 x float>, <3 x i32> }, ptr %p, align 16
  ret { <3 x float>, <3 x i32> } %x
}

define void @take_words({ <6 x i16>, bfloat, i24 } %x, ptr %p) {
  store { <6 x i16>, bfloat, i24 } %x, ptr %p, align 16
  ret void
}

define { <6 x i16>, bfloat, i24 } @give_words(ptr %p) {
  %x = load { <6 x i16>, bfloat, i24 }, ptr %p, align 16
  ret { <6 x i16>, bfloat, i24 } %x
}

define void @take_nested({ [2 x <2 x float>], i1 } %x, ptr %p) {
  store { [2 x <2 x float>], i1 } %x, ptr %p, align 16
  ret void
}

define { [2 x <2 x float>], i1 } @give_nested(ptr %p) {
  %x = load { [2 x <2 x float>], i1 }, ptr %p, align 16
  ret { [2 x <2 x float>], i1 } %x
}

define void @take_wide({ <8 x float>, i32 } %x, ptr %p) {
  store { <8 x float>, i32 } %x, ptr %p, align 16
  ret void
}

define { <8 x float>, i32 } @give_wide(ptr %p) {
  %x = load { <8 x float>, i32 }, ptr %p, align 16
  ret { <8 x float>, i32 } %x
}

define void @take_doubles({ <3 x double>, i8 } %x, ptr %p) {
  store { <3 x double>, i8 } %x, ptr %p, align 16
  ret void
}

define { <3 x double>, i8 } @give_doubles(ptr %p) {
  %x = load { <3 x double>, i8 }, ptr %p, align 16
  ret { <3 x double>, i8 } %x
}

define void @take_pointers({ <2 x ptr>, <1 x ptr> } %x, ptr %p) {
  store { <2 x ptr>, <1 x ptr> } %x, ptr %p, align 16
  ret void
}

define { <2 x ptr>, <1 x ptr> } @give_pointers(ptr %p) {
  %x = load { <2 x ptr>, <1 x ptr> }, ptr %p, align 16
  ret { <2 x ptr>, <1 x ptr> } %x
}

define void @take_odd_mask({ <3 x i1>, i96 } %x, ptr %p) {
  store { <3 x i1>, i96 } %x, ptr %p, align 16
  ret void
}

define { <3 x i1>, i96 } @give_odd_mask(ptr %p) {
  %x = load { <3 x i1>, i96 }, ptr %p, align 16
  ret { <3 x i1>, i96 } %x
}

define void @take_one(<1 x i64> %x, ptr %p) {
  store <1 x i64> %x, ptr %p, align 16
  ret void
}

define <1 x i64> @give_one(ptr %p) {
  %x = load <1 x i64>, ptr %p, align 16
  ret <1 x i64> %x
}

define void @take_bytes(<5 x i8> %x, ptr %p) {
  store <5 x i8> %x, ptr %p, align 16
  ret void
}

define <5 x i8> @give_bytes(ptr %p) {
  %x = load <5 x i8>, ptr %p, align 16
  ret <5 x i8> %x
}

define void @take_shorts(<3 x i16> %x, ptr %p) {
  store <3 x i16> %x, ptr %p, align 16
  ret void
}

define <3 x i16> @give_shorts(ptr %p) {
  %x = load <3 x i16>, ptr %p, align 16
  ret <3 x i16> %x
}

define void @take_plain_wide(<8 x i32> %x, ptr %p) {
  store <8 x i32> %x, ptr %p, align 16
  ret void
}

define <8 x i32> @give_plain_wide(ptr %p) {
  %x = load <8 x i32>, ptr %p, align 16
  ret <8 x i32> %x
}

define void @take_plain_odd(<6 x float> %x, ptr %p) {
  store <6 x float> %x, ptr %p, align 16
  ret void
}

define <6 x float> @give_plain_odd(ptr %p) {
  %x = load <6 x float>, ptr %p, align 16
  ret <6 x float> %x
}

define void @take_sixteen(<16 x float> %x, ptr %p) {
  store <16 x float> %x, ptr %p, align 16
  ret void
}

define <16 x float> @give_sixteen(ptr %p) {
  %x = load <16 x float>, ptr %p, align 16
  ret <16 x float> %x
}

define void @take_plain_mem(<64 x i16> %x, ptr %p) {
  store <64 x i16> %x, ptr %p, align 16
  ret void
}

define <64 x i16> @give_plain_mem(ptr %p) {
  %x = load <64 x i16>, ptr %p, align 16
  ret <64 x i16> %x
}

define void @take_mem_short({ i64, i64, i64, i64, <2 x float> } %x, ptr %p) {
  store { i64, i64, i64, i64, <2 x float> } %x, ptr %p, align 16
  ret void
}

define { i64, i64, i64, i64, <2 x float> } @give_mem_short(ptr %p) {
  %x = load { i64, i64, i64, i64, <2 x float> }, ptr %p, align 16
  ret { i64, i64, i64, i64, <2 x float> } %x
}

define void @take_mem_odd({ i64, i64, i64, i64, half, i24, i1, i7, i96, bfloat, i48, i65 } %x, ptr %p) {
  store { i64, i64, i64, i64, half, i24, i1, i7, i96, bfloat, i48, i65 } %x, ptr %p, align 16
  ret void
}

define { i64, i64, i64, i64, half, i24, i1, i7, i96, bfloat, i48, i65 } @give_mem_odd(ptr %p) {
  %x = load { i64, i64, i64, i64, half, i24, i1, i7, i96, bfloat, i48, i65 }, ptr %p, align 16
  ret { i64, i64, i64, i64, half, i24, i1, i7, i96, bfloat, i48, i65 } %x
}

define void @take_mem_vectors({ i64, i64, i64, i64, <3 x float>, <8 x i1>, <3 x i8>, <7 x i16>, <6 x float>, fp128 } %x, ptr %p) {
  store { i64, i64, i64, i64, <3 x float>, <8 x i1>, <3 x i8>, <7 x i16>, <6 x float>, fp128 } %x, ptr %p, align 16
  ret void
}

define { i64, i64, i64, i64, <3 x float>, <8 x i1>, <3 x i8>, <7 x i16>, <6 x float>, fp128 } @give_mem_vectors(ptr %p) {
  %x = load { i64, i64, i64, i64, <3 x float>, <8 x i1>, <3 x i8>, <7 x i16>, <6 x float>, fp128 }, ptr %p, align 16
  ret { i64, i64, i64, i64, <3 x float>, <8 x i1>, <3 x i8>, <7 x i16>, <6 x float>, fp128 } %x
}

define void @take_mem_packed(<{ i8, i64, i64, i64, <3 x i16>, i40, <1 x half> }> %x, ptr %p) {
  store <{ i8, i64, i64, i64, <3 x i16>, i40, <1 x half> }> %x, ptr %p, align 16
  ret void
}

define <{ i8, i64, i64, i64, <3 x i16>, i40, <1 x half> }> @give_mem_packed(ptr %p) {
  %x = load <{ i8, i64, i64, i64, <3 x i16>, i40, <1 x half> }>, ptr %p, align 16
  ret <{ i8, i64, i64, i64, <3 x i16>, i40, <1 x half> }> %x
}

define void @take_mem_last({ i64, i64, i64, i64, <4 x i8> } %x, ptr %p) {
  store { i64, i64, i64, i64, <4 x i8> } %x, ptr %p, align 16
  ret void
}

define { i64, i64, i64, i64, <4 x i8> } @give_mem_last(ptr %p) {
  %x = load { i64, i64, i64, i64, <4 x i8> }, ptr %p, align 16
  ret { i64, i64, i64, i64, <4 x i8> } %x
}

define void @take_mem_wide({ i64, i64, i64, i64, <8 x float>, <5 x i16> } %x, ptr %p) {
  store { i64, i64, i64, i64, <8 x float>, <5 x i16> } %x, ptr %p, align 16
  ret void
}

define { i64, i64, i64, i64, <8 x float>, <5 x i16> } @give_mem_wide(ptr %p) {
  %x = load { i64, i64, i64, i64, <8 x float>, <5 x i16> }, ptr %p, align 16
  ret { i64, i64, i64, i64, <8 x float>, <5 x i16> } %x
}

define void @take_mem_pointers({ i64, i64, i64, i64, <3 x ptr>, <7 x ptr>, <1 x ptr> } %x, ptr %p) {
  store { i64, i64, i64, i64, <3 x ptr>, <7 x ptr>, <1 x ptr> } %x, ptr %p, align 16
  ret void
}

define { i64, i64, i64, i64, <3 x ptr>, <7 x ptr>, <1 x ptr> } @give_mem_pointers(ptr %p) {
  %x = load { i64, i64, i64, i64, <3 x ptr>, <7 x ptr>, <1 x ptr> }, ptr %p, align 16
  ret { i64, i64, i64, i64, <3 x ptr>, <7 x ptr>, <1 x ptr> } %x
}
