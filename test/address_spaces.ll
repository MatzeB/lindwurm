; The datalayout says where functions (P), global variables (G) and allocas (A)
; are unless they say otherwise, and that is what need not be written out.
target datalayout = "e-P1-G2-A3"

@variable = global i32 0
@elsewhere = addrspace(4) global i32 0
@function_pointer = global ptr addrspace(1) @callee

declare void @callee()

define ptr addrspace(3) @caller(ptr addrspace(1) %fp) {
  %local = alloca i32
  %explicit = alloca i32, addrspace(3)
  call void @callee()
  call addrspace(1) void %fp()
  store ptr addrspace(2) @variable, ptr addrspace(3) %local
  %sum = call i32 @llvm.umax.i32(i32 1, i32 2)
  ret ptr addrspace(3) %local
}

define void @in_data_space() addrspace(0) {
  %in_data_space = alloca i32, addrspace(0)
  call addrspace(0) void @in_data_space()
  ret void
}

@variable_in_data_space = addrspace(0) global i32 0
