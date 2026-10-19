; SSE2 byte builds, including preserved lanes and dirty scalar upper bits.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

define void @build8(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %b0 = load i8, ptr %p0, align 1
  %p1 = getelementptr i8, ptr %in, i64 2
  %b1 = load i8, ptr %p1, align 1
  %p2 = getelementptr i8, ptr %in, i64 4
  %b2 = load i8, ptr %p2, align 1
  %p3 = getelementptr i8, ptr %in, i64 6
  %b3 = load i8, ptr %p3, align 1
  %p4 = getelementptr i8, ptr %in, i64 8
  %b4 = load i8, ptr %p4, align 1
  %p5 = getelementptr i8, ptr %in, i64 10
  %b5 = load i8, ptr %p5, align 1
  %p6 = getelementptr i8, ptr %in, i64 12
  %b6 = load i8, ptr %p6, align 1
  %p7 = getelementptr i8, ptr %in, i64 14
  %b7 = load i8, ptr %p7, align 1
  %v0 = insertelement <8 x i8> poison, i8 %b0, i32 0
  %v1 = insertelement <8 x i8> %v0, i8 %b1, i32 1
  %v2 = insertelement <8 x i8> %v1, i8 %b2, i32 2
  %v3 = insertelement <8 x i8> %v2, i8 %b3, i32 3
  %v4 = insertelement <8 x i8> %v3, i8 %b4, i32 4
  %v5 = insertelement <8 x i8> %v4, i8 %b5, i32 5
  %v6 = insertelement <8 x i8> %v5, i8 %b6, i32 6
  %v7 = insertelement <8 x i8> %v6, i8 %b7, i32 7
  store <8 x i8> %v7, ptr %out, align 1
  ret void
}

define void @build16(ptr %in, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %b0 = load i8, ptr %p0, align 1
  %p1 = getelementptr i8, ptr %in, i64 2
  %b1 = load i8, ptr %p1, align 1
  %p2 = getelementptr i8, ptr %in, i64 4
  %b2 = load i8, ptr %p2, align 1
  %p3 = getelementptr i8, ptr %in, i64 6
  %b3 = load i8, ptr %p3, align 1
  %p4 = getelementptr i8, ptr %in, i64 8
  %b4 = load i8, ptr %p4, align 1
  %p5 = getelementptr i8, ptr %in, i64 10
  %b5 = load i8, ptr %p5, align 1
  %p6 = getelementptr i8, ptr %in, i64 12
  %b6 = load i8, ptr %p6, align 1
  %p7 = getelementptr i8, ptr %in, i64 14
  %b7 = load i8, ptr %p7, align 1
  %p8 = getelementptr i8, ptr %in, i64 16
  %b8 = load i8, ptr %p8, align 1
  %p9 = getelementptr i8, ptr %in, i64 18
  %b9 = load i8, ptr %p9, align 1
  %p10 = getelementptr i8, ptr %in, i64 20
  %b10 = load i8, ptr %p10, align 1
  %p11 = getelementptr i8, ptr %in, i64 22
  %b11 = load i8, ptr %p11, align 1
  %p12 = getelementptr i8, ptr %in, i64 24
  %b12 = load i8, ptr %p12, align 1
  %p13 = getelementptr i8, ptr %in, i64 26
  %b13 = load i8, ptr %p13, align 1
  %p14 = getelementptr i8, ptr %in, i64 28
  %b14 = load i8, ptr %p14, align 1
  %p15 = getelementptr i8, ptr %in, i64 30
  %b15 = load i8, ptr %p15, align 1
  %v0 = insertelement <16 x i8> poison, i8 %b0, i32 0
  %v1 = insertelement <16 x i8> %v0, i8 %b1, i32 1
  %v2 = insertelement <16 x i8> %v1, i8 %b2, i32 2
  %v3 = insertelement <16 x i8> %v2, i8 %b3, i32 3
  %v4 = insertelement <16 x i8> %v3, i8 %b4, i32 4
  %v5 = insertelement <16 x i8> %v4, i8 %b5, i32 5
  %v6 = insertelement <16 x i8> %v5, i8 %b6, i32 6
  %v7 = insertelement <16 x i8> %v6, i8 %b7, i32 7
  %v8 = insertelement <16 x i8> %v7, i8 %b8, i32 8
  %v9 = insertelement <16 x i8> %v8, i8 %b9, i32 9
  %v10 = insertelement <16 x i8> %v9, i8 %b10, i32 10
  %v11 = insertelement <16 x i8> %v10, i8 %b11, i32 11
  %v12 = insertelement <16 x i8> %v11, i8 %b12, i32 12
  %v13 = insertelement <16 x i8> %v12, i8 %b13, i32 13
  %v14 = insertelement <16 x i8> %v13, i8 %b14, i32 14
  %v15 = insertelement <16 x i8> %v14, i8 %b15, i32 15
  store <16 x i8> %v15, ptr %out, align 1
  ret void
}

