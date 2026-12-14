; Checks compress_expand_family.ll against scalar loops under masks of no, all,
; alternating and pseudorandom lanes, the bits above the lanes set as well. A
; compressing store must leave the memory behind its lanes alone.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@name.compress_v16i8_merge = private constant [21 x i8] c"compress_v16i8_merge\00"
@name.compress_v16i8_zero = private constant [20 x i8] c"compress_v16i8_zero\00"
@name.expand_v16i8_merge = private constant [19 x i8] c"expand_v16i8_merge\00"
@name.expand_v16i8_zero = private constant [18 x i8] c"expand_v16i8_zero\00"
@name.compress_v16i8_store = private constant [21 x i8] c"compress_v16i8_store\00"
@name.expand_v16i8_load = private constant [18 x i8] c"expand_v16i8_load\00"
@name.compress_v32i8_merge = private constant [21 x i8] c"compress_v32i8_merge\00"
@name.compress_v32i8_zero = private constant [20 x i8] c"compress_v32i8_zero\00"
@name.expand_v32i8_merge = private constant [19 x i8] c"expand_v32i8_merge\00"
@name.expand_v32i8_zero = private constant [18 x i8] c"expand_v32i8_zero\00"
@name.compress_v32i8_store = private constant [21 x i8] c"compress_v32i8_store\00"
@name.expand_v32i8_load = private constant [18 x i8] c"expand_v32i8_load\00"
@name.compress_v64i8_merge = private constant [21 x i8] c"compress_v64i8_merge\00"
@name.compress_v64i8_zero = private constant [20 x i8] c"compress_v64i8_zero\00"
@name.expand_v64i8_merge = private constant [19 x i8] c"expand_v64i8_merge\00"
@name.expand_v64i8_zero = private constant [18 x i8] c"expand_v64i8_zero\00"
@name.compress_v64i8_store = private constant [21 x i8] c"compress_v64i8_store\00"
@name.expand_v64i8_load = private constant [18 x i8] c"expand_v64i8_load\00"
@name.compress_v8i16_merge = private constant [21 x i8] c"compress_v8i16_merge\00"
@name.compress_v8i16_zero = private constant [20 x i8] c"compress_v8i16_zero\00"
@name.expand_v8i16_merge = private constant [19 x i8] c"expand_v8i16_merge\00"
@name.expand_v8i16_zero = private constant [18 x i8] c"expand_v8i16_zero\00"
@name.compress_v8i16_store = private constant [21 x i8] c"compress_v8i16_store\00"
@name.expand_v8i16_load = private constant [18 x i8] c"expand_v8i16_load\00"
@name.compress_v16i16_merge = private constant [22 x i8] c"compress_v16i16_merge\00"
@name.compress_v16i16_zero = private constant [21 x i8] c"compress_v16i16_zero\00"
@name.expand_v16i16_merge = private constant [20 x i8] c"expand_v16i16_merge\00"
@name.expand_v16i16_zero = private constant [19 x i8] c"expand_v16i16_zero\00"
@name.compress_v16i16_store = private constant [22 x i8] c"compress_v16i16_store\00"
@name.expand_v16i16_load = private constant [19 x i8] c"expand_v16i16_load\00"
@name.compress_v32i16_merge = private constant [22 x i8] c"compress_v32i16_merge\00"
@name.compress_v32i16_zero = private constant [21 x i8] c"compress_v32i16_zero\00"
@name.expand_v32i16_merge = private constant [20 x i8] c"expand_v32i16_merge\00"
@name.expand_v32i16_zero = private constant [19 x i8] c"expand_v32i16_zero\00"
@name.compress_v32i16_store = private constant [22 x i8] c"compress_v32i16_store\00"
@name.expand_v32i16_load = private constant [19 x i8] c"expand_v32i16_load\00"
@name.compress_v4i32_merge = private constant [21 x i8] c"compress_v4i32_merge\00"
@name.compress_v4i32_zero = private constant [20 x i8] c"compress_v4i32_zero\00"
@name.expand_v4i32_merge = private constant [19 x i8] c"expand_v4i32_merge\00"
@name.expand_v4i32_zero = private constant [18 x i8] c"expand_v4i32_zero\00"
@name.compress_v4i32_store = private constant [21 x i8] c"compress_v4i32_store\00"
@name.expand_v4i32_load = private constant [18 x i8] c"expand_v4i32_load\00"
@name.compress_v8i32_merge = private constant [21 x i8] c"compress_v8i32_merge\00"
@name.compress_v8i32_zero = private constant [20 x i8] c"compress_v8i32_zero\00"
@name.expand_v8i32_merge = private constant [19 x i8] c"expand_v8i32_merge\00"
@name.expand_v8i32_zero = private constant [18 x i8] c"expand_v8i32_zero\00"
@name.compress_v8i32_store = private constant [21 x i8] c"compress_v8i32_store\00"
@name.expand_v8i32_load = private constant [18 x i8] c"expand_v8i32_load\00"
@name.compress_v16i32_merge = private constant [22 x i8] c"compress_v16i32_merge\00"
@name.compress_v16i32_zero = private constant [21 x i8] c"compress_v16i32_zero\00"
@name.expand_v16i32_merge = private constant [20 x i8] c"expand_v16i32_merge\00"
@name.expand_v16i32_zero = private constant [19 x i8] c"expand_v16i32_zero\00"
@name.compress_v16i32_store = private constant [22 x i8] c"compress_v16i32_store\00"
@name.expand_v16i32_load = private constant [19 x i8] c"expand_v16i32_load\00"
@name.compress_v2i64_merge = private constant [21 x i8] c"compress_v2i64_merge\00"
@name.compress_v2i64_zero = private constant [20 x i8] c"compress_v2i64_zero\00"
@name.expand_v2i64_merge = private constant [19 x i8] c"expand_v2i64_merge\00"
@name.expand_v2i64_zero = private constant [18 x i8] c"expand_v2i64_zero\00"
@name.compress_v2i64_store = private constant [21 x i8] c"compress_v2i64_store\00"
@name.expand_v2i64_load = private constant [18 x i8] c"expand_v2i64_load\00"
@name.compress_v4i64_merge = private constant [21 x i8] c"compress_v4i64_merge\00"
@name.compress_v4i64_zero = private constant [20 x i8] c"compress_v4i64_zero\00"
@name.expand_v4i64_merge = private constant [19 x i8] c"expand_v4i64_merge\00"
@name.expand_v4i64_zero = private constant [18 x i8] c"expand_v4i64_zero\00"
@name.compress_v4i64_store = private constant [21 x i8] c"compress_v4i64_store\00"
@name.expand_v4i64_load = private constant [18 x i8] c"expand_v4i64_load\00"
@name.compress_v8i64_merge = private constant [21 x i8] c"compress_v8i64_merge\00"
@name.compress_v8i64_zero = private constant [20 x i8] c"compress_v8i64_zero\00"
@name.expand_v8i64_merge = private constant [19 x i8] c"expand_v8i64_merge\00"
@name.expand_v8i64_zero = private constant [18 x i8] c"expand_v8i64_zero\00"
@name.compress_v8i64_store = private constant [21 x i8] c"compress_v8i64_store\00"
@name.expand_v8i64_load = private constant [18 x i8] c"expand_v8i64_load\00"
@name.compress_v4f32_merge = private constant [21 x i8] c"compress_v4f32_merge\00"
@name.compress_v4f32_zero = private constant [20 x i8] c"compress_v4f32_zero\00"
@name.expand_v4f32_merge = private constant [19 x i8] c"expand_v4f32_merge\00"
@name.expand_v4f32_zero = private constant [18 x i8] c"expand_v4f32_zero\00"
@name.compress_v4f32_store = private constant [21 x i8] c"compress_v4f32_store\00"
@name.expand_v4f32_load = private constant [18 x i8] c"expand_v4f32_load\00"
@name.compress_v8f32_merge = private constant [21 x i8] c"compress_v8f32_merge\00"
@name.compress_v8f32_zero = private constant [20 x i8] c"compress_v8f32_zero\00"
@name.expand_v8f32_merge = private constant [19 x i8] c"expand_v8f32_merge\00"
@name.expand_v8f32_zero = private constant [18 x i8] c"expand_v8f32_zero\00"
@name.compress_v8f32_store = private constant [21 x i8] c"compress_v8f32_store\00"
@name.expand_v8f32_load = private constant [18 x i8] c"expand_v8f32_load\00"
@name.compress_v16f32_merge = private constant [22 x i8] c"compress_v16f32_merge\00"
@name.compress_v16f32_zero = private constant [21 x i8] c"compress_v16f32_zero\00"
@name.expand_v16f32_merge = private constant [20 x i8] c"expand_v16f32_merge\00"
@name.expand_v16f32_zero = private constant [19 x i8] c"expand_v16f32_zero\00"
@name.compress_v16f32_store = private constant [22 x i8] c"compress_v16f32_store\00"
@name.expand_v16f32_load = private constant [19 x i8] c"expand_v16f32_load\00"
@name.compress_v2f64_merge = private constant [21 x i8] c"compress_v2f64_merge\00"
@name.compress_v2f64_zero = private constant [20 x i8] c"compress_v2f64_zero\00"
@name.expand_v2f64_merge = private constant [19 x i8] c"expand_v2f64_merge\00"
@name.expand_v2f64_zero = private constant [18 x i8] c"expand_v2f64_zero\00"
@name.compress_v2f64_store = private constant [21 x i8] c"compress_v2f64_store\00"
@name.expand_v2f64_load = private constant [18 x i8] c"expand_v2f64_load\00"
@name.compress_v4f64_merge = private constant [21 x i8] c"compress_v4f64_merge\00"
@name.compress_v4f64_zero = private constant [20 x i8] c"compress_v4f64_zero\00"
@name.expand_v4f64_merge = private constant [19 x i8] c"expand_v4f64_merge\00"
@name.expand_v4f64_zero = private constant [18 x i8] c"expand_v4f64_zero\00"
@name.compress_v4f64_store = private constant [21 x i8] c"compress_v4f64_store\00"
@name.expand_v4f64_load = private constant [18 x i8] c"expand_v4f64_load\00"
@name.compress_v8f64_merge = private constant [21 x i8] c"compress_v8f64_merge\00"
@name.compress_v8f64_zero = private constant [20 x i8] c"compress_v8f64_zero\00"
@name.expand_v8f64_merge = private constant [19 x i8] c"expand_v8f64_merge\00"
@name.expand_v8f64_zero = private constant [18 x i8] c"expand_v8f64_zero\00"
@name.compress_v8f64_store = private constant [21 x i8] c"compress_v8f64_store\00"
@name.expand_v8f64_load = private constant [18 x i8] c"expand_v8f64_load\00"
@name.bits_i4 = private constant [8 x i8] c"bits_i4\00"
@name.bits_i2 = private constant [8 x i8] c"bits_i2\00"
@name.mask_passed = private constant [12 x i8] c"mask_passed\00"
@name.mask_loaded = private constant [12 x i8] c"mask_loaded\00"
@name.mask_inserted = private constant [14 x i8] c"mask_inserted\00"
@name.two_widths = private constant [11 x i8] c"two_widths\00"
@name.remap = private constant [6 x i8] c"remap\00"
@name.gather_qps = private constant [11 x i8] c"gather_qps\00"
@name.gather_halves = private constant [14 x i8] c"gather_halves\00"

