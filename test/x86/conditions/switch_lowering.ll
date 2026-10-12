; Switches compare at the selector's own width, sign-extended to 32 bits:
; signed bounds are immediates and `jl` needs no bias. Destinations that
; share a dense range get one `bt` of a mask each (richards' schedule).

declare void @a()
declare void @b()
declare void @c()
declare void @d()

define void @masks(i32 %state) {
entry:
  switch i32 %state, label %out [
    i32 3, label %three
    i32 0, label %low
    i32 1, label %low
    i32 2, label %high
    i32 4, label %high
    i32 5, label %high
    i32 6, label %high
    i32 7, label %high
  ]
three:
  call void @a()
  ret void
low:
  call void @b()
  ret void
high:
  call void @c()
  ret void
out:
  ret void
}

define void @tree(i32 %x) {
entry:
  switch i32 %x, label %out [
    i32 -100000, label %one
    i32 7, label %two
    i32 1000000, label %three
    i32 2000000000, label %four
  ]
one:
  call void @a()
  ret void
two:
  call void @b()
  ret void
three:
  call void @c()
  ret void
four:
  call void @d()
  ret void
out:
  ret void
}

define void @narrow(i8 %x) {
entry:
  switch i8 %x, label %out [
    i8 -128, label %one
    i8 -3, label %two
    i8 -2, label %two
    i8 100, label %three
  ]
one:
  call void @a()
  ret void
two:
  call void @b()
  ret void
three:
  call void @c()
  ret void
out:
  ret void
}
