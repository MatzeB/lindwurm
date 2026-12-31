target triple = "aarch64-unknown-linux-gnu"



; Compares of vectors with zero on either side, against their llc copies.

define i64 @ieq(i64 %a, i64 %b) {
  %v = bitcast i64 %a to <4 x i16>
  %c = icmp eq <4 x i16> %v, zeroinitializer
  %s = sext <4 x i1> %c to <4 x i16>
  %r = bitcast <4 x i16> %s to i64
  ret i64 %r
}

define i64 @ieql(i64 %a, i64 %b) {
  %v = bitcast i64 %a to <4 x i16>
  %c = icmp eq <4 x i16> zeroinitializer, %v
  %s = sext <4 x i1> %c to <4 x i16>
  %r = bitcast <4 x i16> %s to i64
  ret i64 %r
}

define i64 @ine(i64 %a, i64 %b) {
  %v = bitcast i64 %a to <4 x i16>
  %c = icmp ne <4 x i16> %v, zeroinitializer
  %s = sext <4 x i1> %c to <4 x i16>
  %r = bitcast <4 x i16> %s to i64
  ret i64 %r
}

define i64 @inel(i64 %a, i64 %b) {
  %v = bitcast i64 %a to <4 x i16>
  %c = icmp ne <4 x i16> zeroinitializer, %v
  %s = sext <4 x i1> %c to <4 x i16>
  %r = bitcast <4 x i16> %s to i64
  ret i64 %r
}

define i64 @iugt(i64 %a, i64 %b) {
  %v = bitcast i64 %a to <4 x i16>
  %c = icmp ugt <4 x i16> %v, zeroinitializer
  %s = sext <4 x i1> %c to <4 x i16>
  %r = bitcast <4 x i16> %s to i64
  ret i64 %r
}

define i64 @iugtl(i64 %a, i64 %b) {
  %v = bitcast i64 %a to <4 x i16>
  %c = icmp ugt <4 x i16> zeroinitializer, %v
  %s = sext <4 x i1> %c to <4 x i16>
  %r = bitcast <4 x i16> %s to i64
  ret i64 %r
}

define i64 @iuge(i64 %a, i64 %b) {
  %v = bitcast i64 %a to <4 x i16>
  %c = icmp uge <4 x i16> %v, zeroinitializer
  %s = sext <4 x i1> %c to <4 x i16>
  %r = bitcast <4 x i16> %s to i64
  ret i64 %r
}

define i64 @iugel(i64 %a, i64 %b) {
  %v = bitcast i64 %a to <4 x i16>
  %c = icmp uge <4 x i16> zeroinitializer, %v
  %s = sext <4 x i1> %c to <4 x i16>
  %r = bitcast <4 x i16> %s to i64
  ret i64 %r
}

define i64 @iult(i64 %a, i64 %b) {
  %v = bitcast i64 %a to <4 x i16>
  %c = icmp ult <4 x i16> %v, zeroinitializer
  %s = sext <4 x i1> %c to <4 x i16>
  %r = bitcast <4 x i16> %s to i64
  ret i64 %r
}

define i64 @iultl(i64 %a, i64 %b) {
  %v = bitcast i64 %a to <4 x i16>
  %c = icmp ult <4 x i16> zeroinitializer, %v
  %s = sext <4 x i1> %c to <4 x i16>
  %r = bitcast <4 x i16> %s to i64
  ret i64 %r
}

define i64 @iule(i64 %a, i64 %b) {
  %v = bitcast i64 %a to <4 x i16>
  %c = icmp ule <4 x i16> %v, zeroinitializer
  %s = sext <4 x i1> %c to <4 x i16>
  %r = bitcast <4 x i16> %s to i64
  ret i64 %r
}

define i64 @iulel(i64 %a, i64 %b) {
  %v = bitcast i64 %a to <4 x i16>
  %c = icmp ule <4 x i16> zeroinitializer, %v
  %s = sext <4 x i1> %c to <4 x i16>
  %r = bitcast <4 x i16> %s to i64
  ret i64 %r
}

