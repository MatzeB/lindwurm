target datalayout = "e-i24:32:32"
%opaque = type opaque
@defined = global i24 0
@external = external global i24
@weak = weak global i24 0
@optional = extern_weak global i24
@unknown = external global %opaque

define dereferenceable(12) ptr @callee() { ret ptr null }
declare dereferenceable_or_null(24) ptr @nullable()

define void @facts(ptr sret(i24) %sret, ptr byval(i24) %byval, ptr byref(i24) %byref, ptr preallocated(i24) %preallocated, ptr dereferenceable(7) dereferenceable_or_null(19) %certain, ptr dereferenceable_or_null(13) %optional_arg, ptr %plain, ptr %fn, i64 %count, ptr inalloca(i24) %inalloca) {
entry:
  %single = alloca i24
  %one = alloca i24, i32 1
  %boolean = alloca i24, i1 true
  %array = alloca i24, i32 2
  %dynamic = alloca i24, i64 %count
  %scaled = alloca <vscale x 2 x i32>
  %inherited = call ptr @callee()
  %smaller = call dereferenceable(5) ptr @callee()
  %larger = call dereferenceable(17) ptr @callee()
  %conditional = call dereferenceable_or_null(30) ptr @callee()
  %nullable_call = call ptr @nullable()
  %indirect = call dereferenceable_or_null(6) ptr %fn()
  %loaded = load ptr, ptr %plain, !dereferenceable !0, !dereferenceable_or_null !1
  %zero = load ptr, ptr %plain, !dereferenceable !2, !dereferenceable_or_null !1
  %unknown_load = load ptr, ptr %plain
  %cast = inttoptr i64 16 to ptr, !dereferenceable_or_null !1
  %offset = getelementptr i8, ptr %certain, i64 0
  ret void
}

declare void @protected(ptr dereferenceable(4) %protected_arg) #0
declare void @read_only(ptr dereferenceable(4) %read_only_arg) memory(read) nosync
declare void @free_only(ptr dereferenceable(4) %free_only_arg) nofree
declare void @sync_only(ptr dereferenceable(4) %sync_only_arg) nosync
define void @contracted(ptr %entry_arg) nofree nosync {
  %fresh = call ptr @callee()
  ret void
}
attributes #0 = { nofree nosync }
!0 = !{i64 9}
!1 = !{i64 32}
!2 = !{i64 0}