; The name, the function, whether it expands, whether it writes a whole zeroed
; vector (0), keeps the pass-through (1) or the memory (2), lanes, lane bytes.
%entry = type { ptr, ptr, i32, i32, i64, i64 }
@table = private constant [113 x %entry] [
  %entry { ptr @name.compress_v16i8_merge, ptr @compress_v16i8_merge, i32 0, i32 1, i64 16, i64 1 },
  %entry { ptr @name.compress_v16i8_zero, ptr @compress_v16i8_zero, i32 0, i32 0, i64 16, i64 1 },
  %entry { ptr @name.expand_v16i8_merge, ptr @expand_v16i8_merge, i32 1, i32 1, i64 16, i64 1 },
  %entry { ptr @name.expand_v16i8_zero, ptr @expand_v16i8_zero, i32 1, i32 0, i64 16, i64 1 },
  %entry { ptr @name.compress_v16i8_store, ptr @compress_v16i8_store, i32 0, i32 2, i64 16, i64 1 },
  %entry { ptr @name.expand_v16i8_load, ptr @expand_v16i8_load, i32 1, i32 1, i64 16, i64 1 },
  %entry { ptr @name.compress_v32i8_merge, ptr @compress_v32i8_merge, i32 0, i32 1, i64 32, i64 1 },
  %entry { ptr @name.compress_v32i8_zero, ptr @compress_v32i8_zero, i32 0, i32 0, i64 32, i64 1 },
  %entry { ptr @name.expand_v32i8_merge, ptr @expand_v32i8_merge, i32 1, i32 1, i64 32, i64 1 },
  %entry { ptr @name.expand_v32i8_zero, ptr @expand_v32i8_zero, i32 1, i32 0, i64 32, i64 1 },
  %entry { ptr @name.compress_v32i8_store, ptr @compress_v32i8_store, i32 0, i32 2, i64 32, i64 1 },
  %entry { ptr @name.expand_v32i8_load, ptr @expand_v32i8_load, i32 1, i32 1, i64 32, i64 1 },
  %entry { ptr @name.compress_v64i8_merge, ptr @compress_v64i8_merge, i32 0, i32 1, i64 64, i64 1 },
  %entry { ptr @name.compress_v64i8_zero, ptr @compress_v64i8_zero, i32 0, i32 0, i64 64, i64 1 },
  %entry { ptr @name.expand_v64i8_merge, ptr @expand_v64i8_merge, i32 1, i32 1, i64 64, i64 1 },
  %entry { ptr @name.expand_v64i8_zero, ptr @expand_v64i8_zero, i32 1, i32 0, i64 64, i64 1 },
  %entry { ptr @name.compress_v64i8_store, ptr @compress_v64i8_store, i32 0, i32 2, i64 64, i64 1 },
  %entry { ptr @name.expand_v64i8_load, ptr @expand_v64i8_load, i32 1, i32 1, i64 64, i64 1 },
  %entry { ptr @name.compress_v8i16_merge, ptr @compress_v8i16_merge, i32 0, i32 1, i64 8, i64 2 },
  %entry { ptr @name.compress_v8i16_zero, ptr @compress_v8i16_zero, i32 0, i32 0, i64 8, i64 2 },
  %entry { ptr @name.expand_v8i16_merge, ptr @expand_v8i16_merge, i32 1, i32 1, i64 8, i64 2 },
  %entry { ptr @name.expand_v8i16_zero, ptr @expand_v8i16_zero, i32 1, i32 0, i64 8, i64 2 },
  %entry { ptr @name.compress_v8i16_store, ptr @compress_v8i16_store, i32 0, i32 2, i64 8, i64 2 },
  %entry { ptr @name.expand_v8i16_load, ptr @expand_v8i16_load, i32 1, i32 1, i64 8, i64 2 },
  %entry { ptr @name.compress_v16i16_merge, ptr @compress_v16i16_merge, i32 0, i32 1, i64 16, i64 2 },
  %entry { ptr @name.compress_v16i16_zero, ptr @compress_v16i16_zero, i32 0, i32 0, i64 16, i64 2 },
  %entry { ptr @name.expand_v16i16_merge, ptr @expand_v16i16_merge, i32 1, i32 1, i64 16, i64 2 },
  %entry { ptr @name.expand_v16i16_zero, ptr @expand_v16i16_zero, i32 1, i32 0, i64 16, i64 2 },
  %entry { ptr @name.compress_v16i16_store, ptr @compress_v16i16_store, i32 0, i32 2, i64 16, i64 2 },
  %entry { ptr @name.expand_v16i16_load, ptr @expand_v16i16_load, i32 1, i32 1, i64 16, i64 2 },
  %entry { ptr @name.compress_v32i16_merge, ptr @compress_v32i16_merge, i32 0, i32 1, i64 32, i64 2 },
  %entry { ptr @name.compress_v32i16_zero, ptr @compress_v32i16_zero, i32 0, i32 0, i64 32, i64 2 },
  %entry { ptr @name.expand_v32i16_merge, ptr @expand_v32i16_merge, i32 1, i32 1, i64 32, i64 2 },
  %entry { ptr @name.expand_v32i16_zero, ptr @expand_v32i16_zero, i32 1, i32 0, i64 32, i64 2 },
  %entry { ptr @name.compress_v32i16_store, ptr @compress_v32i16_store, i32 0, i32 2, i64 32, i64 2 },
  %entry { ptr @name.expand_v32i16_load, ptr @expand_v32i16_load, i32 1, i32 1, i64 32, i64 2 },
  %entry { ptr @name.compress_v4i32_merge, ptr @compress_v4i32_merge, i32 0, i32 1, i64 4, i64 4 },
  %entry { ptr @name.compress_v4i32_zero, ptr @compress_v4i32_zero, i32 0, i32 0, i64 4, i64 4 },
  %entry { ptr @name.expand_v4i32_merge, ptr @expand_v4i32_merge, i32 1, i32 1, i64 4, i64 4 },
  %entry { ptr @name.expand_v4i32_zero, ptr @expand_v4i32_zero, i32 1, i32 0, i64 4, i64 4 },
  %entry { ptr @name.compress_v4i32_store, ptr @compress_v4i32_store, i32 0, i32 2, i64 4, i64 4 },
  %entry { ptr @name.expand_v4i32_load, ptr @expand_v4i32_load, i32 1, i32 1, i64 4, i64 4 },
  %entry { ptr @name.compress_v8i32_merge, ptr @compress_v8i32_merge, i32 0, i32 1, i64 8, i64 4 },
  %entry { ptr @name.compress_v8i32_zero, ptr @compress_v8i32_zero, i32 0, i32 0, i64 8, i64 4 },
  %entry { ptr @name.expand_v8i32_merge, ptr @expand_v8i32_merge, i32 1, i32 1, i64 8, i64 4 },
  %entry { ptr @name.expand_v8i32_zero, ptr @expand_v8i32_zero, i32 1, i32 0, i64 8, i64 4 },
  %entry { ptr @name.compress_v8i32_store, ptr @compress_v8i32_store, i32 0, i32 2, i64 8, i64 4 },
  %entry { ptr @name.expand_v8i32_load, ptr @expand_v8i32_load, i32 1, i32 1, i64 8, i64 4 },
  %entry { ptr @name.compress_v16i32_merge, ptr @compress_v16i32_merge, i32 0, i32 1, i64 16, i64 4 },
  %entry { ptr @name.compress_v16i32_zero, ptr @compress_v16i32_zero, i32 0, i32 0, i64 16, i64 4 },
  %entry { ptr @name.expand_v16i32_merge, ptr @expand_v16i32_merge, i32 1, i32 1, i64 16, i64 4 },
  %entry { ptr @name.expand_v16i32_zero, ptr @expand_v16i32_zero, i32 1, i32 0, i64 16, i64 4 },
  %entry { ptr @name.compress_v16i32_store, ptr @compress_v16i32_store, i32 0, i32 2, i64 16, i64 4 },
  %entry { ptr @name.expand_v16i32_load, ptr @expand_v16i32_load, i32 1, i32 1, i64 16, i64 4 },
  %entry { ptr @name.compress_v2i64_merge, ptr @compress_v2i64_merge, i32 0, i32 1, i64 2, i64 8 },
  %entry { ptr @name.compress_v2i64_zero, ptr @compress_v2i64_zero, i32 0, i32 0, i64 2, i64 8 },
  %entry { ptr @name.expand_v2i64_merge, ptr @expand_v2i64_merge, i32 1, i32 1, i64 2, i64 8 },
  %entry { ptr @name.expand_v2i64_zero, ptr @expand_v2i64_zero, i32 1, i32 0, i64 2, i64 8 },
  %entry { ptr @name.compress_v2i64_store, ptr @compress_v2i64_store, i32 0, i32 2, i64 2, i64 8 },
  %entry { ptr @name.expand_v2i64_load, ptr @expand_v2i64_load, i32 1, i32 1, i64 2, i64 8 },
  %entry { ptr @name.compress_v4i64_merge, ptr @compress_v4i64_merge, i32 0, i32 1, i64 4, i64 8 },
  %entry { ptr @name.compress_v4i64_zero, ptr @compress_v4i64_zero, i32 0, i32 0, i64 4, i64 8 },
  %entry { ptr @name.expand_v4i64_merge, ptr @expand_v4i64_merge, i32 1, i32 1, i64 4, i64 8 },
  %entry { ptr @name.expand_v4i64_zero, ptr @expand_v4i64_zero, i32 1, i32 0, i64 4, i64 8 },
  %entry { ptr @name.compress_v4i64_store, ptr @compress_v4i64_store, i32 0, i32 2, i64 4, i64 8 },
  %entry { ptr @name.expand_v4i64_load, ptr @expand_v4i64_load, i32 1, i32 1, i64 4, i64 8 },
  %entry { ptr @name.compress_v8i64_merge, ptr @compress_v8i64_merge, i32 0, i32 1, i64 8, i64 8 },
  %entry { ptr @name.compress_v8i64_zero, ptr @compress_v8i64_zero, i32 0, i32 0, i64 8, i64 8 },
  %entry { ptr @name.expand_v8i64_merge, ptr @expand_v8i64_merge, i32 1, i32 1, i64 8, i64 8 },
  %entry { ptr @name.expand_v8i64_zero, ptr @expand_v8i64_zero, i32 1, i32 0, i64 8, i64 8 },
  %entry { ptr @name.compress_v8i64_store, ptr @compress_v8i64_store, i32 0, i32 2, i64 8, i64 8 },
  %entry { ptr @name.expand_v8i64_load, ptr @expand_v8i64_load, i32 1, i32 1, i64 8, i64 8 },
  %entry { ptr @name.compress_v4f32_merge, ptr @compress_v4f32_merge, i32 0, i32 1, i64 4, i64 4 },
  %entry { ptr @name.compress_v4f32_zero, ptr @compress_v4f32_zero, i32 0, i32 0, i64 4, i64 4 },
  %entry { ptr @name.expand_v4f32_merge, ptr @expand_v4f32_merge, i32 1, i32 1, i64 4, i64 4 },
  %entry { ptr @name.expand_v4f32_zero, ptr @expand_v4f32_zero, i32 1, i32 0, i64 4, i64 4 },
  %entry { ptr @name.compress_v4f32_store, ptr @compress_v4f32_store, i32 0, i32 2, i64 4, i64 4 },
  %entry { ptr @name.expand_v4f32_load, ptr @expand_v4f32_load, i32 1, i32 1, i64 4, i64 4 },
  %entry { ptr @name.compress_v8f32_merge, ptr @compress_v8f32_merge, i32 0, i32 1, i64 8, i64 4 },
  %entry { ptr @name.compress_v8f32_zero, ptr @compress_v8f32_zero, i32 0, i32 0, i64 8, i64 4 },
  %entry { ptr @name.expand_v8f32_merge, ptr @expand_v8f32_merge, i32 1, i32 1, i64 8, i64 4 },
  %entry { ptr @name.expand_v8f32_zero, ptr @expand_v8f32_zero, i32 1, i32 0, i64 8, i64 4 },
  %entry { ptr @name.compress_v8f32_store, ptr @compress_v8f32_store, i32 0, i32 2, i64 8, i64 4 },
  %entry { ptr @name.expand_v8f32_load, ptr @expand_v8f32_load, i32 1, i32 1, i64 8, i64 4 },
  %entry { ptr @name.compress_v16f32_merge, ptr @compress_v16f32_merge, i32 0, i32 1, i64 16, i64 4 },
  %entry { ptr @name.compress_v16f32_zero, ptr @compress_v16f32_zero, i32 0, i32 0, i64 16, i64 4 },
  %entry { ptr @name.expand_v16f32_merge, ptr @expand_v16f32_merge, i32 1, i32 1, i64 16, i64 4 },
  %entry { ptr @name.expand_v16f32_zero, ptr @expand_v16f32_zero, i32 1, i32 0, i64 16, i64 4 },
  %entry { ptr @name.compress_v16f32_store, ptr @compress_v16f32_store, i32 0, i32 2, i64 16, i64 4 },
  %entry { ptr @name.expand_v16f32_load, ptr @expand_v16f32_load, i32 1, i32 1, i64 16, i64 4 },
  %entry { ptr @name.compress_v2f64_merge, ptr @compress_v2f64_merge, i32 0, i32 1, i64 2, i64 8 },
  %entry { ptr @name.compress_v2f64_zero, ptr @compress_v2f64_zero, i32 0, i32 0, i64 2, i64 8 },
  %entry { ptr @name.expand_v2f64_merge, ptr @expand_v2f64_merge, i32 1, i32 1, i64 2, i64 8 },
  %entry { ptr @name.expand_v2f64_zero, ptr @expand_v2f64_zero, i32 1, i32 0, i64 2, i64 8 },
  %entry { ptr @name.compress_v2f64_store, ptr @compress_v2f64_store, i32 0, i32 2, i64 2, i64 8 },
  %entry { ptr @name.expand_v2f64_load, ptr @expand_v2f64_load, i32 1, i32 1, i64 2, i64 8 },
  %entry { ptr @name.compress_v4f64_merge, ptr @compress_v4f64_merge, i32 0, i32 1, i64 4, i64 8 },
  %entry { ptr @name.compress_v4f64_zero, ptr @compress_v4f64_zero, i32 0, i32 0, i64 4, i64 8 },
  %entry { ptr @name.expand_v4f64_merge, ptr @expand_v4f64_merge, i32 1, i32 1, i64 4, i64 8 },
  %entry { ptr @name.expand_v4f64_zero, ptr @expand_v4f64_zero, i32 1, i32 0, i64 4, i64 8 },
  %entry { ptr @name.compress_v4f64_store, ptr @compress_v4f64_store, i32 0, i32 2, i64 4, i64 8 },
  %entry { ptr @name.expand_v4f64_load, ptr @expand_v4f64_load, i32 1, i32 1, i64 4, i64 8 },
  %entry { ptr @name.compress_v8f64_merge, ptr @compress_v8f64_merge, i32 0, i32 1, i64 8, i64 8 },
  %entry { ptr @name.compress_v8f64_zero, ptr @compress_v8f64_zero, i32 0, i32 0, i64 8, i64 8 },
  %entry { ptr @name.expand_v8f64_merge, ptr @expand_v8f64_merge, i32 1, i32 1, i64 8, i64 8 },
  %entry { ptr @name.expand_v8f64_zero, ptr @expand_v8f64_zero, i32 1, i32 0, i64 8, i64 8 },
  %entry { ptr @name.compress_v8f64_store, ptr @compress_v8f64_store, i32 0, i32 2, i64 8, i64 8 },
  %entry { ptr @name.expand_v8f64_load, ptr @expand_v8f64_load, i32 1, i32 1, i64 8, i64 8 },
  %entry { ptr @name.bits_i4, ptr @bits_i4, i32 0, i32 0, i64 4, i64 4 },
  %entry { ptr @name.bits_i2, ptr @bits_i2, i32 0, i32 0, i64 2, i64 8 },
  %entry { ptr @name.mask_passed, ptr @mask_passed, i32 0, i32 0, i64 8, i64 4 },
  %entry { ptr @name.mask_loaded, ptr @mask_loaded, i32 0, i32 0, i64 8, i64 4 },
  %entry { ptr @name.mask_inserted, ptr @mask_inserted, i32 0, i32 0, i64 8, i64 4 }
]
@masks = private constant [8 x i64] [i64 0, i64 -1, i64 6148914691236517205, i64 -8608480567731124088, i64 8986084409158873321, i64 -3335678366873096957, i64 -256, i64 4294901760]
@data = private global [128 x i8] zeroinitializer
@through = private global [128 x i8] zeroinitializer
@actual = private global [192 x i8] zeroinitializer
@expected = private global [192 x i8] zeroinitializer

