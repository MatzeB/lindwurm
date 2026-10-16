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
