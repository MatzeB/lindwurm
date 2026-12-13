target triple = "x86_64-unknown-linux-gnu"

define void @narrow(ptr %out, ptr %a, ptr %b) #0 {
  %x = load <16 x i32>, ptr %a, align 1
  %y = load <16 x i32>, ptr %b, align 1
  %sum = add <16 x i32> %x, %y
  store <16 x i32> %sum, ptr %out, align 1
  ret void
}

define void @wide(ptr %out, ptr %a, ptr %b) #1 {
  %x = load <16 x i32>, ptr %a, align 1
  %y = load <16 x i32>, ptr %b, align 1
  %sum = add <16 x i32> %x, %y
  store <16 x i32> %sum, ptr %out, align 1
  ret void
}

attributes #0 = { nobuiltin "target-cpu"="znver5" "prefer-vector-width"="256" "min-legal-vector-width"="256" "sample-profile-suffix-elision-policy"="selected" }
attributes #1 = { "target-cpu"="znver5" "prefer-vector-width"="256" "min-legal-vector-width"="512" }