declare void @compress_v16i8_merge(ptr, ptr, ptr, i64)
declare void @compress_v16i8_zero(ptr, ptr, ptr, i64)
declare void @expand_v16i8_merge(ptr, ptr, ptr, i64)
declare void @expand_v16i8_zero(ptr, ptr, ptr, i64)
declare void @compress_v16i8_store(ptr, ptr, ptr, i64)
declare void @expand_v16i8_load(ptr, ptr, ptr, i64)
declare void @compress_v32i8_merge(ptr, ptr, ptr, i64)
declare void @compress_v32i8_zero(ptr, ptr, ptr, i64)
declare void @expand_v32i8_merge(ptr, ptr, ptr, i64)
declare void @expand_v32i8_zero(ptr, ptr, ptr, i64)
declare void @compress_v32i8_store(ptr, ptr, ptr, i64)
declare void @expand_v32i8_load(ptr, ptr, ptr, i64)
declare void @compress_v64i8_merge(ptr, ptr, ptr, i64)
declare void @compress_v64i8_zero(ptr, ptr, ptr, i64)
declare void @expand_v64i8_merge(ptr, ptr, ptr, i64)
declare void @expand_v64i8_zero(ptr, ptr, ptr, i64)
declare void @compress_v64i8_store(ptr, ptr, ptr, i64)
declare void @expand_v64i8_load(ptr, ptr, ptr, i64)
declare void @compress_v8i16_merge(ptr, ptr, ptr, i64)
declare void @compress_v8i16_zero(ptr, ptr, ptr, i64)
declare void @expand_v8i16_merge(ptr, ptr, ptr, i64)
declare void @expand_v8i16_zero(ptr, ptr, ptr, i64)
declare void @compress_v8i16_store(ptr, ptr, ptr, i64)
declare void @expand_v8i16_load(ptr, ptr, ptr, i64)
declare void @compress_v16i16_merge(ptr, ptr, ptr, i64)
declare void @compress_v16i16_zero(ptr, ptr, ptr, i64)
declare void @expand_v16i16_merge(ptr, ptr, ptr, i64)
declare void @expand_v16i16_zero(ptr, ptr, ptr, i64)
declare void @compress_v16i16_store(ptr, ptr, ptr, i64)
declare void @expand_v16i16_load(ptr, ptr, ptr, i64)
declare void @compress_v32i16_merge(ptr, ptr, ptr, i64)
declare void @compress_v32i16_zero(ptr, ptr, ptr, i64)
declare void @expand_v32i16_merge(ptr, ptr, ptr, i64)
declare void @expand_v32i16_zero(ptr, ptr, ptr, i64)
declare void @compress_v32i16_store(ptr, ptr, ptr, i64)
declare void @expand_v32i16_load(ptr, ptr, ptr, i64)
declare void @compress_v4i32_merge(ptr, ptr, ptr, i64)
declare void @compress_v4i32_zero(ptr, ptr, ptr, i64)
declare void @expand_v4i32_merge(ptr, ptr, ptr, i64)
declare void @expand_v4i32_zero(ptr, ptr, ptr, i64)
declare void @compress_v4i32_store(ptr, ptr, ptr, i64)
declare void @expand_v4i32_load(ptr, ptr, ptr, i64)
declare void @compress_v8i32_merge(ptr, ptr, ptr, i64)
declare void @compress_v8i32_zero(ptr, ptr, ptr, i64)
declare void @expand_v8i32_merge(ptr, ptr, ptr, i64)
declare void @expand_v8i32_zero(ptr, ptr, ptr, i64)
declare void @compress_v8i32_store(ptr, ptr, ptr, i64)
declare void @expand_v8i32_load(ptr, ptr, ptr, i64)
declare void @compress_v16i32_merge(ptr, ptr, ptr, i64)
declare void @compress_v16i32_zero(ptr, ptr, ptr, i64)
declare void @expand_v16i32_merge(ptr, ptr, ptr, i64)
declare void @expand_v16i32_zero(ptr, ptr, ptr, i64)
declare void @compress_v16i32_store(ptr, ptr, ptr, i64)
declare void @expand_v16i32_load(ptr, ptr, ptr, i64)
declare void @compress_v2i64_merge(ptr, ptr, ptr, i64)
declare void @compress_v2i64_zero(ptr, ptr, ptr, i64)
declare void @expand_v2i64_merge(ptr, ptr, ptr, i64)
declare void @expand_v2i64_zero(ptr, ptr, ptr, i64)
declare void @compress_v2i64_store(ptr, ptr, ptr, i64)
declare void @expand_v2i64_load(ptr, ptr, ptr, i64)
declare void @compress_v4i64_merge(ptr, ptr, ptr, i64)
declare void @compress_v4i64_zero(ptr, ptr, ptr, i64)
declare void @expand_v4i64_merge(ptr, ptr, ptr, i64)
declare void @expand_v4i64_zero(ptr, ptr, ptr, i64)
declare void @compress_v4i64_store(ptr, ptr, ptr, i64)
declare void @expand_v4i64_load(ptr, ptr, ptr, i64)
declare void @compress_v8i64_merge(ptr, ptr, ptr, i64)
declare void @compress_v8i64_zero(ptr, ptr, ptr, i64)
declare void @expand_v8i64_merge(ptr, ptr, ptr, i64)
declare void @expand_v8i64_zero(ptr, ptr, ptr, i64)
declare void @compress_v8i64_store(ptr, ptr, ptr, i64)
declare void @expand_v8i64_load(ptr, ptr, ptr, i64)
declare void @compress_v4f32_merge(ptr, ptr, ptr, i64)
declare void @compress_v4f32_zero(ptr, ptr, ptr, i64)
declare void @expand_v4f32_merge(ptr, ptr, ptr, i64)
declare void @expand_v4f32_zero(ptr, ptr, ptr, i64)
declare void @compress_v4f32_store(ptr, ptr, ptr, i64)
declare void @expand_v4f32_load(ptr, ptr, ptr, i64)
declare void @compress_v8f32_merge(ptr, ptr, ptr, i64)
declare void @compress_v8f32_zero(ptr, ptr, ptr, i64)
declare void @expand_v8f32_merge(ptr, ptr, ptr, i64)
declare void @expand_v8f32_zero(ptr, ptr, ptr, i64)
declare void @compress_v8f32_store(ptr, ptr, ptr, i64)
declare void @expand_v8f32_load(ptr, ptr, ptr, i64)
declare void @compress_v16f32_merge(ptr, ptr, ptr, i64)
declare void @compress_v16f32_zero(ptr, ptr, ptr, i64)
declare void @expand_v16f32_merge(ptr, ptr, ptr, i64)
declare void @expand_v16f32_zero(ptr, ptr, ptr, i64)
declare void @compress_v16f32_store(ptr, ptr, ptr, i64)
declare void @expand_v16f32_load(ptr, ptr, ptr, i64)
declare void @compress_v2f64_merge(ptr, ptr, ptr, i64)
declare void @compress_v2f64_zero(ptr, ptr, ptr, i64)
declare void @expand_v2f64_merge(ptr, ptr, ptr, i64)
declare void @expand_v2f64_zero(ptr, ptr, ptr, i64)
declare void @compress_v2f64_store(ptr, ptr, ptr, i64)
declare void @expand_v2f64_load(ptr, ptr, ptr, i64)
declare void @compress_v4f64_merge(ptr, ptr, ptr, i64)
declare void @compress_v4f64_zero(ptr, ptr, ptr, i64)
declare void @expand_v4f64_merge(ptr, ptr, ptr, i64)
declare void @expand_v4f64_zero(ptr, ptr, ptr, i64)
declare void @compress_v4f64_store(ptr, ptr, ptr, i64)
declare void @expand_v4f64_load(ptr, ptr, ptr, i64)
declare void @compress_v8f64_merge(ptr, ptr, ptr, i64)
declare void @compress_v8f64_zero(ptr, ptr, ptr, i64)
declare void @expand_v8f64_merge(ptr, ptr, ptr, i64)
declare void @expand_v8f64_zero(ptr, ptr, ptr, i64)
declare void @compress_v8f64_store(ptr, ptr, ptr, i64)
declare void @expand_v8f64_load(ptr, ptr, ptr, i64)
declare void @bits_i4(ptr, ptr, ptr, i64)
declare void @bits_i2(ptr, ptr, ptr, i64)
declare void @mask_passed(ptr, ptr, ptr, i64)
declare void @mask_loaded(ptr, ptr, ptr, i64)
declare void @mask_inserted(ptr, ptr, ptr, i64)
declare void @two_widths(ptr, ptr, ptr, i64)
declare void @remap(ptr, ptr, ptr, i64)
declare void @gather_qps(ptr, ptr, ptr, i64)
declare void @gather_halves(ptr, ptr, ptr, i64)
declare i32 @memcmp(ptr, ptr, i64)
declare i32 @puts(ptr)
declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1)
declare void @llvm.memset.p0.i64(ptr, i8, i64, i1)

