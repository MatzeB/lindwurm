; Reads back the data of global_data.ll: a failed check prints its name, and
; the exit status counts the failures.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@i8v = external global i8
@i16v = external global i16
@i64v = external global i64
@i128v = external global i128
@f32v = external global float
@f64v = external global double
@f80v = external global x86_fp80
@nullv = external global ptr
@undefv = external global i32
@zerov = external global [100 x i32]
@doubles = external global [4 x double]
@ints = external global [5 x i32]
@padded = external global [24 x i8]
@nested = external global [40 x i8]
@packed = external global [5 x i8]
@vector = external global <4 x i32>
@to_global = external global ptr
@to_field = external global ptr
@to_function = external global ptr
@to_element = external global ptr
@to_string = external global ptr
@weak = external global i32
@hidden = external global i32
@common = external global i64
@constructed = external global i32
@in_section = external global i32
@in_comdat = external global i32
@"quoted name" = external global i32
@to_unnamed = external global ptr
@relative = external global i32
@float_bits = external global i32
@extracted = external global i32
@failures = internal global i32 0
@name0 = private constant [4 x i8] c"i8v\00"
@name1 = private constant [5 x i8] c"i16v\00"
@name2 = private constant [5 x i8] c"i64v\00"
@name3 = private constant [6 x i8] c"i128v\00"
@name4 = private constant [5 x i8] c"f32v\00"
@name5 = private constant [5 x i8] c"f64v\00"
@name6 = private constant [14 x i8] c"f80v mantissa\00"
@name7 = private constant [14 x i8] c"f80v exponent\00"
@name8 = private constant [6 x i8] c"nullv\00"
@name9 = private constant [7 x i8] c"undefv\00"
@name10 = private constant [9 x i8] c"zerov[0]\00"
@name11 = private constant [10 x i8] c"zerov[99]\00"
@name12 = private constant [11 x i8] c"doubles[1]\00"
@name13 = private constant [11 x i8] c"doubles[2]\00"
@name14 = private constant [11 x i8] c"doubles[3]\00"
@name15 = private constant [8 x i8] c"ints[1]\00"
@name16 = private constant [8 x i8] c"ints[3]\00"
@name17 = private constant [8 x i8] c"ints[4]\00"
@name18 = private constant [9 x i8] c"padded.a\00"
@name19 = private constant [9 x i8] c"padded.b\00"
@name20 = private constant [9 x i8] c"padded.c\00"
@name21 = private constant [9 x i8] c"padded.d\00"
@name22 = private constant [12 x i8] c"nested.s[2]\00"
@name23 = private constant [11 x i8] c"nested.p.b\00"
@name24 = private constant [11 x i8] c"nested.p.d\00"
@name25 = private constant [9 x i8] c"nested.q\00"
@name26 = private constant [9 x i8] c"packed.a\00"
@name27 = private constant [9 x i8] c"packed.b\00"
@name28 = private constant [10 x i8] c"vector[3]\00"
@name29 = private constant [10 x i8] c"to_global\00"
@name30 = private constant [9 x i8] c"to_field\00"
@name31 = private constant [12 x i8] c"to_function\00"
@name32 = private constant [11 x i8] c"to_element\00"
@name33 = private constant [5 x i8] c"weak\00"
@name34 = private constant [7 x i8] c"hidden\00"
@name35 = private constant [7 x i8] c"common\00"
@name36 = private constant [12 x i8] c"constructed\00"
@name37 = private constant [11 x i8] c"in_section\00"
@name38 = private constant [10 x i8] c"in_comdat\00"
@name39 = private constant [12 x i8] c"quoted name\00"
@name40 = private constant [11 x i8] c"float_bits\00"
@name41 = private constant [10 x i8] c"extracted\00"
@name42 = private constant [11 x i8] c"to_unnamed\00"
@name43 = private constant [9 x i8] c"relative\00"
@name44 = private constant [10 x i8] c"to_string\00"
@name45 = private constant [5 x i8] c"call\00"
@ok = private constant [11 x i8] c"globals ok\00"

declare i32 @answer()
declare i32 @puts(ptr)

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

