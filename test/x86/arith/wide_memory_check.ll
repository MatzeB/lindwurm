target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare i65 @load65(ptr)
declare void @store65(ptr, i65)
declare i65 @load65_volatile(ptr)
declare void @store65_volatile(ptr, i65)
declare i66 @load66(ptr)
declare void @store66(ptr, i66)
declare i67 @load67(ptr)
declare void @store67(ptr, i67)
declare i68 @load68(ptr)
declare void @store68(ptr, i68)
declare i69 @load69(ptr)
declare void @store69(ptr, i69)
declare i70 @load70(ptr)
declare void @store70(ptr, i70)
declare i71 @load71(ptr)
declare void @store71(ptr, i71)
declare i72 @load72(ptr)
declare void @store72(ptr, i72)
declare i73 @load73(ptr)
declare void @store73(ptr, i73)
declare i73 @load73_volatile(ptr)
declare void @store73_volatile(ptr, i73)
declare i74 @load74(ptr)
declare void @store74(ptr, i74)
declare i75 @load75(ptr)
declare void @store75(ptr, i75)
declare i76 @load76(ptr)
declare void @store76(ptr, i76)
declare i77 @load77(ptr)
declare void @store77(ptr, i77)
declare i78 @load78(ptr)
declare void @store78(ptr, i78)
declare i79 @load79(ptr)
declare void @store79(ptr, i79)
declare i80 @load80(ptr)
declare void @store80(ptr, i80)
declare i81 @load81(ptr)
declare void @store81(ptr, i81)
declare i81 @load81_volatile(ptr)
declare void @store81_volatile(ptr, i81)
declare i82 @load82(ptr)
declare void @store82(ptr, i82)
declare i83 @load83(ptr)
declare void @store83(ptr, i83)
declare i84 @load84(ptr)
declare void @store84(ptr, i84)
declare i85 @load85(ptr)
declare void @store85(ptr, i85)
declare i86 @load86(ptr)
declare void @store86(ptr, i86)
declare i87 @load87(ptr)
declare void @store87(ptr, i87)
declare i88 @load88(ptr)
declare void @store88(ptr, i88)
declare i89 @load89(ptr)
declare void @store89(ptr, i89)
declare i90 @load90(ptr)
declare void @store90(ptr, i90)
declare i91 @load91(ptr)
declare void @store91(ptr, i91)
declare i92 @load92(ptr)
declare void @store92(ptr, i92)
declare i93 @load93(ptr)
declare void @store93(ptr, i93)
declare i94 @load94(ptr)
declare void @store94(ptr, i94)
declare i95 @load95(ptr)
declare void @store95(ptr, i95)
declare i96 @load96(ptr)
declare void @store96(ptr, i96)
declare i96 @load96_volatile(ptr)
declare void @store96_volatile(ptr, i96)
declare i97 @load97(ptr)
declare void @store97(ptr, i97)
declare i98 @load98(ptr)
declare void @store98(ptr, i98)
declare i99 @load99(ptr)
declare void @store99(ptr, i99)
declare i100 @load100(ptr)
declare void @store100(ptr, i100)
declare i101 @load101(ptr)
declare void @store101(ptr, i101)
declare i102 @load102(ptr)
declare void @store102(ptr, i102)
declare i103 @load103(ptr)
declare void @store103(ptr, i103)
declare i104 @load104(ptr)
declare void @store104(ptr, i104)
declare i105 @load105(ptr)
declare void @store105(ptr, i105)
declare i106 @load106(ptr)
declare void @store106(ptr, i106)
declare i107 @load107(ptr)
declare void @store107(ptr, i107)
declare i108 @load108(ptr)
declare void @store108(ptr, i108)
declare i109 @load109(ptr)
declare void @store109(ptr, i109)
declare i110 @load110(ptr)
declare void @store110(ptr, i110)
declare i111 @load111(ptr)
declare void @store111(ptr, i111)
declare i112 @load112(ptr)
declare void @store112(ptr, i112)
declare i113 @load113(ptr)
declare void @store113(ptr, i113)
declare i113 @load113_volatile(ptr)
declare void @store113_volatile(ptr, i113)
declare i114 @load114(ptr)
declare void @store114(ptr, i114)
declare i115 @load115(ptr)
declare void @store115(ptr, i115)
declare i116 @load116(ptr)
declare void @store116(ptr, i116)
declare i117 @load117(ptr)
declare void @store117(ptr, i117)
declare i118 @load118(ptr)
declare void @store118(ptr, i118)
declare i119 @load119(ptr)
declare void @store119(ptr, i119)
declare i120 @load120(ptr)
declare void @store120(ptr, i120)
declare i121 @load121(ptr)
declare void @store121(ptr, i121)
declare i122 @load122(ptr)
declare void @store122(ptr, i122)
declare i123 @load123(ptr)
declare void @store123(ptr, i123)
declare i124 @load124(ptr)
declare void @store124(ptr, i124)
declare i125 @load125(ptr)
declare void @store125(ptr, i125)
declare i126 @load126(ptr)
declare void @store126(ptr, i126)
declare i127 @load127(ptr)
declare void @store127(ptr, i127)
declare i127 @load127_volatile(ptr)
declare void @store127_volatile(ptr, i127)
declare i128 @load128(ptr)
declare void @store128(ptr, i128)
declare i32 @puts(ptr)
declare ptr @mmap(ptr, i64, i32, i32, i32, i64)
declare i32 @mprotect(ptr, i64, i32)
declare i32 @munmap(ptr, i64)
@failures = internal global i32 0
@setup = private constant [6 x i8] c"setup\00"

define internal void @check(i1 %ok, ptr %name) {
  br i1 %ok, label %done, label %failed
failed:
  %ignored = call i32 @puts(ptr %name)
  %old = load i32, ptr @failures
  %new = add i32 %old, 1
  store i32 %new, ptr @failures
  br label %done
done:
  ret void
}

define internal void @fill(ptr %p, i64 %n) {
entry:
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %q = getelementptr i8, ptr %p, i64 %i
  store i8 -91, ptr %q
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, %n
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal i1 @bytes_equal(ptr %p, i64 %n, i64 %lo, i64 %hi, i8 %lastmask) {
entry:
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %advance]
  %q = getelementptr i8, ptr %p, i64 %i
  %got = load i8, ptr %q
  %low = icmp ult i64 %i, 8
  %word = select i1 %low, i64 %lo, i64 %hi
  %index = and i64 %i, 7
  %shift = shl i64 %index, 3
  %shifted = lshr i64 %word, %shift
  %want = trunc i64 %shifted to i8
  %next = add i64 %i, 1
  %last = icmp eq i64 %next, %n
  %mask = select i1 %last, i8 %lastmask, i8 -1
  %difference = xor i8 %got, %want
  %bits = and i8 %difference, %mask
  %ok = icmp eq i8 %bits, 0
  br i1 %ok, label %advance, label %failed
advance:
  br i1 %last, label %done, label %loop
failed:
  ret i1 false
done:
  ret i1 true
}
@load_name65 = private constant [8 x i8] c"load.65\00"
@store_name65 = private constant [9 x i8] c"store.65\00"

define internal void @case65(ptr %guard) {
  %p = getelementptr i8, ptr %guard, i64 -9
  %before = getelementptr i8, ptr %p, i64 -1
  call void @fill(ptr %before, i64 10)
  %loaded = call i65 @load65(ptr %p)
  %loadok = icmp eq i65 %loaded, 30382872591992202661
  call void @check(i1 %loadok, ptr @load_name65)
  call void @store65(ptr %p, i65 36811502618202616336)
  %bytes0 = call i1 @bytes_equal(ptr %p, i64 9, i64 18364758544493064720, i64 1, i8 1)
  %prior0 = load i8, ptr %before
  %priorok0 = icmp eq i8 %prior0, -91
  %storeok0 = and i1 %bytes0, %priorok0
  call void @check(i1 %storeok0, ptr @store_name65)
  call void @store65(ptr %p, i65 36893488147419103231)
  %bytes1 = call i1 @bytes_equal(ptr %p, i64 9, i64 18446744073709551615, i64 1, i8 1)
  %prior1 = load i8, ptr %before
  %priorok1 = icmp eq i8 %prior1, -91
  %storeok1 = and i1 %bytes1, %priorok1
  call void @check(i1 %storeok1, ptr @store_name65)
  ret void
}
@load_name65_volatile = private constant [17 x i8] c"load.65_volatile\00"
@store_name65_volatile = private constant [18 x i8] c"store.65_volatile\00"

define internal void @case65_volatile(ptr %guard) {
  %p = getelementptr i8, ptr %guard, i64 -9
  %before = getelementptr i8, ptr %p, i64 -1
  call void @fill(ptr %before, i64 10)
  %loaded = call i65 @load65_volatile(ptr %p)
  %loadok = icmp eq i65 %loaded, 30382872591992202661
  call void @check(i1 %loadok, ptr @load_name65_volatile)
  call void @store65_volatile(ptr %p, i65 36811502618202616336)
  %bytes0 = call i1 @bytes_equal(ptr %p, i64 9, i64 18364758544493064720, i64 1, i8 1)
  %prior0 = load i8, ptr %before
  %priorok0 = icmp eq i8 %prior0, -91
  %storeok0 = and i1 %bytes0, %priorok0
  call void @check(i1 %storeok0, ptr @store_name65_volatile)
  call void @store65_volatile(ptr %p, i65 36893488147419103231)
  %bytes1 = call i1 @bytes_equal(ptr %p, i64 9, i64 18446744073709551615, i64 1, i8 1)
  %prior1 = load i8, ptr %before
  %priorok1 = icmp eq i8 %prior1, -91
  %storeok1 = and i1 %bytes1, %priorok1
  call void @check(i1 %storeok1, ptr @store_name65_volatile)
  ret void
}
@load_name66 = private constant [8 x i8] c"load.66\00"
@store_name66 = private constant [9 x i8] c"store.66\00"

define internal void @case66(ptr %guard) {
  %p = getelementptr i8, ptr %guard, i64 -9
  %before = getelementptr i8, ptr %p, i64 -1
  call void @fill(ptr %before, i64 10)
  %loaded = call i66 @load66(ptr %p)
  %loadok = icmp eq i66 %loaded, 30382872591992202661
  call void @check(i1 %loadok, ptr @load_name66)
  call void @store66(ptr %p, i66 73704990765621719568)
  %bytes0 = call i1 @bytes_equal(ptr %p, i64 9, i64 18364758544493064720, i64 3, i8 3)
  %prior0 = load i8, ptr %before
  %priorok0 = icmp eq i8 %prior0, -91
  %storeok0 = and i1 %bytes0, %priorok0
  call void @check(i1 %storeok0, ptr @store_name66)
  call void @store66(ptr %p, i66 73786976294838206463)
  %bytes1 = call i1 @bytes_equal(ptr %p, i64 9, i64 18446744073709551615, i64 3, i8 3)
  %prior1 = load i8, ptr %before
  %priorok1 = icmp eq i8 %prior1, -91
  %storeok1 = and i1 %bytes1, %priorok1
  call void @check(i1 %storeok1, ptr @store_name66)
  ret void
}
@load_name67 = private constant [8 x i8] c"load.67\00"
@store_name67 = private constant [9 x i8] c"store.67\00"

define internal void @case67(ptr %guard) {
  %p = getelementptr i8, ptr %guard, i64 -9
  %before = getelementptr i8, ptr %p, i64 -1
  call void @fill(ptr %before, i64 10)
  %loaded = call i67 @load67(ptr %p)
  %loadok = icmp eq i67 %loaded, 104169848886830409125
  call void @check(i1 %loadok, ptr @load_name67)
  call void @store67(ptr %p, i67 147491967060459926032)
  %bytes0 = call i1 @bytes_equal(ptr %p, i64 9, i64 18364758544493064720, i64 7, i8 7)
  %prior0 = load i8, ptr %before
  %priorok0 = icmp eq i8 %prior0, -91
  %storeok0 = and i1 %bytes0, %priorok0
  call void @check(i1 %storeok0, ptr @store_name67)
  call void @store67(ptr %p, i67 147573952589676412927)
  %bytes1 = call i1 @bytes_equal(ptr %p, i64 9, i64 18446744073709551615, i64 7, i8 7)
  %prior1 = load i8, ptr %before
  %priorok1 = icmp eq i8 %prior1, -91
  %storeok1 = and i1 %bytes1, %priorok1
  call void @check(i1 %storeok1, ptr @store_name67)
  ret void
}
@load_name68 = private constant [8 x i8] c"load.68\00"
@store_name68 = private constant [9 x i8] c"store.68\00"

define internal void @case68(ptr %guard) {
  %p = getelementptr i8, ptr %guard, i64 -9
  %before = getelementptr i8, ptr %p, i64 -1
  call void @fill(ptr %before, i64 10)
  %loaded = call i68 @load68(ptr %p)
  %loadok = icmp eq i68 %loaded, 104169848886830409125
  call void @check(i1 %loadok, ptr @load_name68)
  call void @store68(ptr %p, i68 295065919650136338960)
  %bytes0 = call i1 @bytes_equal(ptr %p, i64 9, i64 18364758544493064720, i64 15, i8 15)
  %prior0 = load i8, ptr %before
  %priorok0 = icmp eq i8 %prior0, -91
  %storeok0 = and i1 %bytes0, %priorok0
  call void @check(i1 %storeok0, ptr @store_name68)
  call void @store68(ptr %p, i68 295147905179352825855)
  %bytes1 = call i1 @bytes_equal(ptr %p, i64 9, i64 18446744073709551615, i64 15, i8 15)
  %prior1 = load i8, ptr %before
  %priorok1 = icmp eq i8 %prior1, -91
  %storeok1 = and i1 %bytes1, %priorok1
  call void @check(i1 %storeok1, ptr @store_name68)
  ret void
}
@load_name69 = private constant [8 x i8] c"load.69\00"
@store_name69 = private constant [9 x i8] c"store.69\00"

