; Calls every function of vector_masks.ll on pseudo-random bytes and
; prints a checksum of each output, to compare with llc's build.

@format = private constant [11 x i8] c"%s %016lx\0A\00"
@in = global [256 x i8] zeroinitializer, align 16
@in2 = global [256 x i8] zeroinitializer, align 16
@out = global [256 x i8] zeroinitializer, align 16
declare i32 @printf(ptr, ...)
declare void @icmp_eq_v16i8(ptr, ptr, ptr)
@name.icmp_eq_v16i8 = private constant [14 x i8] c"icmp_eq_v16i8\00"
declare void @icmp_ne_v16i8(ptr, ptr, ptr)
@name.icmp_ne_v16i8 = private constant [14 x i8] c"icmp_ne_v16i8\00"
declare void @icmp_sgt_v16i8(ptr, ptr, ptr)
@name.icmp_sgt_v16i8 = private constant [15 x i8] c"icmp_sgt_v16i8\00"
declare void @icmp_sge_v16i8(ptr, ptr, ptr)
@name.icmp_sge_v16i8 = private constant [15 x i8] c"icmp_sge_v16i8\00"
declare void @icmp_slt_v16i8(ptr, ptr, ptr)
@name.icmp_slt_v16i8 = private constant [15 x i8] c"icmp_slt_v16i8\00"
declare void @icmp_sle_v16i8(ptr, ptr, ptr)
@name.icmp_sle_v16i8 = private constant [15 x i8] c"icmp_sle_v16i8\00"
declare void @icmp_ugt_v16i8(ptr, ptr, ptr)
@name.icmp_ugt_v16i8 = private constant [15 x i8] c"icmp_ugt_v16i8\00"
declare void @icmp_uge_v16i8(ptr, ptr, ptr)
@name.icmp_uge_v16i8 = private constant [15 x i8] c"icmp_uge_v16i8\00"
declare void @icmp_ult_v16i8(ptr, ptr, ptr)
@name.icmp_ult_v16i8 = private constant [15 x i8] c"icmp_ult_v16i8\00"
declare void @icmp_ule_v16i8(ptr, ptr, ptr)
@name.icmp_ule_v16i8 = private constant [15 x i8] c"icmp_ule_v16i8\00"
declare void @icmp_eq_v8i16(ptr, ptr, ptr)
@name.icmp_eq_v8i16 = private constant [14 x i8] c"icmp_eq_v8i16\00"
declare void @icmp_ne_v8i16(ptr, ptr, ptr)
@name.icmp_ne_v8i16 = private constant [14 x i8] c"icmp_ne_v8i16\00"
declare void @icmp_sgt_v8i16(ptr, ptr, ptr)
@name.icmp_sgt_v8i16 = private constant [15 x i8] c"icmp_sgt_v8i16\00"
declare void @icmp_sge_v8i16(ptr, ptr, ptr)
@name.icmp_sge_v8i16 = private constant [15 x i8] c"icmp_sge_v8i16\00"
declare void @icmp_slt_v8i16(ptr, ptr, ptr)
@name.icmp_slt_v8i16 = private constant [15 x i8] c"icmp_slt_v8i16\00"
declare void @icmp_sle_v8i16(ptr, ptr, ptr)
@name.icmp_sle_v8i16 = private constant [15 x i8] c"icmp_sle_v8i16\00"
declare void @icmp_ugt_v8i16(ptr, ptr, ptr)
@name.icmp_ugt_v8i16 = private constant [15 x i8] c"icmp_ugt_v8i16\00"
declare void @icmp_uge_v8i16(ptr, ptr, ptr)
@name.icmp_uge_v8i16 = private constant [15 x i8] c"icmp_uge_v8i16\00"
declare void @icmp_ult_v8i16(ptr, ptr, ptr)
@name.icmp_ult_v8i16 = private constant [15 x i8] c"icmp_ult_v8i16\00"
declare void @icmp_ule_v8i16(ptr, ptr, ptr)
@name.icmp_ule_v8i16 = private constant [15 x i8] c"icmp_ule_v8i16\00"
declare void @icmp_eq_v4i32(ptr, ptr, ptr)
@name.icmp_eq_v4i32 = private constant [14 x i8] c"icmp_eq_v4i32\00"
declare void @icmp_ne_v4i32(ptr, ptr, ptr)
@name.icmp_ne_v4i32 = private constant [14 x i8] c"icmp_ne_v4i32\00"
declare void @icmp_sgt_v4i32(ptr, ptr, ptr)
@name.icmp_sgt_v4i32 = private constant [15 x i8] c"icmp_sgt_v4i32\00"
declare void @icmp_sge_v4i32(ptr, ptr, ptr)
@name.icmp_sge_v4i32 = private constant [15 x i8] c"icmp_sge_v4i32\00"
declare void @icmp_slt_v4i32(ptr, ptr, ptr)
@name.icmp_slt_v4i32 = private constant [15 x i8] c"icmp_slt_v4i32\00"
declare void @icmp_sle_v4i32(ptr, ptr, ptr)
@name.icmp_sle_v4i32 = private constant [15 x i8] c"icmp_sle_v4i32\00"
declare void @icmp_ugt_v4i32(ptr, ptr, ptr)
@name.icmp_ugt_v4i32 = private constant [15 x i8] c"icmp_ugt_v4i32\00"
declare void @icmp_uge_v4i32(ptr, ptr, ptr)
@name.icmp_uge_v4i32 = private constant [15 x i8] c"icmp_uge_v4i32\00"
declare void @icmp_ult_v4i32(ptr, ptr, ptr)
@name.icmp_ult_v4i32 = private constant [15 x i8] c"icmp_ult_v4i32\00"
declare void @icmp_ule_v4i32(ptr, ptr, ptr)
@name.icmp_ule_v4i32 = private constant [15 x i8] c"icmp_ule_v4i32\00"
declare void @icmp_eq_v8i32(ptr, ptr, ptr)
@name.icmp_eq_v8i32 = private constant [14 x i8] c"icmp_eq_v8i32\00"
declare void @icmp_ne_v8i32(ptr, ptr, ptr)
@name.icmp_ne_v8i32 = private constant [14 x i8] c"icmp_ne_v8i32\00"
declare void @icmp_sgt_v8i32(ptr, ptr, ptr)
@name.icmp_sgt_v8i32 = private constant [15 x i8] c"icmp_sgt_v8i32\00"
declare void @icmp_sge_v8i32(ptr, ptr, ptr)
@name.icmp_sge_v8i32 = private constant [15 x i8] c"icmp_sge_v8i32\00"
declare void @icmp_slt_v8i32(ptr, ptr, ptr)
@name.icmp_slt_v8i32 = private constant [15 x i8] c"icmp_slt_v8i32\00"
declare void @icmp_sle_v8i32(ptr, ptr, ptr)
@name.icmp_sle_v8i32 = private constant [15 x i8] c"icmp_sle_v8i32\00"
declare void @icmp_ugt_v8i32(ptr, ptr, ptr)
@name.icmp_ugt_v8i32 = private constant [15 x i8] c"icmp_ugt_v8i32\00"
declare void @icmp_uge_v8i32(ptr, ptr, ptr)
@name.icmp_uge_v8i32 = private constant [15 x i8] c"icmp_uge_v8i32\00"
declare void @icmp_ult_v8i32(ptr, ptr, ptr)
@name.icmp_ult_v8i32 = private constant [15 x i8] c"icmp_ult_v8i32\00"
declare void @icmp_ule_v8i32(ptr, ptr, ptr)
@name.icmp_ule_v8i32 = private constant [15 x i8] c"icmp_ule_v8i32\00"
declare void @icmp_eq_v32i8(ptr, ptr, ptr)
@name.icmp_eq_v32i8 = private constant [14 x i8] c"icmp_eq_v32i8\00"
declare void @icmp_ne_v32i8(ptr, ptr, ptr)
@name.icmp_ne_v32i8 = private constant [14 x i8] c"icmp_ne_v32i8\00"
declare void @icmp_sgt_v32i8(ptr, ptr, ptr)
@name.icmp_sgt_v32i8 = private constant [15 x i8] c"icmp_sgt_v32i8\00"
declare void @icmp_sge_v32i8(ptr, ptr, ptr)
@name.icmp_sge_v32i8 = private constant [15 x i8] c"icmp_sge_v32i8\00"
declare void @icmp_slt_v32i8(ptr, ptr, ptr)
@name.icmp_slt_v32i8 = private constant [15 x i8] c"icmp_slt_v32i8\00"
declare void @icmp_sle_v32i8(ptr, ptr, ptr)
@name.icmp_sle_v32i8 = private constant [15 x i8] c"icmp_sle_v32i8\00"
declare void @icmp_ugt_v32i8(ptr, ptr, ptr)
@name.icmp_ugt_v32i8 = private constant [15 x i8] c"icmp_ugt_v32i8\00"
declare void @icmp_uge_v32i8(ptr, ptr, ptr)
@name.icmp_uge_v32i8 = private constant [15 x i8] c"icmp_uge_v32i8\00"
declare void @icmp_ult_v32i8(ptr, ptr, ptr)
@name.icmp_ult_v32i8 = private constant [15 x i8] c"icmp_ult_v32i8\00"
declare void @icmp_ule_v32i8(ptr, ptr, ptr)
@name.icmp_ule_v32i8 = private constant [15 x i8] c"icmp_ule_v32i8\00"
declare void @icmp_eq_v16i16(ptr, ptr, ptr)
@name.icmp_eq_v16i16 = private constant [15 x i8] c"icmp_eq_v16i16\00"
declare void @icmp_ne_v16i16(ptr, ptr, ptr)
@name.icmp_ne_v16i16 = private constant [15 x i8] c"icmp_ne_v16i16\00"
declare void @icmp_sgt_v16i16(ptr, ptr, ptr)
@name.icmp_sgt_v16i16 = private constant [16 x i8] c"icmp_sgt_v16i16\00"
declare void @icmp_sge_v16i16(ptr, ptr, ptr)
@name.icmp_sge_v16i16 = private constant [16 x i8] c"icmp_sge_v16i16\00"
declare void @icmp_slt_v16i16(ptr, ptr, ptr)
@name.icmp_slt_v16i16 = private constant [16 x i8] c"icmp_slt_v16i16\00"
declare void @icmp_sle_v16i16(ptr, ptr, ptr)
@name.icmp_sle_v16i16 = private constant [16 x i8] c"icmp_sle_v16i16\00"
declare void @icmp_ugt_v16i16(ptr, ptr, ptr)
@name.icmp_ugt_v16i16 = private constant [16 x i8] c"icmp_ugt_v16i16\00"
declare void @icmp_uge_v16i16(ptr, ptr, ptr)
@name.icmp_uge_v16i16 = private constant [16 x i8] c"icmp_uge_v16i16\00"
declare void @icmp_ult_v16i16(ptr, ptr, ptr)
@name.icmp_ult_v16i16 = private constant [16 x i8] c"icmp_ult_v16i16\00"
declare void @icmp_ule_v16i16(ptr, ptr, ptr)
@name.icmp_ule_v16i16 = private constant [16 x i8] c"icmp_ule_v16i16\00"
declare void @icmp_eq_v2i64(ptr, ptr, ptr)
@name.icmp_eq_v2i64 = private constant [14 x i8] c"icmp_eq_v2i64\00"
declare void @icmp_ne_v2i64(ptr, ptr, ptr)
@name.icmp_ne_v2i64 = private constant [14 x i8] c"icmp_ne_v2i64\00"
declare void @icmp_sgt_v2i64(ptr, ptr, ptr)
@name.icmp_sgt_v2i64 = private constant [15 x i8] c"icmp_sgt_v2i64\00"
declare void @icmp_sge_v2i64(ptr, ptr, ptr)
@name.icmp_sge_v2i64 = private constant [15 x i8] c"icmp_sge_v2i64\00"
declare void @icmp_slt_v2i64(ptr, ptr, ptr)
@name.icmp_slt_v2i64 = private constant [15 x i8] c"icmp_slt_v2i64\00"
declare void @icmp_sle_v2i64(ptr, ptr, ptr)
@name.icmp_sle_v2i64 = private constant [15 x i8] c"icmp_sle_v2i64\00"
declare void @icmp_ugt_v2i64(ptr, ptr, ptr)
@name.icmp_ugt_v2i64 = private constant [15 x i8] c"icmp_ugt_v2i64\00"
declare void @icmp_uge_v2i64(ptr, ptr, ptr)
@name.icmp_uge_v2i64 = private constant [15 x i8] c"icmp_uge_v2i64\00"
declare void @icmp_ult_v2i64(ptr, ptr, ptr)
@name.icmp_ult_v2i64 = private constant [15 x i8] c"icmp_ult_v2i64\00"
declare void @icmp_ule_v2i64(ptr, ptr, ptr)
@name.icmp_ule_v2i64 = private constant [15 x i8] c"icmp_ule_v2i64\00"
declare void @icmp_eq_v4i64(ptr, ptr, ptr)
@name.icmp_eq_v4i64 = private constant [14 x i8] c"icmp_eq_v4i64\00"
declare void @icmp_ne_v4i64(ptr, ptr, ptr)
@name.icmp_ne_v4i64 = private constant [14 x i8] c"icmp_ne_v4i64\00"
declare void @icmp_sgt_v4i64(ptr, ptr, ptr)
@name.icmp_sgt_v4i64 = private constant [15 x i8] c"icmp_sgt_v4i64\00"
declare void @icmp_sge_v4i64(ptr, ptr, ptr)
@name.icmp_sge_v4i64 = private constant [15 x i8] c"icmp_sge_v4i64\00"
declare void @icmp_slt_v4i64(ptr, ptr, ptr)
@name.icmp_slt_v4i64 = private constant [15 x i8] c"icmp_slt_v4i64\00"
declare void @icmp_sle_v4i64(ptr, ptr, ptr)
@name.icmp_sle_v4i64 = private constant [15 x i8] c"icmp_sle_v4i64\00"
declare void @icmp_ugt_v4i64(ptr, ptr, ptr)
@name.icmp_ugt_v4i64 = private constant [15 x i8] c"icmp_ugt_v4i64\00"
declare void @icmp_uge_v4i64(ptr, ptr, ptr)
@name.icmp_uge_v4i64 = private constant [15 x i8] c"icmp_uge_v4i64\00"
declare void @icmp_ult_v4i64(ptr, ptr, ptr)
@name.icmp_ult_v4i64 = private constant [15 x i8] c"icmp_ult_v4i64\00"
declare void @icmp_ule_v4i64(ptr, ptr, ptr)
@name.icmp_ule_v4i64 = private constant [15 x i8] c"icmp_ule_v4i64\00"
declare void @icmpc_ult_v8i32(ptr, ptr, ptr)
@name.icmpc_ult_v8i32 = private constant [16 x i8] c"icmpc_ult_v8i32\00"
declare void @icmpc_ugt_v8i32(ptr, ptr, ptr)
@name.icmpc_ugt_v8i32 = private constant [16 x i8] c"icmpc_ugt_v8i32\00"
declare void @icmpc_slt_v8i32(ptr, ptr, ptr)
@name.icmpc_slt_v8i32 = private constant [16 x i8] c"icmpc_slt_v8i32\00"
declare void @icmpc_eq_v8i32(ptr, ptr, ptr)
@name.icmpc_eq_v8i32 = private constant [15 x i8] c"icmpc_eq_v8i32\00"
declare void @icmpc_sge_v8i32(ptr, ptr, ptr)
@name.icmpc_sge_v8i32 = private constant [16 x i8] c"icmpc_sge_v8i32\00"
declare void @icmpc_ult_v16i8(ptr, ptr, ptr)
@name.icmpc_ult_v16i8 = private constant [16 x i8] c"icmpc_ult_v16i8\00"
declare void @icmpc_ugt_v16i8(ptr, ptr, ptr)
@name.icmpc_ugt_v16i8 = private constant [16 x i8] c"icmpc_ugt_v16i8\00"
declare void @icmpc_slt_v16i8(ptr, ptr, ptr)
@name.icmpc_slt_v16i8 = private constant [16 x i8] c"icmpc_slt_v16i8\00"
declare void @icmpc_eq_v16i8(ptr, ptr, ptr)
@name.icmpc_eq_v16i8 = private constant [15 x i8] c"icmpc_eq_v16i8\00"
declare void @icmpc_sge_v16i8(ptr, ptr, ptr)
@name.icmpc_sge_v16i8 = private constant [16 x i8] c"icmpc_sge_v16i8\00"
declare void @icmpc_ult_v16i16(ptr, ptr, ptr)
@name.icmpc_ult_v16i16 = private constant [17 x i8] c"icmpc_ult_v16i16\00"
declare void @icmpc_ugt_v16i16(ptr, ptr, ptr)
@name.icmpc_ugt_v16i16 = private constant [17 x i8] c"icmpc_ugt_v16i16\00"
declare void @icmpc_slt_v16i16(ptr, ptr, ptr)
@name.icmpc_slt_v16i16 = private constant [17 x i8] c"icmpc_slt_v16i16\00"
declare void @icmpc_eq_v16i16(ptr, ptr, ptr)
@name.icmpc_eq_v16i16 = private constant [16 x i8] c"icmpc_eq_v16i16\00"
declare void @icmpc_sge_v16i16(ptr, ptr, ptr)
@name.icmpc_sge_v16i16 = private constant [17 x i8] c"icmpc_sge_v16i16\00"
declare void @fcmp_oeq_v4float(ptr, ptr, ptr)
@name.fcmp_oeq_v4float = private constant [17 x i8] c"fcmp_oeq_v4float\00"
declare void @fcmp_ogt_v4float(ptr, ptr, ptr)
@name.fcmp_ogt_v4float = private constant [17 x i8] c"fcmp_ogt_v4float\00"
declare void @fcmp_oge_v4float(ptr, ptr, ptr)
@name.fcmp_oge_v4float = private constant [17 x i8] c"fcmp_oge_v4float\00"
declare void @fcmp_olt_v4float(ptr, ptr, ptr)
@name.fcmp_olt_v4float = private constant [17 x i8] c"fcmp_olt_v4float\00"
declare void @fcmp_ole_v4float(ptr, ptr, ptr)
@name.fcmp_ole_v4float = private constant [17 x i8] c"fcmp_ole_v4float\00"
declare void @fcmp_one_v4float(ptr, ptr, ptr)
@name.fcmp_one_v4float = private constant [17 x i8] c"fcmp_one_v4float\00"
declare void @fcmp_ord_v4float(ptr, ptr, ptr)
@name.fcmp_ord_v4float = private constant [17 x i8] c"fcmp_ord_v4float\00"
declare void @fcmp_ueq_v4float(ptr, ptr, ptr)
@name.fcmp_ueq_v4float = private constant [17 x i8] c"fcmp_ueq_v4float\00"
declare void @fcmp_ugt_v4float(ptr, ptr, ptr)
@name.fcmp_ugt_v4float = private constant [17 x i8] c"fcmp_ugt_v4float\00"
declare void @fcmp_uge_v4float(ptr, ptr, ptr)
@name.fcmp_uge_v4float = private constant [17 x i8] c"fcmp_uge_v4float\00"
declare void @fcmp_ult_v4float(ptr, ptr, ptr)
@name.fcmp_ult_v4float = private constant [17 x i8] c"fcmp_ult_v4float\00"
declare void @fcmp_ule_v4float(ptr, ptr, ptr)
@name.fcmp_ule_v4float = private constant [17 x i8] c"fcmp_ule_v4float\00"
declare void @fcmp_une_v4float(ptr, ptr, ptr)
@name.fcmp_une_v4float = private constant [17 x i8] c"fcmp_une_v4float\00"
declare void @fcmp_uno_v4float(ptr, ptr, ptr)
@name.fcmp_uno_v4float = private constant [17 x i8] c"fcmp_uno_v4float\00"
declare void @fcmp_true_v4float(ptr, ptr, ptr)
@name.fcmp_true_v4float = private constant [18 x i8] c"fcmp_true_v4float\00"
declare void @fcmp_false_v4float(ptr, ptr, ptr)
@name.fcmp_false_v4float = private constant [19 x i8] c"fcmp_false_v4float\00"
declare void @fcmp_oeq_v2double(ptr, ptr, ptr)
@name.fcmp_oeq_v2double = private constant [18 x i8] c"fcmp_oeq_v2double\00"
declare void @fcmp_ogt_v2double(ptr, ptr, ptr)
@name.fcmp_ogt_v2double = private constant [18 x i8] c"fcmp_ogt_v2double\00"
declare void @fcmp_oge_v2double(ptr, ptr, ptr)
@name.fcmp_oge_v2double = private constant [18 x i8] c"fcmp_oge_v2double\00"
declare void @fcmp_olt_v2double(ptr, ptr, ptr)
@name.fcmp_olt_v2double = private constant [18 x i8] c"fcmp_olt_v2double\00"
declare void @fcmp_ole_v2double(ptr, ptr, ptr)
@name.fcmp_ole_v2double = private constant [18 x i8] c"fcmp_ole_v2double\00"
declare void @fcmp_one_v2double(ptr, ptr, ptr)
@name.fcmp_one_v2double = private constant [18 x i8] c"fcmp_one_v2double\00"
declare void @fcmp_ord_v2double(ptr, ptr, ptr)
@name.fcmp_ord_v2double = private constant [18 x i8] c"fcmp_ord_v2double\00"
declare void @fcmp_ueq_v2double(ptr, ptr, ptr)
@name.fcmp_ueq_v2double = private constant [18 x i8] c"fcmp_ueq_v2double\00"
declare void @fcmp_ugt_v2double(ptr, ptr, ptr)
@name.fcmp_ugt_v2double = private constant [18 x i8] c"fcmp_ugt_v2double\00"
declare void @fcmp_uge_v2double(ptr, ptr, ptr)
@name.fcmp_uge_v2double = private constant [18 x i8] c"fcmp_uge_v2double\00"
declare void @fcmp_ult_v2double(ptr, ptr, ptr)
@name.fcmp_ult_v2double = private constant [18 x i8] c"fcmp_ult_v2double\00"
declare void @fcmp_ule_v2double(ptr, ptr, ptr)
@name.fcmp_ule_v2double = private constant [18 x i8] c"fcmp_ule_v2double\00"
declare void @fcmp_une_v2double(ptr, ptr, ptr)
@name.fcmp_une_v2double = private constant [18 x i8] c"fcmp_une_v2double\00"
declare void @fcmp_uno_v2double(ptr, ptr, ptr)
@name.fcmp_uno_v2double = private constant [18 x i8] c"fcmp_uno_v2double\00"
declare void @fcmp_true_v2double(ptr, ptr, ptr)
@name.fcmp_true_v2double = private constant [19 x i8] c"fcmp_true_v2double\00"
declare void @fcmp_false_v2double(ptr, ptr, ptr)
@name.fcmp_false_v2double = private constant [20 x i8] c"fcmp_false_v2double\00"
declare void @fcmp_oeq_v8float(ptr, ptr, ptr)
@name.fcmp_oeq_v8float = private constant [17 x i8] c"fcmp_oeq_v8float\00"
declare void @fcmp_ogt_v8float(ptr, ptr, ptr)
@name.fcmp_ogt_v8float = private constant [17 x i8] c"fcmp_ogt_v8float\00"
declare void @fcmp_oge_v8float(ptr, ptr, ptr)
@name.fcmp_oge_v8float = private constant [17 x i8] c"fcmp_oge_v8float\00"
declare void @fcmp_olt_v8float(ptr, ptr, ptr)
@name.fcmp_olt_v8float = private constant [17 x i8] c"fcmp_olt_v8float\00"
declare void @fcmp_ole_v8float(ptr, ptr, ptr)
@name.fcmp_ole_v8float = private constant [17 x i8] c"fcmp_ole_v8float\00"
declare void @fcmp_one_v8float(ptr, ptr, ptr)
@name.fcmp_one_v8float = private constant [17 x i8] c"fcmp_one_v8float\00"
declare void @fcmp_ord_v8float(ptr, ptr, ptr)
@name.fcmp_ord_v8float = private constant [17 x i8] c"fcmp_ord_v8float\00"
declare void @fcmp_ueq_v8float(ptr, ptr, ptr)
@name.fcmp_ueq_v8float = private constant [17 x i8] c"fcmp_ueq_v8float\00"
declare void @fcmp_ugt_v8float(ptr, ptr, ptr)
@name.fcmp_ugt_v8float = private constant [17 x i8] c"fcmp_ugt_v8float\00"
declare void @fcmp_uge_v8float(ptr, ptr, ptr)
@name.fcmp_uge_v8float = private constant [17 x i8] c"fcmp_uge_v8float\00"
declare void @fcmp_ult_v8float(ptr, ptr, ptr)
@name.fcmp_ult_v8float = private constant [17 x i8] c"fcmp_ult_v8float\00"
declare void @fcmp_ule_v8float(ptr, ptr, ptr)
@name.fcmp_ule_v8float = private constant [17 x i8] c"fcmp_ule_v8float\00"
declare void @fcmp_une_v8float(ptr, ptr, ptr)
@name.fcmp_une_v8float = private constant [17 x i8] c"fcmp_une_v8float\00"
declare void @fcmp_uno_v8float(ptr, ptr, ptr)
@name.fcmp_uno_v8float = private constant [17 x i8] c"fcmp_uno_v8float\00"
declare void @fcmp_true_v8float(ptr, ptr, ptr)
@name.fcmp_true_v8float = private constant [18 x i8] c"fcmp_true_v8float\00"
declare void @fcmp_false_v8float(ptr, ptr, ptr)
@name.fcmp_false_v8float = private constant [19 x i8] c"fcmp_false_v8float\00"
declare void @fcmp_oeq_v4double(ptr, ptr, ptr)
@name.fcmp_oeq_v4double = private constant [18 x i8] c"fcmp_oeq_v4double\00"
declare void @fcmp_ogt_v4double(ptr, ptr, ptr)
@name.fcmp_ogt_v4double = private constant [18 x i8] c"fcmp_ogt_v4double\00"
declare void @fcmp_oge_v4double(ptr, ptr, ptr)
@name.fcmp_oge_v4double = private constant [18 x i8] c"fcmp_oge_v4double\00"
declare void @fcmp_olt_v4double(ptr, ptr, ptr)
@name.fcmp_olt_v4double = private constant [18 x i8] c"fcmp_olt_v4double\00"
declare void @fcmp_ole_v4double(ptr, ptr, ptr)
@name.fcmp_ole_v4double = private constant [18 x i8] c"fcmp_ole_v4double\00"
declare void @fcmp_one_v4double(ptr, ptr, ptr)
@name.fcmp_one_v4double = private constant [18 x i8] c"fcmp_one_v4double\00"
declare void @fcmp_ord_v4double(ptr, ptr, ptr)
@name.fcmp_ord_v4double = private constant [18 x i8] c"fcmp_ord_v4double\00"
declare void @fcmp_ueq_v4double(ptr, ptr, ptr)
@name.fcmp_ueq_v4double = private constant [18 x i8] c"fcmp_ueq_v4double\00"
declare void @fcmp_ugt_v4double(ptr, ptr, ptr)
@name.fcmp_ugt_v4double = private constant [18 x i8] c"fcmp_ugt_v4double\00"
declare void @fcmp_uge_v4double(ptr, ptr, ptr)
@name.fcmp_uge_v4double = private constant [18 x i8] c"fcmp_uge_v4double\00"
declare void @fcmp_ult_v4double(ptr, ptr, ptr)
@name.fcmp_ult_v4double = private constant [18 x i8] c"fcmp_ult_v4double\00"
declare void @fcmp_ule_v4double(ptr, ptr, ptr)
@name.fcmp_ule_v4double = private constant [18 x i8] c"fcmp_ule_v4double\00"
declare void @fcmp_une_v4double(ptr, ptr, ptr)
@name.fcmp_une_v4double = private constant [18 x i8] c"fcmp_une_v4double\00"
declare void @fcmp_uno_v4double(ptr, ptr, ptr)
@name.fcmp_uno_v4double = private constant [18 x i8] c"fcmp_uno_v4double\00"
declare void @fcmp_true_v4double(ptr, ptr, ptr)
@name.fcmp_true_v4double = private constant [19 x i8] c"fcmp_true_v4double\00"
declare void @fcmp_false_v4double(ptr, ptr, ptr)
@name.fcmp_false_v4double = private constant [20 x i8] c"fcmp_false_v4double\00"
declare void @logic_v4i32(ptr, ptr, ptr)
@name.logic_v4i32 = private constant [12 x i8] c"logic_v4i32\00"
declare void @zext_v4i32(ptr, ptr, ptr)
@name.zext_v4i32 = private constant [11 x i8] c"zext_v4i32\00"
declare void @bits_v4i32(ptr, ptr, ptr)
@name.bits_v4i32 = private constant [11 x i8] c"bits_v4i32\00"
declare void @reduce_or_v4i32(ptr, ptr, ptr)
@name.reduce_or_v4i32 = private constant [16 x i8] c"reduce_or_v4i32\00"
declare void @reduce_and_v4i32(ptr, ptr, ptr)
@name.reduce_and_v4i32 = private constant [17 x i8] c"reduce_and_v4i32\00"
declare void @reduce_xor_v4i32(ptr, ptr, ptr)
@name.reduce_xor_v4i32 = private constant [17 x i8] c"reduce_xor_v4i32\00"
declare void @extract_v4i32(ptr, ptr, ptr)
@name.extract_v4i32 = private constant [14 x i8] c"extract_v4i32\00"
declare void @trunc_v4i32(ptr, ptr, ptr)
@name.trunc_v4i32 = private constant [12 x i8] c"trunc_v4i32\00"
declare void @logic_v8i32(ptr, ptr, ptr)
@name.logic_v8i32 = private constant [12 x i8] c"logic_v8i32\00"
declare void @zext_v8i32(ptr, ptr, ptr)
@name.zext_v8i32 = private constant [11 x i8] c"zext_v8i32\00"
declare void @bits_v8i32(ptr, ptr, ptr)
@name.bits_v8i32 = private constant [11 x i8] c"bits_v8i32\00"
declare void @reduce_or_v8i32(ptr, ptr, ptr)
@name.reduce_or_v8i32 = private constant [16 x i8] c"reduce_or_v8i32\00"
declare void @reduce_and_v8i32(ptr, ptr, ptr)
@name.reduce_and_v8i32 = private constant [17 x i8] c"reduce_and_v8i32\00"
declare void @reduce_xor_v8i32(ptr, ptr, ptr)
@name.reduce_xor_v8i32 = private constant [17 x i8] c"reduce_xor_v8i32\00"
declare void @extract_v8i32(ptr, ptr, ptr)
@name.extract_v8i32 = private constant [14 x i8] c"extract_v8i32\00"
declare void @trunc_v8i32(ptr, ptr, ptr)
@name.trunc_v8i32 = private constant [12 x i8] c"trunc_v8i32\00"
declare void @logic_v16i8(ptr, ptr, ptr)
@name.logic_v16i8 = private constant [12 x i8] c"logic_v16i8\00"
declare void @zext_v16i8(ptr, ptr, ptr)
@name.zext_v16i8 = private constant [11 x i8] c"zext_v16i8\00"
declare void @bits_v16i8(ptr, ptr, ptr)
@name.bits_v16i8 = private constant [11 x i8] c"bits_v16i8\00"
declare void @reduce_or_v16i8(ptr, ptr, ptr)
@name.reduce_or_v16i8 = private constant [16 x i8] c"reduce_or_v16i8\00"
declare void @reduce_and_v16i8(ptr, ptr, ptr)
@name.reduce_and_v16i8 = private constant [17 x i8] c"reduce_and_v16i8\00"
declare void @reduce_xor_v16i8(ptr, ptr, ptr)
@name.reduce_xor_v16i8 = private constant [17 x i8] c"reduce_xor_v16i8\00"
declare void @extract_v16i8(ptr, ptr, ptr)
@name.extract_v16i8 = private constant [14 x i8] c"extract_v16i8\00"
declare void @trunc_v16i8(ptr, ptr, ptr)
@name.trunc_v16i8 = private constant [12 x i8] c"trunc_v16i8\00"
declare void @logic_v32i8(ptr, ptr, ptr)
@name.logic_v32i8 = private constant [12 x i8] c"logic_v32i8\00"
declare void @zext_v32i8(ptr, ptr, ptr)
@name.zext_v32i8 = private constant [11 x i8] c"zext_v32i8\00"
declare void @bits_v32i8(ptr, ptr, ptr)
@name.bits_v32i8 = private constant [11 x i8] c"bits_v32i8\00"
declare void @reduce_or_v32i8(ptr, ptr, ptr)
@name.reduce_or_v32i8 = private constant [16 x i8] c"reduce_or_v32i8\00"
declare void @reduce_and_v32i8(ptr, ptr, ptr)
@name.reduce_and_v32i8 = private constant [17 x i8] c"reduce_and_v32i8\00"
declare void @reduce_xor_v32i8(ptr, ptr, ptr)
@name.reduce_xor_v32i8 = private constant [17 x i8] c"reduce_xor_v32i8\00"
declare void @extract_v32i8(ptr, ptr, ptr)
@name.extract_v32i8 = private constant [14 x i8] c"extract_v32i8\00"
declare void @trunc_v32i8(ptr, ptr, ptr)
@name.trunc_v32i8 = private constant [12 x i8] c"trunc_v32i8\00"
declare void @logic_v8i16(ptr, ptr, ptr)
@name.logic_v8i16 = private constant [12 x i8] c"logic_v8i16\00"
declare void @zext_v8i16(ptr, ptr, ptr)
@name.zext_v8i16 = private constant [11 x i8] c"zext_v8i16\00"
declare void @bits_v8i16(ptr, ptr, ptr)
@name.bits_v8i16 = private constant [11 x i8] c"bits_v8i16\00"
declare void @reduce_or_v8i16(ptr, ptr, ptr)
@name.reduce_or_v8i16 = private constant [16 x i8] c"reduce_or_v8i16\00"
declare void @reduce_and_v8i16(ptr, ptr, ptr)
@name.reduce_and_v8i16 = private constant [17 x i8] c"reduce_and_v8i16\00"
declare void @reduce_xor_v8i16(ptr, ptr, ptr)
@name.reduce_xor_v8i16 = private constant [17 x i8] c"reduce_xor_v8i16\00"
declare void @extract_v8i16(ptr, ptr, ptr)
@name.extract_v8i16 = private constant [14 x i8] c"extract_v8i16\00"
declare void @trunc_v8i16(ptr, ptr, ptr)
@name.trunc_v8i16 = private constant [12 x i8] c"trunc_v8i16\00"
declare void @logic_v4i64(ptr, ptr, ptr)
@name.logic_v4i64 = private constant [12 x i8] c"logic_v4i64\00"
declare void @zext_v4i64(ptr, ptr, ptr)
@name.zext_v4i64 = private constant [11 x i8] c"zext_v4i64\00"
declare void @bits_v4i64(ptr, ptr, ptr)
@name.bits_v4i64 = private constant [11 x i8] c"bits_v4i64\00"
declare void @reduce_or_v4i64(ptr, ptr, ptr)
@name.reduce_or_v4i64 = private constant [16 x i8] c"reduce_or_v4i64\00"
declare void @reduce_and_v4i64(ptr, ptr, ptr)
@name.reduce_and_v4i64 = private constant [17 x i8] c"reduce_and_v4i64\00"
declare void @reduce_xor_v4i64(ptr, ptr, ptr)
@name.reduce_xor_v4i64 = private constant [17 x i8] c"reduce_xor_v4i64\00"
declare void @extract_v4i64(ptr, ptr, ptr)
@name.extract_v4i64 = private constant [14 x i8] c"extract_v4i64\00"
declare void @trunc_v4i64(ptr, ptr, ptr)
@name.trunc_v4i64 = private constant [12 x i8] c"trunc_v4i64\00"
declare void @logic_v16i32(ptr, ptr, ptr)
@name.logic_v16i32 = private constant [13 x i8] c"logic_v16i32\00"
declare void @zext_v16i32(ptr, ptr, ptr)
@name.zext_v16i32 = private constant [12 x i8] c"zext_v16i32\00"
declare void @bits_v16i32(ptr, ptr, ptr)
@name.bits_v16i32 = private constant [12 x i8] c"bits_v16i32\00"
declare void @reduce_or_v16i32(ptr, ptr, ptr)
@name.reduce_or_v16i32 = private constant [17 x i8] c"reduce_or_v16i32\00"
declare void @reduce_and_v16i32(ptr, ptr, ptr)
@name.reduce_and_v16i32 = private constant [18 x i8] c"reduce_and_v16i32\00"
declare void @reduce_xor_v16i32(ptr, ptr, ptr)
@name.reduce_xor_v16i32 = private constant [18 x i8] c"reduce_xor_v16i32\00"
declare void @extract_v16i32(ptr, ptr, ptr)
@name.extract_v16i32 = private constant [15 x i8] c"extract_v16i32\00"
declare void @trunc_v16i32(ptr, ptr, ptr)
@name.trunc_v16i32 = private constant [13 x i8] c"trunc_v16i32\00"
declare void @loop_mask_v8i32(ptr, ptr, ptr)
@name.loop_mask_v8i32 = private constant [16 x i8] c"loop_mask_v8i32\00"
declare void @hex_v32i8(ptr, ptr, ptr)
@name.hex_v32i8 = private constant [10 x i8] c"hex_v32i8\00"

