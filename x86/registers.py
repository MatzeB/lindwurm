from __future__ import annotations

from target.registers import make_register, make_register_class

R_AH = make_register("AH", "ah")
R_AL = make_register("AL", "al")
R_AX = make_register("AX", "ax")
R_BH = make_register("BH", "bh")
R_BL = make_register("BL", "bl")
R_BP = make_register("BP", "bp")
R_BPH = make_register("BPH", "")
R_BPL = make_register("BPL", "bpl")
R_BX = make_register("BX", "bx")
R_CH = make_register("CH", "ch")
R_CL = make_register("CL", "cl")
R_CR0 = make_register("CR0", "cr0")
R_CR1 = make_register("CR1", "cr1")
R_CR10 = make_register("CR10", "cr10")
R_CR11 = make_register("CR11", "cr11")
R_CR12 = make_register("CR12", "cr12")
R_CR13 = make_register("CR13", "cr13")
R_CR14 = make_register("CR14", "cr14")
R_CR15 = make_register("CR15", "cr15")
R_CR2 = make_register("CR2", "cr2")
R_CR3 = make_register("CR3", "cr3")
R_CR4 = make_register("CR4", "cr4")
R_CR5 = make_register("CR5", "cr5")
R_CR6 = make_register("CR6", "cr6")
R_CR7 = make_register("CR7", "cr7")
R_CR8 = make_register("CR8", "cr8")
R_CR9 = make_register("CR9", "cr9")
R_CS = make_register("CS", "cs")
R_CX = make_register("CX", "cx")
R_DF = make_register("DF", "dirflag")
R_DH = make_register("DH", "dh")
R_DI = make_register("DI", "di")
R_DIH = make_register("DIH", "")
R_DIL = make_register("DIL", "dil")
R_DL = make_register("DL", "dl")
R_DR0 = make_register("DR0", "dr0")
R_DR1 = make_register("DR1", "dr1")
R_DR10 = make_register("DR10", "dr10")
R_DR11 = make_register("DR11", "dr11")
R_DR12 = make_register("DR12", "dr12")
R_DR13 = make_register("DR13", "dr13")
R_DR14 = make_register("DR14", "dr14")
R_DR15 = make_register("DR15", "dr15")
R_DR2 = make_register("DR2", "dr2")
R_DR3 = make_register("DR3", "dr3")
R_DR4 = make_register("DR4", "dr4")
R_DR5 = make_register("DR5", "dr5")
R_DR6 = make_register("DR6", "dr6")
R_DR7 = make_register("DR7", "dr7")
R_DR8 = make_register("DR8", "dr8")
R_DR9 = make_register("DR9", "dr9")
R_DS = make_register("DS", "ds")
R_DX = make_register("DX", "dx")
R_EAX = make_register("EAX", "eax")
R_EBP = make_register("EBP", "ebp")
R_EBX = make_register("EBX", "ebx")
R_ECX = make_register("ECX", "ecx")
R_EDI = make_register("EDI", "edi")
R_EDX = make_register("EDX", "edx")
R_EFLAGS = make_register("EFLAGS", "flags")
R_EIP = make_register("EIP", "eip")
R_EIZ = make_register("EIZ", "eiz")
R_ES = make_register("ES", "es")
R_ESI = make_register("ESI", "esi")
R_ESP = make_register("ESP", "esp")
R_FP0 = make_register("FP0", "fp0")
R_FP1 = make_register("FP1", "fp1")
R_FP2 = make_register("FP2", "fp2")
R_FP3 = make_register("FP3", "fp3")
R_FP4 = make_register("FP4", "fp4")
R_FP5 = make_register("FP5", "fp5")
R_FP6 = make_register("FP6", "fp6")
R_FP7 = make_register("FP7", "fp7")
R_FPCW = make_register("FPCW", "fpcr")
R_FPSW = make_register("FPSW", "fpsr")
R_FS = make_register("FS", "fs")
R_FS_BASE = make_register("FS_BASE", "fs.base")
R_GS = make_register("GS", "gs")
R_GS_BASE = make_register("GS_BASE", "gs.base")
R_HAX = make_register("HAX", "")
R_HBP = make_register("HBP", "")
R_HBX = make_register("HBX", "")
R_HCX = make_register("HCX", "")
R_HDI = make_register("HDI", "")
R_HDX = make_register("HDX", "")
R_HIP = make_register("HIP", "")
R_HSI = make_register("HSI", "")
R_HSP = make_register("HSP", "")
R_IP = make_register("IP", "ip")
R_K0 = make_register("K0", "k0")
R_K1 = make_register("K1", "k1")
R_K2 = make_register("K2", "k2")
R_K3 = make_register("K3", "k3")
R_K4 = make_register("K4", "k4")
R_K5 = make_register("K5", "k5")
R_K6 = make_register("K6", "k6")
R_K7 = make_register("K7", "k7")
R_MM0 = make_register("MM0", "mm0")
R_MM1 = make_register("MM1", "mm1")
R_MM2 = make_register("MM2", "mm2")
R_MM3 = make_register("MM3", "mm3")
R_MM4 = make_register("MM4", "mm4")
R_MM5 = make_register("MM5", "mm5")
R_MM6 = make_register("MM6", "mm6")
R_MM7 = make_register("MM7", "mm7")
R_MXCSR = make_register("MXCSR", "mxcsr")
R_R10 = make_register("R10", "r10")
R_R10B = make_register("R10B", "r10b")
R_R10BH = make_register("R10BH", "")
R_R10D = make_register("R10D", "r10d")
R_R10W = make_register("R10W", "r10w")
R_R10WH = make_register("R10WH", "")
R_R11 = make_register("R11", "r11")
R_R11B = make_register("R11B", "r11b")
R_R11BH = make_register("R11BH", "")
R_R11D = make_register("R11D", "r11d")
R_R11W = make_register("R11W", "r11w")
R_R11WH = make_register("R11WH", "")
R_R12 = make_register("R12", "r12")
R_R12B = make_register("R12B", "r12b")
R_R12BH = make_register("R12BH", "")
R_R12D = make_register("R12D", "r12d")
R_R12W = make_register("R12W", "r12w")
R_R12WH = make_register("R12WH", "")
R_R13 = make_register("R13", "r13")
R_R13B = make_register("R13B", "r13b")
R_R13BH = make_register("R13BH", "")
R_R13D = make_register("R13D", "r13d")
R_R13W = make_register("R13W", "r13w")
R_R13WH = make_register("R13WH", "")
R_R14 = make_register("R14", "r14")
R_R14B = make_register("R14B", "r14b")
R_R14BH = make_register("R14BH", "")
R_R14D = make_register("R14D", "r14d")
R_R14W = make_register("R14W", "r14w")
R_R14WH = make_register("R14WH", "")
R_R15 = make_register("R15", "r15")
R_R15B = make_register("R15B", "r15b")
R_R15BH = make_register("R15BH", "")
R_R15D = make_register("R15D", "r15d")
R_R15W = make_register("R15W", "r15w")
R_R15WH = make_register("R15WH", "")
R_R16 = make_register("R16", "r16")
R_R16B = make_register("R16B", "r16b")
R_R16BH = make_register("R16BH", "")
R_R16D = make_register("R16D", "r16d")
R_R16W = make_register("R16W", "r16w")
R_R16WH = make_register("R16WH", "")
R_R17 = make_register("R17", "r17")
R_R17B = make_register("R17B", "r17b")
R_R17BH = make_register("R17BH", "")
R_R17D = make_register("R17D", "r17d")
R_R17W = make_register("R17W", "r17w")
R_R17WH = make_register("R17WH", "")
R_R18 = make_register("R18", "r18")
R_R18B = make_register("R18B", "r18b")
R_R18BH = make_register("R18BH", "")
R_R18D = make_register("R18D", "r18d")
R_R18W = make_register("R18W", "r18w")
R_R18WH = make_register("R18WH", "")
R_R19 = make_register("R19", "r19")
R_R19B = make_register("R19B", "r19b")
R_R19BH = make_register("R19BH", "")
R_R19D = make_register("R19D", "r19d")
R_R19W = make_register("R19W", "r19w")
R_R19WH = make_register("R19WH", "")
R_R20 = make_register("R20", "r20")
R_R20B = make_register("R20B", "r20b")
R_R20BH = make_register("R20BH", "")
R_R20D = make_register("R20D", "r20d")
R_R20W = make_register("R20W", "r20w")
R_R20WH = make_register("R20WH", "")
R_R21 = make_register("R21", "r21")
R_R21B = make_register("R21B", "r21b")
R_R21BH = make_register("R21BH", "")
R_R21D = make_register("R21D", "r21d")
R_R21W = make_register("R21W", "r21w")
R_R21WH = make_register("R21WH", "")
R_R22 = make_register("R22", "r22")
R_R22B = make_register("R22B", "r22b")
R_R22BH = make_register("R22BH", "")
R_R22D = make_register("R22D", "r22d")
R_R22W = make_register("R22W", "r22w")
R_R22WH = make_register("R22WH", "")
R_R23 = make_register("R23", "r23")
R_R23B = make_register("R23B", "r23b")
R_R23BH = make_register("R23BH", "")
R_R23D = make_register("R23D", "r23d")
R_R23W = make_register("R23W", "r23w")
R_R23WH = make_register("R23WH", "")
R_R24 = make_register("R24", "r24")
R_R24B = make_register("R24B", "r24b")
R_R24BH = make_register("R24BH", "")
R_R24D = make_register("R24D", "r24d")
R_R24W = make_register("R24W", "r24w")
R_R24WH = make_register("R24WH", "")
R_R25 = make_register("R25", "r25")
R_R25B = make_register("R25B", "r25b")
R_R25BH = make_register("R25BH", "")
R_R25D = make_register("R25D", "r25d")
R_R25W = make_register("R25W", "r25w")
R_R25WH = make_register("R25WH", "")
R_R26 = make_register("R26", "r26")
R_R26B = make_register("R26B", "r26b")
R_R26BH = make_register("R26BH", "")
R_R26D = make_register("R26D", "r26d")
R_R26W = make_register("R26W", "r26w")
R_R26WH = make_register("R26WH", "")
R_R27 = make_register("R27", "r27")
R_R27B = make_register("R27B", "r27b")
R_R27BH = make_register("R27BH", "")
R_R27D = make_register("R27D", "r27d")
R_R27W = make_register("R27W", "r27w")
R_R27WH = make_register("R27WH", "")
R_R28 = make_register("R28", "r28")
R_R28B = make_register("R28B", "r28b")
R_R28BH = make_register("R28BH", "")
R_R28D = make_register("R28D", "r28d")
R_R28W = make_register("R28W", "r28w")
R_R28WH = make_register("R28WH", "")
R_R29 = make_register("R29", "r29")
R_R29B = make_register("R29B", "r29b")
R_R29BH = make_register("R29BH", "")
R_R29D = make_register("R29D", "r29d")
R_R29W = make_register("R29W", "r29w")
R_R29WH = make_register("R29WH", "")
R_R30 = make_register("R30", "r30")
R_R30B = make_register("R30B", "r30b")
R_R30BH = make_register("R30BH", "")
R_R30D = make_register("R30D", "r30d")
R_R30W = make_register("R30W", "r30w")
R_R30WH = make_register("R30WH", "")
R_R31 = make_register("R31", "r31")
R_R31B = make_register("R31B", "r31b")
R_R31BH = make_register("R31BH", "")
R_R31D = make_register("R31D", "r31d")
R_R31W = make_register("R31W", "r31w")
R_R31WH = make_register("R31WH", "")
R_R8 = make_register("R8", "r8")
R_R8B = make_register("R8B", "r8b")
R_R8BH = make_register("R8BH", "")
R_R8D = make_register("R8D", "r8d")
R_R8W = make_register("R8W", "r8w")
R_R8WH = make_register("R8WH", "")
R_R9 = make_register("R9", "r9")
R_R9B = make_register("R9B", "r9b")
R_R9BH = make_register("R9BH", "")
R_R9D = make_register("R9D", "r9d")
R_R9W = make_register("R9W", "r9w")
R_R9WH = make_register("R9WH", "")
R_RAX = make_register("RAX", "rax")
R_RBP = make_register("RBP", "rbp")
R_RBX = make_register("RBX", "rbx")
R_RCX = make_register("RCX", "rcx")
R_RDI = make_register("RDI", "rdi")
R_RDX = make_register("RDX", "rdx")
R_RFLAGS = make_register("RFLAGS", "rflags")
R_RIP = make_register("RIP", "rip")
R_RIZ = make_register("RIZ", "riz")
R_RSI = make_register("RSI", "rsi")
R_RSP = make_register("RSP", "rsp")
R_SI = make_register("SI", "si")
R_SIH = make_register("SIH", "")
R_SIL = make_register("SIL", "sil")
R_SP = make_register("SP", "sp")
R_SPH = make_register("SPH", "")
R_SPL = make_register("SPL", "spl")
R_SS = make_register("SS", "ss")
R_SSP = make_register("SSP", "ssp")
R_ST0 = make_register("ST0", "st")
R_ST1 = make_register("ST1", "st(1)")
R_ST2 = make_register("ST2", "st(2)")
R_ST3 = make_register("ST3", "st(3)")
R_ST4 = make_register("ST4", "st(4)")
R_ST5 = make_register("ST5", "st(5)")
R_ST6 = make_register("ST6", "st(6)")
R_ST7 = make_register("ST7", "st(7)")
R_TMM0 = make_register("TMM0", "tmm0")
R_TMM1 = make_register("TMM1", "tmm1")
R_TMM2 = make_register("TMM2", "tmm2")
R_TMM3 = make_register("TMM3", "tmm3")
R_TMM4 = make_register("TMM4", "tmm4")
R_TMM5 = make_register("TMM5", "tmm5")
R_TMM6 = make_register("TMM6", "tmm6")
R_TMM7 = make_register("TMM7", "tmm7")
R_TMMCFG = make_register("TMMCFG", "tmmcfg")
R_XMM0 = make_register("XMM0", "xmm0")
R_XMM1 = make_register("XMM1", "xmm1")
R_XMM10 = make_register("XMM10", "xmm10")
R_XMM11 = make_register("XMM11", "xmm11")
R_XMM12 = make_register("XMM12", "xmm12")
R_XMM13 = make_register("XMM13", "xmm13")
R_XMM14 = make_register("XMM14", "xmm14")
R_XMM15 = make_register("XMM15", "xmm15")
R_XMM16 = make_register("XMM16", "xmm16")
R_XMM17 = make_register("XMM17", "xmm17")
R_XMM18 = make_register("XMM18", "xmm18")
R_XMM19 = make_register("XMM19", "xmm19")
R_XMM2 = make_register("XMM2", "xmm2")
R_XMM20 = make_register("XMM20", "xmm20")
R_XMM21 = make_register("XMM21", "xmm21")
R_XMM22 = make_register("XMM22", "xmm22")
R_XMM23 = make_register("XMM23", "xmm23")
R_XMM24 = make_register("XMM24", "xmm24")
R_XMM25 = make_register("XMM25", "xmm25")
R_XMM26 = make_register("XMM26", "xmm26")
R_XMM27 = make_register("XMM27", "xmm27")
R_XMM28 = make_register("XMM28", "xmm28")
R_XMM29 = make_register("XMM29", "xmm29")
R_XMM3 = make_register("XMM3", "xmm3")
R_XMM30 = make_register("XMM30", "xmm30")
R_XMM31 = make_register("XMM31", "xmm31")
R_XMM4 = make_register("XMM4", "xmm4")
R_XMM5 = make_register("XMM5", "xmm5")
R_XMM6 = make_register("XMM6", "xmm6")
R_XMM7 = make_register("XMM7", "xmm7")
R_XMM8 = make_register("XMM8", "xmm8")
R_XMM9 = make_register("XMM9", "xmm9")
R_YMM0 = make_register("YMM0", "ymm0")
R_YMM1 = make_register("YMM1", "ymm1")
R_YMM10 = make_register("YMM10", "ymm10")
R_YMM11 = make_register("YMM11", "ymm11")
R_YMM12 = make_register("YMM12", "ymm12")
R_YMM13 = make_register("YMM13", "ymm13")
R_YMM14 = make_register("YMM14", "ymm14")
R_YMM15 = make_register("YMM15", "ymm15")
R_YMM16 = make_register("YMM16", "ymm16")
R_YMM17 = make_register("YMM17", "ymm17")
R_YMM18 = make_register("YMM18", "ymm18")
R_YMM19 = make_register("YMM19", "ymm19")
R_YMM2 = make_register("YMM2", "ymm2")
R_YMM20 = make_register("YMM20", "ymm20")
R_YMM21 = make_register("YMM21", "ymm21")
R_YMM22 = make_register("YMM22", "ymm22")
R_YMM23 = make_register("YMM23", "ymm23")
R_YMM24 = make_register("YMM24", "ymm24")
R_YMM25 = make_register("YMM25", "ymm25")
R_YMM26 = make_register("YMM26", "ymm26")
R_YMM27 = make_register("YMM27", "ymm27")
R_YMM28 = make_register("YMM28", "ymm28")
R_YMM29 = make_register("YMM29", "ymm29")
R_YMM3 = make_register("YMM3", "ymm3")
R_YMM30 = make_register("YMM30", "ymm30")
R_YMM31 = make_register("YMM31", "ymm31")
R_YMM4 = make_register("YMM4", "ymm4")
R_YMM5 = make_register("YMM5", "ymm5")
R_YMM6 = make_register("YMM6", "ymm6")
R_YMM7 = make_register("YMM7", "ymm7")
R_YMM8 = make_register("YMM8", "ymm8")
R_YMM9 = make_register("YMM9", "ymm9")
R_ZMM0 = make_register("ZMM0", "zmm0")
R_ZMM1 = make_register("ZMM1", "zmm1")
R_ZMM10 = make_register("ZMM10", "zmm10")
R_ZMM11 = make_register("ZMM11", "zmm11")
R_ZMM12 = make_register("ZMM12", "zmm12")
R_ZMM13 = make_register("ZMM13", "zmm13")
R_ZMM14 = make_register("ZMM14", "zmm14")
R_ZMM15 = make_register("ZMM15", "zmm15")
R_ZMM16 = make_register("ZMM16", "zmm16")
R_ZMM17 = make_register("ZMM17", "zmm17")
R_ZMM18 = make_register("ZMM18", "zmm18")
R_ZMM19 = make_register("ZMM19", "zmm19")
R_ZMM2 = make_register("ZMM2", "zmm2")
R_ZMM20 = make_register("ZMM20", "zmm20")
R_ZMM21 = make_register("ZMM21", "zmm21")
R_ZMM22 = make_register("ZMM22", "zmm22")
R_ZMM23 = make_register("ZMM23", "zmm23")
R_ZMM24 = make_register("ZMM24", "zmm24")
R_ZMM25 = make_register("ZMM25", "zmm25")
R_ZMM26 = make_register("ZMM26", "zmm26")
R_ZMM27 = make_register("ZMM27", "zmm27")
R_ZMM28 = make_register("ZMM28", "zmm28")
R_ZMM29 = make_register("ZMM29", "zmm29")
R_ZMM3 = make_register("ZMM3", "zmm3")
R_ZMM30 = make_register("ZMM30", "zmm30")
R_ZMM31 = make_register("ZMM31", "zmm31")
R_ZMM4 = make_register("ZMM4", "zmm4")
R_ZMM5 = make_register("ZMM5", "zmm5")
R_ZMM6 = make_register("ZMM6", "zmm6")
R_ZMM7 = make_register("ZMM7", "zmm7")
R_ZMM8 = make_register("ZMM8", "zmm8")
R_ZMM9 = make_register("ZMM9", "zmm9")
R__EFLAGS = make_register("_EFLAGS", "eflags")

