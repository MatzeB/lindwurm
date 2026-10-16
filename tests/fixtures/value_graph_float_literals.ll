@half = global half 1.5
@bfloat = global bfloat -2.0
@float = global float 1.0
@inexact = global float 0x3FB99999A0000000
@double = global double 2.5e+10
@hex = global double 0x400921FB54442D18
@c99 = global double 0x1.8p+1
@inf = global double +inf
@negative_inf = global float -inf
@qnan = global double +qnan
@snan = global float +snan(0x1)
@nan_payload = global double -nan(0xDEAD)
@extended = global x86_fp80 0xK4000C90FDAA22168C235
@extended_decimal = global x86_fp80 1.0
@quad = global fp128 0xL00000000000000004000000000000000
@quad_decimal = global fp128 0.1
@ppc = global ppc_fp128 0xM3FF00000000000000000000000000000
@ppc_decimal = global ppc_fp128 0.1
@half_bits = global half 0xH3C00
@bfloat_bits = global bfloat 0xR3F80
@float_bits = global float f0x3F800000
define i1 @compare(float %f) {
entry:
  %first = fcmp true float %f, 1.0
  %second = fcmp false float %f, 2.0
  %result = or i1 %first, %second
  ret i1 %result
}
