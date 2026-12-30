target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@counter = thread_local global i32 5
@external_name = thread_local alias i32, ptr @counter
@local_name = dso_local thread_local alias i32, ptr @external_name
declare ptr @llvm.threadlocal.address.p0(ptr)

define ptr @address() {
  ret ptr @external_name
}

define i32 @read_alias() {
  %p = call ptr @llvm.threadlocal.address.p0(ptr @local_name)
  %v = load i32, ptr %p
  ret i32 %v
}