; Pseudorandom bytes from a linear congruential generator.
define void @fill(ptr %p, i64 %bytes, i32 %seed) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %x = phi i32 [ %seed, %entry ], [ %x.next, %loop ]
  %m = mul i32 %x, 1103515245
  %x.next = add i32 %m, 12345
  %h = lshr i32 %x.next, 16
  %b = trunc i32 %h to i8
  %slot = getelementptr i8, ptr %p, i64 %i
  store i8 %b, ptr %slot
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, %bytes
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define void @copy_lane(ptr %out, i64 %to, ptr %from, i64 %lane, i64 %size) {
  %d = mul i64 %to, %size
  %s = mul i64 %lane, %size
  %dst = getelementptr i8, ptr %out, i64 %d
  %src = getelementptr i8, ptr %from, i64 %s
  call void @llvm.memcpy.p0.p0.i64(ptr %dst, ptr %src, i64 %size, i1 false)
  ret void
}

; Into `out`, which holds the inactive lanes' values: the active lanes of
; `data` one after another, or for an expansion the lanes of `data` one after
; another into the active ones.
define void @reference(ptr %out, ptr %data, i64 %mask, i32 %expand, i64 %lanes, i64 %size) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %latch ]
  %j = phi i64 [ 0, %entry ], [ %j.next, %latch ]
  %bit = lshr i64 %mask, %i
  %low = and i64 %bit, 1
  %active = icmp ne i64 %low, 0
  br i1 %active, label %take, label %latch
