; A function or call is in the program address space of the datalayout (P)
; unless it says otherwise. Global variables and allocas are in address space 0
; then: their address spaces (G, A) only stand behind `addrspace("G")` and
; `addrspace("A")`.
target datalayout = "e-P1-G2-A3"

@variable = global i32 0
@symbolic = addrspace("G") global ptr addrspace("P") @callee
@elsewhere = addrspace(4) global i32 0
@function_pointer = global ptr addrspace(1) @callee

declare void @callee()

define ptr addrspace(3) @caller(ptr addrspace(1) %fp) {
  %local = alloca i32, addrspace("A")
  %explicit = alloca i32, addrspace(3)
  %plain = alloca i32
  call void @callee()
  call addrspace(1) void %fp()
  store ptr @variable, ptr addrspace(3) %local
  store ptr addrspace(2) @symbolic, ptr %plain
  %sum = call i32 @llvm.umax.i32(i32 1, i32 2)
  ret ptr addrspace(3) %local
}

define void @in_data_space() addrspace(0) {
  call addrspace(0) void @in_data_space()
  ret void
}
