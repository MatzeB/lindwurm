from __future__ import annotations

# A calling convention is its LLVM number; `ccc`, the C convention, is 0 and the
# default. The ones with a keyword are listed here, any other is written
# `cc <number>`.
C = 0
FAST = 8
COLD = 9
PRESERVE_MOST = 14
PRESERVE_ALL = 15
CXX_FAST_TLS = 17
PRESERVE_NONE = 21
X86_64_SYSV = 78

CALLING_CONVENTION_KEYWORDS: dict[str, int] = {
    "ccc": C,
    "fastcc": FAST,
    "coldcc": COLD,
    "ghccc": 10,
    "anyregcc": 13,
    "preserve_mostcc": PRESERVE_MOST,
    "preserve_allcc": PRESERVE_ALL,
    "swiftcc": 16,
    "cxx_fast_tlscc": CXX_FAST_TLS,
    "tailcc": 18,
    "cfguard_checkcc": 19,
    "swifttailcc": 20,
    "preserve_nonecc": PRESERVE_NONE,
    "x86_stdcallcc": 64,
    "x86_fastcallcc": 65,
    "arm_apcscc": 66,
    "arm_aapcscc": 67,
    "arm_aapcs_vfpcc": 68,
    "msp430_intrcc": 69,
    "x86_thiscallcc": 70,
    "ptx_kernel": 71,
    "ptx_device": 72,
    "spir_func": 75,
    "spir_kernel": 76,
    "intel_ocl_bicc": 77,
    "x86_64_sysvcc": X86_64_SYSV,
    "win64cc": 79,
    "x86_vectorcallcc": 80,
    "x86_intrcc": 83,
    "avr_intrcc": 84,
    "avr_signalcc": 85,
    "amdgpu_vs": 87,
    "amdgpu_gs": 88,
    "amdgpu_ps": 89,
    "amdgpu_cs": 90,
    "amdgpu_kernel": 91,
    "x86_regcallcc": 92,
    "amdgpu_hs": 93,
    "amdgpu_ls": 95,
    "amdgpu_es": 96,
    "aarch64_vector_pcs": 97,
    "aarch64_sve_vector_pcs": 98,
    "amdgpu_gfx": 100,
    "amdgpu_cs_chain": 104,
    "amdgpu_cs_chain_preserve": 105,
    "m68k_rtdcc": 106,
    "graalcc": 107,
    "riscv_vector_cc": 110,
}

CALLING_CONVENTION_NAMES: dict[int, str] = {
    number: keyword for keyword, number in CALLING_CONVENTION_KEYWORDS.items()
}

# `riscv_vls_cc(N)` is one convention per vector length N, a power of two from
# 32 to 65536.
RISCV_VLS_KEYWORD = "riscv_vls_cc"
RISCV_VLS_CALLING_CONVENTIONS: dict[int, int] = {
    32 << index: 112 + index for index in range(12)
}
RISCV_VLS_LENGTHS: dict[int, int] = {
    number: length for length, number in RISCV_VLS_CALLING_CONVENTIONS.items()
}