define i64 @isgt(i64 %a, i64 %b) {
  %v = bitcast i64 %a to <4 x i16>
  %c = icmp sgt <4 x i16> %v, zeroinitializer
  %s = sext <4 x i1> %c to <4 x i16>
  %r = bitcast <4 x i16> %s to i64
  ret i64 %r
}

define i64 @isgtl(i64 %a, i64 %b) {
  %v = bitcast i64 %a to <4 x i16>
  %c = icmp sgt <4 x i16> zeroinitializer, %v
  %s = sext <4 x i1> %c to <4 x i16>
  %r = bitcast <4 x i16> %s to i64
  ret i64 %r
}

define i64 @isge(i64 %a, i64 %b) {
  %v = bitcast i64 %a to <4 x i16>
  %c = icmp sge <4 x i16> %v, zeroinitializer
  %s = sext <4 x i1> %c to <4 x i16>
  %r = bitcast <4 x i16> %s to i64
  ret i64 %r
}

define i64 @isgel(i64 %a, i64 %b) {
  %v = bitcast i64 %a to <4 x i16>
  %c = icmp sge <4 x i16> zeroinitializer, %v
  %s = sext <4 x i1> %c to <4 x i16>
  %r = bitcast <4 x i16> %s to i64
  ret i64 %r
}

define i64 @islt(i64 %a, i64 %b) {
  %v = bitcast i64 %a to <4 x i16>
  %c = icmp slt <4 x i16> %v, zeroinitializer
  %s = sext <4 x i1> %c to <4 x i16>
  %r = bitcast <4 x i16> %s to i64
  ret i64 %r
}

define i64 @isltl(i64 %a, i64 %b) {
  %v = bitcast i64 %a to <4 x i16>
  %c = icmp slt <4 x i16> zeroinitializer, %v
  %s = sext <4 x i1> %c to <4 x i16>
  %r = bitcast <4 x i16> %s to i64
  ret i64 %r
}

define i64 @isle(i64 %a, i64 %b) {
  %v = bitcast i64 %a to <4 x i16>
  %c = icmp sle <4 x i16> %v, zeroinitializer
  %s = sext <4 x i1> %c to <4 x i16>
  %r = bitcast <4 x i16> %s to i64
  ret i64 %r
}

define i64 @islel(i64 %a, i64 %b) {
  %v = bitcast i64 %a to <4 x i16>
  %c = icmp sle <4 x i16> zeroinitializer, %v
  %s = sext <4 x i1> %c to <4 x i16>
  %r = bitcast <4 x i16> %s to i64
  ret i64 %r
}

define i64 @foeq(i64 %a, i64 %b) {
  %v = bitcast i64 %a to <2 x float>
  %c = fcmp oeq <2 x float> %v, zeroinitializer
  %s = sext <2 x i1> %c to <2 x i32>
  %r = bitcast <2 x i32> %s to i64
  ret i64 %r
}

define i64 @foeql(i64 %a, i64 %b) {
  %v = bitcast i64 %a to <2 x float>
  %c = fcmp oeq <2 x float> <float -0.0, float 0.0>, %v
  %s = sext <2 x i1> %c to <2 x i32>
  %r = bitcast <2 x i32> %s to i64
  ret i64 %r
}

define i64 @fogt(i64 %a, i64 %b) {
  %v = bitcast i64 %a to <2 x float>
  %c = fcmp ogt <2 x float> %v, zeroinitializer
  %s = sext <2 x i1> %c to <2 x i32>
  %r = bitcast <2 x i32> %s to i64
  ret i64 %r
}

define i64 @fogtl(i64 %a, i64 %b) {
  %v = bitcast i64 %a to <2 x float>
  %c = fcmp ogt <2 x float> <float -0.0, float 0.0>, %v
  %s = sext <2 x i1> %c to <2 x i32>
  %r = bitcast <2 x i32> %s to i64
  ret i64 %r
}