take:
  %expands = icmp ne i32 %expand, 0
  %to = select i1 %expands, i64 %i, i64 %j
  %from = select i1 %expands, i64 %j, i64 %i
  call void @copy_lane(ptr %out, i64 %to, ptr %data, i64 %from, i64 %size)
  br label %latch
latch:
  %j.next = add i64 %j, %low
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, %lanes
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

; Whether the whole buffers agree, what is behind the result included.
define i32 @check(ptr %name) {
  %difference = call i32 @memcmp(ptr @actual, ptr @expected, i64 192)
  %ok = icmp eq i32 %difference, 0
  br i1 %ok, label %pass, label %fail
pass:
  ret i32 0
fail:
  %printed = call i32 @puts(ptr %name)
  ret i32 1
}

define void @clear() {
  call void @llvm.memset.p0.i64(ptr @actual, i8 -91, i64 192, i1 false)
  call void @llvm.memset.p0.i64(ptr @expected, i8 -91, i64 192, i1 false)
  ret void
}

define i32 @check_entry(i64 %number, i64 %mask) {
entry:
  %e = getelementptr %entry, ptr @table, i64 %number
  %name = load ptr, ptr %e
  %f.slot = getelementptr %entry, ptr %e, i64 0, i32 1
  %f = load ptr, ptr %f.slot
  %expand.slot = getelementptr %entry, ptr %e, i64 0, i32 2
  %expand = load i32, ptr %expand.slot
  %form.slot = getelementptr %entry, ptr %e, i64 0, i32 3
  %form = load i32, ptr %form.slot
  %lanes.slot = getelementptr %entry, ptr %e, i64 0, i32 4
  %lanes = load i64, ptr %lanes.slot
  %size.slot = getelementptr %entry, ptr %e, i64 0, i32 5
  %size = load i64, ptr %size.slot
  call void @clear()
  %bytes = mul i64 %lanes, %size
  switch i32 %form, label %run [ i32 0, label %zero
                                 i32 1, label %merge ]
zero:
  call void @llvm.memset.p0.i64(ptr @expected, i8 0, i64 %bytes, i1 false)
  br label %run
merge:
  call void @llvm.memcpy.p0.p0.i64(ptr @expected, ptr @through, i64 %bytes, i1 false)
  br label %run
run:
  call void @reference(ptr @expected, ptr @data, i64 %mask, i32 %expand, i64 %lanes, i64 %size)
  call void %f(ptr @actual, ptr @data, ptr @through, i64 %mask)
  %failed = call i32 @check(ptr %name)
  ret i32 %failed
}

