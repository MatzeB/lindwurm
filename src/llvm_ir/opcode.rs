//! LLVM IR instruction opcodes. Unknown spellings remain representable so the
//! source-retaining frontend can roundtrip newer LLVM syntax.

macro_rules! opcodes {
    ($($variant:ident => $spelling:literal,)+) => {
        #[derive(Clone, Debug, PartialEq, Eq, Hash)]
        pub enum Opcode {
            $($variant,)+
            Unknown(String),
        }

        impl Opcode {
            pub fn as_str(&self) -> &str {
                match self {
                    $(Self::$variant => $spelling,)+
                    Self::Unknown(spelling) => spelling,
                }
            }
        }

        impl From<&str> for Opcode {
            fn from(spelling: &str) -> Self {
                match spelling {
                    $($spelling => Self::$variant,)+
                    _ => Self::Unknown(spelling.to_string()),
                }
            }
        }
    };
}

opcodes! {
    Ret => "ret",
    Br => "br",
    Switch => "switch",
    IndirectBr => "indirectbr",
    Invoke => "invoke",
    CallBr => "callbr",
    Resume => "resume",
    Unreachable => "unreachable",
    CatchRet => "catchret",
    CleanupRet => "cleanupret",
    CatchSwitch => "catchswitch",
    FNeg => "fneg",
    Add => "add",
    FAdd => "fadd",
    Sub => "sub",
    FSub => "fsub",
    Mul => "mul",
    FMul => "fmul",
    UDiv => "udiv",
    SDiv => "sdiv",
    FDiv => "fdiv",
    URem => "urem",
    SRem => "srem",
    FRem => "frem",
    Shl => "shl",
    LShr => "lshr",
    AShr => "ashr",
    And => "and",
    Or => "or",
    Xor => "xor",
    Alloca => "alloca",
    Load => "load",
    Store => "store",
    Fence => "fence",
    CmpXchg => "cmpxchg",
    AtomicRmw => "atomicrmw",
    GetElementPtr => "getelementptr",
    PtrAdd => "ptradd",
    Trunc => "trunc",
    ZExt => "zext",
    SExt => "sext",
    FPTrunc => "fptrunc",
    FPExt => "fpext",
    FPToUI => "fptoui",
    FPToSI => "fptosi",
    UIToFP => "uitofp",
    SIToFP => "sitofp",
    PtrToInt => "ptrtoint",
    IntToPtr => "inttoptr",
    BitCast => "bitcast",
    AddrSpaceCast => "addrspacecast",
    PtrToAddr => "ptrtoaddr",
    ICmp => "icmp",
    FCmp => "fcmp",
    Phi => "phi",
    Select => "select",
    Freeze => "freeze",
    Call => "call",
    VAArg => "va_arg",
    ExtractElement => "extractelement",
    InsertElement => "insertelement",
    ShuffleVector => "shufflevector",
    ExtractValue => "extractvalue",
    InsertValue => "insertvalue",
    LandingPad => "landingpad",
    CatchPad => "catchpad",
    CleanupPad => "cleanuppad",
    UserListOrder => "uselistorder",
    UserListOrderBB => "uselistorder_bb",
}

impl Opcode {
    pub fn is_terminator(&self) -> bool {
        matches!(
            self,
            Self::Ret
                | Self::Br
                | Self::Switch
                | Self::IndirectBr
                | Self::Invoke
                | Self::CallBr
                | Self::Resume
                | Self::Unreachable
                | Self::CatchRet
                | Self::CleanupRet
                | Self::CatchSwitch
        )
    }

    pub fn is_directive(&self) -> bool {
        matches!(self, Self::UserListOrder | Self::UserListOrderBB)
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum IcmpPredicate {
    Eq,
    Ne,
    Ugt,
    Uge,
    Ult,
    Ule,
    Sgt,
    Sge,
    Slt,
    Sle,
}

impl IcmpPredicate {
    /// Predicate for the logical complement, preserving signedness.
    pub const fn inverse(self) -> Self {
        match self {
            Self::Eq => Self::Ne,
            Self::Ne => Self::Eq,
            Self::Ugt => Self::Ule,
            Self::Ule => Self::Ugt,
            Self::Uge => Self::Ult,
            Self::Ult => Self::Uge,
            Self::Sgt => Self::Sle,
            Self::Sle => Self::Sgt,
            Self::Sge => Self::Slt,
            Self::Slt => Self::Sge,
        }
    }

    /// Equivalent predicate when the left and right inputs are exchanged.
    pub const fn swapped(self) -> Self {
        match self {
            Self::Eq | Self::Ne => self,
            Self::Ugt => Self::Ult,
            Self::Ult => Self::Ugt,
            Self::Uge => Self::Ule,
            Self::Ule => Self::Uge,
            Self::Sgt => Self::Slt,
            Self::Slt => Self::Sgt,
            Self::Sge => Self::Sle,
            Self::Sle => Self::Sge,
        }
    }

    pub fn as_str(self) -> &'static str {
        match self {
            Self::Eq => "eq",
            Self::Ne => "ne",
            Self::Ugt => "ugt",
            Self::Uge => "uge",
            Self::Ult => "ult",
            Self::Ule => "ule",
            Self::Sgt => "sgt",
            Self::Sge => "sge",
            Self::Slt => "slt",
            Self::Sle => "sle",
        }
    }
}

impl std::str::FromStr for IcmpPredicate {
    type Err = ();