define internal void @case69(ptr %guard) {
  %p = getelementptr i8, ptr %guard, i64 -9
  %before = getelementptr i8, ptr %p, i64 -1
  call void @fill(ptr %before, i64 10)
  %loaded = call i69 @load69(ptr %p)
  %loadok = icmp eq i69 %loaded, 104169848886830409125
  call void @check(i1 %loadok, ptr @load_name69)
  call void @store69(ptr %p, i69 295065919650136338960)
  %bytes0 = call i1 @bytes_equal(ptr %p, i64 9, i64 18364758544493064720, i64 15, i8 31)
  %prior0 = load i8, ptr %before
  %priorok0 = icmp eq i8 %prior0, -91
  %storeok0 = and i1 %bytes0, %priorok0
  call void @check(i1 %storeok0, ptr @store_name69)
  call void @store69(ptr %p, i69 590295810358705651711)
  %bytes1 = call i1 @bytes_equal(ptr %p, i64 9, i64 18446744073709551615, i64 31, i8 31)
  %prior1 = load i8, ptr %before
  %priorok1 = icmp eq i8 %prior1, -91
  %storeok1 = and i1 %bytes1, %priorok1
  call void @check(i1 %storeok1, ptr @store_name69)
  ret void
}
@load_name70 = private constant [8 x i8] c"load.70\00"
@store_name70 = private constant [9 x i8] c"store.70\00"

define internal void @case70(ptr %guard) {
  %p = getelementptr i8, ptr %guard, i64 -9
  %before = getelementptr i8, ptr %p, i64 -1
  call void @fill(ptr %before, i64 10)
  %loaded = call i70 @load70(ptr %p)
  %loadok = icmp eq i70 %loaded, 694465659245536060837
  call void @check(i1 %loadok, ptr @load_name70)
  call void @store70(ptr %p, i70 885361730008841990672)
  %bytes0 = call i1 @bytes_equal(ptr %p, i64 9, i64 18364758544493064720, i64 47, i8 63)
  %prior0 = load i8, ptr %before
  %priorok0 = icmp eq i8 %prior0, -91
  %storeok0 = and i1 %bytes0, %priorok0
  call void @check(i1 %storeok0, ptr @store_name70)
  call void @store70(ptr %p, i70 1180591620717411303423)
  %bytes1 = call i1 @bytes_equal(ptr %p, i64 9, i64 18446744073709551615, i64 63, i8 63)
  %prior1 = load i8, ptr %before
  %priorok1 = icmp eq i8 %prior1, -91
  %storeok1 = and i1 %bytes1, %priorok1
  call void @check(i1 %storeok1, ptr @store_name70)
  ret void
}
@load_name71 = private constant [8 x i8] c"load.71\00"
@store_name71 = private constant [9 x i8] c"store.71\00"

define internal void @case71(ptr %guard) {
  %p = getelementptr i8, ptr %guard, i64 -9
  %before = getelementptr i8, ptr %p, i64 -1
  call void @fill(ptr %before, i64 10)
  %loaded = call i71 @load71(ptr %p)
  %loadok = icmp eq i71 %loaded, 694465659245536060837
  call void @check(i1 %loadok, ptr @load_name71)
  call void @store71(ptr %p, i71 2065953350726253294096)
  %bytes0 = call i1 @bytes_equal(ptr %p, i64 9, i64 18364758544493064720, i64 111, i8 127)
  %prior0 = load i8, ptr %before
  %priorok0 = icmp eq i8 %prior0, -91
  %storeok0 = and i1 %bytes0, %priorok0
  call void @check(i1 %storeok0, ptr @store_name71)
  call void @store71(ptr %p, i71 2361183241434822606847)
  %bytes1 = call i1 @bytes_equal(ptr %p, i64 9, i64 18446744073709551615, i64 127, i8 127)
  %prior1 = load i8, ptr %before
  %priorok1 = icmp eq i8 %prior1, -91
  %storeok1 = and i1 %bytes1, %priorok1
  call void @check(i1 %storeok1, ptr @store_name71)
  ret void
}
@load_name72 = private constant [8 x i8] c"load.72\00"
@store_name72 = private constant [9 x i8] c"store.72\00"

define internal void @case72(ptr %guard) {
  %p = getelementptr i8, ptr %guard, i64 -9
  %before = getelementptr i8, ptr %p, i64 -1
  call void @fill(ptr %before, i64 10)
  %loaded = call i72 @load72(ptr %p)
  %loadok = icmp eq i72 %loaded, 3055648900680358667685
  call void @check(i1 %loadok, ptr @load_name72)
  call void @store72(ptr %p, i72 4427136592161075900944)
  %bytes0 = call i1 @bytes_equal(ptr %p, i64 9, i64 18364758544493064720, i64 239, i8 255)
  %prior0 = load i8, ptr %before
  %priorok0 = icmp eq i8 %prior0, -91
  %storeok0 = and i1 %bytes0, %priorok0
  call void @check(i1 %storeok0, ptr @store_name72)
  call void @store72(ptr %p, i72 4722366482869645213695)
  %bytes1 = call i1 @bytes_equal(ptr %p, i64 9, i64 18446744073709551615, i64 255, i8 255)
  %prior1 = load i8, ptr %before
  %priorok1 = icmp eq i8 %prior1, -91
  %storeok1 = and i1 %bytes1, %priorok1
  call void @check(i1 %storeok1, ptr @store_name72)
  ret void
}
@load_name73 = private constant [8 x i8] c"load.73\00"
@store_name73 = private constant [9 x i8] c"store.73\00"

define internal void @case73(ptr %guard) {
  %p = getelementptr i8, ptr %guard, i64 -10
  %before = getelementptr i8, ptr %p, i64 -1
  call void @fill(ptr %before, i64 11)
  %loaded = call i73 @load73(ptr %p)
  %loadok = icmp eq i73 %loaded, 7778015383550003881381
  call void @check(i1 %loadok, ptr @load_name73)
  call void @store73(ptr %p, i73 9149503075030721114640)
  %bytes0 = call i1 @bytes_equal(ptr %p, i64 10, i64 18364758544493064720, i64 495, i8 1)
  %prior0 = load i8, ptr %before
  %priorok0 = icmp eq i8 %prior0, -91
  %storeok0 = and i1 %bytes0, %priorok0
  call void @check(i1 %storeok0, ptr @store_name73)
  call void @store73(ptr %p, i73 9444732965739290427391)
  %bytes1 = call i1 @bytes_equal(ptr %p, i64 10, i64 18446744073709551615, i64 511, i8 1)
  %prior1 = load i8, ptr %before
  %priorok1 = icmp eq i8 %prior1, -91
  %storeok1 = and i1 %bytes1, %priorok1
  call void @check(i1 %storeok1, ptr @store_name73)
  ret void
}
@load_name73_volatile = private constant [17 x i8] c"load.73_volatile\00"
@store_name73_volatile = private constant [18 x i8] c"store.73_volatile\00"

define internal void @case73_volatile(ptr %guard) {
  %p = getelementptr i8, ptr %guard, i64 -10
  %before = getelementptr i8, ptr %p, i64 -1
  call void @fill(ptr %before, i64 11)
  %loaded = call i73 @load73_volatile(ptr %p)
  %loadok = icmp eq i73 %loaded, 7778015383550003881381
  call void @check(i1 %loadok, ptr @load_name73_volatile)
  call void @store73_volatile(ptr %p, i73 9149503075030721114640)
  %bytes0 = call i1 @bytes_equal(ptr %p, i64 10, i64 18364758544493064720, i64 495, i8 1)
  %prior0 = load i8, ptr %before
  %priorok0 = icmp eq i8 %prior0, -91
  %storeok0 = and i1 %bytes0, %priorok0
  call void @check(i1 %storeok0, ptr @store_name73_volatile)
  call void @store73_volatile(ptr %p, i73 9444732965739290427391)
  %bytes1 = call i1 @bytes_equal(ptr %p, i64 10, i64 18446744073709551615, i64 511, i8 1)
  %prior1 = load i8, ptr %before
  %priorok1 = icmp eq i8 %prior1, -91
  %storeok1 = and i1 %bytes1, %priorok1
  call void @check(i1 %storeok1, ptr @store_name73_volatile)
  ret void
}
@load_name74 = private constant [8 x i8] c"load.74\00"
@store_name74 = private constant [9 x i8] c"store.74\00"

define internal void @case74(ptr %guard) {
  %p = getelementptr i8, ptr %guard, i64 -10
  %before = getelementptr i8, ptr %p, i64 -1
  call void @fill(ptr %before, i64 11)
  %loaded = call i74 @load74(ptr %p)
  %loadok = icmp eq i74 %loaded, 7778015383550003881381
  call void @check(i1 %loadok, ptr @load_name74)
  call void @store74(ptr %p, i74 9149503075030721114640)
  %bytes0 = call i1 @bytes_equal(ptr %p, i64 10, i64 18364758544493064720, i64 495, i8 3)
  %prior0 = load i8, ptr %before
  %priorok0 = icmp eq i8 %prior0, -91
  %storeok0 = and i1 %bytes0, %priorok0
  call void @check(i1 %storeok0, ptr @store_name74)
  call void @store74(ptr %p, i74 18889465931478580854783)
  %bytes1 = call i1 @bytes_equal(ptr %p, i64 10, i64 18446744073709551615, i64 1023, i8 3)
  %prior1 = load i8, ptr %before
  %priorok1 = icmp eq i8 %prior1, -91
  %storeok1 = and i1 %bytes1, %priorok1
  call void @check(i1 %storeok1, ptr @store_name74)
  ret void
}
@load_name75 = private constant [8 x i8] c"load.75\00"
@store_name75 = private constant [9 x i8] c"store.75\00"

define internal void @case75(ptr %guard) {
  %p = getelementptr i8, ptr %guard, i64 -10
  %before = getelementptr i8, ptr %p, i64 -1
  call void @fill(ptr %before, i64 11)
  %loaded = call i75 @load75(ptr %p)
  %loadok = icmp eq i75 %loaded, 26667481315028584736165
  call void @check(i1 %loadok, ptr @load_name75)
  call void @store75(ptr %p, i75 28038969006509301969424)
  %bytes0 = call i1 @bytes_equal(ptr %p, i64 10, i64 18364758544493064720, i64 1519, i8 7)
  %prior0 = load i8, ptr %before
  %priorok0 = icmp eq i8 %prior0, -91
  %storeok0 = and i1 %bytes0, %priorok0
  call void @check(i1 %storeok0, ptr @store_name75)
  call void @store75(ptr %p, i75 37778931862957161709567)
  %bytes1 = call i1 @bytes_equal(ptr %p, i64 10, i64 18446744073709551615, i64 2047, i8 7)
  %prior1 = load i8, ptr %before
  %priorok1 = icmp eq i8 %prior1, -91
  %storeok1 = and i1 %bytes1, %priorok1
  call void @check(i1 %storeok1, ptr @store_name75)
  ret void
}
@load_name76 = private constant [8 x i8] c"load.76\00"
@store_name76 = private constant [9 x i8] c"store.76\00"

define internal void @case76(ptr %guard) {
  %p = getelementptr i8, ptr %guard, i64 -10
  %before = getelementptr i8, ptr %p, i64 -1
  call void @fill(ptr %before, i64 11)
  %loaded = call i76 @load76(ptr %p)
  %loadok = icmp eq i76 %loaded, 26667481315028584736165
  call void @check(i1 %loadok, ptr @load_name76)
  call void @store76(ptr %p, i76 65817900869466463678992)
  %bytes0 = call i1 @bytes_equal(ptr %p, i64 10, i64 18364758544493064720, i64 3567, i8 15)
  %prior0 = load i8, ptr %before
  %priorok0 = icmp eq i8 %prior0, -91
  %storeok0 = and i1 %bytes0, %priorok0
  call void @check(i1 %storeok0, ptr @store_name76)
  call void @store76(ptr %p, i76 75557863725914323419135)
  %bytes1 = call i1 @bytes_equal(ptr %p, i64 10, i64 18446744073709551615, i64 4095, i8 15)
  %prior1 = load i8, ptr %before
  %priorok1 = icmp eq i8 %prior1, -91
  %storeok1 = and i1 %bytes1, %priorok1
  call void @check(i1 %storeok1, ptr @store_name76)
  ret void
}
@load_name77 = private constant [8 x i8] c"load.77\00"
@store_name77 = private constant [9 x i8] c"store.77\00"

define internal void @case77(ptr %guard) {
  %p = getelementptr i8, ptr %guard, i64 -10
  %before = getelementptr i8, ptr %p, i64 -1
  call void @fill(ptr %before, i64 11)
  %loaded = call i77 @load77(ptr %p)
  %loadok = icmp eq i77 %loaded, 26667481315028584736165
  call void @check(i1 %loadok, ptr @load_name77)
  call void @store77(ptr %p, i77 65817900869466463678992)
  %bytes0 = call i1 @bytes_equal(ptr %p, i64 10, i64 18364758544493064720, i64 3567, i8 31)
  %prior0 = load i8, ptr %before
  %priorok0 = icmp eq i8 %prior0, -91
  %storeok0 = and i1 %bytes0, %priorok0
  call void @check(i1 %storeok0, ptr @store_name77)
  call void @store77(ptr %p, i77 151115727451828646838271)
  %bytes1 = call i1 @bytes_equal(ptr %p, i64 10, i64 18446744073709551615, i64 8191, i8 31)
  %prior1 = load i8, ptr %before
  %priorok1 = icmp eq i8 %prior1, -91
  %storeok1 = and i1 %bytes1, %priorok1
  call void @check(i1 %storeok1, ptr @store_name77)
  ret void
}
@load_name78 = private constant [8 x i8] c"load.78\00"
@store_name78 = private constant [9 x i8] c"store.78\00"

