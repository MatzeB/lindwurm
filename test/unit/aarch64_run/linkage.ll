target triple = "aarch64-unknown-linux-gnu"
$same = comdat any

define internal i32 @local() { ret i32 7 }
define linkonce_odr i32 @same() comdat { ret i32 11 }

define i32 @other() {
  %x = call i32 @local()
  %y = call i32 @same()
  %sum = add i32 %x, %y
  ret i32 %sum
}