define i64 @foge(i64 %a, i64 %b) {
  %v = bitcast i64 %a to <2 x float>
  %c = fcmp oge <2 x float> %v, zeroinitializer
  %s = sext <2 x i1> %c to <2 x i32>
  %r = bitcast <2 x i32> %s to i64
  ret i64 %r
}

define i64 @fogel(i64 %a, i64 %b) {
  %v = bitcast i64 %a to <2 x float>
  %c = fcmp oge <2 x float> <float -0.0, float 0.0>, %v
  %s = sext <2 x i1> %c to <2 x i32>
  %r = bitcast <2 x i32> %s to i64
  ret i64 %r
}

define i64 @folt(i64 %a, i64 %b) {
  %v = bitcast i64 %a to <2 x float>
  %c = fcmp olt <2 x float> %v, zeroinitializer
  %s = sext <2 x i1> %c to <2 x i32>
  %r = bitcast <2 x i32> %s to i64
  ret i64 %r
}

define i64 @foltl(i64 %a, i64 %b) {
  %v = bitcast i64 %a to <2 x float>
  %c = fcmp olt <2 x float> <float -0.0, float 0.0>, %v
  %s = sext <2 x i1> %c to <2 x i32>
  %r = bitcast <2 x i32> %s to i64
  ret i64 %r
}

define i64 @fole(i64 %a, i64 %b) {
  %v = bitcast i64 %a to <2 x float>
  %c = fcmp ole <2 x float> %v, zeroinitializer
  %s = sext <2 x i1> %c to <2 x i32>
  %r = bitcast <2 x i32> %s to i64
  ret i64 %r
}

define i64 @folel(i64 %a, i64 %b) {
  %v = bitcast i64 %a to <2 x float>
  %c = fcmp ole <2 x float> <float -0.0, float 0.0>, %v
  %s = sext <2 x i1> %c to <2 x i32>
  %r = bitcast <2 x i32> %s to i64
  ret i64 %r
}

define i64 @fone(i64 %a, i64 %b) {
  %v = bitcast i64 %a to <2 x float>
  %c = fcmp one <2 x float> %v, zeroinitializer
  %s = sext <2 x i1> %c to <2 x i32>
  %r = bitcast <2 x i32> %s to i64
  ret i64 %r
}

define i64 @fonel(i64 %a, i64 %b) {
  %v = bitcast i64 %a to <2 x float>
  %c = fcmp one <2 x float> <float -0.0, float 0.0>, %v
  %s = sext <2 x i1> %c to <2 x i32>
  %r = bitcast <2 x i32> %s to i64
  ret i64 %r
}

define i64 @ford(i64 %a, i64 %b) {
  %v = bitcast i64 %a to <2 x float>
  %c = fcmp ord <2 x float> %v, zeroinitializer
  %s = sext <2 x i1> %c to <2 x i32>
  %r = bitcast <2 x i32> %s to i64
  ret i64 %r
}

define i64 @fordl(i64 %a, i64 %b) {
  %v = bitcast i64 %a to <2 x float>
  %c = fcmp ord <2 x float> <float -0.0, float 0.0>, %v
  %s = sext <2 x i1> %c to <2 x i32>
  %r = bitcast <2 x i32> %s to i64
  ret i64 %r
}

define i64 @fueq(i64 %a, i64 %b) {
  %v = bitcast i64 %a to <2 x float>
  %c = fcmp ueq <2 x float> %v, zeroinitializer
  %s = sext <2 x i1> %c to <2 x i32>
  %r = bitcast <2 x i32> %s to i64
  ret i64 %r
}

define i64 @fueql(i64 %a, i64 %b) {
  %v = bitcast i64 %a to <2 x float>
  %c = fcmp ueq <2 x float> <float -0.0, float 0.0>, %v
  %s = sext <2 x i1> %c to <2 x i32>
  %r = bitcast <2 x i32> %s to i64
  ret i64 %r
}

