target triple = "x86_64-unknown-linux-gnu"

@data = global i32 42

declare i32 @external()

define i32 @first() {
  ret i32 1
}

define i32 @second() {
  ret i32 2
}
