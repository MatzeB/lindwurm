target triple = "x86_64-unknown-linux-gnu"
declare x86_fp80 @llvm.ceil.f80(x86_fp80)
define x86_fp80 @ceil80(x86_fp80 %x) "target-features"="+sse4.1" {
  %y = call x86_fp80 @llvm.ceil.f80(x86_fp80 %x)
  ret x86_fp80 %y
}
declare x86_fp80 @llvm.floor.f80(x86_fp80)
define x86_fp80 @floor80(x86_fp80 %x) "target-features"="+sse4.1" {
  %y = call x86_fp80 @llvm.floor.f80(x86_fp80 %x)
  ret x86_fp80 %y
}
declare x86_fp80 @llvm.nearbyint.f80(x86_fp80)
define x86_fp80 @nearbyint80(x86_fp80 %x) "target-features"="+sse4.1" {
  %y = call x86_fp80 @llvm.nearbyint.f80(x86_fp80 %x)
  ret x86_fp80 %y
}
declare x86_fp80 @llvm.rint.f80(x86_fp80)
define x86_fp80 @rint80(x86_fp80 %x) "target-features"="+sse4.1" {
  %y = call x86_fp80 @llvm.rint.f80(x86_fp80 %x)
  ret x86_fp80 %y
}
declare x86_fp80 @llvm.roundeven.f80(x86_fp80)
define x86_fp80 @roundeven80(x86_fp80 %x) "target-features"="+sse4.1" {
  %y = call x86_fp80 @llvm.roundeven.f80(x86_fp80 %x)
  ret x86_fp80 %y
}
declare x86_fp80 @llvm.trunc.f80(x86_fp80)
define x86_fp80 @trunc80(x86_fp80 %x) "target-features"="+sse4.1" {
  %y = call x86_fp80 @llvm.trunc.f80(x86_fp80 %x)
  ret x86_fp80 %y
}
declare x86_fp80 @llvm.round.f80(x86_fp80)
define x86_fp80 @round80(x86_fp80 %x) "target-features"="+sse4.1" {
  %y = call x86_fp80 @llvm.round.f80(x86_fp80 %x)
  ret x86_fp80 %y
}