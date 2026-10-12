target triple = "x86_64-apple-darwin"

declare signext i8 @callee(i8 signext)

define signext i8 @call_extend(i8 signext %x) "frame-pointer"="all" {
  %result = call i8 @callee(i8 %x)
  %sum = add i8 %result, %x
  ret i8 %sum
}