define internal void @case78(ptr %guard) {
  %p = getelementptr i8, ptr %guard, i64 -10
  %before = getelementptr i8, ptr %p, i64 -1
  call void @fill(ptr %before, i64 11)
  %loaded = call i78 @load78(ptr %p)
  %loadok = icmp eq i78 %loaded, 177783208766857231574437
  call void @check(i1 %loadok, ptr @load_name78)
  call void @store78(ptr %p, i78 65817900869466463678992)
  %bytes0 = call i1 @bytes_equal(ptr %p, i64 10, i64 18364758544493064720, i64 3567, i8 63)
  %prior0 = load i8, ptr %before
  %priorok0 = icmp eq i8 %prior0, -91
  %storeok0 = and i1 %bytes0, %priorok0
  call void @check(i1 %storeok0, ptr @store_name78)
  call void @store78(ptr %p, i78 302231454903657293676543)
  %bytes1 = call i1 @bytes_equal(ptr %p, i64 10, i64 18446744073709551615, i64 16383, i8 63)
  %prior1 = load i8, ptr %before
  %priorok1 = icmp eq i8 %prior1, -91
  %storeok1 = and i1 %bytes1, %priorok1
  call void @check(i1 %storeok1, ptr @store_name78)
  ret void
}
@load_name79 = private constant [8 x i8] c"load.79\00"
@store_name79 = private constant [9 x i8] c"store.79\00"

define internal void @case79(ptr %guard) {
  %p = getelementptr i8, ptr %guard, i64 -10
  %before = getelementptr i8, ptr %p, i64 -1
  call void @fill(ptr %before, i64 11)
  %loaded = call i79 @load79(ptr %p)
  %loadok = icmp eq i79 %loaded, 177783208766857231574437
  call void @check(i1 %loadok, ptr @load_name79)
  call void @store79(ptr %p, i79 368049355773123757355536)
  %bytes0 = call i1 @bytes_equal(ptr %p, i64 10, i64 18364758544493064720, i64 19951, i8 127)
  %prior0 = load i8, ptr %before
  %priorok0 = icmp eq i8 %prior0, -91
  %storeok0 = and i1 %bytes0, %priorok0
  call void @check(i1 %storeok0, ptr @store_name79)
  call void @store79(ptr %p, i79 604462909807314587353087)
  %bytes1 = call i1 @bytes_equal(ptr %p, i64 10, i64 18446744073709551615, i64 32767, i8 127)
  %prior1 = load i8, ptr %before
  %priorok1 = icmp eq i8 %prior1, -91
  %storeok1 = and i1 %bytes1, %priorok1
  call void @check(i1 %storeok1, ptr @store_name79)
  ret void
}
@load_name80 = private constant [8 x i8] c"load.80\00"
@store_name80 = private constant [9 x i8] c"store.80\00"

define internal void @case80(ptr %guard) {
  %p = getelementptr i8, ptr %guard, i64 -10
  %before = getelementptr i8, ptr %p, i64 -1
  call void @fill(ptr %before, i64 11)
  %loaded = call i80 @load80(ptr %p)
  %loadok = icmp eq i80 %loaded, 782246118574171818927525
  call void @check(i1 %loadok, ptr @load_name80)
  call void @store80(ptr %p, i80 972512265580438344708624)
  %bytes0 = call i1 @bytes_equal(ptr %p, i64 10, i64 18364758544493064720, i64 52719, i8 255)
  %prior0 = load i8, ptr %before
  %priorok0 = icmp eq i8 %prior0, -91
  %storeok0 = and i1 %bytes0, %priorok0
  call void @check(i1 %storeok0, ptr @store_name80)
  call void @store80(ptr %p, i80 1208925819614629174706175)
  %bytes1 = call i1 @bytes_equal(ptr %p, i64 10, i64 18446744073709551615, i64 65535, i8 255)
  %prior1 = load i8, ptr %before
  %priorok1 = icmp eq i8 %prior1, -91
  %storeok1 = and i1 %bytes1, %priorok1
  call void @check(i1 %storeok1, ptr @store_name80)
  ret void
}
@load_name81 = private constant [8 x i8] c"load.81\00"
@store_name81 = private constant [9 x i8] c"store.81\00"

define internal void @case81(ptr %guard) {
  %p = getelementptr i8, ptr %guard, i64 -11
  %before = getelementptr i8, ptr %p, i64 -1
  call void @fill(ptr %before, i64 12)
  %loaded = call i81 @load81(ptr %p)
  %loadok = icmp eq i81 %loaded, 1991171938188800993633701
  call void @check(i1 %loadok, ptr @load_name81)
  call void @store81(ptr %p, i81 2181438085195067519414800)
  %bytes0 = call i1 @bytes_equal(ptr %p, i64 11, i64 18364758544493064720, i64 118255, i8 1)
  %prior0 = load i8, ptr %before
  %priorok0 = icmp eq i8 %prior0, -91
  %storeok0 = and i1 %bytes0, %priorok0
  call void @check(i1 %storeok0, ptr @store_name81)
  call void @store81(ptr %p, i81 2417851639229258349412351)
  %bytes1 = call i1 @bytes_equal(ptr %p, i64 11, i64 18446744073709551615, i64 131071, i8 1)
  %prior1 = load i8, ptr %before
  %priorok1 = icmp eq i8 %prior1, -91
  %storeok1 = and i1 %bytes1, %priorok1
  call void @check(i1 %storeok1, ptr @store_name81)
  ret void
}
@load_name81_volatile = private constant [17 x i8] c"load.81_volatile\00"
@store_name81_volatile = private constant [18 x i8] c"store.81_volatile\00"

define internal void @case81_volatile(ptr %guard) {
  %p = getelementptr i8, ptr %guard, i64 -11
  %before = getelementptr i8, ptr %p, i64 -1
  call void @fill(ptr %before, i64 12)
  %loaded = call i81 @load81_volatile(ptr %p)
  %loadok = icmp eq i81 %loaded, 1991171938188800993633701
  call void @check(i1 %loadok, ptr @load_name81_volatile)
  call void @store81_volatile(ptr %p, i81 2181438085195067519414800)
  %bytes0 = call i1 @bytes_equal(ptr %p, i64 11, i64 18364758544493064720, i64 118255, i8 1)
  %prior0 = load i8, ptr %before
  %priorok0 = icmp eq i8 %prior0, -91
  %storeok0 = and i1 %bytes0, %priorok0
  call void @check(i1 %storeok0, ptr @store_name81_volatile)
  call void @store81_volatile(ptr %p, i81 2417851639229258349412351)
  %bytes1 = call i1 @bytes_equal(ptr %p, i64 11, i64 18446744073709551615, i64 131071, i8 1)
  %prior1 = load i8, ptr %before
  %priorok1 = icmp eq i8 %prior1, -91
  %storeok1 = and i1 %bytes1, %priorok1
  call void @check(i1 %storeok1, ptr @store_name81_volatile)
  ret void
}
@load_name82 = private constant [8 x i8] c"load.82\00"
@store_name82 = private constant [9 x i8] c"store.82\00"

define internal void @case82(ptr %guard) {
  %p = getelementptr i8, ptr %guard, i64 -11
  %before = getelementptr i8, ptr %p, i64 -1
  call void @fill(ptr %before, i64 12)
  %loaded = call i82 @load82(ptr %p)
  %loadok = icmp eq i82 %loaded, 1991171938188800993633701
  call void @check(i1 %loadok, ptr @load_name82)
  call void @store82(ptr %p, i82 4599289724424325868827152)
  %bytes0 = call i1 @bytes_equal(ptr %p, i64 11, i64 18364758544493064720, i64 249327, i8 3)
  %prior0 = load i8, ptr %before
  %priorok0 = icmp eq i8 %prior0, -91
  %storeok0 = and i1 %bytes0, %priorok0
  call void @check(i1 %storeok0, ptr @store_name82)
  call void @store82(ptr %p, i82 4835703278458516698824703)
  %bytes1 = call i1 @bytes_equal(ptr %p, i64 11, i64 18446744073709551615, i64 262143, i8 3)
  %prior1 = load i8, ptr %before
  %priorok1 = icmp eq i8 %prior1, -91
  %storeok1 = and i1 %bytes1, %priorok1
  call void @check(i1 %storeok1, ptr @store_name82)
  ret void
}
@load_name83 = private constant [8 x i8] c"load.83\00"
@store_name83 = private constant [9 x i8] c"store.83\00"

define internal void @case83(ptr %guard) {
  %p = getelementptr i8, ptr %guard, i64 -11
  %before = getelementptr i8, ptr %p, i64 -1
  call void @fill(ptr %before, i64 12)
  %loaded = call i83 @load83(ptr %p)
  %loadok = icmp eq i83 %loaded, 6826875216647317692458405
  call void @check(i1 %loadok, ptr @load_name83)
  call void @store83(ptr %p, i83 4599289724424325868827152)
  %bytes0 = call i1 @bytes_equal(ptr %p, i64 11, i64 18364758544493064720, i64 249327, i8 7)
  %prior0 = load i8, ptr %before
  %priorok0 = icmp eq i8 %prior0, -91
  %storeok0 = and i1 %bytes0, %priorok0
  call void @check(i1 %storeok0, ptr @store_name83)
  call void @store83(ptr %p, i83 9671406556917033397649407)
  %bytes1 = call i1 @bytes_equal(ptr %p, i64 11, i64 18446744073709551615, i64 524287, i8 7)
  %prior1 = load i8, ptr %before
  %priorok1 = icmp eq i8 %prior1, -91
  %storeok1 = and i1 %bytes1, %priorok1
  call void @check(i1 %storeok1, ptr @store_name83)
  ret void
}
@load_name84 = private constant [8 x i8] c"load.84\00"
@store_name84 = private constant [9 x i8] c"store.84\00"

define internal void @case84(ptr %guard) {
  %p = getelementptr i8, ptr %guard, i64 -11
  %before = getelementptr i8, ptr %p, i64 -1
  call void @fill(ptr %before, i64 12)
  %loaded = call i84 @load84(ptr %p)
  %loadok = icmp eq i84 %loaded, 6826875216647317692458405
  call void @check(i1 %loadok, ptr @load_name84)
  call void @store84(ptr %p, i84 14270696281341359266476560)
  %bytes0 = call i1 @bytes_equal(ptr %p, i64 11, i64 18364758544493064720, i64 773615, i8 15)
  %prior0 = load i8, ptr %before
  %priorok0 = icmp eq i8 %prior0, -91
  %storeok0 = and i1 %bytes0, %priorok0
  call void @check(i1 %storeok0, ptr @store_name84)
  call void @store84(ptr %p, i84 19342813113834066795298815)
  %bytes1 = call i1 @bytes_equal(ptr %p, i64 11, i64 18446744073709551615, i64 1048575, i8 15)
  %prior1 = load i8, ptr %before
  %priorok1 = icmp eq i8 %prior1, -91
  %storeok1 = and i1 %bytes1, %priorok1
  call void @check(i1 %storeok1, ptr @store_name84)
  ret void
}
@load_name85 = private constant [8 x i8] c"load.85\00"
@store_name85 = private constant [9 x i8] c"store.85\00"

define internal void @case85(ptr %guard) {
  %p = getelementptr i8, ptr %guard, i64 -11
  %before = getelementptr i8, ptr %p, i64 -1
  call void @fill(ptr %before, i64 12)
  %loaded = call i85 @load85(ptr %p)
  %loadok = icmp eq i85 %loaded, 6826875216647317692458405
  call void @check(i1 %loadok, ptr @load_name85)
  call void @store85(ptr %p, i85 14270696281341359266476560)
  %bytes0 = call i1 @bytes_equal(ptr %p, i64 11, i64 18364758544493064720, i64 773615, i8 31)
  %prior0 = load i8, ptr %before
  %priorok0 = icmp eq i8 %prior0, -91
  %storeok0 = and i1 %bytes0, %priorok0
  call void @check(i1 %storeok0, ptr @store_name85)
  call void @store85(ptr %p, i85 38685626227668133590597631)
  %bytes1 = call i1 @bytes_equal(ptr %p, i64 11, i64 18446744073709551615, i64 2097151, i8 31)
  %prior1 = load i8, ptr %before
  %priorok1 = icmp eq i8 %prior1, -91
  %storeok1 = and i1 %bytes1, %priorok1
  call void @check(i1 %storeok1, ptr @store_name85)
  ret void
}
@load_name86 = private constant [8 x i8] c"load.86\00"
@store_name86 = private constant [9 x i8] c"store.86\00"

