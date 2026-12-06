target triple = "x86_64-unknown-linux-gnu"

@external_values = global [4 x i64] [i64 11, i64 22, i64 33, i64 44], align 8
@results = private constant [12 x i32] [i32 10, i32 32, i32 64, i32 9, i32 76, i32 54, i32 21, i32 -1, i32 43, i32 18, i32 11, i32 30]
@table_message = private constant [15 x i8] c"dispatch table\00"
@address_message = private constant [17 x i8] c"symbol addresses\00"

declare ptr @local_address()
declare i64 @local_element(i64)
declare i64 @local_byte_offset(i64)
declare i64 @external_element(i64)
declare void @dense_dispatch(i32, ptr)
declare i32 @puts(ptr)

define void @record(ptr %out, i32 %value) {
  store i32 %value, ptr %out, align 4
  ret void
}

define internal i32 @check(i1 %ok, ptr %message) {
  br i1 %ok, label %pass, label %fail
pass:
  ret i32 0
fail:
  call i32 @puts(ptr %message)
  ret i32 1
}

define i32 @main() {
entry:
  %out = alloca i32, align 4
  %ptr = call ptr @local_address()
  %direct = load i64, ptr %ptr, align 8
  %indexed = call i64 @local_element(i64 1)
  %byte_offset = call i64 @local_byte_offset(i64 16)
  %external = call i64 @external_element(i64 3)
  %a = icmp eq i64 %direct, 45
  %b = icmp eq i64 %indexed, 61
  %c = icmp eq i64 %external, 44
  %d = icmp eq i64 %byte_offset, 45
  %ab = and i1 %a, %b
  %cd = and i1 %c, %d
  %addresses = and i1 %ab, %cd
  %address_errors = call i32 @check(i1 %addresses, ptr @address_message)
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %loop ]
  %errors = phi i32 [ %address_errors, %entry ], [ %total, %loop ]
  call void @dense_dispatch(i32 %i, ptr %out)
  %result = load i32, ptr %out, align 4
  %expected_ptr = getelementptr [12 x i32], ptr @results, i32 0, i32 %i
  %expected = load i32, ptr %expected_ptr, align 4
  %correct = icmp eq i32 %result, %expected
  %error = call i32 @check(i1 %correct, ptr @table_message)
  %total = add i32 %errors, %error
  %next = add i32 %i, 1
  %continue = icmp ult i32 %next, 12
  br i1 %continue, label %loop, label %end
end:
  call void @dense_dispatch(i32 -1, ptr %out)
  %negative = load i32, ptr %out, align 4
  call void @dense_dispatch(i32 12, ptr %out)
  %past = load i32, ptr %out, align 4
  %left = icmp eq i32 %negative, -1
  %right = icmp eq i32 %past, -1
  %ok = and i1 %left, %right
  %range_errors = call i32 @check(i1 %ok, ptr @table_message)
  %return = add i32 %total, %range_errors
  ret i32 %return
}
