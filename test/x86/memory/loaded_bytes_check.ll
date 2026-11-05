; Independent checks of unaligned byte tilings and aliased observations.
target triple = "x86_64-unknown-linux-gnu"
@data = internal global [24 x i8] zeroinitializer
@failures = internal global i32 0
declare i32 @puts(ptr)
declare i64 @read_reduction(ptr)
declare <2 x i32> @read_pairs(ptr, ptr)
declare <2 x i32> @read_columns(ptr, ptr)
declare <2 x i32> @read_hole(ptr, ptr)
declare <2 x i32> @read_volatile(ptr, ptr)
declare <2 x i32> @read_after_alias_store(ptr, ptr)
declare <2 x i32> @read_after_disjoint_store(ptr, ptr)
declare <2 x i32> @read_shared(ptr, ptr)
@name_read_pairs = private constant [11 x i8] c"read_pairs\00"
@name_read_columns = private constant [13 x i8] c"read_columns\00"
@name_read_hole = private constant [10 x i8] c"read_hole\00"
@name_read_volatile = private constant [14 x i8] c"read_volatile\00"
@name_read_after_alias_store = private constant [23 x i8] c"read_after_alias_store\00"
@name_read_after_disjoint_store = private constant [26 x i8] c"read_after_disjoint_store\00"
@name_read_shared = private constant [12 x i8] c"read_shared\00"
@name_read_reduction = private constant [15 x i8] c"read_reduction\00"

define internal void @check(i1 %ok, ptr %name) {
entry:
  br i1 %ok, label %done, label %bad
bad:
  %old = load i32, ptr @failures
  %next = add i32 %old, 1
  store i32 %next, ptr @failures
  %unused = call i32 @puts(ptr %name)
  br label %done
done:
  ret void
}

define internal void @reset() {
entry:
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %p = getelementptr i8, ptr @data, i64 %i
  %byte = trunc i64 %i to i8
  store i8 %byte, ptr %p
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, 24
  br i1 %more, label %loop, label %done
done:
  ret void
}

define i32 @main() {
entry:
  %input = getelementptr i8, ptr @data, i64 1
  %output = getelementptr i8, ptr @data, i64 12
  %overlap = getelementptr i8, ptr @data, i64 2
  call void @reset()
  %read_pairs = call <2 x i32> @read_pairs(ptr %input, ptr %output)
  %read_pairs_lo = extractelement <2 x i32> %read_pairs, i32 0
  %read_pairs_hi = extractelement <2 x i32> %read_pairs, i32 1
  %read_pairs_a = icmp eq i32 %read_pairs_lo, 67305985
  %read_pairs_b = icmp eq i32 %read_pairs_hi, 134678021
  %read_pairs_ok = and i1 %read_pairs_a, %read_pairs_b
  call void @check(i1 %read_pairs_ok, ptr @name_read_pairs)
  call void @reset()
  %read_columns = call <2 x i32> @read_columns(ptr %input, ptr %output)
  %read_columns_lo = extractelement <2 x i32> %read_columns, i32 0
  %read_columns_hi = extractelement <2 x i32> %read_columns, i32 1
  %read_columns_a = icmp eq i32 %read_columns_lo, 67305985
  %read_columns_b = icmp eq i32 %read_columns_hi, 134678021
  %read_columns_ok = and i1 %read_columns_a, %read_columns_b
  call void @check(i1 %read_columns_ok, ptr @name_read_columns)
  call void @reset()
  %read_hole = call <2 x i32> @read_hole(ptr %input, ptr %output)
  %read_hole_lo = extractelement <2 x i32> %read_hole, i32 0
  %read_hole_hi = extractelement <2 x i32> %read_hole, i32 1
  %read_hole_a = icmp eq i32 %read_hole_lo, 67305985
  %read_hole_b = icmp eq i32 %read_hole_hi, 117900805
  %read_hole_ok = and i1 %read_hole_a, %read_hole_b
  call void @check(i1 %read_hole_ok, ptr @name_read_hole)
  call void @reset()
  %read_volatile = call <2 x i32> @read_volatile(ptr %input, ptr %output)
  %read_volatile_lo = extractelement <2 x i32> %read_volatile, i32 0
  %read_volatile_hi = extractelement <2 x i32> %read_volatile, i32 1
  %read_volatile_a = icmp eq i32 %read_volatile_lo, 67305985
  %read_volatile_b = icmp eq i32 %read_volatile_hi, 134678021
  %read_volatile_ok = and i1 %read_volatile_a, %read_volatile_b
  call void @check(i1 %read_volatile_ok, ptr @name_read_volatile)
  call void @reset()
  %read_after_alias_store = call <2 x i32> @read_after_alias_store(ptr %input, ptr %output)
  %read_after_alias_store_lo = extractelement <2 x i32> %read_after_alias_store, i32 0
  %read_after_alias_store_hi = extractelement <2 x i32> %read_after_alias_store, i32 1
  %read_after_alias_store_a = icmp eq i32 %read_after_alias_store_lo, 67305985
  %read_after_alias_store_b = icmp eq i32 %read_after_alias_store_hi, 134678021
  %read_after_alias_store_ok = and i1 %read_after_alias_store_a, %read_after_alias_store_b
  call void @check(i1 %read_after_alias_store_ok, ptr @name_read_after_alias_store)
  call void @reset()
  %read_after_disjoint_store = call <2 x i32> @read_after_disjoint_store(ptr %input, ptr %output)
  %read_after_disjoint_store_lo = extractelement <2 x i32> %read_after_disjoint_store, i32 0
  %read_after_disjoint_store_hi = extractelement <2 x i32> %read_after_disjoint_store, i32 1
  %read_after_disjoint_store_a = icmp eq i32 %read_after_disjoint_store_lo, 67305985
  %read_after_disjoint_store_b = icmp eq i32 %read_after_disjoint_store_hi, 134678021
  %read_after_disjoint_store_ok = and i1 %read_after_disjoint_store_a, %read_after_disjoint_store_b
  call void @check(i1 %read_after_disjoint_store_ok, ptr @name_read_after_disjoint_store)
  call void @reset()
  %read_shared = call <2 x i32> @read_shared(ptr %input, ptr %overlap)
  %read_shared_lo = extractelement <2 x i32> %read_shared, i32 0
  %read_shared_hi = extractelement <2 x i32> %read_shared, i32 1
  %read_shared_a = icmp eq i32 %read_shared_lo, 67305985
  %read_shared_b = icmp eq i32 %read_shared_hi, 134678021
  %read_shared_ok = and i1 %read_shared_a, %read_shared_b
  call void @check(i1 %read_shared_ok, ptr @name_read_shared)
  call void @reset()
  %reduced = call i64 @read_reduction(ptr %input)
  %reduced_ok = icmp eq i64 %reduced, 578437695752307201
  call void @check(i1 %reduced_ok, ptr @name_read_reduction)
  %result = load i32, ptr @failures
  ret i32 %result
}