define i32 @check_mixed(i64 %mask) {
entry:
  call void @clear()
  call void @llvm.memset.p0.i64(ptr @expected, i8 0, i64 96, i1 false)
  call void @reference(ptr @expected, ptr @data, i64 %mask, i32 0, i64 8, i64 8)
  %second = getelementptr i8, ptr @expected, i64 64
  %dwords = getelementptr i8, ptr @data, i64 64
  call void @reference(ptr %second, ptr %dwords, i64 %mask, i32 0, i64 8, i64 4)
  call void @two_widths(ptr @actual, ptr @data, ptr @through, i64 %mask)
  %f1 = call i32 @check(ptr @name.two_widths)
  call void @clear()
  call void @llvm.memset.p0.i64(ptr @expected, i8 0, i64 64, i1 false)
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %latch ]
  %j = phi i64 [ 0, %entry ], [ %j.next, %latch ]
  %value = call i32 @table_lane(i64 %i)
  %bit = lshr i64 %mask, %i
  %active = trunc i64 %bit to i1
  %positive = icmp sgt i32 %value, -1
  %kept = and i1 %active, %positive
  br i1 %kept, label %take, label %latch
take:
  %wide = sext i32 %value to i64
  %slot = getelementptr i64, ptr @expected, i64 %j
  store i64 %wide, ptr %slot
  br label %latch