define i64 @fugt(i64 %a, i64 %b) {
  %v = bitcast i64 %a to <2 x float>
  %c = fcmp ugt <2 x float> %v, zeroinitializer
  %s = sext <2 x i1> %c to <2 x i32>
  %r = bitcast <2 x i32> %s to i64
  ret i64 %r
}

define i64 @fugtl(i64 %a, i64 %b) {
  %v = bitcast i64 %a to <2 x float>
  %c = fcmp ugt <2 x float> <float -0.0, float 0.0>, %v
  %s = sext <2 x i1> %c to <2 x i32>
  %r = bitcast <2 x i32> %s to i64
  ret i64 %r
}

define i64 @fuge(i64 %a, i64 %b) {
  %v = bitcast i64 %a to <2 x float>
  %c = fcmp uge <2 x float> %v, zeroinitializer
  %s = sext <2 x i1> %c to <2 x i32>
  %r = bitcast <2 x i32> %s to i64
  ret i64 %r
}

define i64 @fugel(i64 %a, i64 %b) {
  %v = bitcast i64 %a to <2 x float>
  %c = fcmp uge <2 x float> <float -0.0, float 0.0>, %v
  %s = sext <2 x i1> %c to <2 x i32>
  %r = bitcast <2 x i32> %s to i64
  ret i64 %r
}

define i64 @fult(i64 %a, i64 %b) {
  %v = bitcast i64 %a to <2 x float>
  %c = fcmp ult <2 x float> %v, zeroinitializer
  %s = sext <2 x i1> %c to <2 x i32>
  %r = bitcast <2 x i32> %s to i64
  ret i64 %r
}

define i64 @fultl(i64 %a, i64 %b) {
  %v = bitcast i64 %a to <2 x float>
  %c = fcmp ult <2 x float> <float -0.0, float 0.0>, %v
  %s = sext <2 x i1> %c to <2 x i32>
  %r = bitcast <2 x i32> %s to i64
  ret i64 %r
}

define i64 @fule(i64 %a, i64 %b) {
  %v = bitcast i64 %a to <2 x float>
  %c = fcmp ule <2 x float> %v, zeroinitializer
  %s = sext <2 x i1> %c to <2 x i32>
  %r = bitcast <2 x i32> %s to i64
  ret i64 %r
}

define i64 @fulel(i64 %a, i64 %b) {
  %v = bitcast i64 %a to <2 x float>
  %c = fcmp ule <2 x float> <float -0.0, float 0.0>, %v
  %s = sext <2 x i1> %c to <2 x i32>
  %r = bitcast <2 x i32> %s to i64
  ret i64 %r
}

define i64 @fune(i64 %a, i64 %b) {
  %v = bitcast i64 %a to <2 x float>
  %c = fcmp une <2 x float> %v, zeroinitializer
  %s = sext <2 x i1> %c to <2 x i32>
  %r = bitcast <2 x i32> %s to i64
  ret i64 %r
}

define i64 @funel(i64 %a, i64 %b) {
  %v = bitcast i64 %a to <2 x float>
  %c = fcmp une <2 x float> <float -0.0, float 0.0>, %v
  %s = sext <2 x i1> %c to <2 x i32>
  %r = bitcast <2 x i32> %s to i64
  ret i64 %r
}

define i64 @funo(i64 %a, i64 %b) {
  %v = bitcast i64 %a to <2 x float>
  %c = fcmp uno <2 x float> %v, zeroinitializer
  %s = sext <2 x i1> %c to <2 x i32>
  %r = bitcast <2 x i32> %s to i64
  ret i64 %r
}

define i64 @funol(i64 %a, i64 %b) {
  %v = bitcast i64 %a to <2 x float>
  %c = fcmp uno <2 x float> <float -0.0, float 0.0>, %v
  %s = sext <2 x i1> %c to <2 x i32>
  %r = bitcast <2 x i32> %s to i64
  ret i64 %r
}