define i64 @fill(i64 %seed) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %s = phi i64 [ %seed, %entry ], [ %s3, %loop ]
  %x1 = shl i64 %s, 13
  %s1 = xor i64 %s, %x1
  %x2 = lshr i64 %s1, 7
  %s2 = xor i64 %s1, %x2
  %x3 = shl i64 %s2, 17
  %s3 = xor i64 %s2, %x3
  %p = getelementptr i64, ptr @in, i64 %i
  store i64 %s3, ptr %p
  %q = getelementptr i64, ptr @in2, i64 %i
  %t = mul i64 %s3, 2862933555777941757
  store i64 %t, ptr %q
  %o = getelementptr i64, ptr @out, i64 %i
  store i64 0, ptr %o
  %i.next = add i64 %i, 1
  %more = icmp ult i64 %i.next, 32
  br i1 %more, label %loop, label %done
done:
  ret i64 %s3
}

define i64 @hash(i64 %h0) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %h = phi i64 [ %h0, %entry ], [ %h2, %loop ]
  %p = getelementptr i64, ptr @out, i64 %i
  %v = load i64, ptr %p
  %h1 = xor i64 %h, %v
  %h2 = mul i64 %h1, 1099511628211
  %i.next = add i64 %i, 1
  %more = icmp ult i64 %i.next, 32
  br i1 %more, label %loop, label %done