latch:
  %more = zext i1 %kept to i64
  %j.next = add i64 %j, %more
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 8
  br i1 %done, label %remapped, label %loop
remapped:
  call void @remap(ptr @actual, ptr @data, ptr @through, i64 %mask)
  %f2 = call i32 @check(ptr @name.remap)
  call void @clear()
  call void @llvm.memcpy.p0.p0.i64(ptr @expected, ptr @data, i64 32, i1 false)
  br label %gathered
gathered:
  %n = phi i64 [ 0, %remapped ], [ %n.next, %gathered.latch ]
  %n.bit = lshr i64 %mask, %n
  %n.active = trunc i64 %n.bit to i1
  br i1 %n.active, label %gather.lane, label %gathered.latch
gather.lane:
  %loaded = call i32 @table_lane(i64 %n)
  %to = getelementptr i32, ptr @expected, i64 %n
  store i32 %loaded, ptr %to
  br label %gathered.latch
gathered.latch:
  %n.next = add i64 %n, 1
  %n.done = icmp eq i64 %n.next, 8
  br i1 %n.done, label %finish, label %gathered
finish:
  call void @gather_qps(ptr @actual, ptr @data, ptr @through, i64 %mask)
  %f3 = call i32 @check(ptr @name.gather_qps)
  call void @llvm.memset.p0.i64(ptr @actual, i8 -91, i64 192, i1 false)
  call void @gather_halves(ptr @actual, ptr @data, ptr @through, i64 %mask)
  %f4 = call i32 @check(ptr @name.gather_halves)
  %sum = add i32 %f1, %f2
  %more.failed = add i32 %f3, %f4
  %all = add i32 %sum, %more.failed
  ret i32 %all
}