define internal void @case86(ptr %guard) {
  %p = getelementptr i8, ptr %guard, i64 -11
  %before = getelementptr i8, ptr %p, i64 -1
  call void @fill(ptr %before, i64 12)
  %loaded = call i86 @load86(ptr %p)
  %loadok = icmp eq i86 %loaded, 45512501444315451283056037
  call void @check(i1 %loadok, ptr @load_name86)
  call void @store86(ptr %p, i86 52956322509009492857074192)
  %bytes0 = call i1 @bytes_equal(ptr %p, i64 11, i64 18364758544493064720, i64 2870767, i8 63)
  %prior0 = load i8, ptr %before
  %priorok0 = icmp eq i8 %prior0, -91
  %storeok0 = and i1 %bytes0, %priorok0
  call void @check(i1 %storeok0, ptr @store_name86)
  call void @store86(ptr %p, i86 77371252455336267181195263)
  %bytes1 = call i1 @bytes_equal(ptr %p, i64 11, i64 18446744073709551615, i64 4194303, i8 63)
  %prior1 = load i8, ptr %before
  %priorok1 = icmp eq i8 %prior1, -91
  %storeok1 = and i1 %bytes1, %priorok1
  call void @check(i1 %storeok1, ptr @store_name86)
  ret void
}
@load_name87 = private constant [8 x i8] c"load.87\00"
@store_name87 = private constant [9 x i8] c"store.87\00"

define internal void @case87(ptr %guard) {
  %p = getelementptr i8, ptr %guard, i64 -11
  %before = getelementptr i8, ptr %p, i64 -1
  call void @fill(ptr %before, i64 12)
  %loaded = call i87 @load87(ptr %p)
  %loadok = icmp eq i87 %loaded, 45512501444315451283056037
  call void @check(i1 %loadok, ptr @load_name87)
  call void @store87(ptr %p, i87 52956322509009492857074192)
  %bytes0 = call i1 @bytes_equal(ptr %p, i64 11, i64 18364758544493064720, i64 2870767, i8 127)
  %prior0 = load i8, ptr %before
  %priorok0 = icmp eq i8 %prior0, -91
  %storeok0 = and i1 %bytes0, %priorok0
  call void @check(i1 %storeok0, ptr @store_name87)
  call void @store87(ptr %p, i87 154742504910672534362390527)
  %bytes1 = call i1 @bytes_equal(ptr %p, i64 11, i64 18446744073709551615, i64 8388607, i8 127)
  %prior1 = load i8, ptr %before
  %priorok1 = icmp eq i8 %prior1, -91
  %storeok1 = and i1 %bytes1, %priorok1
  call void @check(i1 %storeok1, ptr @store_name87)
  ret void
}
@load_name88 = private constant [8 x i8] c"load.88\00"
@store_name88 = private constant [9 x i8] c"store.88\00"

define internal void @case88(ptr %guard) {
  %p = getelementptr i8, ptr %guard, i64 -11
  %before = getelementptr i8, ptr %p, i64 -1
  call void @fill(ptr %before, i64 12)
  %loaded = call i88 @load88(ptr %p)
  %loadok = icmp eq i88 %loaded, 200255006354987985645446565
  call void @check(i1 %loadok, ptr @load_name88)
  call void @store88(ptr %p, i88 207698827419682027219464720)
  %bytes0 = call i1 @bytes_equal(ptr %p, i64 11, i64 18364758544493064720, i64 11259375, i8 255)
  %prior0 = load i8, ptr %before
  %priorok0 = icmp eq i8 %prior0, -91
  %storeok0 = and i1 %bytes0, %priorok0
  call void @check(i1 %storeok0, ptr @store_name88)
  call void @store88(ptr %p, i88 309485009821345068724781055)
  %bytes1 = call i1 @bytes_equal(ptr %p, i64 11, i64 18446744073709551615, i64 16777215, i8 255)
  %prior1 = load i8, ptr %before
  %priorok1 = icmp eq i8 %prior1, -91
  %storeok1 = and i1 %bytes1, %priorok1
  call void @check(i1 %storeok1, ptr @store_name88)
  ret void
}
@load_name89 = private constant [8 x i8] c"load.89\00"
@store_name89 = private constant [9 x i8] c"store.89\00"

define internal void @case89(ptr %guard) {
  %p = getelementptr i8, ptr %guard, i64 -12
  %before = getelementptr i8, ptr %p, i64 -1
  call void @fill(ptr %before, i64 13)
  %loaded = call i89 @load89(ptr %p)
  %loadok = icmp eq i89 %loaded, 509740016176333054370227621
  call void @check(i1 %loadok, ptr @load_name89)
  call void @store89(ptr %p, i89 517183837241027095944245776)
  %bytes0 = call i1 @bytes_equal(ptr %p, i64 12, i64 18364758544493064720, i64 28036591, i8 1)
  %prior0 = load i8, ptr %before
  %priorok0 = icmp eq i8 %prior0, -91
  %storeok0 = and i1 %bytes0, %priorok0
  call void @check(i1 %storeok0, ptr @store_name89)
  call void @store89(ptr %p, i89 618970019642690137449562111)
  %bytes1 = call i1 @bytes_equal(ptr %p, i64 12, i64 18446744073709551615, i64 33554431, i8 1)
  %prior1 = load i8, ptr %before
  %priorok1 = icmp eq i8 %prior1, -91
  %storeok1 = and i1 %bytes1, %priorok1
  call void @check(i1 %storeok1, ptr @store_name89)
  ret void
}
@load_name90 = private constant [8 x i8] c"load.90\00"
@store_name90 = private constant [9 x i8] c"store.90\00"

define internal void @case90(ptr %guard) {
  %p = getelementptr i8, ptr %guard, i64 -12
  %before = getelementptr i8, ptr %p, i64 -1
  call void @fill(ptr %before, i64 13)
  %loaded = call i90 @load90(ptr %p)
  %loadok = icmp eq i90 %loaded, 509740016176333054370227621
  call void @check(i1 %loadok, ptr @load_name90)
  call void @store90(ptr %p, i90 517183837241027095944245776)
  %bytes0 = call i1 @bytes_equal(ptr %p, i64 12, i64 18364758544493064720, i64 28036591, i8 3)
  %prior0 = load i8, ptr %before
  %priorok0 = icmp eq i8 %prior0, -91
  %storeok0 = and i1 %bytes0, %priorok0
  call void @check(i1 %storeok0, ptr @store_name90)
  call void @store90(ptr %p, i90 1237940039285380274899124223)
  %bytes1 = call i1 @bytes_equal(ptr %p, i64 12, i64 18446744073709551615, i64 67108863, i8 3)
  %prior1 = load i8, ptr %before
  %priorok1 = icmp eq i8 %prior1, -91
  %storeok1 = and i1 %bytes1, %priorok1
  call void @check(i1 %storeok1, ptr @store_name90)
  ret void
}
@load_name91 = private constant [8 x i8] c"load.91\00"
@store_name91 = private constant [9 x i8] c"store.91\00"

define internal void @case91(ptr %guard) {
  %p = getelementptr i8, ptr %guard, i64 -12
  %before = getelementptr i8, ptr %p, i64 -1
  call void @fill(ptr %before, i64 13)
  %loaded = call i91 @load91(ptr %p)
  %loadok = icmp eq i91 %loaded, 1747680055461713329269351845
  call void @check(i1 %loadok, ptr @load_name91)
  call void @store91(ptr %p, i91 517183837241027095944245776)
  %bytes0 = call i1 @bytes_equal(ptr %p, i64 12, i64 18364758544493064720, i64 28036591, i8 7)
  %prior0 = load i8, ptr %before
  %priorok0 = icmp eq i8 %prior0, -91
  %storeok0 = and i1 %bytes0, %priorok0
  call void @check(i1 %storeok0, ptr @store_name91)
  call void @store91(ptr %p, i91 2475880078570760549798248447)
  %bytes1 = call i1 @bytes_equal(ptr %p, i64 12, i64 18446744073709551615, i64 134217727, i8 7)
  %prior1 = load i8, ptr %before
  %priorok1 = icmp eq i8 %prior1, -91
  %storeok1 = and i1 %bytes1, %priorok1
  call void @check(i1 %storeok1, ptr @store_name91)
  ret void
}
@load_name92 = private constant [8 x i8] c"load.92\00"
@store_name92 = private constant [9 x i8] c"store.92\00"

define internal void @case92(ptr %guard) {
  %p = getelementptr i8, ptr %guard, i64 -12
  %before = getelementptr i8, ptr %p, i64 -1
  call void @fill(ptr %before, i64 13)
  %loaded = call i92 @load92(ptr %p)
  %loadok = icmp eq i92 %loaded, 1747680055461713329269351845
  call void @check(i1 %loadok, ptr @load_name92)
  call void @store92(ptr %p, i92 2993063915811787645742494224)
  %bytes0 = call i1 @bytes_equal(ptr %p, i64 12, i64 18364758544493064720, i64 162254319, i8 15)
  %prior0 = load i8, ptr %before
  %priorok0 = icmp eq i8 %prior0, -91
  %storeok0 = and i1 %bytes0, %priorok0
  call void @check(i1 %storeok0, ptr @store_name92)
  call void @store92(ptr %p, i92 4951760157141521099596496895)
  %bytes1 = call i1 @bytes_equal(ptr %p, i64 12, i64 18446744073709551615, i64 268435455, i8 15)
  %prior1 = load i8, ptr %before
  %priorok1 = icmp eq i8 %prior1, -91
  %storeok1 = and i1 %bytes1, %priorok1
  call void @check(i1 %storeok1, ptr @store_name92)
  ret void
}
@load_name93 = private constant [8 x i8] c"load.93\00"
@store_name93 = private constant [9 x i8] c"store.93\00"

define internal void @case93(ptr %guard) {
  %p = getelementptr i8, ptr %guard, i64 -12
  %before = getelementptr i8, ptr %p, i64 -1
  call void @fill(ptr %before, i64 13)
  %loaded = call i93 @load93(ptr %p)
  %loadok = icmp eq i93 %loaded, 1747680055461713329269351845
  call void @check(i1 %loadok, ptr @load_name93)
  call void @store93(ptr %p, i93 2993063915811787645742494224)
  %bytes0 = call i1 @bytes_equal(ptr %p, i64 12, i64 18364758544493064720, i64 162254319, i8 31)
  %prior0 = load i8, ptr %before
  %priorok0 = icmp eq i8 %prior0, -91
  %storeok0 = and i1 %bytes0, %priorok0
  call void @check(i1 %storeok0, ptr @store_name93)
  call void @store93(ptr %p, i93 9903520314283042199192993791)
  %bytes1 = call i1 @bytes_equal(ptr %p, i64 12, i64 18446744073709551615, i64 536870911, i8 31)
  %prior1 = load i8, ptr %before
  %priorok1 = icmp eq i8 %prior1, -91
  %storeok1 = and i1 %bytes1, %priorok1
  call void @check(i1 %storeok1, ptr @store_name93)
  ret void
}
@load_name94 = private constant [8 x i8] c"load.94\00"
@store_name94 = private constant [9 x i8] c"store.94\00"

define internal void @case94(ptr %guard) {
  %p = getelementptr i8, ptr %guard, i64 -12
  %before = getelementptr i8, ptr %p, i64 -1
  call void @fill(ptr %before, i64 13)
  %loaded = call i94 @load94(ptr %p)
  %loadok = icmp eq i94 %loaded, 11651200369744755528462345637
  call void @check(i1 %loadok, ptr @load_name94)
  call void @store94(ptr %p, i94 2993063915811787645742494224)
  %bytes0 = call i1 @bytes_equal(ptr %p, i64 12, i64 18364758544493064720, i64 162254319, i8 63)
  %prior0 = load i8, ptr %before
  %priorok0 = icmp eq i8 %prior0, -91
  %storeok0 = and i1 %bytes0, %priorok0
  call void @check(i1 %storeok0, ptr @store_name94)
  call void @store94(ptr %p, i94 19807040628566084398385987583)
  %bytes1 = call i1 @bytes_equal(ptr %p, i64 12, i64 18446744073709551615, i64 1073741823, i8 63)
  %prior1 = load i8, ptr %before
  %priorok1 = icmp eq i8 %prior1, -91
  %storeok1 = and i1 %bytes1, %priorok1
  call void @check(i1 %storeok1, ptr @store_name94)
  ret void
}
@load_name95 = private constant [8 x i8] c"load.95\00"
@store_name95 = private constant [9 x i8] c"store.95\00"

define internal void @case95(ptr %guard) {
  %p = getelementptr i8, ptr %guard, i64 -12
  %before = getelementptr i8, ptr %p, i64 -1
  call void @fill(ptr %before, i64 13)
  %loaded = call i95 @load95(ptr %p)
  %loadok = icmp eq i95 %loaded, 11651200369744755528462345637
  call void @check(i1 %loadok, ptr @load_name95)
  call void @store95(ptr %p, i95 2993063915811787645742494224)
  %bytes0 = call i1 @bytes_equal(ptr %p, i64 12, i64 18364758544493064720, i64 162254319, i8 127)
  %prior0 = load i8, ptr %before
  %priorok0 = icmp eq i8 %prior0, -91
  %storeok0 = and i1 %bytes0, %priorok0
  call void @check(i1 %storeok0, ptr @store_name95)
  call void @store95(ptr %p, i95 39614081257132168796771975167)
  %bytes1 = call i1 @bytes_equal(ptr %p, i64 12, i64 18446744073709551615, i64 2147483647, i8 127)
  %prior1 = load i8, ptr %before
  %priorok1 = icmp eq i8 %prior1, -91
  %storeok1 = and i1 %bytes1, %priorok1
  call void @check(i1 %storeok1, ptr @store_name95)
  ret void
}
@load_name96 = private constant [8 x i8] c"load.96\00"
@store_name96 = private constant [9 x i8] c"store.96\00"