done:
  ret i64 %h2
}

define void @run(ptr %f, ptr %name) {
entry:
  br label %loop
loop:
  %n = phi i32 [ 0, %entry ], [ %n.next, %loop ]
  %seed = phi i64 [ 88172645463325252, %entry ], [ %seed.next, %loop ]
  %h = phi i64 [ -3750763034362895579, %entry ], [ %h.next, %loop ]
  %seed.next = call i64 @fill(i64 %seed)
  call void %f(ptr @in, ptr @in2, ptr @out)
  %h.next = call i64 @hash(i64 %h)
  %n.next = add i32 %n, 1
  %more = icmp ult i32 %n.next, 200
  br i1 %more, label %loop, label %done
done:
  %r = call i32 (ptr, ...) @printf(ptr @format, ptr %name, i64 %h.next)
  ret void
}

define i32 @main() {
  call void @run(ptr @icmp_eq_v16i8, ptr @name.icmp_eq_v16i8)
  call void @run(ptr @icmp_ne_v16i8, ptr @name.icmp_ne_v16i8)
  call void @run(ptr @icmp_sgt_v16i8, ptr @name.icmp_sgt_v16i8)
  call void @run(ptr @icmp_sge_v16i8, ptr @name.icmp_sge_v16i8)
  call void @run(ptr @icmp_slt_v16i8, ptr @name.icmp_slt_v16i8)
  call void @run(ptr @icmp_sle_v16i8, ptr @name.icmp_sle_v16i8)
  call void @run(ptr @icmp_ugt_v16i8, ptr @name.icmp_ugt_v16i8)
  call void @run(ptr @icmp_uge_v16i8, ptr @name.icmp_uge_v16i8)
  call void @run(ptr @icmp_ult_v16i8, ptr @name.icmp_ult_v16i8)
  call void @run(ptr @icmp_ule_v16i8, ptr @name.icmp_ule_v16i8)
  call void @run(ptr @icmp_eq_v8i16, ptr @name.icmp_eq_v8i16)
  call void @run(ptr @icmp_ne_v8i16, ptr @name.icmp_ne_v8i16)
  call void @run(ptr @icmp_sgt_v8i16, ptr @name.icmp_sgt_v8i16)
  call void @run(ptr @icmp_sge_v8i16, ptr @name.icmp_sge_v8i16)
  call void @run(ptr @icmp_slt_v8i16, ptr @name.icmp_slt_v8i16)
  call void @run(ptr @icmp_sle_v8i16, ptr @name.icmp_sle_v8i16)
  call void @run(ptr @icmp_ugt_v8i16, ptr @name.icmp_ugt_v8i16)
  call void @run(ptr @icmp_uge_v8i16, ptr @name.icmp_uge_v8i16)
  call void @run(ptr @icmp_ult_v8i16, ptr @name.icmp_ult_v8i16)
  call void @run(ptr @icmp_ule_v8i16, ptr @name.icmp_ule_v8i16)
  call void @run(ptr @icmp_eq_v4i32, ptr @name.icmp_eq_v4i32)
  call void @run(ptr @icmp_ne_v4i32, ptr @name.icmp_ne_v4i32)
  call void @run(ptr @icmp_sgt_v4i32, ptr @name.icmp_sgt_v4i32)
  call void @run(ptr @icmp_sge_v4i32, ptr @name.icmp_sge_v4i32)
  call void @run(ptr @icmp_slt_v4i32, ptr @name.icmp_slt_v4i32)
  call void @run(ptr @icmp_sle_v4i32, ptr @name.icmp_sle_v4i32)
  call void @run(ptr @icmp_ugt_v4i32, ptr @name.icmp_ugt_v4i32)
  call void @run(ptr @icmp_uge_v4i32, ptr @name.icmp_uge_v4i32)
  call void @run(ptr @icmp_ult_v4i32, ptr @name.icmp_ult_v4i32)
  call void @run(ptr @icmp_ule_v4i32, ptr @name.icmp_ule_v4i32)
  call void @run(ptr @icmp_eq_v8i32, ptr @name.icmp_eq_v8i32)
  call void @run(ptr @icmp_ne_v8i32, ptr @name.icmp_ne_v8i32)
  call void @run(ptr @icmp_sgt_v8i32, ptr @name.icmp_sgt_v8i32)
  call void @run(ptr @icmp_sge_v8i32, ptr @name.icmp_sge_v8i32)
  call void @run(ptr @icmp_slt_v8i32, ptr @name.icmp_slt_v8i32)
  call void @run(ptr @icmp_sle_v8i32, ptr @name.icmp_sle_v8i32)
  call void @run(ptr @icmp_ugt_v8i32, ptr @name.icmp_ugt_v8i32)
  call void @run(ptr @icmp_uge_v8i32, ptr @name.icmp_uge_v8i32)
  call void @run(ptr @icmp_ult_v8i32, ptr @name.icmp_ult_v8i32)
  call void @run(ptr @icmp_ule_v8i32, ptr @name.icmp_ule_v8i32)
  call void @run(ptr @icmp_eq_v32i8, ptr @name.icmp_eq_v32i8)
  call void @run(ptr @icmp_ne_v32i8, ptr @name.icmp_ne_v32i8)
  call void @run(ptr @icmp_sgt_v32i8, ptr @name.icmp_sgt_v32i8)
  call void @run(ptr @icmp_sge_v32i8, ptr @name.icmp_sge_v32i8)
  call void @run(ptr @icmp_slt_v32i8, ptr @name.icmp_slt_v32i8)
  call void @run(ptr @icmp_sle_v32i8, ptr @name.icmp_sle_v32i8)
  call void @run(ptr @icmp_ugt_v32i8, ptr @name.icmp_ugt_v32i8)
  call void @run(ptr @icmp_uge_v32i8, ptr @name.icmp_uge_v32i8)
  call void @run(ptr @icmp_ult_v32i8, ptr @name.icmp_ult_v32i8)
  call void @run(ptr @icmp_ule_v32i8, ptr @name.icmp_ule_v32i8)
  call void @run(ptr @icmp_eq_v16i16, ptr @name.icmp_eq_v16i16)
  call void @run(ptr @icmp_ne_v16i16, ptr @name.icmp_ne_v16i16)
  call void @run(ptr @icmp_sgt_v16i16, ptr @name.icmp_sgt_v16i16)
  call void @run(ptr @icmp_sge_v16i16, ptr @name.icmp_sge_v16i16)
  call void @run(ptr @icmp_slt_v16i16, ptr @name.icmp_slt_v16i16)
  call void @run(ptr @icmp_sle_v16i16, ptr @name.icmp_sle_v16i16)
  call void @run(ptr @icmp_ugt_v16i16, ptr @name.icmp_ugt_v16i16)
  call void @run(ptr @icmp_uge_v16i16, ptr @name.icmp_uge_v16i16)
  call void @run(ptr @icmp_ult_v16i16, ptr @name.icmp_ult_v16i16)
  call void @run(ptr @icmp_ule_v16i16, ptr @name.icmp_ule_v16i16)
  call void @run(ptr @icmp_eq_v2i64, ptr @name.icmp_eq_v2i64)
  call void @run(ptr @icmp_ne_v2i64, ptr @name.icmp_ne_v2i64)
  call void @run(ptr @icmp_sgt_v2i64, ptr @name.icmp_sgt_v2i64)
  call void @run(ptr @icmp_sge_v2i64, ptr @name.icmp_sge_v2i64)
  call void @run(ptr @icmp_slt_v2i64, ptr @name.icmp_slt_v2i64)
  call void @run(ptr @icmp_sle_v2i64, ptr @name.icmp_sle_v2i64)
  call void @run(ptr @icmp_ugt_v2i64, ptr @name.icmp_ugt_v2i64)
  call void @run(ptr @icmp_uge_v2i64, ptr @name.icmp_uge_v2i64)
  call void @run(ptr @icmp_ult_v2i64, ptr @name.icmp_ult_v2i64)
  call void @run(ptr @icmp_ule_v2i64, ptr @name.icmp_ule_v2i64)
  call void @run(ptr @icmp_eq_v4i64, ptr @name.icmp_eq_v4i64)
  call void @run(ptr @icmp_ne_v4i64, ptr @name.icmp_ne_v4i64)
  call void @run(ptr @icmp_sgt_v4i64, ptr @name.icmp_sgt_v4i64)
  call void @run(ptr @icmp_sge_v4i64, ptr @name.icmp_sge_v4i64)
  call void @run(ptr @icmp_slt_v4i64, ptr @name.icmp_slt_v4i64)
  call void @run(ptr @icmp_sle_v4i64, ptr @name.icmp_sle_v4i64)
  call void @run(ptr @icmp_ugt_v4i64, ptr @name.icmp_ugt_v4i64)
  call void @run(ptr @icmp_uge_v4i64, ptr @name.icmp_uge_v4i64)
  call void @run(ptr @icmp_ult_v4i64, ptr @name.icmp_ult_v4i64)
  call void @run(ptr @icmp_ule_v4i64, ptr @name.icmp_ule_v4i64)
  call void @run(ptr @icmpc_ult_v8i32, ptr @name.icmpc_ult_v8i32)
  call void @run(ptr @icmpc_ugt_v8i32, ptr @name.icmpc_ugt_v8i32)
  call void @run(ptr @icmpc_slt_v8i32, ptr @name.icmpc_slt_v8i32)
  call void @run(ptr @icmpc_eq_v8i32, ptr @name.icmpc_eq_v8i32)
  call void @run(ptr @icmpc_sge_v8i32, ptr @name.icmpc_sge_v8i32)
  call void @run(ptr @icmpc_ult_v16i8, ptr @name.icmpc_ult_v16i8)
  call void @run(ptr @icmpc_ugt_v16i8, ptr @name.icmpc_ugt_v16i8)
  call void @run(ptr @icmpc_slt_v16i8, ptr @name.icmpc_slt_v16i8)
  call void @run(ptr @icmpc_eq_v16i8, ptr @name.icmpc_eq_v16i8)
  call void @run(ptr @icmpc_sge_v16i8, ptr @name.icmpc_sge_v16i8)
  call void @run(ptr @icmpc_ult_v16i16, ptr @name.icmpc_ult_v16i16)
  call void @run(ptr @icmpc_ugt_v16i16, ptr @name.icmpc_ugt_v16i16)
  call void @run(ptr @icmpc_slt_v16i16, ptr @name.icmpc_slt_v16i16)
  call void @run(ptr @icmpc_eq_v16i16, ptr @name.icmpc_eq_v16i16)
  call void @run(ptr @icmpc_sge_v16i16, ptr @name.icmpc_sge_v16i16)
  call void @run(ptr @fcmp_oeq_v4float, ptr @name.fcmp_oeq_v4float)
  call void @run(ptr @fcmp_ogt_v4float, ptr @name.fcmp_ogt_v4float)
  call void @run(ptr @fcmp_oge_v4float, ptr @name.fcmp_oge_v4float)
  call void @run(ptr @fcmp_olt_v4float, ptr @name.fcmp_olt_v4float)
  call void @run(ptr @fcmp_ole_v4float, ptr @name.fcmp_ole_v4float)
  call void @run(ptr @fcmp_one_v4float, ptr @name.fcmp_one_v4float)
  call void @run(ptr @fcmp_ord_v4float, ptr @name.fcmp_ord_v4float)
  call void @run(ptr @fcmp_ueq_v4float, ptr @name.fcmp_ueq_v4float)
  call void @run(ptr @fcmp_ugt_v4float, ptr @name.fcmp_ugt_v4float)
  call void @run(ptr @fcmp_uge_v4float, ptr @name.fcmp_uge_v4float)
  call void @run(ptr @fcmp_ult_v4float, ptr @name.fcmp_ult_v4float)
  call void @run(ptr @fcmp_ule_v4float, ptr @name.fcmp_ule_v4float)
  call void @run(ptr @fcmp_une_v4float, ptr @name.fcmp_une_v4float)
  call void @run(ptr @fcmp_uno_v4float, ptr @name.fcmp_uno_v4float)
  call void @run(ptr @fcmp_true_v4float, ptr @name.fcmp_true_v4float)
  call void @run(ptr @fcmp_false_v4float, ptr @name.fcmp_false_v4float)
  call void @run(ptr @fcmp_oeq_v2double, ptr @name.fcmp_oeq_v2double)
  call void @run(ptr @fcmp_ogt_v2double, ptr @name.fcmp_ogt_v2double)
  call void @run(ptr @fcmp_oge_v2double, ptr @name.fcmp_oge_v2double)
  call void @run(ptr @fcmp_olt_v2double, ptr @name.fcmp_olt_v2double)
  call void @run(ptr @fcmp_ole_v2double, ptr @name.fcmp_ole_v2double)
  call void @run(ptr @fcmp_one_v2double, ptr @name.fcmp_one_v2double)
  call void @run(ptr @fcmp_ord_v2double, ptr @name.fcmp_ord_v2double)
  call void @run(ptr @fcmp_ueq_v2double, ptr @name.fcmp_ueq_v2double)
  call void @run(ptr @fcmp_ugt_v2double, ptr @name.fcmp_ugt_v2double)
  call void @run(ptr @fcmp_uge_v2double, ptr @name.fcmp_uge_v2double)
  call void @run(ptr @fcmp_ult_v2double, ptr @name.fcmp_ult_v2double)
  call void @run(ptr @fcmp_ule_v2double, ptr @name.fcmp_ule_v2double)
  call void @run(ptr @fcmp_une_v2double, ptr @name.fcmp_une_v2double)
  call void @run(ptr @fcmp_uno_v2double, ptr @name.fcmp_uno_v2double)
  call void @run(ptr @fcmp_true_v2double, ptr @name.fcmp_true_v2double)
  call void @run(ptr @fcmp_false_v2double, ptr @name.fcmp_false_v2double)
  call void @run(ptr @fcmp_oeq_v8float, ptr @name.fcmp_oeq_v8float)
  call void @run(ptr @fcmp_ogt_v8float, ptr @name.fcmp_ogt_v8float)
  call void @run(ptr @fcmp_oge_v8float, ptr @name.fcmp_oge_v8float)
  call void @run(ptr @fcmp_olt_v8float, ptr @name.fcmp_olt_v8float)
  call void @run(ptr @fcmp_ole_v8float, ptr @name.fcmp_ole_v8float)
  call void @run(ptr @fcmp_one_v8float, ptr @name.fcmp_one_v8float)
  call void @run(ptr @fcmp_ord_v8float, ptr @name.fcmp_ord_v8float)
  call void @run(ptr @fcmp_ueq_v8float, ptr @name.fcmp_ueq_v8float)
  call void @run(ptr @fcmp_ugt_v8float, ptr @name.fcmp_ugt_v8float)
  call void @run(ptr @fcmp_uge_v8float, ptr @name.fcmp_uge_v8float)
  call void @run(ptr @fcmp_ult_v8float, ptr @name.fcmp_ult_v8float)
  call void @run(ptr @fcmp_ule_v8float, ptr @name.fcmp_ule_v8float)
  call void @run(ptr @fcmp_une_v8float, ptr @name.fcmp_une_v8float)
  call void @run(ptr @fcmp_uno_v8float, ptr @name.fcmp_uno_v8float)
  call void @run(ptr @fcmp_true_v8float, ptr @name.fcmp_true_v8float)
  call void @run(ptr @fcmp_false_v8float, ptr @name.fcmp_false_v8float)
  call void @run(ptr @fcmp_oeq_v4double, ptr @name.fcmp_oeq_v4double)
  call void @run(ptr @fcmp_ogt_v4double, ptr @name.fcmp_ogt_v4double)
  call void @run(ptr @fcmp_oge_v4double, ptr @name.fcmp_oge_v4double)
  call void @run(ptr @fcmp_olt_v4double, ptr @name.fcmp_olt_v4double)
  call void @run(ptr @fcmp_ole_v4double, ptr @name.fcmp_ole_v4double)
  call void @run(ptr @fcmp_one_v4double, ptr @name.fcmp_one_v4double)
  call void @run(ptr @fcmp_ord_v4double, ptr @name.fcmp_ord_v4double)
  call void @run(ptr @fcmp_ueq_v4double, ptr @name.fcmp_ueq_v4double)
  call void @run(ptr @fcmp_ugt_v4double, ptr @name.fcmp_ugt_v4double)
  call void @run(ptr @fcmp_uge_v4double, ptr @name.fcmp_uge_v4double)
  call void @run(ptr @fcmp_ult_v4double, ptr @name.fcmp_ult_v4double)
  call void @run(ptr @fcmp_ule_v4double, ptr @name.fcmp_ule_v4double)
  call void @run(ptr @fcmp_une_v4double, ptr @name.fcmp_une_v4double)
  call void @run(ptr @fcmp_uno_v4double, ptr @name.fcmp_uno_v4double)
  call void @run(ptr @fcmp_true_v4double, ptr @name.fcmp_true_v4double)
  call void @run(ptr @fcmp_false_v4double, ptr @name.fcmp_false_v4double)
  call void @run(ptr @logic_v4i32, ptr @name.logic_v4i32)
  call void @run(ptr @zext_v4i32, ptr @name.zext_v4i32)
  call void @run(ptr @bits_v4i32, ptr @name.bits_v4i32)
  call void @run(ptr @reduce_or_v4i32, ptr @name.reduce_or_v4i32)
  call void @run(ptr @reduce_and_v4i32, ptr @name.reduce_and_v4i32)
  call void @run(ptr @reduce_xor_v4i32, ptr @name.reduce_xor_v4i32)
  call void @run(ptr @extract_v4i32, ptr @name.extract_v4i32)
  call void @run(ptr @trunc_v4i32, ptr @name.trunc_v4i32)
  call void @run(ptr @logic_v8i32, ptr @name.logic_v8i32)
  call void @run(ptr @zext_v8i32, ptr @name.zext_v8i32)
  call void @run(ptr @bits_v8i32, ptr @name.bits_v8i32)
  call void @run(ptr @reduce_or_v8i32, ptr @name.reduce_or_v8i32)
  call void @run(ptr @reduce_and_v8i32, ptr @name.reduce_and_v8i32)
  call void @run(ptr @reduce_xor_v8i32, ptr @name.reduce_xor_v8i32)
  call void @run(ptr @extract_v8i32, ptr @name.extract_v8i32)
  call void @run(ptr @trunc_v8i32, ptr @name.trunc_v8i32)
  call void @run(ptr @logic_v16i8, ptr @name.logic_v16i8)
  call void @run(ptr @zext_v16i8, ptr @name.zext_v16i8)
  call void @run(ptr @bits_v16i8, ptr @name.bits_v16i8)
  call void @run(ptr @reduce_or_v16i8, ptr @name.reduce_or_v16i8)
  call void @run(ptr @reduce_and_v16i8, ptr @name.reduce_and_v16i8)
  call void @run(ptr @reduce_xor_v16i8, ptr @name.reduce_xor_v16i8)
  call void @run(ptr @extract_v16i8, ptr @name.extract_v16i8)
  call void @run(ptr @trunc_v16i8, ptr @name.trunc_v16i8)
  call void @run(ptr @logic_v32i8, ptr @name.logic_v32i8)
  call void @run(ptr @zext_v32i8, ptr @name.zext_v32i8)
  call void @run(ptr @bits_v32i8, ptr @name.bits_v32i8)
  call void @run(ptr @reduce_or_v32i8, ptr @name.reduce_or_v32i8)
  call void @run(ptr @reduce_and_v32i8, ptr @name.reduce_and_v32i8)
  call void @run(ptr @reduce_xor_v32i8, ptr @name.reduce_xor_v32i8)
  call void @run(ptr @extract_v32i8, ptr @name.extract_v32i8)
  call void @run(ptr @trunc_v32i8, ptr @name.trunc_v32i8)
  call void @run(ptr @logic_v8i16, ptr @name.logic_v8i16)
  call void @run(ptr @zext_v8i16, ptr @name.zext_v8i16)
  call void @run(ptr @bits_v8i16, ptr @name.bits_v8i16)
  call void @run(ptr @reduce_or_v8i16, ptr @name.reduce_or_v8i16)
  call void @run(ptr @reduce_and_v8i16, ptr @name.reduce_and_v8i16)
  call void @run(ptr @reduce_xor_v8i16, ptr @name.reduce_xor_v8i16)
  call void @run(ptr @extract_v8i16, ptr @name.extract_v8i16)
  call void @run(ptr @trunc_v8i16, ptr @name.trunc_v8i16)
  call void @run(ptr @logic_v4i64, ptr @name.logic_v4i64)
  call void @run(ptr @zext_v4i64, ptr @name.zext_v4i64)
  call void @run(ptr @bits_v4i64, ptr @name.bits_v4i64)
  call void @run(ptr @reduce_or_v4i64, ptr @name.reduce_or_v4i64)
  call void @run(ptr @reduce_and_v4i64, ptr @name.reduce_and_v4i64)
  call void @run(ptr @reduce_xor_v4i64, ptr @name.reduce_xor_v4i64)
  call void @run(ptr @extract_v4i64, ptr @name.extract_v4i64)
  call void @run(ptr @trunc_v4i64, ptr @name.trunc_v4i64)
  call void @run(ptr @logic_v16i32, ptr @name.logic_v16i32)
  call void @run(ptr @zext_v16i32, ptr @name.zext_v16i32)
  call void @run(ptr @bits_v16i32, ptr @name.bits_v16i32)
  call void @run(ptr @reduce_or_v16i32, ptr @name.reduce_or_v16i32)
  call void @run(ptr @reduce_and_v16i32, ptr @name.reduce_and_v16i32)
  call void @run(ptr @reduce_xor_v16i32, ptr @name.reduce_xor_v16i32)
  call void @run(ptr @extract_v16i32, ptr @name.extract_v16i32)
  call void @run(ptr @trunc_v16i32, ptr @name.trunc_v16i32)
  call void @run(ptr @loop_mask_v8i32, ptr @name.loop_mask_v8i32)
  call void @run(ptr @hex_v32i8, ptr @name.hex_v32i8)
  ret i32 0
}
