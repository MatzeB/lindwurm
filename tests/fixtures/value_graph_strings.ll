@hello = constant [6 x i8] c"hello\00"
@escaped = constant [4 x i8] c"\22\5C\0A\00"
@nested = global [2 x [2 x i8]] [[2 x i8] c"ab", [2 x i8] c"\22\5C"]
