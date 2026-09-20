  $ PATH=${TESTDIR}/..:$PATH

  $ parser_test.py ${TESTDIR}/calls.ll
  declare void @plain()
  declare fastcc i32 @fast(i32)
  declare void @variadic(ptr, ...)
  declare void @llvm.dbg.value(metadata, metadata, metadata)
  declare float @llvm.experimental.constrained.fadd.f32(float, float, metadata, metadata)
  declare void @llvm.assume(i1)
  define fastcc i32 @conventions(i32 %a, ptr %fp) {
  0:
    %direct = call fastcc i32 (i32) @fast(i32 %a)
    %tail = tail call fastcc i32 (i32) @fast(i32 %direct)
    call x86_stdcallcc void (i32) %fp(i32 %tail)
    call cc 1023 void () %fp()
    notail call void () @plain()
    %last = musttail call fastcc i32 (i32, ptr) @conventions(i32 %a, ptr %fp)
    ret i32 %last
  }
  define void @forwarding(ptr %p, ...) {
  0:
    musttail call void (ptr, ...) @variadic(ptr %p, ...)
    ret void
  }
  define void @other_space(ptr addrspace(1) %fp) {
  0:
    call addrspace(1) void () %fp()
    ret void
  }
  define i32 @inline_asm(i32 %x) {
  0:
    call void () asm "nop", ""()
    %swapped = call i32 (i32) asm "bswap $0", "=r,r"(i32 %x)
    call void () asm sideeffect alignstack inteldialect unwind "int3", "~{dirflag},~{fpsr},~{flags}"()
    ret i32 %swapped
  }
  define void @bundles(i32 %x, ptr %p) {
  0:
    call void () @plain() [ "deopt"(i32 %x, ptr %p) ]
    call void () @plain() [ "deopt"(), "other"(i32 1) ]
    call void (i1) @llvm.assume(i1 true) [ "align"(ptr %p, i64 8), "nonnull"(ptr %p) ]
    call void () @plain() #0 [ "tagged"(metadata !0) ]
    ret void
  }
  define float @metadata_operands(i32 %x, float %f) {
  0:
    call void (metadata, metadata, metadata) @llvm.dbg.value(metadata i32 %later, metadata !0, metadata !DIExpression())
    %later = add i32 %x, 1
    call void (metadata, metadata, metadata) @llvm.dbg.value(metadata !{}, metadata !"string", metadata !1)
    call void (metadata, metadata, metadata) @llvm.dbg.value(metadata i32 7, metadata !0, metadata !DIExpression(DW_OP_plus_uconst, 4))
    %sum = call float (float, float, metadata, metadata) @llvm.experimental.constrained.fadd.f32(float %f, float 1.000000e+00, metadata !"round.dynamic", metadata !"fpexcept.strict")
    ret float %sum
  }
  attributes #0 = { nounwind }
  !0 = !{}
  !1 = !{!0}
