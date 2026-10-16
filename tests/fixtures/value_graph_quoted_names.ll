%"quoted type" = type { i32 }
@"quoted name" = global i32 1
@"\01_escaped" = global i32 2
@"semi;colon" = global i32 3
define i32 @"function (odd)"(i32 %"some arg") {
"entry block":
  %"result name" = add i32 %"some arg", 1
  %"quote\22inside" = add i32 %"result name", 2
  br label %"1st"
1st:
  %loaded = load i32, ptr @"quoted name"
  %result = add i32 %loaded, %"quote\22inside"
  ret i32 %result
}
