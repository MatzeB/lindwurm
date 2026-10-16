define float @floating_math(float %a, float %b) {
entry:
  %neg = fneg fast float %a
  %sum = fadd reassoc nnan float %neg, %b
  %difference = fsub float %sum, %a
  %product = fmul ninf nsz float %difference, %b
  %quotient = fdiv arcp float %product, %a
  %remainder = frem contract afn float %quotient, %b
  %test = fcmp nnan olt float %remainder, %a
  %result = select i1 %test, float %remainder, float %b
  ret float %result
}
define <2 x i1> @floating_vector(<2 x double> %a, <2 x double> %b) {
entry:
  %sum = fadd <2 x double> %a, %b
  %test = fcmp ord <2 x double> %sum, %a
  ret <2 x i1> %test
}
