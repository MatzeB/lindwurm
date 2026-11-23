declare { <2 x float>, <2 x float> } @pair()

define <2 x float> @first() #0 {
  %p = call { <2 x float>, <2 x float> } @pair()
  %a = extractvalue { <2 x float>, <2 x float> } %p, 0
  %b = extractvalue { <2 x float>, <2 x float> } %p, 1
  %s = fadd <2 x float> %a, %b
  ret <2 x float> %s
}

attributes #0 = { "target-cpu"="raptorlake" "target-features"="+avx,+avx2,+sse4.2" }
