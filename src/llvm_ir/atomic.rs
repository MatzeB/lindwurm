//! Typed atomic memory semantics.
use std::str::FromStr;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum AtomicOrdering {
    Unordered,
    Monotonic,
    Acquire,
    Release,
    AcqRel,
    SeqCst,
}

impl AtomicOrdering {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Unordered => "unordered",
            Self::Monotonic => "monotonic",
            Self::Acquire => "acquire",
            Self::Release => "release",
            Self::AcqRel => "acq_rel",
            Self::SeqCst => "seq_cst",
        }
    }
    pub fn valid_load(self) -> bool {
        matches!(
            self,
            Self::Unordered | Self::Monotonic | Self::Acquire | Self::SeqCst
        )
    }
    pub fn valid_store(self) -> bool {
        matches!(
            self,
            Self::Unordered | Self::Monotonic | Self::Release | Self::SeqCst
        )
    }
    pub fn valid_rmw(self) -> bool {
        self != Self::Unordered
    }
    pub fn valid_fence(self) -> bool {
        matches!(
            self,
            Self::Acquire | Self::Release | Self::AcqRel | Self::SeqCst
        )
    }
    pub fn permits_failure(self, failure: Self) -> bool {
        self.valid_rmw()
            && match failure {
                Self::Monotonic => true,
                Self::Acquire => matches!(self, Self::Acquire | Self::AcqRel | Self::SeqCst),
                Self::SeqCst => self == Self::SeqCst,
                _ => false,
            }
    }
}

impl FromStr for AtomicOrdering {
    type Err = ();
    fn from_str(text: &str) -> Result<Self, ()> {
        match text {
            "unordered" => Ok(Self::Unordered),
            "monotonic" => Ok(Self::Monotonic),
            "acquire" => Ok(Self::Acquire),
            "release" => Ok(Self::Release),
            "acq_rel" => Ok(Self::AcqRel),
            "seq_cst" => Ok(Self::SeqCst),
            _ => Err(()),
        }
    }
}

macro_rules! rmw_operations {
    ($($variant:ident => $name:literal),* $(,)?) => {
        #[derive(Clone, Copy, Debug, PartialEq, Eq)]
        pub enum AtomicRmwOperation { $($variant),* }
        impl AtomicRmwOperation {
            pub fn as_str(self) -> &'static str { match self { $(Self::$variant => $name),* } }
        }
        impl FromStr for AtomicRmwOperation {
            type Err = ();
            fn from_str(text: &str) -> Result<Self, ()> { match text { $($name => Ok(Self::$variant)),*, _ => Err(()) } }
        }
    };
}

rmw_operations! {
    Xchg => "xchg", Add => "add", Sub => "sub", And => "and", Nand => "nand",
    Or => "or", Xor => "xor", Max => "max", Min => "min", UMax => "umax", UMin => "umin",
    FAdd => "fadd", FSub => "fsub", FMax => "fmax", FMin => "fmin",
    FMaximum => "fmaximum", FMinimum => "fminimum", FMaximumNum => "fmaximumnum", FMinimumNum => "fminimumnum",
    UIncWrap => "uinc_wrap", UDecWrap => "udec_wrap", USubCond => "usub_cond", USubSat => "usub_sat",
}

impl AtomicRmwOperation {
    pub fn is_floating(self) -> bool {
        matches!(
            self,
            Self::FAdd
                | Self::FSub
                | Self::FMax
                | Self::FMin
                | Self::FMaximum
                | Self::FMinimum
                | Self::FMaximumNum
                | Self::FMinimumNum
        )
    }
}
