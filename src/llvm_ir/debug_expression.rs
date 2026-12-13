//! Native LLVM DIExpression words and checked operation boundaries.
use super::{DebugSymbol, DebugSymbolKind};
use std::collections::BTreeSet;

/// Errors decoding LLVM's uint64 word stream, not a DWARF bytecode program.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum DebugExpressionError {
    InvalidOpcode(DebugSymbol),
    ArgumentCount {
        opcode: DebugSymbol,
        expected: usize,
        actual: usize,
    },
    UnknownOpcode {
        offset: usize,
        code: u64,
    },
    Truncated {
        offset: usize,
        opcode: DebugSymbol,
        expected: usize,
        remaining: usize,
    },
}

impl std::fmt::Display for DebugExpressionError {
    fn fmt(&self, out: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::InvalidOpcode(opcode) => write!(out, "{opcode} is not a debug operation"),
            Self::ArgumentCount {
                opcode,
                expected,
                actual,
            } => write!(out, "{opcode} needs {expected} arguments, got {actual}"),
            Self::UnknownOpcode { offset, code } => {
                write!(out, "unknown debug operation {code} at word {offset}")
            }
            Self::Truncated {
                offset,
                opcode,
                expected,
                remaining,
            } => write!(
                out,
                "{opcode} at word {offset} needs {expected} arguments, only {remaining} remain"
            ),
        }
    }
}
impl std::error::Error for DebugExpressionError {}

/// A known tagged operation and exactly its LLVM DIExpression arguments.
/// Opcode tags come from DebugSymbol's bounded Operation domain. This checks
/// word framing, not expression stack semantics or target DWARF support.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct DebugExpressionOperation {
    opcode: DebugSymbol,
    arguments: Vec<u64>,
}

impl DebugExpressionOperation {
    pub fn new(
        opcode: DebugSymbol,
        arguments: impl Into<Vec<u64>>,
    ) -> Result<Self, DebugExpressionError> {
        let expected = opcode
            .expression_argument_count()
            .ok_or(DebugExpressionError::InvalidOpcode(opcode))?;
        let arguments = arguments.into();
        if arguments.len() != expected {
            return Err(DebugExpressionError::ArgumentCount {
                opcode,
                expected,
                actual: arguments.len(),
            });
        }
        Ok(Self { opcode, arguments })
    }
    pub fn opcode(&self) -> DebugSymbol {
        self.opcode
    }
    pub fn arguments(&self) -> &[u64] {
        &self.arguments
    }
}

impl DebugSymbol {
    /// Argument count in LLVM's DIExpression word encoding, following
    /// DIExpression::ExprOperand::getSize. This differs from general DWARF
    /// bytecode encoding. Non-operation symbols return None. Known operations
    /// outside LLVM's supported expression semantics retain its default size 1.
    pub fn expression_argument_count(self) -> Option<usize> {
        if self.kind() != DebugSymbolKind::Operation {
            return None;
        }
        if (Self::DwOpBreg0.value()..=Self::DwOpBreg31.value()).contains(&self.value()) {
            return Some(1);
        }
        Some(match self {
            Self::DwOpLlvmConvert
            | Self::DwOpLlvmFragment
            | Self::DwOpLlvmExtractBitsSext
            | Self::DwOpLlvmExtractBitsZext
            | Self::DwOpBregx => 2,
            Self::DwOpConstu
            | Self::DwOpConsts
            | Self::DwOpDerefSize
            | Self::DwOpPlusUconst
            | Self::DwOpLlvmTagOffset
            | Self::DwOpLlvmEntryValue
            | Self::DwOpLlvmArg
            | Self::DwOpRegx => 1,
            _ => 0,
        })
    }
}

/// A bit fragment description, without narrowing offset/size or assuming an
/// enclosing variable's size. No end-offset arithmetic is performed.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct DebugExpressionFragment {
    pub offset_in_bits: u64,
    pub size_in_bits: u64,
}

/// Lossless LLVM DIExpression numeric data, independent of source spelling.
/// Raw words may include unknown or truncated operations, as LLVM metadata can;
/// operations() reports those instead of inventing operation boundaries.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct DebugExpression {
    elements: Vec<u64>,
}

impl DebugExpression {
    pub fn from_elements(elements: impl Into<Vec<u64>>) -> Self {
        Self {
            elements: elements.into(),
        }
    }
    pub fn from_operations(operations: impl IntoIterator<Item = DebugExpressionOperation>) -> Self {
        let mut elements = vec![];
        for operation in operations {
            elements.push(operation.opcode.value());
            elements.extend(operation.arguments);
        }
        Self { elements }
    }
    pub fn elements(&self) -> &[u64] {
        &self.elements
    }

    /// Decode all operations using bounded tags and LLVM's word arities. Numeric
    /// words in argument positions remain arguments even if they name opcodes.
    pub fn operations(&self) -> Result<Vec<DebugExpressionOperation>, DebugExpressionError> {
        let mut operations = vec![];
        let mut offset = 0;
        while let Some(&code) = self.elements.get(offset) {
            let opcode = DebugSymbol::ALL
                .iter()
                .copied()
                .find(|symbol| {
                    symbol.kind() == DebugSymbolKind::Operation && symbol.value() == code
                })
                .ok_or(DebugExpressionError::UnknownOpcode { offset, code })?;
            let count = opcode.expression_argument_count().unwrap();
            let remaining = self.elements.len() - offset - 1;
            if remaining < count {
                return Err(DebugExpressionError::Truncated {
                    offset,
                    opcode,
                    expected: count,
                    remaining,
                });
            }
            operations.push(DebugExpressionOperation {
                opcode,
                arguments: self.elements[offset + 1..offset + 1 + count].to_vec(),
            });
            offset += 1 + count;
        }
        Ok(operations)
    }

    /// First fragment, as in LLVM's getFragmentInfo. This is not a check of the
    /// semantic rule requiring fragments to end a valid expression.
    pub fn fragment(&self) -> Result<Option<DebugExpressionFragment>, DebugExpressionError> {
        Ok(self
            .operations()?
            .into_iter()
            .find(|operation| operation.opcode == DebugSymbol::DwOpLlvmFragment)
            .map(|operation| DebugExpressionFragment {
                offset_in_bits: operation.arguments[0],
                size_in_bits: operation.arguments[1],
            }))
    }

    /// Explicit DW_OP_LLVM_arg indices, deduplicated and sorted. This does not
    /// require contiguous indices or add one to an index that might be u64::MAX.
    pub fn location_operands(&self) -> Result<BTreeSet<u64>, DebugExpressionError> {
        Ok(self
            .operations()?
            .into_iter()
            .filter(|operation| operation.opcode == DebugSymbol::DwOpLlvmArg)
            .map(|operation| operation.arguments[0])
            .collect())
    }
}
