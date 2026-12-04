target triple = "x86_64-unknown-linux-gnu"

define void @compare_and_copy(ptr %mem, ptr %out, i128 %expected, i128 %new, i1 %ordered) #0 {
entry:
  br i1 %ordered, label %acquire, label %relaxed
acquire:
  %strong = cmpxchg ptr %mem, i128 %expected, i128 %new acq_rel acquire, align 16
  br label %join
relaxed:
  %weak = cmpxchg weak ptr %mem, i128 %expected, i128 %new monotonic monotonic, align 16
  br label %join
join:
  %pair = phi { i128, i1 } [ %strong, %acquire ], [ %weak, %relaxed ]
  store { i128, i1 } %pair, ptr %out, align 16
  ret void
}

define void @compare_direct(ptr %mem, ptr %out, i128 %expected, i128 %new) #0 {
  %pair = cmpxchg ptr %mem, i128 %expected, i128 %new seq_cst monotonic, align 16
  store { i128, i1 } %pair, ptr %out, align 16
  ret void
}

attributes #0 = { "target-features"="+cx16" }