; The dword of the table that qword `lane` of the data indexes.
define i32 @table_lane(i64 %lane) {
  %slot = getelementptr i64, ptr @data, i64 %lane
  %raw = load i64, ptr %slot
  %index = and i64 %raw, 15
  %dword = getelementptr i32, ptr @through, i64 %index
  %value = load i32, ptr %dword
  ret i32 %value
}

define i32 @main() {
entry:
  call void @fill(ptr @data, i64 128, i32 1)
  call void @fill(ptr @through, i64 128, i32 77)
  br label %masks.loop
masks.loop:
  %m = phi i64 [ 0, %entry ], [ %m.next, %masks.latch ]
  %failures = phi i32 [ 0, %entry ], [ %after.mixed, %masks.latch ]
  %mask.slot = getelementptr i64, ptr @masks, i64 %m
  %mask = load i64, ptr %mask.slot
  br label %entries
entries:
  %e = phi i64 [ 0, %masks.loop ], [ %e.next, %entries ]
  %count = phi i32 [ %failures, %masks.loop ], [ %count.next, %entries ]
  %failed = call i32 @check_entry(i64 %e, i64 %mask)
  %count.next = add i32 %count, %failed
  %e.next = add i64 %e, 1
  %e.done = icmp eq i64 %e.next, 113
  br i1 %e.done, label %masks.latch, label %entries
masks.latch:
  %mixed = call i32 @check_mixed(i64 %mask)
  %after.mixed = add i32 %count.next, %mixed
  %m.next = add i64 %m, 1
  %m.done = icmp eq i64 %m.next, 8
  br i1 %m.done, label %exit, label %masks.loop
exit:
  ret i32 %after.mixed
}
