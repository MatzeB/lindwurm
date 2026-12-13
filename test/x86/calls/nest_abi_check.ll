; This module is compiled apart from nest_abi.ll so the ABI is observable
; in each direction when only one module is compiled with Lindwurm.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

@chain = private constant i64 37
@pointer = global ptr @peer_chain

@entry_name = private constant [12 x i8] c"chain entry\00"
@decl_name = private constant [11 x i8] c"decl chain\00"
@site_name = private constant [11 x i8] c"site chain\00"
@indirect_name = private constant [15 x i8] c"indirect chain\00"
@tail_name = private constant [16 x i8] c"tail via memory\00"
@stack_name = private constant [15 x i8] c"musttail stack\00"
@inreg_name = private constant [15 x i8] c"inreg boundary\00"

declare i32 @puts(ptr)
declare i64 @chain_entry(i64, ptr nest, i64)
declare i64 @decl_chain(i64, ptr, i64)
declare i64 @site_chain(i64, ptr, i64)
declare i64 @indirect_chain(ptr, i64, ptr, i64)
declare i64 @tail_indirect_chain(ptr, i64, ptr, i64)
declare i64 @musttail_chain(ptr nest, i64, i64, i64, i64, i64, i64, i64, i64)
declare i64 @stack_entry(ptr nest, i64, i64, i64, i64, i64, i64, i64, i64)
declare inreg double @inreg_boundary(i64 inreg, i64, i64, i64, i64, i64, i64 inreg, double inreg)

define i64 @peer_chain(i64 %lo, ptr nest %chain, i64 %hi) {
  %r = tail call i64 @chain_entry(i64 %lo, ptr nest %chain, i64 %hi)
  ret i64 %r
}

define i64 @peer_chain_site(i64 %lo, ptr nest %chain, i64 %hi) {
  %r = tail call i64 @chain_entry(i64 %lo, ptr nest %chain, i64 %hi)
  ret i64 %r
}

define i64 @peer_stack(ptr nest %chain, i64 %a0, i64 %a1, i64 %a2, i64 %a3, i64 %a4, i64 %a5, i64 %a6, i64 %a7) {
  %r = musttail call i64 @stack_entry(ptr nest %chain, i64 %a0, i64 %a1, i64 %a2, i64 %a3, i64 %a4, i64 %a5, i64 %a6, i64 %a7)
  ret i64 %r
}

define internal i32 @check(i64 %got, i64 %expected, ptr %name) {
  %ok = icmp eq i64 %got, %expected
  br i1 %ok, label %pass, label %fail
pass:
  ret i32 0
fail:
  call i32 @puts(ptr %name)
  ret i32 1
}

define i32 @main() {
  %entry = call i64 @chain_entry(i64 5, ptr nest @chain, i64 11)
  %e0 = call i32 @check(i64 %entry, i64 63, ptr @entry_name)
  %decl = call i64 @decl_chain(i64 5, ptr @chain, i64 11)
  %e1 = call i32 @check(i64 %decl, i64 100, ptr @decl_name)
  %site = call i64 @site_chain(i64 5, ptr @chain, i64 11)
  %e2 = call i32 @check(i64 %site, i64 63, ptr @site_name)
  %indirect = call i64 @indirect_chain(ptr @peer_chain, i64 5, ptr @chain, i64 11)
  %e3 = call i32 @check(i64 %indirect, i64 63, ptr @indirect_name)
  %tail = call i64 @tail_indirect_chain(ptr @pointer, i64 5, ptr @chain, i64 11)
  %e4 = call i32 @check(i64 %tail, i64 63, ptr @tail_name)
  %stack = call i64 @musttail_chain(ptr nest @chain, i64 1, i64 2, i64 3, i64 4, i64 5, i64 6, i64 7, i64 8)
  %e5 = call i32 @check(i64 %stack, i64 239, ptr @stack_name)
  %v = call inreg double @inreg_boundary(i64 inreg 4, i64 8, i64 16, i64 32, i64 64, i64 128, i64 inreg 256, double inreg 1.5)
  %correct = fcmp oeq double %v, 2.615000e+02
  %matched = zext i1 %correct to i64
  %e6 = call i32 @check(i64 %matched, i64 1, ptr @inreg_name)
  %s0 = add i32 %e0, %e1
  %s1 = add i32 %s0, %e2
  %s2 = add i32 %s1, %e3
  %s3 = add i32 %s2, %e4
  %s4 = add i32 %s3, %e5
  %s5 = add i32 %s4, %e6
  ret i32 %s5
}