CLS_CCR = make_register_class(
    "CCR",
    size_bits=32,
    alignment=32,
    allocatable=False,
    members=(R_EFLAGS,),
)
CLS_CONTROL_REG = make_register_class(
    "CONTROL_REG",
    size_bits=64,
    alignment=64,
    allocatable=True,
    members=(
        R_CR0,
        R_CR1,
        R_CR2,
        R_CR3,
        R_CR4,
        R_CR5,
        R_CR6,
        R_CR7,
        R_CR8,
        R_CR9,
        R_CR10,
        R_CR11,
        R_CR12,
        R_CR13,
        R_CR14,
        R_CR15,
    ),
)
CLS_DEBUG_REG = make_register_class(
    "DEBUG_REG",
    size_bits=32,
    alignment=32,
    allocatable=True,
    members=(
        R_DR0,
        R_DR1,
        R_DR2,
        R_DR3,
        R_DR4,
        R_DR5,
        R_DR6,
        R_DR7,
        R_DR8,
        R_DR9,
        R_DR10,
        R_DR11,
        R_DR12,
        R_DR13,
        R_DR14,
        R_DR15,
    ),
)
CLS_DFCCR = make_register_class(
    "DFCCR",
    size_bits=32,
    alignment=32,
    allocatable=False,
    members=(R_DF,),
)
CLS_FPCCR = make_register_class(
    "FPCCR",
    size_bits=16,
    alignment=16,
    allocatable=False,
    members=(R_FPSW,),
)
CLS_FR16 = make_register_class(
    "FR16",
    size_bits=16,
    alignment=16,
    allocatable=True,
    members=(
        R_XMM0,
        R_XMM1,
        R_XMM2,
        R_XMM3,
        R_XMM4,
        R_XMM5,
        R_XMM6,
        R_XMM7,
        R_XMM8,
        R_XMM9,
        R_XMM10,
        R_XMM11,
        R_XMM12,
        R_XMM13,
        R_XMM14,
        R_XMM15,
    ),
)
CLS_FR16X = make_register_class(
    "FR16X",
    size_bits=16,
    alignment=16,
    allocatable=True,
    members=(
        R_XMM0,
        R_XMM1,
        R_XMM2,
        R_XMM3,
        R_XMM4,
        R_XMM5,
        R_XMM6,
        R_XMM7,
        R_XMM8,
        R_XMM9,
        R_XMM10,
        R_XMM11,
        R_XMM12,
        R_XMM13,
        R_XMM14,
        R_XMM15,
        R_XMM16,
        R_XMM17,
        R_XMM18,
        R_XMM19,
        R_XMM20,
        R_XMM21,
        R_XMM22,
        R_XMM23,
        R_XMM24,
        R_XMM25,
        R_XMM26,
        R_XMM27,
        R_XMM28,
        R_XMM29,
        R_XMM30,
        R_XMM31,
    ),
)
CLS_FR32 = make_register_class(
    "FR32",
    size_bits=32,
    alignment=32,
    allocatable=True,
    members=(
        R_XMM0,
        R_XMM1,
        R_XMM2,
        R_XMM3,
        R_XMM4,
        R_XMM5,
        R_XMM6,
        R_XMM7,
        R_XMM8,
        R_XMM9,
        R_XMM10,
        R_XMM11,
        R_XMM12,
        R_XMM13,
        R_XMM14,
        R_XMM15,
    ),
)
CLS_FR32X = make_register_class(
    "FR32X",
    size_bits=32,
    alignment=32,
    allocatable=True,
    members=(
        R_XMM0,
        R_XMM1,
        R_XMM2,
        R_XMM3,
        R_XMM4,
        R_XMM5,
        R_XMM6,
        R_XMM7,
        R_XMM8,
        R_XMM9,
        R_XMM10,
        R_XMM11,
        R_XMM12,
        R_XMM13,
        R_XMM14,
        R_XMM15,
        R_XMM16,
        R_XMM17,
        R_XMM18,
        R_XMM19,
        R_XMM20,
        R_XMM21,
        R_XMM22,
        R_XMM23,
        R_XMM24,
        R_XMM25,
        R_XMM26,
        R_XMM27,
        R_XMM28,
        R_XMM29,
        R_XMM30,
        R_XMM31,
    ),
)
CLS_FR64 = make_register_class(
    "FR64",
    size_bits=64,
    alignment=64,
    allocatable=True,
    members=(
        R_XMM0,
        R_XMM1,
        R_XMM2,
        R_XMM3,
        R_XMM4,
        R_XMM5,
        R_XMM6,
        R_XMM7,
        R_XMM8,
        R_XMM9,
        R_XMM10,
        R_XMM11,
        R_XMM12,
        R_XMM13,
        R_XMM14,
        R_XMM15,
    ),
)
CLS_FR64X = make_register_class(
    "FR64X",
    size_bits=64,
    alignment=64,
    allocatable=True,
    members=(
        R_XMM0,
        R_XMM1,
        R_XMM2,
        R_XMM3,
        R_XMM4,
        R_XMM5,
        R_XMM6,
        R_XMM7,
        R_XMM8,
        R_XMM9,
        R_XMM10,
        R_XMM11,
        R_XMM12,
        R_XMM13,
        R_XMM14,
        R_XMM15,
        R_XMM16,
        R_XMM17,
        R_XMM18,
        R_XMM19,
        R_XMM20,
        R_XMM21,
        R_XMM22,
        R_XMM23,
        R_XMM24,
        R_XMM25,
        R_XMM26,
        R_XMM27,
        R_XMM28,
        R_XMM29,
        R_XMM30,
        R_XMM31,
    ),
)
CLS_GR16 = make_register_class(
    "GR16",
    size_bits=16,
    alignment=16,
    allocatable=True,
    members=(
        R_AX,
        R_CX,
        R_DX,
        R_SI,
        R_DI,
        R_BX,
        R_BP,
        R_SP,
        R_R8W,
        R_R9W,
        R_R10W,
        R_R11W,
        R_R16W,
        R_R17W,
        R_R18W,
        R_R19W,
        R_R20W,
        R_R21W,
        R_R22W,
        R_R23W,
        R_R24W,
        R_R25W,
        R_R26W,
        R_R27W,
        R_R28W,
        R_R29W,
        R_R30W,
        R_R31W,
        R_R14W,
        R_R15W,
        R_R12W,
        R_R13W,
    ),
)
CLS_GR16_ABCD = make_register_class(
    "GR16_ABCD",
    size_bits=16,
    alignment=16,
    allocatable=True,
    members=(
        R_AX,
        R_CX,
        R_DX,
        R_BX,
    ),
)
CLS_GR16_NOREX = make_register_class(
    "GR16_NOREX",
    size_bits=16,
    alignment=16,
    allocatable=True,
    members=(
        R_AX,
        R_CX,
        R_DX,
        R_SI,
        R_DI,
        R_BX,
        R_BP,
        R_SP,
    ),
)
CLS_GR16_NOREX2 = make_register_class(
    "GR16_NOREX2",
    size_bits=16,
    alignment=16,
    allocatable=True,
    members=(
        R_DX,
        R_R10W,
        R_R13W,
        R_CX,
        R_BX,
        R_R9W,
        R_BP,
        R_R12W,
        R_R15W,
        R_AX,
        R_SP,
        R_R11W,
        R_R14W,
        R_DI,
        R_R8W,
        R_SI,
    ),
)
CLS_GR32 = make_register_class(
    "GR32",
    size_bits=32,
    alignment=32,
    allocatable=True,
    members=(
        R_EAX,
        R_ECX,
        R_EDX,
        R_ESI,
        R_EDI,
        R_EBX,
        R_EBP,
        R_ESP,
        R_R8D,
        R_R9D,
        R_R10D,
        R_R11D,
        R_R16D,
        R_R17D,
        R_R18D,
        R_R19D,
        R_R20D,
        R_R21D,
        R_R22D,
        R_R23D,
        R_R24D,
        R_R25D,
        R_R26D,
        R_R27D,
        R_R28D,
        R_R29D,
        R_R30D,
        R_R31D,
        R_R14D,
        R_R15D,
        R_R12D,
        R_R13D,
    ),
)
CLS_GR32_ABCD = make_register_class(
    "GR32_ABCD",
    size_bits=32,
    alignment=32,
    allocatable=True,
    members=(
        R_EAX,
        R_ECX,
        R_EDX,
        R_EBX,
    ),
)
CLS_GR32_AD = make_register_class(
    "GR32_AD",
    size_bits=32,
    alignment=32,
    allocatable=True,
    members=(
        R_EAX,
        R_EDX,
    ),
)
CLS_GR32_ArgRef = make_register_class(
    "GR32_ArgRef",
    size_bits=32,
    alignment=32,
    allocatable=True,
    members=(
        R_ECX,
        R_EDX,
    ),
)
CLS_GR32_BPSP = make_register_class(
    "GR32_BPSP",
    size_bits=32,
    alignment=32,
    allocatable=True,
    members=(
        R_EBP,
        R_ESP,
    ),
)
CLS_GR32_BSI = make_register_class(
    "GR32_BSI",
    size_bits=32,
    alignment=32,
    allocatable=True,
    members=(
        R_EBX,
        R_ESI,
    ),
)
CLS_GR32_CB = make_register_class(
    "GR32_CB",
    size_bits=32,
    alignment=32,
    allocatable=True,
    members=(
        R_ECX,
        R_EBX,
    ),
)
CLS_GR32_DC = make_register_class(
    "GR32_DC",
    size_bits=32,
    alignment=32,
    allocatable=True,
    members=(
        R_EDX,
        R_ECX,
    ),
)
CLS_GR32_DIBP = make_register_class(
    "GR32_DIBP",
    size_bits=32,
    alignment=32,
    allocatable=True,
    members=(
        R_EDI,
        R_EBP,
    ),
)
CLS_GR32_NOREX = make_register_class(
    "GR32_NOREX",
    size_bits=32,
    alignment=32,
    allocatable=True,
    members=(
        R_EAX,
        R_ECX,
        R_EDX,
        R_ESI,
        R_EDI,
        R_EBX,
        R_EBP,
        R_ESP,
    ),
)
CLS_GR32_NOREX2 = make_register_class(
    "GR32_NOREX2",
    size_bits=32,
    alignment=32,
    allocatable=True,
    members=(
        R_ESI,
        R_EBX,
        R_R11D,
        R_R8D,
        R_EDX,
        R_EDI,
        R_EBP,
        R_EAX,
        R_R14D,
        R_R9D,
        R_R10D,
        R_R13D,
        R_ESP,
        R_ECX,
        R_R15D,
        R_R12D,
    ),
)
CLS_GR32_NOREX2_NOSP = make_register_class(
    "GR32_NOREX2_NOSP",
    size_bits=32,
    alignment=32,
    allocatable=True,
    members=(
        R_R11D,
        R_EBP,
        R_R14D,
        R_EAX,
        R_R15D,
        R_R12D,
        R_ESI,
        R_EBX,
        R_R8D,
        R_EDX,
        R_EDI,
        R_R9D,
        R_R10D,
        R_R13D,
        R_ECX,
    ),
)
CLS_GR32_NOREX_NOSP = make_register_class(
    "GR32_NOREX_NOSP",
    size_bits=32,
    alignment=32,
    allocatable=True,
    members=(
        R_ESI,
        R_EBX,
        R_EDI,
        R_EDX,
        R_EBP,
        R_EAX,
        R_ECX,
    ),
)
CLS_GR32_NOSP = make_register_class(
    "GR32_NOSP",
    size_bits=32,
    alignment=32,
    allocatable=True,
    members=(
        R_R16D,
        R_R31D,
        R_R27D,
        R_R11D,
        R_R20D,
        R_R28D,
        R_EBP,
        R_R24D,
        R_R21D,
        R_R15D,
        R_ESI,
        R_EBX,
        R_R8D,
        R_R17D,
        R_R30D,
        R_EDX,
        R_ECX,
        R_R25D,
        R_R29D,
        R_R14D,
        R_R18D,
        R_EAX,
        R_R12D,
        R_R19D,
        R_R23D,
        R_EDI,
        R_R9D,
        R_R10D,
        R_R22D,
        R_R13D,
        R_R26D,
    ),
)
CLS_GR32_SIDI = make_register_class(
    "GR32_SIDI",
    size_bits=32,
    alignment=32,
    allocatable=True,
    members=(
        R_ESI,
        R_EDI,
    ),
)
CLS_GR32_TC = make_register_class(
    "GR32_TC",
    size_bits=32,
    alignment=32,
    allocatable=True,
    members=(
        R_EAX,
        R_ECX,
        R_EDX,
        R_ESP,
    ),
)
CLS_GR64 = make_register_class(
    "GR64",
    size_bits=64,
    alignment=64,
    allocatable=True,
    members=(
        R_RAX,
        R_RCX,
        R_RDX,
        R_RSI,
        R_RDI,
        R_R8,
        R_R9,
        R_R10,
        R_R11,
        R_R16,
        R_R17,
        R_R18,
        R_R19,
        R_R20,
        R_R21,
        R_R22,
        R_R23,
        R_R24,
        R_R25,
        R_R26,
        R_R27,
        R_R28,
        R_R29,
        R_R30,
        R_R31,
        R_RBX,
        R_R14,
        R_R15,
        R_R12,
        R_R13,
        R_RBP,
        R_RSP,
        R_RIP,
    ),
)
CLS_GR64PLTSafe = make_register_class(
    "GR64PLTSafe",
    size_bits=64,
    alignment=64,
    allocatable=True,
    members=(
        R_RAX,
        R_RCX,
        R_RDX,
        R_RSI,
        R_RDI,
        R_R8,
        R_R9,
        R_RBX,
        R_R14,
        R_R15,
        R_R12,
        R_R13,
        R_RBP,
    ),
)
CLS_GR64_ABCD = make_register_class(
    "GR64_ABCD",
    size_bits=64,
    alignment=64,
    allocatable=True,
    members=(
        R_RAX,
        R_RCX,
        R_RDX,
        R_RBX,
    ),
)
CLS_GR64_AD = make_register_class(
    "GR64_AD",
    size_bits=64,
    alignment=64,
    allocatable=True,
    members=(
        R_RAX,
        R_RDX,
    ),
)
CLS_GR64_ArgRef = make_register_class(
    "GR64_ArgRef",
    size_bits=64,
    alignment=64,
    allocatable=True,
    members=(
        R_R10,
        R_R11,
    ),
)
CLS_GR64_NOREX = make_register_class(
    "GR64_NOREX",
    size_bits=64,
    alignment=64,
    allocatable=True,
    members=(
        R_RAX,
        R_RCX,
        R_RDX,
        R_RSI,
        R_RDI,
        R_RBX,
        R_RBP,
        R_RSP,
        R_RIP,
    ),
)
CLS_GR64_NOREX2 = make_register_class(
    "GR64_NOREX2",
    size_bits=64,
    alignment=64,
    allocatable=True,
    members=(
        R_RSI,
        R_R11,
        R_R13,
        R_RCX,
        R_RAX,
        R_R14,
        R_RDI,
        R_RSP,
        R_R9,
        R_R15,
        R_R8,
        R_R10,
        R_RDX,
        R_R12,
        R_RBP,
        R_RIP,
        R_RBX,
    ),
)
CLS_GR64_NOREX2_NOSP = make_register_class(
    "GR64_NOREX2_NOSP",
    size_bits=64,
    alignment=64,
    allocatable=True,
    members=(
        R_RSI,
        R_RCX,
        R_RAX,
        R_R9,
        R_R8,
        R_R10,
        R_RDX,
        R_RBP,
        R_R13,
        R_R14,
        R_RDI,
        R_R15,
        R_R12,
        R_R11,
        R_RIP,
        R_RBX,
    ),
)
CLS_GR64_NOREX_NOSP = make_register_class(
    "GR64_NOREX_NOSP",
    size_bits=64,
    alignment=64,
    allocatable=True,
    members=(
        R_RSI,
        R_RCX,
        R_RAX,
        R_RDI,
        R_RDX,
        R_RBP,
        R_RIP,
        R_RBX,
    ),
)
CLS_GR64_NOSP = make_register_class(
    "GR64_NOSP",
    size_bits=64,
    alignment=64,
    allocatable=True,
    members=(
        R_R26,
        R_RCX,
        R_R28,
        R_R20,
        R_R9,
        R_R17,
        R_RDX,
        R_R22,
        R_R13,
        R_R29,
        R_R25,
        R_RSI,
        R_R23,
        R_R31,
        R_R30,
        R_RAX,
        R_R16,
        R_R8,
        R_R10,
        R_RBP,
        R_R14,
        R_RDI,
        R_R27,
        R_R21,
        R_R15,
        R_R18,
        R_R19,
        R_R12,
        R_R11,
        R_RIP,
        R_RBX,
        R_R24,
    ),
)
CLS_GR64_TC = make_register_class(
    "GR64_TC",
    size_bits=64,
    alignment=64,
    allocatable=True,
    members=(
        R_RAX,
        R_RCX,
        R_RDX,
        R_RSI,
        R_RDI,
        R_R8,
        R_R9,
        R_R11,
        R_RIP,
        R_RSP,
    ),
)
CLS_GR64_TCW64 = make_register_class(
    "GR64_TCW64",
    size_bits=64,
    alignment=64,
    allocatable=True,
    members=(
        R_RAX,
        R_RCX,
        R_RDX,
        R_R8,
        R_R9,
        R_R10,
        R_R11,
        R_RIP,
        R_RSP,
    ),
)
CLS_GR8 = make_register_class(
    "GR8",
    size_bits=8,
    alignment=8,
    allocatable=True,
    members=(
        R_AL,
        R_CL,
        R_DL,
        R_AH,
        R_CH,
        R_DH,
        R_BL,
        R_BH,
        R_SIL,
        R_DIL,
        R_BPL,
        R_SPL,
        R_R8B,
        R_R9B,
        R_R10B,
        R_R11B,
        R_R16B,
        R_R17B,
        R_R18B,
        R_R19B,
        R_R20B,
        R_R21B,
        R_R22B,
        R_R23B,
        R_R24B,
        R_R25B,
        R_R26B,
        R_R27B,
        R_R28B,
        R_R29B,
        R_R30B,
        R_R31B,
        R_R14B,
        R_R15B,
        R_R12B,
        R_R13B,
    ),
)
CLS_GR8_ABCD_H = make_register_class(
    "GR8_ABCD_H",
    size_bits=8,
    alignment=8,
    allocatable=True,
    members=(
        R_AH,
        R_CH,
        R_DH,
        R_BH,
    ),
)
CLS_GR8_ABCD_L = make_register_class(
    "GR8_ABCD_L",
    size_bits=8,
    alignment=8,
    allocatable=True,
    members=(
        R_AL,
        R_CL,
        R_DL,
        R_BL,
    ),
)
CLS_GR8_NOREX = make_register_class(
    "GR8_NOREX",
    size_bits=8,
    alignment=8,
    allocatable=True,
    members=(
        R_AL,
        R_CL,
        R_DL,
        R_AH,
        R_CH,
        R_DH,
        R_BL,
        R_BH,
    ),
)
CLS_GR8_NOREX2 = make_register_class(
    "GR8_NOREX2",
    size_bits=8,
    alignment=8,
    allocatable=True,
    members=(
        R_AL,
        R_BPL,
        R_R12B,
        R_R8B,
        R_CL,
        R_R10B,
        R_AH,
        R_DIL,
        R_R15B,
        R_R11B,
        R_DH,
        R_BH,
        R_BL,
        R_R13B,
        R_DL,
        R_R14B,
        R_R9B,
        R_SIL,
        R_CH,
        R_SPL,
    ),
)
CLS_GRH16 = make_register_class(
    "GRH16",
    size_bits=16,
    alignment=16,
    allocatable=False,
    members=(
        R_HAX,
        R_HCX,
        R_HDX,
        R_HSI,
        R_HDI,
        R_HBX,
        R_HBP,
        R_HSP,
        R_HIP,
        R_R8WH,
        R_R9WH,
        R_R10WH,
        R_R11WH,
        R_R12WH,
        R_R13WH,
        R_R14WH,
        R_R15WH,
        R_R16WH,
        R_R17WH,
        R_R18WH,
        R_R19WH,
        R_R20WH,
        R_R21WH,
        R_R22WH,
        R_R23WH,
        R_R24WH,
        R_R25WH,
        R_R26WH,
        R_R27WH,
        R_R28WH,
        R_R29WH,
        R_R30WH,
        R_R31WH,
    ),
)
CLS_GRH8 = make_register_class(
    "GRH8",
    size_bits=8,
    alignment=8,
    allocatable=False,
    members=(
        R_SIH,
        R_DIH,
        R_BPH,
        R_SPH,
        R_R8BH,
        R_R9BH,
        R_R10BH,
        R_R11BH,
        R_R12BH,
        R_R13BH,
        R_R14BH,
        R_R15BH,
        R_R16BH,
        R_R17BH,
        R_R18BH,
        R_R19BH,
        R_R20BH,
        R_R21BH,
        R_R22BH,
        R_R23BH,
        R_R24BH,
        R_R25BH,
        R_R26BH,
        R_R27BH,
        R_R28BH,
        R_R29BH,
        R_R30BH,
        R_R31BH,
    ),
)
CLS_LOW32_ADDR_ACCESS = make_register_class(
    "LOW32_ADDR_ACCESS",
    size_bits=32,
    alignment=32,
    allocatable=True,
    members=(
        R_EAX,
        R_ECX,
        R_EDX,
        R_ESI,
        R_EDI,
        R_EBX,
        R_EBP,
        R_ESP,
        R_R8D,
        R_R9D,
        R_R10D,
        R_R11D,
        R_R16D,
        R_R17D,
        R_R18D,
        R_R19D,
        R_R20D,
        R_R21D,
        R_R22D,
        R_R23D,
        R_R24D,
        R_R25D,
        R_R26D,
        R_R27D,
        R_R28D,
        R_R29D,
        R_R30D,
        R_R31D,
        R_R14D,
        R_R15D,
        R_R12D,
        R_R13D,
        R_RIP,
    ),
)
CLS_LOW32_ADDR_ACCESS_RBP = make_register_class(
    "LOW32_ADDR_ACCESS_RBP",
    size_bits=32,
    alignment=32,
    allocatable=True,
    members=(
        R_EAX,
        R_ECX,
        R_EDX,
        R_ESI,
        R_EDI,
        R_EBX,
        R_EBP,
        R_ESP,
        R_R8D,
        R_R9D,
        R_R10D,
        R_R11D,
        R_R16D,
        R_R17D,
        R_R18D,
        R_R19D,
        R_R20D,
        R_R21D,
        R_R22D,
        R_R23D,
        R_R24D,
        R_R25D,
        R_R26D,
        R_R27D,
        R_R28D,
        R_R29D,
        R_R30D,
        R_R31D,
        R_R14D,
        R_R15D,
        R_R12D,
        R_R13D,
        R_RIP,
        R_RBP,
    ),
)
CLS_RFP32 = make_register_class(
    "RFP32",
    size_bits=32,
    alignment=32,
    allocatable=True,
    members=(
        R_FP0,
        R_FP1,
        R_FP2,
        R_FP3,
        R_FP4,
        R_FP5,
        R_FP6,
    ),
)
CLS_RFP64 = make_register_class(
    "RFP64",
    size_bits=64,
    alignment=32,
    allocatable=True,
    members=(
        R_FP0,
        R_FP1,
        R_FP2,
        R_FP3,
        R_FP4,
        R_FP5,
        R_FP6,
    ),
)
CLS_RFP80 = make_register_class(
    "RFP80",
    size_bits=80,
    alignment=32,
    allocatable=True,
    members=(
        R_FP0,
        R_FP1,
        R_FP2,
        R_FP3,
        R_FP4,
        R_FP5,
        R_FP6,
    ),
)
CLS_RFP80_7 = make_register_class(
    "RFP80_7",
    size_bits=80,
    alignment=32,
    allocatable=False,
    members=(R_FP7,),
)
CLS_RST = make_register_class(
    "RST",
    size_bits=80,
    alignment=32,
    allocatable=False,
    members=(
        R_ST0,
        R_ST1,
        R_ST2,
        R_ST3,
        R_ST4,
        R_ST5,
        R_ST6,
        R_ST7,
    ),
)
CLS_SEGMENT_REG = make_register_class(
    "SEGMENT_REG",
    size_bits=16,
    alignment=16,
    allocatable=True,
    members=(
        R_CS,
        R_DS,
        R_SS,
        R_ES,
        R_FS,
        R_GS,
    ),
)
CLS_TILE = make_register_class(
    "TILE",
    size_bits=0,
    alignment=8192,
    allocatable=True,
    members=(
        R_TMM0,
        R_TMM1,
        R_TMM2,
        R_TMM3,
        R_TMM4,
        R_TMM5,
        R_TMM6,
        R_TMM7,
    ),
)
CLS_VK1 = make_register_class(
    "VK1",
    size_bits=0,
    alignment=16,
    allocatable=True,
    members=(
        R_K0,
        R_K1,
        R_K2,
        R_K3,
        R_K4,
        R_K5,
        R_K6,
        R_K7,
    ),
)
CLS_VK16 = make_register_class(
    "VK16",
    size_bits=16,
    alignment=16,
    allocatable=True,
    members=(
        R_K0,
        R_K1,
        R_K2,
        R_K3,
        R_K4,
        R_K5,
        R_K6,
        R_K7,
    ),
)
CLS_VK16PAIR = make_register_class(
    "VK16PAIR",
    size_bits=0,
    alignment=16,
    allocatable=True,
    members=(),
)
CLS_VK16WM = make_register_class(
    "VK16WM",
    size_bits=16,
    alignment=16,
    allocatable=True,
    members=(
        R_K3,
        R_K7,
        R_K1,
        R_K2,
        R_K6,
        R_K5,
        R_K4,
    ),
)
CLS_VK1PAIR = make_register_class(
    "VK1PAIR",
    size_bits=0,
    alignment=16,
    allocatable=True,
    members=(),
)
CLS_VK1WM = make_register_class(
    "VK1WM",
    size_bits=0,
    alignment=16,
    allocatable=True,
    members=(
        R_K3,
        R_K7,
        R_K1,
        R_K2,
        R_K6,
        R_K5,
        R_K4,
    ),
)
CLS_VK2 = make_register_class(
    "VK2",
    size_bits=0,
    alignment=16,
    allocatable=True,
    members=(
        R_K0,
        R_K1,
        R_K2,
        R_K3,
        R_K4,
        R_K5,
        R_K6,
        R_K7,
    ),
)
CLS_VK2PAIR = make_register_class(
    "VK2PAIR",
    size_bits=0,
    alignment=16,
    allocatable=True,
    members=(),
)
CLS_VK2WM = make_register_class(
    "VK2WM",
    size_bits=0,
    alignment=16,
    allocatable=True,
    members=(
        R_K3,
        R_K7,
        R_K1,
        R_K2,
        R_K6,
        R_K5,
        R_K4,
    ),
)
CLS_VK32 = make_register_class(
    "VK32",
    size_bits=0,
    alignment=32,
    allocatable=True,
    members=(
        R_K0,
        R_K1,
        R_K2,
        R_K3,
        R_K4,
        R_K5,
        R_K6,
        R_K7,
    ),
)
CLS_VK32WM = make_register_class(
    "VK32WM",
    size_bits=0,
    alignment=32,
    allocatable=True,
    members=(
        R_K3,
        R_K7,
        R_K1,
        R_K2,
        R_K6,
        R_K5,
        R_K4,
    ),
)
CLS_VK4 = make_register_class(
    "VK4",
    size_bits=0,
    alignment=16,
    allocatable=True,
    members=(
        R_K0,
        R_K1,
        R_K2,
        R_K3,
        R_K4,
        R_K5,
        R_K6,
        R_K7,
    ),
)
CLS_VK4PAIR = make_register_class(
    "VK4PAIR",
    size_bits=0,
    alignment=16,
    allocatable=True,
    members=(),
)
CLS_VK4WM = make_register_class(
    "VK4WM",
    size_bits=0,
    alignment=16,
    allocatable=True,
    members=(
        R_K3,
        R_K7,
        R_K1,
        R_K2,
        R_K6,
        R_K5,
        R_K4,
    ),
)
CLS_VK64 = make_register_class(
    "VK64",
    size_bits=0,
    alignment=64,
    allocatable=True,
    members=(
        R_K0,
        R_K1,
        R_K2,
        R_K3,
        R_K4,
        R_K5,
        R_K6,
        R_K7,
    ),
)
CLS_VK64WM = make_register_class(
    "VK64WM",
    size_bits=0,
    alignment=64,
    allocatable=True,
    members=(
        R_K3,
        R_K7,
        R_K1,
        R_K2,
        R_K6,
        R_K5,
        R_K4,
    ),
)
CLS_VK8 = make_register_class(
    "VK8",
    size_bits=0,
    alignment=16,
    allocatable=True,
    members=(
        R_K0,
        R_K1,
        R_K2,
        R_K3,
        R_K4,
        R_K5,
        R_K6,
        R_K7,
    ),
)
CLS_VK8PAIR = make_register_class(
    "VK8PAIR",
    size_bits=0,
    alignment=16,
    allocatable=True,
    members=(),
)
CLS_VK8WM = make_register_class(
    "VK8WM",
    size_bits=0,
    alignment=16,
    allocatable=True,
    members=(
        R_K3,
        R_K7,
        R_K1,
        R_K2,
        R_K6,
        R_K5,
        R_K4,
    ),
)
CLS_VR128 = make_register_class(
    "VR128",
    size_bits=0,
    alignment=128,
    allocatable=True,
    members=(
        R_XMM0,
        R_XMM1,
        R_XMM2,
        R_XMM3,
        R_XMM4,
        R_XMM5,
        R_XMM6,
        R_XMM7,
        R_XMM8,
        R_XMM9,
        R_XMM10,
        R_XMM11,
        R_XMM12,
        R_XMM13,
        R_XMM14,
        R_XMM15,
    ),
)
CLS_VR128X = make_register_class(
    "VR128X",
    size_bits=0,
    alignment=128,
    allocatable=True,
    members=(
        R_XMM0,
        R_XMM1,
        R_XMM2,
        R_XMM3,
        R_XMM4,
        R_XMM5,
        R_XMM6,
        R_XMM7,
        R_XMM8,
        R_XMM9,
        R_XMM10,
        R_XMM11,
        R_XMM12,
        R_XMM13,
        R_XMM14,
        R_XMM15,
        R_XMM16,
        R_XMM17,
        R_XMM18,
        R_XMM19,
        R_XMM20,
        R_XMM21,
        R_XMM22,
        R_XMM23,
        R_XMM24,
        R_XMM25,
        R_XMM26,
        R_XMM27,
        R_XMM28,
        R_XMM29,
        R_XMM30,
        R_XMM31,
    ),
)
CLS_VR256 = make_register_class(
    "VR256",
    size_bits=0,
    alignment=256,
    allocatable=True,
    members=(
        R_YMM0,
        R_YMM1,
        R_YMM2,
        R_YMM3,
        R_YMM4,
        R_YMM5,
        R_YMM6,
        R_YMM7,
        R_YMM8,
        R_YMM9,
        R_YMM10,
        R_YMM11,
        R_YMM12,
        R_YMM13,
        R_YMM14,
        R_YMM15,
    ),
)
CLS_VR256X = make_register_class(
    "VR256X",
    size_bits=0,
    alignment=256,
    allocatable=True,
    members=(
        R_YMM0,
        R_YMM1,
        R_YMM2,
        R_YMM3,
        R_YMM4,
        R_YMM5,
        R_YMM6,
        R_YMM7,
        R_YMM8,
        R_YMM9,
        R_YMM10,
        R_YMM11,
        R_YMM12,
        R_YMM13,
        R_YMM14,
        R_YMM15,
        R_YMM16,
        R_YMM17,
        R_YMM18,
        R_YMM19,
        R_YMM20,
        R_YMM21,
        R_YMM22,
        R_YMM23,
        R_YMM24,
        R_YMM25,
        R_YMM26,
        R_YMM27,
        R_YMM28,
        R_YMM29,
        R_YMM30,
        R_YMM31,
    ),
)
CLS_VR512 = make_register_class(
    "VR512",
    size_bits=0,
    alignment=512,
    allocatable=True,
    members=(
        R_ZMM0,
        R_ZMM1,
        R_ZMM2,
        R_ZMM3,
        R_ZMM4,
        R_ZMM5,
        R_ZMM6,
        R_ZMM7,
        R_ZMM8,
        R_ZMM9,
        R_ZMM10,
        R_ZMM11,
        R_ZMM12,
        R_ZMM13,
        R_ZMM14,
        R_ZMM15,
        R_ZMM16,
        R_ZMM17,
        R_ZMM18,
        R_ZMM19,
        R_ZMM20,
        R_ZMM21,
        R_ZMM22,
        R_ZMM23,
        R_ZMM24,
        R_ZMM25,
        R_ZMM26,
        R_ZMM27,
        R_ZMM28,
        R_ZMM29,
        R_ZMM30,
        R_ZMM31,
    ),
)
CLS_VR512_0_15 = make_register_class(
    "VR512_0_15",
    size_bits=0,
    alignment=512,
    allocatable=True,
    members=(
        R_ZMM0,
        R_ZMM1,
        R_ZMM2,
        R_ZMM3,
        R_ZMM4,
        R_ZMM5,
        R_ZMM6,
        R_ZMM7,
        R_ZMM8,
        R_ZMM9,
        R_ZMM10,
        R_ZMM11,
        R_ZMM12,
        R_ZMM13,
        R_ZMM14,
        R_ZMM15,
    ),
)
CLS_VR64 = make_register_class(
    "VR64",
    size_bits=0,
    alignment=64,
    allocatable=True,
    members=(
        R_MM0,
        R_MM1,
        R_MM2,
        R_MM3,
        R_MM4,
        R_MM5,
        R_MM6,
        R_MM7,
    ),
)


def init() -> None:
    pass