define i32 @main() {
entry:
  %v0 = load i8, ptr @i8v
  %ok0 = icmp eq i8 %v0, -5
  call void @check(i1 %ok0, ptr @name0)
  %v1 = load i16, ptr @i16v
  %ok1 = icmp eq i16 %v1, -300
  call void @check(i1 %ok1, ptr @name1)
  %v2 = load i64, ptr @i64v
  %ok2 = icmp eq i64 %v2, -1234567890123
  call void @check(i1 %ok2, ptr @name2)
  %v3.low = load i64, ptr @i128v
  %i128v.high = getelementptr i8, ptr @i128v, i64 8
  %v3.high = load i64, ptr %i128v.high
  %ok3.low = icmp eq i64 %v3.low, -1
  %ok3.high = icmp eq i64 %v3.high, 9223372036854775807
  %ok3 = and i1 %ok3.low, %ok3.high
  call void @check(i1 %ok3, ptr @name3)
  %v4 = load i32, ptr @f32v
  %ok4 = icmp eq i32 %v4, 1069547520
  call void @check(i1 %ok4, ptr @name4)
  %v5 = load i64, ptr @f64v
  %ok5 = icmp eq i64 %v5, -4611123068473966592
  call void @check(i1 %ok5, ptr @name5)
  %v6 = load i64, ptr @f80v
  %ok6 = icmp eq i64 %v6, -4611686018427387904
  call void @check(i1 %ok6, ptr @name6)
  %v7 = load i16, ptr getelementptr (i8, ptr @f80v, i64 8)
  %ok7 = icmp eq i16 %v7, 16384
  call void @check(i1 %ok7, ptr @name7)
  %v8 = load ptr, ptr @nullv
  %ok8 = icmp eq ptr %v8, null
  call void @check(i1 %ok8, ptr @name8)
  %v9 = load i32, ptr @undefv
  %ok9 = icmp eq i32 %v9, 0
  call void @check(i1 %ok9, ptr @name9)
  %v10 = load i32, ptr @zerov
  %ok10 = icmp eq i32 %v10, 0
  call void @check(i1 %ok10, ptr @name10)
  %v11 = load i32, ptr getelementptr (i8, ptr @zerov, i64 396)
  %ok11 = icmp eq i32 %v11, 0
  call void @check(i1 %ok11, ptr @name11)
  %v12 = load i64, ptr getelementptr (i8, ptr @doubles, i64 8)
  %ok12 = icmp eq i64 %v12, 4612811918334230528
  call void @check(i1 %ok12, ptr @name12)
  %v13 = load i64, ptr getelementptr (i8, ptr @doubles, i64 16)
  %ok13 = icmp eq i64 %v13, -9223372036854775808
  call void @check(i1 %ok13, ptr @name13)
  %v14 = load i64, ptr getelementptr (i8, ptr @doubles, i64 24)
  %ok14 = icmp eq i64 %v14, 9218868437227405312
  call void @check(i1 %ok14, ptr @name14)
  %v15 = load i32, ptr getelementptr (i8, ptr @ints, i64 4)
  %ok15 = icmp eq i32 %v15, -2
  call void @check(i1 %ok15, ptr @name15)
  %v16 = load i32, ptr getelementptr (i8, ptr @ints, i64 12)
  %ok16 = icmp eq i32 %v16, 2147483647
  call void @check(i1 %ok16, ptr @name16)
  %v17 = load i32, ptr getelementptr (i8, ptr @ints, i64 16)
  %ok17 = icmp eq i32 %v17, 7
  call void @check(i1 %ok17, ptr @name17)
  %v18 = load i8, ptr @padded
  %ok18 = icmp eq i8 %v18, 1
  call void @check(i1 %ok18, ptr @name18)
  %v19 = load i32, ptr getelementptr (i8, ptr @padded, i64 4)
  %ok19 = icmp eq i32 %v19, 2
  call void @check(i1 %ok19, ptr @name19)
  %v20 = load i64, ptr getelementptr (i8, ptr @padded, i64 8)
  %ok20 = icmp eq i64 %v20, 4613937818241073152
  call void @check(i1 %ok20, ptr @name20)
  %v21 = load i16, ptr getelementptr (i8, ptr @padded, i64 16)
  %ok21 = icmp eq i16 %v21, 4
  call void @check(i1 %ok21, ptr @name21)
  %v22 = load i16, ptr getelementptr (i8, ptr @nested, i64 4)
  %ok22 = icmp eq i16 %v22, 30
  call void @check(i1 %ok22, ptr @name22)
  %v23 = load i32, ptr getelementptr (i8, ptr @nested, i64 12)
  %ok23 = icmp eq i32 %v23, 6
  call void @check(i1 %ok23, ptr @name23)
  %v24 = load i16, ptr getelementptr (i8, ptr @nested, i64 24)
  %ok24 = icmp eq i16 %v24, 8
  call void @check(i1 %ok24, ptr @name24)
  %v25 = load ptr, ptr getelementptr (i8, ptr @nested, i64 32)
  %ok25 = icmp eq ptr %v25, getelementptr (i8, ptr @ints, i64 8)
  call void @check(i1 %ok25, ptr @name25)
  %v26 = load i8, ptr @packed
  %ok26 = icmp eq i8 %v26, 9
  call void @check(i1 %ok26, ptr @name26)
  %v27 = load i32, ptr getelementptr (i8, ptr @packed, i64 1)
  %ok27 = icmp eq i32 %v27, 10
  call void @check(i1 %ok27, ptr @name27)
  %v28 = load i32, ptr getelementptr (i8, ptr @vector, i64 12)
  %ok28 = icmp eq i32 %v28, 14
  call void @check(i1 %ok28, ptr @name28)
  %v29 = load ptr, ptr @to_global
  %ok29 = icmp eq ptr %v29, @padded
  call void @check(i1 %ok29, ptr @name29)
  %v30 = load ptr, ptr @to_field
  %ok30 = icmp eq ptr %v30, getelementptr (i8, ptr @padded, i64 8)
  call void @check(i1 %ok30, ptr @name30)
  %v31 = load ptr, ptr @to_function
  %ok31 = icmp eq ptr %v31, @answer
  call void @check(i1 %ok31, ptr @name31)
  %v32 = load ptr, ptr @to_element
  %ok32 = icmp eq ptr %v32, getelementptr (i8, ptr @ints, i64 12)
  call void @check(i1 %ok32, ptr @name32)
  %v33 = load i32, ptr @weak
  %ok33 = icmp eq i32 %v33, 42
  call void @check(i1 %ok33, ptr @name33)
  %v34 = load i32, ptr @hidden
  %ok34 = icmp eq i32 %v34, 43
  call void @check(i1 %ok34, ptr @name34)
  %v35 = load i64, ptr @common
  %ok35 = icmp eq i64 %v35, 0
  call void @check(i1 %ok35, ptr @name35)
  %v36 = load i32, ptr @constructed
  %ok36 = icmp eq i32 %v36, 99
  call void @check(i1 %ok36, ptr @name36)
  %v37 = load i32, ptr @in_section
  %ok37 = icmp eq i32 %v37, 44
  call void @check(i1 %ok37, ptr @name37)
  %v38 = load i32, ptr @in_comdat
  %ok38 = icmp eq i32 %v38, 45
  call void @check(i1 %ok38, ptr @name38)
  %v39 = load i32, ptr @"quoted name"
  %ok39 = icmp eq i32 %v39, 46
  call void @check(i1 %ok39, ptr @name39)
  %v40 = load i32, ptr @float_bits
  %ok40 = icmp eq i32 %v40, 1065353216
  call void @check(i1 %ok40, ptr @name40)
  %v41 = load i32, ptr @extracted
  %ok41 = icmp eq i32 %v41, 49
  call void @check(i1 %ok41, ptr @name41)
  %unnamed = load ptr, ptr @to_unnamed
  %unnamed.value = load i32, ptr %unnamed
  %ok42 = icmp eq i32 %unnamed.value, 47
  call void @check(i1 %ok42, ptr @name42)
  %relative.value = load i32, ptr @relative
  %relative.offset = sext i32 %relative.value to i64
  %relative.target = getelementptr i8, ptr @relative, i64 %relative.offset
  %ok43 = icmp eq ptr %relative.target, @ints
  call void @check(i1 %ok43, ptr @name43)
  %string = load ptr, ptr @to_string
  %string.head = load i32, ptr %string
  %string.tail = getelementptr i8, ptr %string, i64 4
  %string.rest = load i16, ptr %string.tail
  %ok.head = icmp eq i32 %string.head, 1819043176
  %ok.rest = icmp eq i16 %string.rest, 111
  %ok44 = and i1 %ok.head, %ok.rest
  call void @check(i1 %ok44, ptr @name44)
  %function = load ptr, ptr @to_function
  %answer = call i32 %function()
  %ok45 = icmp eq i32 %answer, 42
  call void @check(i1 %ok45, ptr @name45)
  %failed = load i32, ptr @failures
  %all = icmp eq i32 %failed, 0
  br i1 %all, label %ok, label %done

ok:
  %puts = call i32 @puts(ptr @ok)
  br label %done

done:
  ret i32 %failed
}
