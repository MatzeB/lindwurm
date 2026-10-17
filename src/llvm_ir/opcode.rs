//! Bounded LLVM IR instruction opcode tags. Source recognition is fallible;
//! unknown spellings and assembly directives are not instruction values.

/// An unrecognized instruction spelling, kept in the diagnostic only.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ParseOpcodeError {
    pub spelling: String,
}
impl std::fmt::Display for ParseOpcodeError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "unknown LLVM instruction opcode {:?}", self.spelling)
    }
}
impl std::error::Error for ParseOpcodeError {}

macro_rules! opcodes {
    ($($variant:ident => $spelling:literal,)+) => {
        #[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
        pub enum Opcode {
            $($variant,)+
        }

        impl Opcode {
            /// Every supported LLVM instruction opcode, with no string-valued
            /// fallback or assembly directive variants.
            pub const ALL: &'static [Self] = &[$(Self::$variant,)+];

            pub fn as_str(&self) -> &str {
                match self {
                    $(Self::$variant => $spelling,)+
                }
            }
        }

        impl Opcode {
            /// Recognize an exact, case-sensitive LLVM instruction keyword.
            pub fn from_keyword(spelling: &str) -> Option<Self> {
                match spelling {
                    $($spelling => Some(Self::$variant),)+
                    _ => None,
                }
            }
        }

        impl std::str::FromStr for Opcode {
            type Err = ParseOpcodeError;
            fn from_str(spelling: &str) -> Result<Self, Self::Err> {
                Self::from_keyword(spelling).ok_or_else(|| ParseOpcodeError {
                    spelling: spelling.to_string(),
                })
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
}

impl Opcode {
    /// LLVM unary arithmetic operators; one-operand loads/casts are separate.
    pub fn is_unary_operator(&self) -> bool {
        matches!(self, Self::FNeg)
    }

    pub fn is_integer_binary_operator(&self) -> bool {
        matches!(
            self,
            Self::Add
                | Self::Sub
                | Self::Mul
                | Self::UDiv
                | Self::SDiv
                | Self::URem
                | Self::SRem
                | Self::Shl
                | Self::LShr
                | Self::AShr
                | Self::And
                | Self::Or
                | Self::Xor
        )
    }

    pub fn is_floating_binary_operator(&self) -> bool {
        matches!(
            self,
            Self::FAdd | Self::FSub | Self::FMul | Self::FDiv | Self::FRem
        )
    }

    pub fn is_binary_operator(&self) -> bool {
        self.is_integer_binary_operator() || self.is_floating_binary_operator()
    }

    pub fn is_cast(&self) -> bool {
        matches!(
            self,
            Self::Trunc
                | Self::ZExt
                | Self::SExt
                | Self::FPTrunc
                | Self::FPExt
                | Self::FPToUI
                | Self::FPToSI
                | Self::UIToFP
                | Self::SIToFP
                | Self::PtrToInt
                | Self::IntToPtr
                | Self::BitCast
                | Self::AddrSpaceCast
                | Self::PtrToAddr
        )
    }

    pub fn is_shift(&self) -> bool {
        matches!(self, Self::Shl | Self::LShr | Self::AShr)
    }

    pub fn is_comparison(&self) -> bool {
        matches!(self, Self::ICmp | Self::FCmp)
    }

    pub fn is_call_like(&self) -> bool {
        matches!(self, Self::Call | Self::Invoke | Self::CallBr)
    }

    /// Commutative binary opcodes. This is not an associativity or speculation
    /// guarantee, nor permission to discard instruction-specific flags.
    pub fn is_commutative(&self) -> bool {
        matches!(
            self,
            Self::Add | Self::FAdd | Self::Mul | Self::FMul | Self::And | Self::Or | Self::Xor
        )
    }

    /// Number of linked operands for a supported fixed-arity instruction.
    /// Indices stored in properties (extractvalue/insertvalue) are not operands.
    /// None covers variable forms, source directives, and reserved/unknown ops;
    /// it does not mean arbitrary counts are legal. InstructionForm validates
    /// actual forms, properties, and types.
    pub fn fixed_operand_count(&self) -> Option<usize> {
        match self {
            Self::Unreachable | Self::Fence => Some(0),
            Self::Resume
            | Self::FNeg
            | Self::Load
            | Self::Trunc
            | Self::ZExt
            | Self::SExt
            | Self::FPTrunc
            | Self::FPExt
            | Self::FPToUI
            | Self::FPToSI
            | Self::UIToFP
            | Self::SIToFP
            | Self::PtrToInt
            | Self::IntToPtr
            | Self::BitCast
            | Self::AddrSpaceCast
            | Self::PtrToAddr
            | Self::Freeze
            | Self::VAArg
            | Self::ExtractValue => Some(1),
            Self::Add
            | Self::FAdd
            | Self::Sub
            | Self::FSub
            | Self::Mul
            | Self::FMul
            | Self::UDiv
            | Self::SDiv
            | Self::FDiv
            | Self::URem
            | Self::SRem
            | Self::FRem
            | Self::Shl
            | Self::LShr
            | Self::AShr
            | Self::And
            | Self::Or
            | Self::Xor
            | Self::Store
            | Self::AtomicRmw
            | Self::ICmp
            | Self::FCmp
            | Self::ExtractElement
            | Self::InsertValue
            | Self::CatchRet => Some(2),
            Self::CmpXchg | Self::Select | Self::InsertElement | Self::ShuffleVector => Some(3),
            Self::Ret
            | Self::Br
            | Self::Switch
            | Self::IndirectBr
            | Self::Invoke
            | Self::CallBr
            | Self::CleanupRet
            | Self::CatchSwitch
            | Self::Alloca
            | Self::GetElementPtr
            | Self::PtrAdd
            | Self::Phi
            | Self::Call
            | Self::LandingPad
            | Self::CatchPad
            | Self::CleanupPad => None,
        }
    }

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
