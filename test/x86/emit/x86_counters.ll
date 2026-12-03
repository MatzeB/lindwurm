target triple = "x86_64-unknown-linux-gnu"

declare i64 @llvm.x86.rdtsc()
declare {i64, i32} @llvm.x86.rdtscp()
declare i64 @llvm.x86.rdpmc(i32)
declare i64 @llvm.x86.rdpru(i32)
declare i32 @llvm.x86.rdpid()

define i64 @ordered_tsc(ptr %p, i32 %value) {
  %first = call i64 @llvm.x86.rdtsc()
  store i32 %value, ptr %p, align 4
  %second = call i64 @llvm.x86.rdtsc()
  %delta = sub i64 %second, %first
  ret i64 %delta
}

define i64 @timestamp_aux(ptr %p) {
  %pair = call {i64, i32} @llvm.x86.rdtscp()
  %timestamp = extractvalue {i64, i32} %pair, 0
  %aux = extractvalue {i64, i32} %pair, 1
  store i32 %aux, ptr %p, align 4
  ret i64 %timestamp
}

define i64 @pmc(i32 %counter) {
  %result = call i64 @llvm.x86.rdpmc(i32 %counter)
  ret i64 %result
}

define i64 @pru(i32 %counter) "target-features"="+rdpru" {
  %result = call i64 @llvm.x86.rdpru(i32 %counter)
  ret i64 %result
}

define i32 @pid() "target-features"="+rdpid" {
  %result = call i32 @llvm.x86.rdpid()
  ret i32 %result
}

define void @discard_tsc() {
  call i64 @llvm.x86.rdtsc()
  ret void
}

define {i64, i32} @rdtscp_pair() {
  %pair = call {i64, i32} @llvm.x86.rdtscp()
  ret {i64, i32} %pair
}

define i32 @rdtscp_aux_only() {
  %pair = call {i64, i32} @llvm.x86.rdtscp()
  %aux = extractvalue {i64, i32} %pair, 1
  ret i32 %aux
}