    fn from_str(spelling: &str) -> Result<Self, Self::Err> {
        match spelling {
            "eq" => Ok(Self::Eq),
            "ne" => Ok(Self::Ne),
            "ugt" => Ok(Self::Ugt),
            "uge" => Ok(Self::Uge),
            "ult" => Ok(Self::Ult),
            "ule" => Ok(Self::Ule),
            "sgt" => Ok(Self::Sgt),
            "sge" => Ok(Self::Sge),
            "slt" => Ok(Self::Slt),
            "sle" => Ok(Self::Sle),
            _ => Err(()),
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum FcmpPredicate {
    False,
    Oeq,
    Ogt,
    Oge,
    Olt,
    Ole,
    One,
    Ord,
    Ueq,
    Ugt,
    Uge,
    Ult,
    Ule,
    Une,
    Uno,
    True,
}

impl FcmpPredicate {
    /// Logical complement, including unordered (NaN) outcomes.
    pub const fn inverse(self) -> Self {
        match self {
            Self::False => Self::True,
            Self::True => Self::False,
            Self::Oeq => Self::Une,
            Self::Une => Self::Oeq,
            Self::Ogt => Self::Ule,
            Self::Ule => Self::Ogt,
            Self::Oge => Self::Ult,
            Self::Ult => Self::Oge,
            Self::Olt => Self::Uge,
            Self::Uge => Self::Olt,
            Self::Ole => Self::Ugt,
            Self::Ugt => Self::Ole,
            Self::One => Self::Ueq,
            Self::Ueq => Self::One,
            Self::Ord => Self::Uno,
            Self::Uno => Self::Ord,
        }
    }

    pub const fn swapped(self) -> Self {
        match self {
            Self::Ogt => Self::Olt,
            Self::Olt => Self::Ogt,
            Self::Oge => Self::Ole,
            Self::Ole => Self::Oge,
            Self::Ugt => Self::Ult,
            Self::Ult => Self::Ugt,
            Self::Uge => Self::Ule,
            Self::Ule => Self::Uge,
            Self::False
            | Self::True
            | Self::Oeq
            | Self::One
            | Self::Ord
            | Self::Uno
            | Self::Ueq
            | Self::Une => self,
        }
    }

    pub fn as_str(self) -> &'static str {
        match self {
            Self::False => "false",
            Self::Oeq => "oeq",
            Self::Ogt => "ogt",
            Self::Oge => "oge",
            Self::Olt => "olt",
            Self::Ole => "ole",
            Self::One => "one",
            Self::Ord => "ord",
            Self::Ueq => "ueq",
            Self::Ugt => "ugt",
            Self::Uge => "uge",
            Self::Ult => "ult",
            Self::Ule => "ule",
            Self::Une => "une",
            Self::Uno => "uno",
            Self::True => "true",
        }
    }
}

impl std::str::FromStr for FcmpPredicate {
    type Err = ();

    fn from_str(text: &str) -> Result<Self, Self::Err> {
        Ok(match text {
            "false" => Self::False,
            "oeq" => Self::Oeq,
            "ogt" => Self::Ogt,
            "oge" => Self::Oge,
            "olt" => Self::Olt,
            "ole" => Self::Ole,
            "one" => Self::One,
            "ord" => Self::Ord,
            "ueq" => Self::Ueq,
            "ugt" => Self::Ugt,
            "uge" => Self::Uge,
            "ult" => Self::Ult,
            "ule" => Self::Ule,
            "une" => Self::Une,
            "uno" => Self::Uno,
            "true" => Self::True,
            _ => return Err(()),
        })
    }
}
