target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

@a = private constant x86_fp80 0xK4002A000000000000000, align 16 ; 10
@b = private constant x86_fp80 0xK40018000000000000000, align 16 ; 4
@observed = internal global x86_fp80 zeroinitializer, align 16
@failures = internal global i32 0
@divide = private constant [12 x i8] c"x87 divide\00\00"
@stored = private constant [10 x i8] c"x87 store\00"
@raw = private constant [13 x i8] c"x87 raw bits\00"

@label_zero = private constant [13 x i8] c"literal zero\00"
@label_one = private constant [12 x i8] c"literal one\00"
@label_negative_zero = private constant [22 x i8] c"literal negative zero\00"
@label_single = private constant [15 x i8] c"literal single\00"
@label_double = private constant [15 x i8] c"literal double\00"
@label_store = private constant [14 x i8] c"literal store\00"
declare i32 @puts(ptr)
declare double @call_homes(ptr, ptr, ptr)
declare i64 @opaque_call_home(ptr)
declare x86_fp80 @literal_zero()
declare x86_fp80 @literal_one()
declare x86_fp80 @literal_negative_zero()
declare x86_fp80 @literal_single()
declare x86_fp80 @literal_double()
declare void @literal_store(ptr)

define x86_fp80 @read_extended(ptr %address) {
  %value = load volatile x86_fp80, ptr %address, align 16
  ret x86_fp80 %value
}

define internal void @check(i1 %ok, ptr %label) {
  br i1 %ok, label %done, label %bad
bad:
  %unused = call i32 @puts(ptr %label)
  %old = load i32, ptr @failures
  %next = add i32 %old, 1
  store i32 %next, ptr @failures
  br label %done
done:
  ret void
}

define i32 @main() {
  %q = call double @call_homes(ptr @a, ptr @b, ptr @observed)
  %q_ok = fcmp oeq double %q, 2.5
  call void @check(i1 %q_ok, ptr @divide)
  %copy = load x86_fp80, ptr @observed, align 16
  %copy_ok = fcmp oeq x86_fp80 %copy, 0xK4002A000000000000000
  call void @check(i1 %copy_ok, ptr @stored)
  %bits = call i64 @opaque_call_home(ptr @a)
  %bits_ok = icmp eq i64 %bits, -6917529027641081856
  call void @check(i1 %bits_ok, ptr @raw)
  %zero = call x86_fp80 @literal_zero()
  %zero_bits = bitcast x86_fp80 %zero to i80
  %zero_ok = icmp eq i80 %zero_bits, 0
  call void @check(i1 %zero_ok, ptr @label_zero)
  %one = call x86_fp80 @literal_one()
  %one_bits = bitcast x86_fp80 %one to i80
  %one_ok = icmp eq i80 %one_bits, 302222231531620438900736
  call void @check(i1 %one_ok, ptr @label_one)
  %negative_zero = call x86_fp80 @literal_negative_zero()
  %negative_zero_bits = bitcast x86_fp80 %negative_zero to i80
  %negative_zero_ok = icmp eq i80 %negative_zero_bits, 604462909807314587353088
  call void @check(i1 %negative_zero_ok, ptr @label_negative_zero)
  %single = call x86_fp80 @literal_single()
  %single_bits = bitcast x86_fp80 %single to i80
  %single_ok = icmp eq i80 %single_bits, 302242984118703362146304
  call void @check(i1 %single_ok, ptr @label_single)
  %double = call x86_fp80 @literal_double()
  %double_bits = bitcast x86_fp80 %double to i80
  %double_ok = icmp eq i80 %double_bits, 302222231531620447289344
  call void @check(i1 %double_ok, ptr @label_double)
  call void @literal_store(ptr @observed)
  %store = load x86_fp80, ptr @observed, align 16
  %store_bits = bitcast x86_fp80 %store to i80
  %store_ok = icmp eq i80 %store_bits, 302222231531620438900737
  call void @check(i1 %store_ok, ptr @label_store)
  %status = load i32, ptr @failures
  ret i32 %status
}
