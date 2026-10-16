declare float @sqrtf(float)
declare { float, float } @pair(float)
declare <2 x double> @vector(<2 x double>)
define float @fast_calls(float %a) {
entry:
  %root = call fast float @sqrtf(float %a)
  %tail = tail call nnan nsz float @sqrtf(float %root)
  %two = call ninf { float, float } @pair(float %tail)
  %vec = call contract <2 x double> @vector(<2 x double> zeroinitializer)
  ret float %tail
}
define float @fast_phi(float %a, i1 %c) {
entry:
  br i1 %c, label %yes, label %no
yes:
  br label %join
no:
  br label %join
join:
  %chosen = phi fast float [ %a, %yes ], [ %a, %no ]
  ret float %chosen
}