define internal void @case96(ptr %guard) {
  %p = getelementptr i8, ptr %guard, i64 -12
  %before = getelementptr i8, ptr %p, i64 -1
  call void @fill(ptr %before, i64 13)
  %loaded = call i96 @load96(ptr %p)
  %loadok = icmp eq i96 %loaded, 51265281626876924325234320805
  call void @check(i1 %loadok, ptr @load_name96)
  call void @store96(ptr %p, i96 42607145172943956442514469392)
  %bytes0 = call i1 @bytes_equal(ptr %p, i64 12, i64 18364758544493064720, i64 2309737967, i8 255)
  %prior0 = load i8, ptr %before
  %priorok0 = icmp eq i8 %prior0, -91
  %storeok0 = and i1 %bytes0, %priorok0
  call void @check(i1 %storeok0, ptr @store_name96)
  call void @store96(ptr %p, i96 79228162514264337593543950335)
  %bytes1 = call i1 @bytes_equal(ptr %p, i64 12, i64 18446744073709551615, i64 4294967295, i8 255)
  %prior1 = load i8, ptr %before
  %priorok1 = icmp eq i8 %prior1, -91
  %storeok1 = and i1 %bytes1, %priorok1
  call void @check(i1 %storeok1, ptr @store_name96)
  ret void
}
@load_name96_volatile = private constant [17 x i8] c"load.96_volatile\00"
@store_name96_volatile = private constant [18 x i8] c"store.96_volatile\00"

define internal void @case96_volatile(ptr %guard) {
  %p = getelementptr i8, ptr %guard, i64 -12
  %before = getelementptr i8, ptr %p, i64 -1
  call void @fill(ptr %before, i64 13)
  %loaded = call i96 @load96_volatile(ptr %p)
  %loadok = icmp eq i96 %loaded, 51265281626876924325234320805
  call void @check(i1 %loadok, ptr @load_name96_volatile)
  call void @store96_volatile(ptr %p, i96 42607145172943956442514469392)
  %bytes0 = call i1 @bytes_equal(ptr %p, i64 12, i64 18364758544493064720, i64 2309737967, i8 255)
  %prior0 = load i8, ptr %before
  %priorok0 = icmp eq i8 %prior0, -91
  %storeok0 = and i1 %bytes0, %priorok0
  call void @check(i1 %storeok0, ptr @store_name96_volatile)
  call void @store96_volatile(ptr %p, i96 79228162514264337593543950335)
  %bytes1 = call i1 @bytes_equal(ptr %p, i64 12, i64 18446744073709551615, i64 4294967295, i8 255)
  %prior1 = load i8, ptr %before
  %priorok1 = icmp eq i8 %prior1, -91
  %storeok1 = and i1 %bytes1, %priorok1
  call void @check(i1 %storeok1, ptr @store_name96_volatile)
  ret void
}
@load_name97 = private constant [8 x i8] c"load.97\00"
@store_name97 = private constant [9 x i8] c"store.97\00"

define internal void @case97(ptr %guard) {
  %p = getelementptr i8, ptr %guard, i64 -13
  %before = getelementptr i8, ptr %p, i64 -1
  call void @fill(ptr %before, i64 14)
  %loaded = call i97 @load97(ptr %p)
  %loadok = icmp eq i97 %loaded, 130493444141141261918778271141
  call void @check(i1 %loadok, ptr @load_name97)
  call void @store97(ptr %p, i97 121835307687208294036058419728)
  %bytes0 = call i1 @bytes_equal(ptr %p, i64 13, i64 18364758544493064720, i64 6604705263, i8 1)
  %prior0 = load i8, ptr %before
  %priorok0 = icmp eq i8 %prior0, -91
  %storeok0 = and i1 %bytes0, %priorok0
  call void @check(i1 %storeok0, ptr @store_name97)
  call void @store97(ptr %p, i97 158456325028528675187087900671)
  %bytes1 = call i1 @bytes_equal(ptr %p, i64 13, i64 18446744073709551615, i64 8589934591, i8 1)
  %prior1 = load i8, ptr %before
  %priorok1 = icmp eq i8 %prior1, -91
  %storeok1 = and i1 %bytes1, %priorok1
  call void @check(i1 %storeok1, ptr @store_name97)
  ret void
}
@load_name98 = private constant [8 x i8] c"load.98\00"
@store_name98 = private constant [9 x i8] c"store.98\00"

define internal void @case98(ptr %guard) {
  %p = getelementptr i8, ptr %guard, i64 -13
  %before = getelementptr i8, ptr %p, i64 -1
  call void @fill(ptr %before, i64 14)
  %loaded = call i98 @load98(ptr %p)
  %loadok = icmp eq i98 %loaded, 130493444141141261918778271141
  call void @check(i1 %loadok, ptr @load_name98)
  call void @store98(ptr %p, i98 280291632715736969223146320400)
  %bytes0 = call i1 @bytes_equal(ptr %p, i64 13, i64 18364758544493064720, i64 15194639855, i8 3)
  %prior0 = load i8, ptr %before
  %priorok0 = icmp eq i8 %prior0, -91
  %storeok0 = and i1 %bytes0, %priorok0
  call void @check(i1 %storeok0, ptr @store_name98)
  call void @store98(ptr %p, i98 316912650057057350374175801343)
  %bytes1 = call i1 @bytes_equal(ptr %p, i64 13, i64 18446744073709551615, i64 17179869183, i8 3)
  %prior1 = load i8, ptr %before
  %priorok1 = icmp eq i8 %prior1, -91
  %storeok1 = and i1 %bytes1, %priorok1
  call void @check(i1 %storeok1, ptr @store_name98)
  ret void
}
@load_name99 = private constant [8 x i8] c"load.99\00"
@store_name99 = private constant [9 x i8] c"store.99\00"

define internal void @case99(ptr %guard) {
  %p = getelementptr i8, ptr %guard, i64 -13
  %before = getelementptr i8, ptr %p, i64 -1
  call void @fill(ptr %before, i64 14)
  %loaded = call i99 @load99(ptr %p)
  %loadok = icmp eq i99 %loaded, 447406094198198612292954072485
  call void @check(i1 %loadok, ptr @load_name99)
  call void @store99(ptr %p, i99 597204282772794319597322121744)
  %bytes0 = call i1 @bytes_equal(ptr %p, i64 13, i64 18364758544493064720, i64 32374509039, i8 7)
  %prior0 = load i8, ptr %before
  %priorok0 = icmp eq i8 %prior0, -91
  %storeok0 = and i1 %bytes0, %priorok0
  call void @check(i1 %storeok0, ptr @store_name99)
  call void @store99(ptr %p, i99 633825300114114700748351602687)
  %bytes1 = call i1 @bytes_equal(ptr %p, i64 13, i64 18446744073709551615, i64 34359738367, i8 7)
  %prior1 = load i8, ptr %before
  %priorok1 = icmp eq i8 %prior1, -91
  %storeok1 = and i1 %bytes1, %priorok1
  call void @check(i1 %storeok1, ptr @store_name99)
  ret void
}
@load_name100 = private constant [9 x i8] c"load.100\00"
@store_name100 = private constant [10 x i8] c"store.100\00"

define internal void @case100(ptr %guard) {
  %p = getelementptr i8, ptr %guard, i64 -13
  %before = getelementptr i8, ptr %p, i64 -1
  call void @fill(ptr %before, i64 14)
  %loaded = call i100 @load100(ptr %p)
  %loadok = icmp eq i100 %loaded, 447406094198198612292954072485
  call void @check(i1 %loadok, ptr @load_name100)
  call void @store100(ptr %p, i100 597204282772794319597322121744)
  %bytes0 = call i1 @bytes_equal(ptr %p, i64 13, i64 18364758544493064720, i64 32374509039, i8 15)
  %prior0 = load i8, ptr %before
  %priorok0 = icmp eq i8 %prior0, -91
  %storeok0 = and i1 %bytes0, %priorok0
  call void @check(i1 %storeok0, ptr @store_name100)
  call void @store100(ptr %p, i100 1267650600228229401496703205375)
  %bytes1 = call i1 @bytes_equal(ptr %p, i64 13, i64 18446744073709551615, i64 68719476735, i8 15)
  %prior1 = load i8, ptr %before
  %priorok1 = icmp eq i8 %prior1, -91
  %storeok1 = and i1 %bytes1, %priorok1
  call void @check(i1 %storeok1, ptr @store_name100)
  ret void
}
@load_name101 = private constant [9 x i8] c"load.101\00"
@store_name101 = private constant [10 x i8] c"store.101\00"

define internal void @case101(ptr %guard) {
  %p = getelementptr i8, ptr %guard, i64 -13
  %before = getelementptr i8, ptr %p, i64 -1
  call void @fill(ptr %before, i64 14)
  %loaded = call i101 @load101(ptr %p)
  %loadok = icmp eq i101 %loaded, 447406094198198612292954072485
  call void @check(i1 %loadok, ptr @load_name101)
  call void @store101(ptr %p, i101 597204282772794319597322121744)
  %bytes0 = call i1 @bytes_equal(ptr %p, i64 13, i64 18364758544493064720, i64 32374509039, i8 31)
  %prior0 = load i8, ptr %before
  %priorok0 = icmp eq i8 %prior0, -91
  %storeok0 = and i1 %bytes0, %priorok0
  call void @check(i1 %storeok0, ptr @store_name101)
  call void @store101(ptr %p, i101 2535301200456458802993406410751)
  %bytes1 = call i1 @bytes_equal(ptr %p, i64 13, i64 18446744073709551615, i64 137438953471, i8 31)
  %prior1 = load i8, ptr %before
  %priorok1 = icmp eq i8 %prior1, -91
  %storeok1 = and i1 %bytes1, %priorok1
  call void @check(i1 %storeok1, ptr @store_name101)
  ret void
}
@load_name102 = private constant [9 x i8] c"load.102\00"
@store_name102 = private constant [10 x i8] c"store.102\00"

define internal void @case102(ptr %guard) {
  %p = getelementptr i8, ptr %guard, i64 -13
  %before = getelementptr i8, ptr %p, i64 -1
  call void @fill(ptr %before, i64 14)
  %loaded = call i102 @load102(ptr %p)
  %loadok = icmp eq i102 %loaded, 2982707294654657415286360483237
  call void @check(i1 %loadok, ptr @load_name102)
  call void @store102(ptr %p, i102 3132505483229253122590728532496)
  %bytes0 = call i1 @bytes_equal(ptr %p, i64 13, i64 18364758544493064720, i64 169813462511, i8 63)
  %prior0 = load i8, ptr %before
  %priorok0 = icmp eq i8 %prior0, -91
  %storeok0 = and i1 %bytes0, %priorok0
  call void @check(i1 %storeok0, ptr @store_name102)
  call void @store102(ptr %p, i102 5070602400912917605986812821503)
  %bytes1 = call i1 @bytes_equal(ptr %p, i64 13, i64 18446744073709551615, i64 274877906943, i8 63)
  %prior1 = load i8, ptr %before
  %priorok1 = icmp eq i8 %prior1, -91
  %storeok1 = and i1 %bytes1, %priorok1
  call void @check(i1 %storeok1, ptr @store_name102)
  ret void
}
@load_name103 = private constant [9 x i8] c"load.103\00"
@store_name103 = private constant [10 x i8] c"store.103\00"

define internal void @case103(ptr %guard) {
  %p = getelementptr i8, ptr %guard, i64 -13
  %before = getelementptr i8, ptr %p, i64 -1
  call void @fill(ptr %before, i64 14)
  %loaded = call i103 @load103(ptr %p)
  %loadok = icmp eq i103 %loaded, 2982707294654657415286360483237
  call void @check(i1 %loadok, ptr @load_name103)
  call void @store103(ptr %p, i103 8203107884142170728577541354000)
  %bytes0 = call i1 @bytes_equal(ptr %p, i64 13, i64 18364758544493064720, i64 444691369455, i8 127)
  %prior0 = load i8, ptr %before
  %priorok0 = icmp eq i8 %prior0, -91
  %storeok0 = and i1 %bytes0, %priorok0
  call void @check(i1 %storeok0, ptr @store_name103)
  call void @store103(ptr %p, i103 10141204801825835211973625643007)
  %bytes1 = call i1 @bytes_equal(ptr %p, i64 13, i64 18446744073709551615, i64 549755813887, i8 127)
  %prior1 = load i8, ptr %before
  %priorok1 = icmp eq i8 %prior1, -91
  %storeok1 = and i1 %bytes1, %priorok1
  call void @check(i1 %storeok1, ptr @store_name103)
  ret void
}
@load_name104 = private constant [9 x i8] c"load.104\00"
@store_name104 = private constant [10 x i8] c"store.104\00"

define internal void @case104(ptr %guard) {
  %p = getelementptr i8, ptr %guard, i64 -13
  %before = getelementptr i8, ptr %p, i64 -1
  call void @fill(ptr %before, i64 14)
  %loaded = call i104 @load104(ptr %p)
  %loadok = icmp eq i104 %loaded, 13123912096480492627259986126245
  call void @check(i1 %loadok, ptr @load_name104)
  call void @store104(ptr %p, i104 8203107884142170728577541354000)
  %bytes0 = call i1 @bytes_equal(ptr %p, i64 13, i64 18364758544493064720, i64 444691369455, i8 255)
  %prior0 = load i8, ptr %before
  %priorok0 = icmp eq i8 %prior0, -91
  %storeok0 = and i1 %bytes0, %priorok0
  call void @check(i1 %storeok0, ptr @store_name104)
  call void @store104(ptr %p, i104 20282409603651670423947251286015)
  %bytes1 = call i1 @bytes_equal(ptr %p, i64 13, i64 18446744073709551615, i64 1099511627775, i8 255)
  %prior1 = load i8, ptr %before
  %priorok1 = icmp eq i8 %prior1, -91
  %storeok1 = and i1 %bytes1, %priorok1
  call void @check(i1 %storeok1, ptr @store_name104)
  ret void
}
@load_name105 = private constant [9 x i8] c"load.105\00"
@store_name105 = private constant [10 x i8] c"store.105\00"

