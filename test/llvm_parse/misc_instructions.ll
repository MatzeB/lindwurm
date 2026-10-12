; extractvalue, insertvalue, freeze, va_arg and ptrtoaddr.
%pair = type { i32, [2 x i8] }

define i8 @extract(%pair %agg, [3 x { i16, ptr }] %array) {
  %first = extractvalue %pair %agg, 0
  %byte = extractvalue %pair %agg, 1, 1
  %whole = extractvalue %pair %agg, 1
  %pointer = extractvalue [3 x { i16, ptr }] %array, 2, 1
  %noted = extractvalue %pair %agg, 0, !note !0
  ret i8 %byte
}

define %pair @insert(%pair %agg, i32 %x, i8 %b) {
  %a = insertvalue %pair %agg, i32 %x, 0
  %c = insertvalue %pair %a, i8 %b, 1, 0
  %d = insertvalue %pair %c, [2 x i8] zeroinitializer, 1, !note !0
  %built = insertvalue { i32, ptr } poison, i32 %x, 0
  ret %pair %d
}

define i32 @frozen(i32 %x, ptr %p, <2 x i1> %mask) {
  %a = freeze i32 %x
  %b = freeze ptr %p
  %c = freeze <2 x i1> %mask
  %d = freeze i32 poison
  %sum = add i32 %a, %d
  ret i32 %sum
}

define i32 @variadic(ptr %list, ...) {
  %int = va_arg ptr %list, i32
  %pointer = va_arg ptr %list, ptr
  %double = va_arg ptr %list, double
  ret i32 %int
}

define i64 @address(ptr %p, <2 x ptr> %ps) {
  %address = ptrtoaddr ptr %p to i64
  %addresses = ptrtoaddr <2 x ptr> %ps to <2 x i64>
  ret i64 %address
}

; An attribute group that is only referenced is an empty one.
declare void @references_undefined_group() #42

!0 = !{}
