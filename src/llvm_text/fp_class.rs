//! LLVM floating-point class spelling shared by source reader and printer.
pub(crate) const FP_CLASS_NAMES: &[(u16, &str)] = &[
    (1023, "all"),
    (3, "nan"),
    (1, "snan"),
    (2, "qnan"),
    (516, "inf"),
    (4, "ninf"),
    (512, "pinf"),
    (96, "zero"),
    (32, "nzero"),
    (64, "pzero"),
    (144, "sub"),
    (16, "nsub"),
    (128, "psub"),
    (264, "norm"),
    (8, "nnorm"),
    (256, "pnorm"),
];