define internal void @case105(ptr %guard) {
  %p = getelementptr i8, ptr %guard, i64 -14
  %before = getelementptr i8, ptr %p, i64 -1
  call void @fill(ptr %before, i64 15)
  %loaded = call i105 @load105(ptr %p)
  %loadok = icmp eq i105 %loaded, 33406321700132163051207237412261
  call void @check(i1 %loadok, ptr @load_name105)
  call void @store105(ptr %p, i105 28485517487793841152524792640016)
  %bytes0 = call i1 @bytes_equal(ptr %p, i64 14, i64 18364758544493064720, i64 1544202997231, i8 1)
  %prior0 = load i8, ptr %before
  %priorok0 = icmp eq i8 %prior0, -91
  %storeok0 = and i1 %bytes0, %priorok0
  call void @check(i1 %storeok0, ptr @store_name105)
  call void @store105(ptr %p, i105 40564819207303340847894502572031)
  %bytes1 = call i1 @bytes_equal(ptr %p, i64 14, i64 18446744073709551615, i64 2199023255551, i8 1)
  %prior1 = load i8, ptr %before
  %priorok1 = icmp eq i8 %prior1, -91
  %storeok1 = and i1 %bytes1, %priorok1
  call void @check(i1 %storeok1, ptr @store_name105)
  ret void
}
@load_name106 = private constant [9 x i8] c"load.106\00"
@store_name106 = private constant [10 x i8] c"store.106\00"

define internal void @case106(ptr %guard) {
  %p = getelementptr i8, ptr %guard, i64 -14
  %before = getelementptr i8, ptr %p, i64 -1
  call void @fill(ptr %before, i64 15)
  %loaded = call i106 @load106(ptr %p)
  %loadok = icmp eq i106 %loaded, 33406321700132163051207237412261
  call void @check(i1 %loadok, ptr @load_name106)
  call void @store106(ptr %p, i106 28485517487793841152524792640016)
  %bytes0 = call i1 @bytes_equal(ptr %p, i64 14, i64 18364758544493064720, i64 1544202997231, i8 3)
  %prior0 = load i8, ptr %before
  %priorok0 = icmp eq i8 %prior0, -91
  %storeok0 = and i1 %bytes0, %priorok0
  call void @check(i1 %storeok0, ptr @store_name106)
  call void @store106(ptr %p, i106 81129638414606681695789005144063)
  %bytes1 = call i1 @bytes_equal(ptr %p, i64 14, i64 18446744073709551615, i64 4398046511103, i8 3)
  %prior1 = load i8, ptr %before
  %priorok1 = icmp eq i8 %prior1, -91
  %storeok1 = and i1 %bytes1, %priorok1
  call void @check(i1 %storeok1, ptr @store_name106)
  ret void
}
@load_name107 = private constant [9 x i8] c"load.107\00"
@store_name107 = private constant [10 x i8] c"store.107\00"

define internal void @case107(ptr %guard) {
  %p = getelementptr i8, ptr %guard, i64 -14
  %before = getelementptr i8, ptr %p, i64 -1
  call void @fill(ptr %before, i64 15)
  %loaded = call i107 @load107(ptr %p)
  %loadok = icmp eq i107 %loaded, 114535960114738844746996242556325
  call void @check(i1 %loadok, ptr @load_name107)
  call void @store107(ptr %p, i107 109615155902400522848313797784080)
  %bytes0 = call i1 @bytes_equal(ptr %p, i64 14, i64 18364758544493064720, i64 5942249508335, i8 7)
  %prior0 = load i8, ptr %before
  %priorok0 = icmp eq i8 %prior0, -91
  %storeok0 = and i1 %bytes0, %priorok0
  call void @check(i1 %storeok0, ptr @store_name107)
  call void @store107(ptr %p, i107 162259276829213363391578010288127)
  %bytes1 = call i1 @bytes_equal(ptr %p, i64 14, i64 18446744073709551615, i64 8796093022207, i8 7)
  %prior1 = load i8, ptr %before
  %priorok1 = icmp eq i8 %prior1, -91
  %storeok1 = and i1 %bytes1, %priorok1
  call void @check(i1 %storeok1, ptr @store_name107)
  ret void
}
@load_name108 = private constant [9 x i8] c"load.108\00"
@store_name108 = private constant [10 x i8] c"store.108\00"

define internal void @case108(ptr %guard) {
  %p = getelementptr i8, ptr %guard, i64 -14
  %before = getelementptr i8, ptr %p, i64 -1
  call void @fill(ptr %before, i64 15)
  %loaded = call i108 @load108(ptr %p)
  %loadok = icmp eq i108 %loaded, 114535960114738844746996242556325
  call void @check(i1 %loadok, ptr @load_name108)
  call void @store108(ptr %p, i108 109615155902400522848313797784080)
  %bytes0 = call i1 @bytes_equal(ptr %p, i64 14, i64 18364758544493064720, i64 5942249508335, i8 15)
  %prior0 = load i8, ptr %before
  %priorok0 = icmp eq i8 %prior0, -91
  %storeok0 = and i1 %bytes0, %priorok0
  call void @check(i1 %storeok0, ptr @store_name108)
  call void @store108(ptr %p, i108 324518553658426726783156020576255)
  %bytes1 = call i1 @bytes_equal(ptr %p, i64 14, i64 18446744073709551615, i64 17592186044415, i8 15)
  %prior1 = load i8, ptr %before
  %priorok1 = icmp eq i8 %prior1, -91
  %storeok1 = and i1 %bytes1, %priorok1
  call void @check(i1 %storeok1, ptr @store_name108)
  ret void
}
@load_name109 = private constant [9 x i8] c"load.109\00"
@store_name109 = private constant [10 x i8] c"store.109\00"

define internal void @case109(ptr %guard) {
  %p = getelementptr i8, ptr %guard, i64 -14
  %before = getelementptr i8, ptr %p, i64 -1
  call void @fill(ptr %before, i64 15)
  %loaded = call i109 @load109(ptr %p)
  %loadok = icmp eq i109 %loaded, 114535960114738844746996242556325
  call void @check(i1 %loadok, ptr @load_name109)
  call void @store109(ptr %p, i109 109615155902400522848313797784080)
  %bytes0 = call i1 @bytes_equal(ptr %p, i64 14, i64 18364758544493064720, i64 5942249508335, i8 31)
  %prior0 = load i8, ptr %before
  %priorok0 = icmp eq i8 %prior0, -91
  %storeok0 = and i1 %bytes0, %priorok0
  call void @check(i1 %storeok0, ptr @store_name109)
  call void @store109(ptr %p, i109 649037107316853453566312041152511)
  %bytes1 = call i1 @bytes_equal(ptr %p, i64 14, i64 18446744073709551615, i64 35184372088831, i8 31)
  %prior1 = load i8, ptr %before
  %priorok1 = icmp eq i8 %prior1, -91
  %storeok1 = and i1 %bytes1, %priorok1
  call void @check(i1 %storeok1, ptr @store_name109)
  ret void
}
@load_name110 = private constant [9 x i8] c"load.110\00"
@store_name110 = private constant [10 x i8] c"store.110\00"

define internal void @case110(ptr %guard) {
  %p = getelementptr i8, ptr %guard, i64 -14
  %before = getelementptr i8, ptr %p, i64 -1
  call void @fill(ptr %before, i64 15)
  %loaded = call i110 @load110(ptr %p)
  %loadok = icmp eq i110 %loaded, 763573067431592298313308283708837
  call void @check(i1 %loadok, ptr @load_name110)
  call void @store110(ptr %p, i110 109615155902400522848313797784080)
  %bytes0 = call i1 @bytes_equal(ptr %p, i64 14, i64 18364758544493064720, i64 5942249508335, i8 63)
  %prior0 = load i8, ptr %before
  %priorok0 = icmp eq i8 %prior0, -91
  %storeok0 = and i1 %bytes0, %priorok0
  call void @check(i1 %storeok0, ptr @store_name110)
  call void @store110(ptr %p, i110 1298074214633706907132624082305023)
  %bytes1 = call i1 @bytes_equal(ptr %p, i64 14, i64 18446744073709551615, i64 70368744177663, i8 63)
  %prior1 = load i8, ptr %before
  %priorok1 = icmp eq i8 %prior1, -91
  %storeok1 = and i1 %bytes1, %priorok1
  call void @check(i1 %storeok1, ptr @store_name110)
  ret void
}
@load_name111 = private constant [9 x i8] c"load.111\00"
@store_name111 = private constant [10 x i8] c"store.111\00"

define internal void @case111(ptr %guard) {
  %p = getelementptr i8, ptr %guard, i64 -14
  %before = getelementptr i8, ptr %p, i64 -1
  call void @fill(ptr %before, i64 15)
  %loaded = call i111 @load111(ptr %p)
  %loadok = icmp eq i111 %loaded, 763573067431592298313308283708837
  call void @check(i1 %loadok, ptr @load_name111)
  call void @store111(ptr %p, i111 1407689370536107429980937880089104)
  %bytes0 = call i1 @bytes_equal(ptr %p, i64 14, i64 18364758544493064720, i64 76310993685999, i8 127)
  %prior0 = load i8, ptr %before
  %priorok0 = icmp eq i8 %prior0, -91
  %storeok0 = and i1 %bytes0, %priorok0
  call void @check(i1 %storeok0, ptr @store_name111)
  call void @store111(ptr %p, i111 2596148429267413814265248164610047)
  %bytes1 = call i1 @bytes_equal(ptr %p, i64 14, i64 18446744073709551615, i64 140737488355327, i8 127)
  %prior1 = load i8, ptr %before
  %priorok1 = icmp eq i8 %prior1, -91
  %storeok1 = and i1 %bytes1, %priorok1
  call void @check(i1 %storeok1, ptr @store_name111)
  ret void
}
@load_name112 = private constant [9 x i8] c"load.112\00"
@store_name112 = private constant [10 x i8] c"store.112\00"

define internal void @case112(ptr %guard) {
  %p = getelementptr i8, ptr %guard, i64 -14
  %before = getelementptr i8, ptr %p, i64 -1
  call void @fill(ptr %before, i64 15)
  %loaded = call i112 @load112(ptr %p)
  %loadok = icmp eq i112 %loaded, 3359721496699006112578556448318885
  call void @check(i1 %loadok, ptr @load_name112)
  call void @store112(ptr %p, i112 1407689370536107429980937880089104)
  %bytes0 = call i1 @bytes_equal(ptr %p, i64 14, i64 18364758544493064720, i64 76310993685999, i8 255)
  %prior0 = load i8, ptr %before
  %priorok0 = icmp eq i8 %prior0, -91
  %storeok0 = and i1 %bytes0, %priorok0
  call void @check(i1 %storeok0, ptr @store_name112)
  call void @store112(ptr %p, i112 5192296858534827628530496329220095)
  %bytes1 = call i1 @bytes_equal(ptr %p, i64 14, i64 18446744073709551615, i64 281474976710655, i8 255)
  %prior1 = load i8, ptr %before
  %priorok1 = icmp eq i8 %prior1, -91
  %storeok1 = and i1 %bytes1, %priorok1
  call void @check(i1 %storeok1, ptr @store_name112)
  ret void
}
@load_name113 = private constant [9 x i8] c"load.113\00"
@store_name113 = private constant [10 x i8] c"store.113\00"

define internal void @case113(ptr %guard) {
  %p = getelementptr i8, ptr %guard, i64 -15
  %before = getelementptr i8, ptr %p, i64 -1
  call void @fill(ptr %before, i64 16)
  %loaded = call i113 @load113(ptr %p)
  %loadok = icmp eq i113 %loaded, 8552018355233833741109052777538981
  call void @check(i1 %loadok, ptr @load_name113)
  call void @store113(ptr %p, i113 6599986229070935058511434209309200)
  %bytes0 = call i1 @bytes_equal(ptr %p, i64 15, i64 18364758544493064720, i64 357785970396655, i8 1)
  %prior0 = load i8, ptr %before
  %priorok0 = icmp eq i8 %prior0, -91
  %storeok0 = and i1 %bytes0, %priorok0
  call void @check(i1 %storeok0, ptr @store_name113)
  call void @store113(ptr %p, i113 10384593717069655257060992658440191)
  %bytes1 = call i1 @bytes_equal(ptr %p, i64 15, i64 18446744073709551615, i64 562949953421311, i8 1)
  %prior1 = load i8, ptr %before
  %priorok1 = icmp eq i8 %prior1, -91
  %storeok1 = and i1 %bytes1, %priorok1
  call void @check(i1 %storeok1, ptr @store_name113)
  ret void
}
@load_name113_volatile = private constant [18 x i8] c"load.113_volatile\00"
@store_name113_volatile = private constant [19 x i8] c"store.113_volatile\00"