define void @replace(i32 %a32, i32 %b32, ptr %in, ptr %out) #0 {
  %a = trunc i32 %a32 to i8
  %b = trunc i32 %b32 to i8
  %base = load <16 x i8>, ptr %in, align 1
  %v0 = insertelement <16 x i8> %base, i8 %b, i32 7
  %v1 = insertelement <16 x i8> %v0, i8 %a, i32 6
  store <16 x i8> %v1, ptr %out, align 1
  ret void
}

define void @sparse(i32 %a32, i32 %b32, ptr %in, ptr %out) #0 {
  %a = trunc i32 %a32 to i8
  %b = trunc i32 %b32 to i8
  %v0 = insertelement <16 x i8> zeroinitializer, i8 %a, i32 14
  %v1 = insertelement <16 x i8> %v0, i8 %b, i32 15
  %v2 = insertelement <16 x i8> %v1, i8 %a, i32 3
  store <16 x i8> %v2, ptr %out, align 1
  ret void
}

define void @overwrite(i32 %a32, i32 %b32, ptr %in, ptr %out) #0 {
  %a = trunc i32 %a32 to i8
  %b = trunc i32 %b32 to i8
  %v0 = insertelement <16 x i8> zeroinitializer, i8 %b, i32 6
  %v1 = insertelement <16 x i8> %v0, i8 %b, i32 7
  %v2 = insertelement <16 x i8> %v1, i8 %a, i32 6
  store <16 x i8> %v2, ptr %out, align 1
  ret void
}

define void @shared(i32 %a32, i32 %b32, ptr %in, ptr %out) #0 {
  %a = trunc i32 %a32 to i8
  %b = trunc i32 %b32 to i8
  %v0 = insertelement <16 x i8> zeroinitializer, i8 %a, i32 6
  store <16 x i8> %v0, ptr %in, align 1
  %v1 = insertelement <16 x i8> %v0, i8 %b, i32 7
  store <16 x i8> %v1, ptr %out, align 1
  ret void
}

define void @native(i32 %a32, i32 %b32, ptr %in, ptr %out) #1 {
  %a = trunc i32 %a32 to i8
  %b = trunc i32 %b32 to i8
  %base = load <16 x i8>, ptr %in, align 1
  %v0 = insertelement <16 x i8> %base, i8 %b, i32 7
  %v1 = insertelement <16 x i8> %v0, i8 %a, i32 6
  store <16 x i8> %v1, ptr %out, align 1
  ret void
}

define void @short(i32 %a32, i32 %b32, ptr %in, ptr %out) #0 {
  %a = trunc i32 %a32 to i8
  %b = trunc i32 %b32 to i8
  %v0 = insertelement <3 x i8> zeroinitializer, i8 %a, i32 0
  %v1 = insertelement <3 x i8> %v0, i8 %b, i32 1
  %v2 = insertelement <3 x i8> %v1, i8 %a, i32 2
  store <3 x i8> %v2, ptr %out, align 1
  ret void
}

define void @constant(i32 %a32, i32 %b32, ptr %in, ptr %out) #0 {
  %a = trunc i32 %a32 to i8
  %b = trunc i32 %b32 to i8
  %v0 = insertelement <16 x i8> zeroinitializer, i8 %a, i32 0
  %v1 = insertelement <16 x i8> %v0, i8 -97, i32 1
  %v2 = insertelement <16 x i8> %v1, i8 42, i32 14
  %v3 = insertelement <16 x i8> %v2, i8 %b, i32 15
  store <16 x i8> %v3, ptr %out, align 1
  ret void
}

attributes #0 = { "target-cpu"="x86-64" }
attributes #1 = { "target-cpu"="penryn" }
