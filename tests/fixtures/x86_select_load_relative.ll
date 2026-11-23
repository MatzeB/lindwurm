declare ptr @llvm.load.relative.i64(ptr, i64)
declare ptr @llvm.load.relative.i32(ptr, i32)

define ptr @wide(ptr %table, i64 %index) {
  %slot = call ptr @llvm.load.relative.i64(ptr %table, i64 %index)
  ret ptr %slot
}

define ptr @narrow(ptr %table, i32 %index) {
  %slot = call ptr @llvm.load.relative.i32(ptr %table, i32 %index)
  ret ptr %slot
}

define ptr @constant_offset(ptr %table) {
  %slot = call ptr @llvm.load.relative.i64(ptr %table, i64 8)
  ret ptr %slot
}