define internal void @case113_volatile(ptr %guard) {
  %p = getelementptr i8, ptr %guard, i64 -15
  %before = getelementptr i8, ptr %p, i64 -1
  call void @fill(ptr %before, i64 16)
  %loaded = call i113 @load113_volatile(ptr %p)
  %loadok = icmp eq i113 %loaded, 8552018355233833741109052777538981
  call void @check(i1 %loadok, ptr @load_name113_volatile)
  call void @store113_volatile(ptr %p, i113 6599986229070935058511434209309200)
  %bytes0 = call i1 @bytes_equal(ptr %p, i64 15, i64 18364758544493064720, i64 357785970396655, i8 1)
  %prior0 = load i8, ptr %before
  %priorok0 = icmp eq i8 %prior0, -91
  %storeok0 = and i1 %bytes0, %priorok0
  call void @check(i1 %storeok0, ptr @store_name113_volatile)
  call void @store113_volatile(ptr %p, i113 10384593717069655257060992658440191)
  %bytes1 = call i1 @bytes_equal(ptr %p, i64 15, i64 18446744073709551615, i64 562949953421311, i8 1)
  %prior1 = load i8, ptr %before
  %priorok1 = icmp eq i8 %prior1, -91
  %storeok1 = and i1 %bytes1, %priorok1
  call void @check(i1 %storeok1, ptr @store_name113_volatile)
  ret void
}
@load_name114 = private constant [9 x i8] c"load.114\00"
@store_name114 = private constant [10 x i8] c"store.114\00"

define internal void @case114(ptr %guard) {
  %p = getelementptr i8, ptr %guard, i64 -15
  %before = getelementptr i8, ptr %p, i64 -1
  call void @fill(ptr %before, i64 16)
  %loaded = call i114 @load114(ptr %p)
  %loadok = icmp eq i114 %loaded, 8552018355233833741109052777538981
  call void @check(i1 %loadok, ptr @load_name114)
  call void @store114(ptr %p, i114 16984579946140590315572426867749392)
  %bytes0 = call i1 @bytes_equal(ptr %p, i64 15, i64 18364758544493064720, i64 920735923817967, i8 3)
  %prior0 = load i8, ptr %before
  %priorok0 = icmp eq i8 %prior0, -91
  %storeok0 = and i1 %bytes0, %priorok0
  call void @check(i1 %storeok0, ptr @store_name114)
  call void @store114(ptr %p, i114 20769187434139310514121985316880383)
  %bytes1 = call i1 @bytes_equal(ptr %p, i64 15, i64 18446744073709551615, i64 1125899906842623, i8 3)
  %prior1 = load i8, ptr %before
  %priorok1 = icmp eq i8 %prior1, -91
  %storeok1 = and i1 %bytes1, %priorok1
  call void @check(i1 %storeok1, ptr @store_name114)
  ret void
}
@load_name115 = private constant [9 x i8] c"load.115\00"
@store_name115 = private constant [10 x i8] c"store.115\00"

define internal void @case115(ptr %guard) {
  %p = getelementptr i8, ptr %guard, i64 -15
  %before = getelementptr i8, ptr %p, i64 -1
  call void @fill(ptr %before, i64 16)
  %loaded = call i115 @load115(ptr %p)
  %loadok = icmp eq i115 %loaded, 29321205789373144255231038094419365
  call void @check(i1 %loadok, ptr @load_name115)
  call void @store115(ptr %p, i115 16984579946140590315572426867749392)
  %bytes0 = call i1 @bytes_equal(ptr %p, i64 15, i64 18364758544493064720, i64 920735923817967, i8 7)
  %prior0 = load i8, ptr %before
  %priorok0 = icmp eq i8 %prior0, -91
  %storeok0 = and i1 %bytes0, %priorok0
  call void @check(i1 %storeok0, ptr @store_name115)
  call void @store115(ptr %p, i115 41538374868278621028243970633760767)
  %bytes1 = call i1 @bytes_equal(ptr %p, i64 15, i64 18446744073709551615, i64 2251799813685247, i8 7)
  %prior1 = load i8, ptr %before
  %priorok1 = icmp eq i8 %prior1, -91
  %storeok1 = and i1 %bytes1, %priorok1
  call void @check(i1 %storeok1, ptr @store_name115)
  ret void
}
@load_name116 = private constant [9 x i8] c"load.116\00"
@store_name116 = private constant [10 x i8] c"store.116\00"

define internal void @case116(ptr %guard) {
  %p = getelementptr i8, ptr %guard, i64 -15
  %before = getelementptr i8, ptr %p, i64 -1
  call void @fill(ptr %before, i64 16)
  %loaded = call i116 @load116(ptr %p)
  %loadok = icmp eq i116 %loaded, 29321205789373144255231038094419365
  call void @check(i1 %loadok, ptr @load_name116)
  call void @store116(ptr %p, i116 16984579946140590315572426867749392)
  %bytes0 = call i1 @bytes_equal(ptr %p, i64 15, i64 18364758544493064720, i64 920735923817967, i8 15)
  %prior0 = load i8, ptr %before
  %priorok0 = icmp eq i8 %prior0, -91
  %storeok0 = and i1 %bytes0, %priorok0
  call void @check(i1 %storeok0, ptr @store_name116)
  call void @store116(ptr %p, i116 83076749736557242056487941267521535)
  %bytes1 = call i1 @bytes_equal(ptr %p, i64 15, i64 18446744073709551615, i64 4503599627370495, i8 15)
  %prior1 = load i8, ptr %before
  %priorok1 = icmp eq i8 %prior1, -91
  %storeok1 = and i1 %bytes1, %priorok1
  call void @check(i1 %storeok1, ptr @store_name116)
  ret void
}
@load_name117 = private constant [9 x i8] c"load.117\00"
@store_name117 = private constant [10 x i8] c"store.117\00"

define internal void @case117(ptr %guard) {
  %p = getelementptr i8, ptr %guard, i64 -15
  %before = getelementptr i8, ptr %p, i64 -1
  call void @fill(ptr %before, i64 16)
  %loaded = call i117 @load117(ptr %p)
  %loadok = icmp eq i117 %loaded, 29321205789373144255231038094419365
  call void @check(i1 %loadok, ptr @load_name117)
  call void @store117(ptr %p, i117 16984579946140590315572426867749392)
  %bytes0 = call i1 @bytes_equal(ptr %p, i64 15, i64 18364758544493064720, i64 920735923817967, i8 31)
  %prior0 = load i8, ptr %before
  %priorok0 = icmp eq i8 %prior0, -91
  %storeok0 = and i1 %bytes0, %priorok0
  call void @check(i1 %storeok0, ptr @store_name117)
  call void @store117(ptr %p, i117 166153499473114484112975882535043071)
  %bytes1 = call i1 @bytes_equal(ptr %p, i64 15, i64 18446744073709551615, i64 9007199254740991, i8 31)
  %prior1 = load i8, ptr %before
  %priorok1 = icmp eq i8 %prior1, -91
  %storeok1 = and i1 %bytes1, %priorok1
  call void @check(i1 %storeok1, ptr @store_name117)
  ret void
}
@load_name118 = private constant [9 x i8] c"load.118\00"
@store_name118 = private constant [10 x i8] c"store.118\00"

define internal void @case118(ptr %guard) {
  %p = getelementptr i8, ptr %guard, i64 -15
  %before = getelementptr i8, ptr %p, i64 -1
  call void @fill(ptr %before, i64 16)
  %loaded = call i118 @load118(ptr %p)
  %loadok = icmp eq i118 %loaded, 195474705262487628368206920629462437
  call void @check(i1 %loadok, ptr @load_name118)
  call void @store118(ptr %p, i118 183138079419255074428548309402792464)
  %bytes0 = call i1 @bytes_equal(ptr %p, i64 15, i64 18364758544493064720, i64 9927935178558959, i8 63)
  %prior0 = load i8, ptr %before
  %priorok0 = icmp eq i8 %prior0, -91
  %storeok0 = and i1 %bytes0, %priorok0
  call void @check(i1 %storeok0, ptr @store_name118)
  call void @store118(ptr %p, i118 332306998946228968225951765070086143)
  %bytes1 = call i1 @bytes_equal(ptr %p, i64 15, i64 18446744073709551615, i64 18014398509481983, i8 63)
  %prior1 = load i8, ptr %before
  %priorok1 = icmp eq i8 %prior1, -91
  %storeok1 = and i1 %bytes1, %priorok1
  call void @check(i1 %storeok1, ptr @store_name118)
  ret void
}
@load_name119 = private constant [9 x i8] c"load.119\00"
@store_name119 = private constant [10 x i8] c"store.119\00"

define internal void @case119(ptr %guard) {
  %p = getelementptr i8, ptr %guard, i64 -15
  %before = getelementptr i8, ptr %p, i64 -1
  call void @fill(ptr %before, i64 16)
  %loaded = call i119 @load119(ptr %p)
  %loadok = icmp eq i119 %loaded, 195474705262487628368206920629462437
  call void @check(i1 %loadok, ptr @load_name119)
  call void @store119(ptr %p, i119 183138079419255074428548309402792464)
  %bytes0 = call i1 @bytes_equal(ptr %p, i64 15, i64 18364758544493064720, i64 9927935178558959, i8 127)
  %prior0 = load i8, ptr %before
  %priorok0 = icmp eq i8 %prior0, -91
  %storeok0 = and i1 %bytes0, %priorok0
  call void @check(i1 %storeok0, ptr @store_name119)
  call void @store119(ptr %p, i119 664613997892457936451903530140172287)
  %bytes1 = call i1 @bytes_equal(ptr %p, i64 15, i64 18446744073709551615, i64 36028797018963967, i8 127)
  %prior1 = load i8, ptr %before
  %priorok1 = icmp eq i8 %prior1, -91
  %storeok1 = and i1 %bytes1, %priorok1
  call void @check(i1 %storeok1, ptr @store_name119)
  ret void
}
@load_name120 = private constant [9 x i8] c"load.120\00"
@store_name120 = private constant [10 x i8] c"store.120\00"

define internal void @case120(ptr %guard) {
  %p = getelementptr i8, ptr %guard, i64 -15
  %before = getelementptr i8, ptr %p, i64 -1
  call void @fill(ptr %before, i64 16)
  %loaded = call i120 @load120(ptr %p)
  %loadok = icmp eq i120 %loaded, 860088703154945564820110450769634725
  call void @check(i1 %loadok, ptr @load_name120)
  call void @store120(ptr %p, i120 183138079419255074428548309402792464)
  %bytes0 = call i1 @bytes_equal(ptr %p, i64 15, i64 18364758544493064720, i64 9927935178558959, i8 255)
  %prior0 = load i8, ptr %before
  %priorok0 = icmp eq i8 %prior0, -91
  %storeok0 = and i1 %bytes0, %priorok0
  call void @check(i1 %storeok0, ptr @store_name120)
  call void @store120(ptr %p, i120 1329227995784915872903807060280344575)
  %bytes1 = call i1 @bytes_equal(ptr %p, i64 15, i64 18446744073709551615, i64 72057594037927935, i8 255)
  %prior1 = load i8, ptr %before
  %priorok1 = icmp eq i8 %prior1, -91
  %storeok1 = and i1 %bytes1, %priorok1
  call void @check(i1 %storeok1, ptr @store_name120)
  ret void
}
@load_name121 = private constant [9 x i8] c"load.121\00"
@store_name121 = private constant [10 x i8] c"store.121\00"

define internal void @case121(ptr %guard) {
  %p = getelementptr i8, ptr %guard, i64 -16
  %before = getelementptr i8, ptr %p, i64 -1
  call void @fill(ptr %before, i64 17)
  %loaded = call i121 @load121(ptr %p)
  %loadok = icmp eq i121 %loaded, 2189316698939861437723917511049979301
  call void @check(i1 %loadok, ptr @load_name121)
  call void @store121(ptr %p, i121 1512366075204170947332355369683137040)
  %bytes0 = call i1 @bytes_equal(ptr %p, i64 16, i64 18364758544493064720, i64 81985529216486895, i8 1)
  %prior0 = load i8, ptr %before
  %priorok0 = icmp eq i8 %prior0, -91
  %storeok0 = and i1 %bytes0, %priorok0
  call void @check(i1 %storeok0, ptr @store_name121)
  call void @store121(ptr %p, i121 2658455991569831745807614120560689151)
  %bytes1 = call i1 @bytes_equal(ptr %p, i64 16, i64 18446744073709551615, i64 144115188075855871, i8 1)
  %prior1 = load i8, ptr %before
  %priorok1 = icmp eq i8 %prior1, -91
  %storeok1 = and i1 %bytes1, %priorok1
  call void @check(i1 %storeok1, ptr @store_name121)
  ret void
}
@load_name122 = private constant [9 x i8] c"load.122\00"
@store_name122 = private constant [10 x i8] c"store.122\00"

define internal void @case122(ptr %guard) {
  %p = getelementptr i8, ptr %guard, i64 -16
  %before = getelementptr i8, ptr %p, i64 -1
  call void @fill(ptr %before, i64 17)
  %loaded = call i122 @load122(ptr %p)
  %loadok = icmp eq i122 %loaded, 2189316698939861437723917511049979301
  call void @check(i1 %loadok, ptr @load_name122)
  call void @store122(ptr %p, i122 1512366075204170947332355369683137040)
  %bytes0 = call i1 @bytes_equal(ptr %p, i64 16, i64 18364758544493064720, i64 81985529216486895, i8 3)
  %prior0 = load i8, ptr %before
  %priorok0 = icmp eq i8 %prior0, -91
  %storeok0 = and i1 %bytes0, %priorok0
  call void @check(i1 %storeok0, ptr @store_name122)
  call void @store122(ptr %p, i122 5316911983139663491615228241121378303)
  %bytes1 = call i1 @bytes_equal(ptr %p, i64 16, i64 18446744073709551615, i64 288230376151711743, i8 3)
  %prior1 = load i8, ptr %before
  %priorok1 = icmp eq i8 %prior1, -91
  %storeok1 = and i1 %bytes1, %priorok1
  call void @check(i1 %storeok1, ptr @store_name122)
  ret void
}
@load_name123 = private constant [9 x i8] c"load.123\00"
@store_name123 = private constant [10 x i8] c"store.123\00"

