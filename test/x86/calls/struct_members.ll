; Results whose members take the third and fourth register of their kind, and
; structs with a vector member on the stack. struct_members_check.ll calls
; them; cg.struct_members.t links the two with llc's code both ways.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define { <2 x double>, <2 x double>, <2 x double> } @three_vectors(double %x) {
  %v0 = fadd double %x, 0.0
  %c0a = insertelement <2 x double> poison, double %v0, i32 0
  %c0b = insertelement <2 x double> %c0a, double %v0, i32 1
  %s0 = insertvalue { <2 x double>, <2 x double>, <2 x double> } poison, <2 x double> %c0b, 0
  %v1 = fadd double %x, 1.0
  %c1a = insertelement <2 x double> poison, double %v1, i32 0
  %c1b = insertelement <2 x double> %c1a, double %v1, i32 1
  %s1 = insertvalue { <2 x double>, <2 x double>, <2 x double> } %s0, <2 x double> %c1b, 1
  %v2 = fadd double %x, 2.0
  %c2a = insertelement <2 x double> poison, double %v2, i32 0
  %c2b = insertelement <2 x double> %c2a, double %v2, i32 1
  %s2 = insertvalue { <2 x double>, <2 x double>, <2 x double> } %s1, <2 x double> %c2b, 2
  ret { <2 x double>, <2 x double>, <2 x double> } %s2
}

define { <2 x double>, <2 x double>, <2 x double>, <2 x double> } @four_vectors(double %x) {
  %v0 = fadd double %x, 0.0
  %c0a = insertelement <2 x double> poison, double %v0, i32 0
  %c0b = insertelement <2 x double> %c0a, double %v0, i32 1
  %s0 = insertvalue { <2 x double>, <2 x double>, <2 x double>, <2 x double> } poison, <2 x double> %c0b, 0
  %v1 = fadd double %x, 1.0
  %c1a = insertelement <2 x double> poison, double %v1, i32 0
  %c1b = insertelement <2 x double> %c1a, double %v1, i32 1
  %s1 = insertvalue { <2 x double>, <2 x double>, <2 x double>, <2 x double> } %s0, <2 x double> %c1b, 1
  %v2 = fadd double %x, 2.0
  %c2a = insertelement <2 x double> poison, double %v2, i32 0
  %c2b = insertelement <2 x double> %c2a, double %v2, i32 1
  %s2 = insertvalue { <2 x double>, <2 x double>, <2 x double>, <2 x double> } %s1, <2 x double> %c2b, 2
  %v3 = fadd double %x, 3.0
  %c3a = insertelement <2 x double> poison, double %v3, i32 0
  %c3b = insertelement <2 x double> %c3a, double %v3, i32 1
  %s3 = insertvalue { <2 x double>, <2 x double>, <2 x double>, <2 x double> } %s2, <2 x double> %c3b, 3
  ret { <2 x double>, <2 x double>, <2 x double>, <2 x double> } %s3
}

define { double, double, double } @three_doubles(double %x) {
  %v0 = fadd double %x, 0.0
  %s0 = insertvalue { double, double, double } poison, double %v0, 0
  %v1 = fadd double %x, 1.0
  %s1 = insertvalue { double, double, double } %s0, double %v1, 1
  %v2 = fadd double %x, 2.0
  %s2 = insertvalue { double, double, double } %s1, double %v2, 2
  ret { double, double, double } %s2
}

define fastcc { double, double, double, double } @fast_doubles(double %x) {
  %v0 = fadd double %x, 0.0
  %s0 = insertvalue { double, double, double, double } poison, double %v0, 0
  %v1 = fadd double %x, 1.0
  %s1 = insertvalue { double, double, double, double } %s0, double %v1, 1
  %v2 = fadd double %x, 2.0
  %s2 = insertvalue { double, double, double, double } %s1, double %v2, 2
  %v3 = fadd double %x, 3.0
  %s3 = insertvalue { double, double, double, double } %s2, double %v3, 3
  ret { double, double, double, double } %s3
}

define fastcc { float, float, float, float, float } @fast_five(double %x) {
  %v0 = fadd double %x, 0.0
  %c0 = fptrunc double %v0 to float
  %s0 = insertvalue { float, float, float, float, float } poison, float %c0, 0
  %v1 = fadd double %x, 1.0
  %c1 = fptrunc double %v1 to float
  %s1 = insertvalue { float, float, float, float, float } %s0, float %c1, 1
  %v2 = fadd double %x, 2.0
  %c2 = fptrunc double %v2 to float
  %s2 = insertvalue { float, float, float, float, float } %s1, float %c2, 2
  %v3 = fadd double %x, 3.0
  %c3 = fptrunc double %v3 to float
  %s3 = insertvalue { float, float, float, float, float } %s2, float %c3, 3
  %v4 = fadd double %x, 4.0
  %c4 = fptrunc double %v4 to float
  %s4 = insertvalue { float, float, float, float, float } %s3, float %c4, 4
  ret { float, float, float, float, float } %s4
}

define { half, half, half } @three_halves(double %x) {
  %v0 = fadd double %x, 0.0
  %c0 = fptrunc double %v0 to half
  %s0 = insertvalue { half, half, half } poison, half %c0, 0
  %v1 = fadd double %x, 1.0
  %c1 = fptrunc double %v1 to half
  %s1 = insertvalue { half, half, half } %s0, half %c1, 1
  %v2 = fadd double %x, 2.0
  %c2 = fptrunc double %v2 to half
  %s2 = insertvalue { half, half, half } %s1, half %c2, 2
  ret { half, half, half } %s2
}

define { double, <2 x double>, double, i32 } @mixed(double %x) {
  %v0 = fadd double %x, 0.0
  %s0 = insertvalue { double, <2 x double>, double, i32 } poison, double %v0, 0
  %v1 = fadd double %x, 1.0
  %c1a = insertelement <2 x double> poison, double %v1, i32 0
  %c1b = insertelement <2 x double> %c1a, double %v1, i32 1
  %s1 = insertvalue { double, <2 x double>, double, i32 } %s0, <2 x double> %c1b, 1
  %v2 = fadd double %x, 2.0
  %s2 = insertvalue { double, <2 x double>, double, i32 } %s1, double %v2, 2
  %v3 = fadd double %x, 3.0
  %c3 = fptosi double %v3 to i32
  %s3 = insertvalue { double, <2 x double>, double, i32 } %s2, i32 %c3, 3
  ret { double, <2 x double>, double, i32 } %s3
}

define double @on_stack(<2 x double> %a0, <2 x double> %a1, <2 x double> %a2, <2 x double> %a3, <2 x double> %a4, <2 x double> %a5, <2 x double> %a6, { double, <2 x double>, <2 x double> } %s) {
  %v = extractvalue { double, <2 x double>, <2 x double> } %s, 1
  %w = extractvalue { double, <2 x double>, <2 x double> } %s, 2
  %x = extractelement <2 x double> %v, i32 1
  %y = extractelement <2 x double> %w, i32 0
  %r = fsub double %x, %y
  ret double %r
}