define internal void @case123(ptr %guard) {
  %p = getelementptr i8, ptr %guard, i64 -16
  %before = getelementptr i8, ptr %p, i64 -1
  call void @fill(ptr %before, i64 17)
  %loaded = call i123 @load123(ptr %p)
  %loadok = icmp eq i123 %loaded, 7506228682079524929339145752171357605
  call void @check(i1 %loadok, ptr @load_name123)
  call void @store123(ptr %p, i123 1512366075204170947332355369683137040)
  %bytes0 = call i1 @bytes_equal(ptr %p, i64 16, i64 18364758544493064720, i64 81985529216486895, i8 7)
  %prior0 = load i8, ptr %before
  %priorok0 = icmp eq i8 %prior0, -91
  %storeok0 = and i1 %bytes0, %priorok0
  call void @check(i1 %storeok0, ptr @store_name123)
  call void @store123(ptr %p, i123 10633823966279326983230456482242756607)
  %bytes1 = call i1 @bytes_equal(ptr %p, i64 16, i64 18446744073709551615, i64 576460752303423487, i8 7)
  %prior1 = load i8, ptr %before
  %priorok1 = icmp eq i8 %prior1, -91
  %storeok1 = and i1 %bytes1, %priorok1
  call void @check(i1 %storeok1, ptr @store_name123)
  ret void
}
@load_name124 = private constant [9 x i8] c"load.124\00"
@store_name124 = private constant [10 x i8] c"store.124\00"

define internal void @case124(ptr %guard) {
  %p = getelementptr i8, ptr %guard, i64 -16
  %before = getelementptr i8, ptr %p, i64 -1
  call void @fill(ptr %before, i64 17)
  %loaded = call i124 @load124(ptr %p)
  %loadok = icmp eq i124 %loaded, 7506228682079524929339145752171357605
  call void @check(i1 %loadok, ptr @load_name124)
  call void @store124(ptr %p, i124 1512366075204170947332355369683137040)
  %bytes0 = call i1 @bytes_equal(ptr %p, i64 16, i64 18364758544493064720, i64 81985529216486895, i8 15)
  %prior0 = load i8, ptr %before
  %priorok0 = icmp eq i8 %prior0, -91
  %storeok0 = and i1 %bytes0, %priorok0
  call void @check(i1 %storeok0, ptr @store_name124)
  call void @store124(ptr %p, i124 21267647932558653966460912964485513215)
  %bytes1 = call i1 @bytes_equal(ptr %p, i64 16, i64 18446744073709551615, i64 1152921504606846975, i8 15)
  %prior1 = load i8, ptr %before
  %priorok1 = icmp eq i8 %prior1, -91
  %storeok1 = and i1 %bytes1, %priorok1
  call void @check(i1 %storeok1, ptr @store_name124)
  ret void
}
@load_name125 = private constant [9 x i8] c"load.125\00"
@store_name125 = private constant [10 x i8] c"store.125\00"

define internal void @case125(ptr %guard) {
  %p = getelementptr i8, ptr %guard, i64 -16
  %before = getelementptr i8, ptr %p, i64 -1
  call void @fill(ptr %before, i64 17)
  %loaded = call i125 @load125(ptr %p)
  %loadok = icmp eq i125 %loaded, 7506228682079524929339145752171357605
  call void @check(i1 %loadok, ptr @load_name125)
  call void @store125(ptr %p, i125 1512366075204170947332355369683137040)
  %bytes0 = call i1 @bytes_equal(ptr %p, i64 16, i64 18364758544493064720, i64 81985529216486895, i8 31)
  %prior0 = load i8, ptr %before
  %priorok0 = icmp eq i8 %prior0, -91
  %storeok0 = and i1 %bytes0, %priorok0
  call void @check(i1 %storeok0, ptr @store_name125)
  call void @store125(ptr %p, i125 42535295865117307932921825928971026431)
  %bytes1 = call i1 @bytes_equal(ptr %p, i64 16, i64 18446744073709551615, i64 2305843009213693951, i8 31)
  %prior1 = load i8, ptr %before
  %priorok1 = icmp eq i8 %prior1, -91
  %storeok1 = and i1 %bytes1, %priorok1
  call void @check(i1 %storeok1, ptr @store_name125)
  ret void
}
@load_name126 = private constant [9 x i8] c"load.126\00"
@store_name126 = private constant [10 x i8] c"store.126\00"

define internal void @case126(ptr %guard) {
  %p = getelementptr i8, ptr %guard, i64 -16
  %before = getelementptr i8, ptr %p, i64 -1
  call void @fill(ptr %before, i64 17)
  %loaded = call i126 @load126(ptr %p)
  %loadok = icmp eq i126 %loaded, 50041524547196832862260971681142384037
  call void @check(i1 %loadok, ptr @load_name126)
  call void @store126(ptr %p, i126 1512366075204170947332355369683137040)
  %bytes0 = call i1 @bytes_equal(ptr %p, i64 16, i64 18364758544493064720, i64 81985529216486895, i8 63)
  %prior0 = load i8, ptr %before
  %priorok0 = icmp eq i8 %prior0, -91
  %storeok0 = and i1 %bytes0, %priorok0
  call void @check(i1 %storeok0, ptr @store_name126)
  call void @store126(ptr %p, i126 85070591730234615865843651857942052863)
  %bytes1 = call i1 @bytes_equal(ptr %p, i64 16, i64 18446744073709551615, i64 4611686018427387903, i8 63)
  %prior1 = load i8, ptr %before
  %priorok1 = icmp eq i8 %prior1, -91
  %storeok1 = and i1 %bytes1, %priorok1
  call void @check(i1 %storeok1, ptr @store_name126)
  ret void
}
@load_name127 = private constant [9 x i8] c"load.127\00"
@store_name127 = private constant [10 x i8] c"store.127\00"

define internal void @case127(ptr %guard) {
  %p = getelementptr i8, ptr %guard, i64 -16
  %before = getelementptr i8, ptr %p, i64 -1
  call void @fill(ptr %before, i64 17)
  %loaded = call i127 @load127(ptr %p)
  %loadok = icmp eq i127 %loaded, 50041524547196832862260971681142384037
  call void @check(i1 %loadok, ptr @load_name127)
  call void @store127(ptr %p, i127 1512366075204170947332355369683137040)
  %bytes0 = call i1 @bytes_equal(ptr %p, i64 16, i64 18364758544493064720, i64 81985529216486895, i8 127)
  %prior0 = load i8, ptr %before
  %priorok0 = icmp eq i8 %prior0, -91
  %storeok0 = and i1 %bytes0, %priorok0
  call void @check(i1 %storeok0, ptr @store_name127)
  call void @store127(ptr %p, i127 170141183460469231731687303715884105727)
  %bytes1 = call i1 @bytes_equal(ptr %p, i64 16, i64 18446744073709551615, i64 9223372036854775807, i8 127)
  %prior1 = load i8, ptr %before
  %priorok1 = icmp eq i8 %prior1, -91
  %storeok1 = and i1 %bytes1, %priorok1
  call void @check(i1 %storeok1, ptr @store_name127)
  ret void
}
@load_name127_volatile = private constant [18 x i8] c"load.127_volatile\00"
@store_name127_volatile = private constant [19 x i8] c"store.127_volatile\00"

define internal void @case127_volatile(ptr %guard) {
  %p = getelementptr i8, ptr %guard, i64 -16
  %before = getelementptr i8, ptr %p, i64 -1
  call void @fill(ptr %before, i64 17)
  %loaded = call i127 @load127_volatile(ptr %p)
  %loadok = icmp eq i127 %loaded, 50041524547196832862260971681142384037
  call void @check(i1 %loadok, ptr @load_name127_volatile)
  call void @store127_volatile(ptr %p, i127 1512366075204170947332355369683137040)
  %bytes0 = call i1 @bytes_equal(ptr %p, i64 16, i64 18364758544493064720, i64 81985529216486895, i8 127)
  %prior0 = load i8, ptr %before
  %priorok0 = icmp eq i8 %prior0, -91
  %storeok0 = and i1 %bytes0, %priorok0
  call void @check(i1 %storeok0, ptr @store_name127_volatile)
  call void @store127_volatile(ptr %p, i127 170141183460469231731687303715884105727)
  %bytes1 = call i1 @bytes_equal(ptr %p, i64 16, i64 18446744073709551615, i64 9223372036854775807, i8 127)
  %prior1 = load i8, ptr %before
  %priorok1 = icmp eq i8 %prior1, -91
  %storeok1 = and i1 %bytes1, %priorok1
  call void @check(i1 %storeok1, ptr @store_name127_volatile)
  ret void
}
@load_name128 = private constant [9 x i8] c"load.128\00"
@store_name128 = private constant [10 x i8] c"store.128\00"

define internal void @case128(ptr %guard) {
  %p = getelementptr i8, ptr %guard, i64 -16
  %before = getelementptr i8, ptr %p, i64 -1
  call void @fill(ptr %before, i64 17)
  %loaded = call i128 @load128(ptr %p)
  %loadok = icmp eq i128 %loaded, 220182708007666064593948275397026489765
  call void @check(i1 %loadok, ptr @load_name128)
  call void @store128(ptr %p, i128 1512366075204170947332355369683137040)
  %bytes0 = call i1 @bytes_equal(ptr %p, i64 16, i64 18364758544493064720, i64 81985529216486895, i8 255)
  %prior0 = load i8, ptr %before
  %priorok0 = icmp eq i8 %prior0, -91
  %storeok0 = and i1 %bytes0, %priorok0
  call void @check(i1 %storeok0, ptr @store_name128)
  call void @store128(ptr %p, i128 340282366920938463463374607431768211455)
  %bytes1 = call i1 @bytes_equal(ptr %p, i64 16, i64 18446744073709551615, i64 18446744073709551615, i8 255)
  %prior1 = load i8, ptr %before
  %priorok1 = icmp eq i8 %prior1, -91
  %storeok1 = and i1 %bytes1, %priorok1
  call void @check(i1 %storeok1, ptr @store_name128)
  ret void
}

define i32 @main() {
  %pages = call ptr @mmap(ptr null, i64 8192, i32 3, i32 34, i32 -1, i64 0)
  %mapok = icmp ne ptr %pages, inttoptr (i64 -1 to ptr)
  br i1 %mapok, label %protect, label %failed
protect:
  %guard = getelementptr i8, ptr %pages, i64 4096
  %protected = call i32 @mprotect(ptr %guard, i64 4096, i32 0)
  %protectok = icmp eq i32 %protected, 0
  br i1 %protectok, label %run, label %failed
failed:
  %ignored = call i32 @puts(ptr @setup)
  ret i32 1
run:
  call void @case65(ptr %guard)
  call void @case65_volatile(ptr %guard)
  call void @case66(ptr %guard)
  call void @case67(ptr %guard)
  call void @case68(ptr %guard)
  call void @case69(ptr %guard)
  call void @case70(ptr %guard)
  call void @case71(ptr %guard)
  call void @case72(ptr %guard)
  call void @case73(ptr %guard)
  call void @case73_volatile(ptr %guard)
  call void @case74(ptr %guard)
  call void @case75(ptr %guard)
  call void @case76(ptr %guard)
  call void @case77(ptr %guard)
  call void @case78(ptr %guard)
  call void @case79(ptr %guard)
  call void @case80(ptr %guard)
  call void @case81(ptr %guard)
  call void @case81_volatile(ptr %guard)
  call void @case82(ptr %guard)
  call void @case83(ptr %guard)
  call void @case84(ptr %guard)
  call void @case85(ptr %guard)
  call void @case86(ptr %guard)
  call void @case87(ptr %guard)
  call void @case88(ptr %guard)
  call void @case89(ptr %guard)
  call void @case90(ptr %guard)
  call void @case91(ptr %guard)
  call void @case92(ptr %guard)
  call void @case93(ptr %guard)
  call void @case94(ptr %guard)
  call void @case95(ptr %guard)
  call void @case96(ptr %guard)
  call void @case96_volatile(ptr %guard)
  call void @case97(ptr %guard)
  call void @case98(ptr %guard)
  call void @case99(ptr %guard)
  call void @case100(ptr %guard)
  call void @case101(ptr %guard)
  call void @case102(ptr %guard)
  call void @case103(ptr %guard)
  call void @case104(ptr %guard)
  call void @case105(ptr %guard)
  call void @case106(ptr %guard)
  call void @case107(ptr %guard)
  call void @case108(ptr %guard)
  call void @case109(ptr %guard)
  call void @case110(ptr %guard)
  call void @case111(ptr %guard)
  call void @case112(ptr %guard)
  call void @case113(ptr %guard)
  call void @case113_volatile(ptr %guard)
  call void @case114(ptr %guard)
  call void @case115(ptr %guard)
  call void @case116(ptr %guard)
  call void @case117(ptr %guard)
  call void @case118(ptr %guard)
  call void @case119(ptr %guard)
  call void @case120(ptr %guard)
  call void @case121(ptr %guard)
  call void @case122(ptr %guard)
  call void @case123(ptr %guard)
  call void @case124(ptr %guard)
  call void @case125(ptr %guard)
  call void @case126(ptr %guard)
  call void @case127(ptr %guard)
  call void @case127_volatile(ptr %guard)
  call void @case128(ptr %guard)
  %unmapped = call i32 @munmap(ptr %pages, i64 8192)
  %failures = load i32, ptr @failures
  ret i32 %failures
}
