//! Borrowed views of instruction operand roles. These expose existing slots;
//! assigning values still goes through Module's checked mutation methods.
use super::{InstructionForm, InstructionRef, Opcode, OperandId};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum BranchOperands {
    Unconditional {
        destination: OperandId,
    },
    Conditional {
        condition: OperandId,
        true_destination: OperandId,
        false_destination: OperandId,
    },
}

impl BranchOperands {
    /// Unconditional target, or true then false targets. Repeated targets
    /// remain separate operand slots.
    pub fn destinations(&self) -> impl DoubleEndedIterator<Item = OperandId> + Clone + use<> {
        let (first, second) = match *self {
            Self::Unconditional { destination } => (destination, None),
            Self::Conditional {
                true_destination,
                false_destination,
                ..
            } => (true_destination, Some(false_destination)),
        };
        std::iter::once(first).chain(second)
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct PhiIncoming {
    pub value: OperandId,
    pub predecessor: OperandId,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct SwitchCase {
    pub value: OperandId,
    pub destination: OperandId,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct SwitchOperands<'a> {
    pub condition: OperandId,
    pub default_destination: OperandId,
    cases: &'a [OperandId],
}

impl<'a> SwitchOperands<'a> {
    /// Non-default cases in their current instruction order. Each item exposes
    /// the original case value and destination slots, including parallel edges.
    pub fn cases(
        &self,
    ) -> impl ExactSizeIterator<Item = SwitchCase> + DoubleEndedIterator + Clone + 'a + use<'a>
    {
        self.cases.chunks_exact(2).map(|pair| SwitchCase {
            value: pair[0],
            destination: pair[1],
        })
    }

    /// All successor slots, default first, preserving parallel occurrences.
    pub fn destinations(&self) -> impl Iterator<Item = OperandId> + Clone + 'a + use<'a> {
        std::iter::once(self.default_destination).chain(self.cases().map(|case| case.destination))
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct GepOperands<'a> {
    pub base: OperandId,
    pub indices: &'a [OperandId],
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct CallOperands<'a> {
    pub callee: OperandId,
    /// Ordinary call arguments, excluding operand bundle inputs.
    pub arguments: &'a [OperandId],
    /// Flattened bundle inputs in CallProperties::operand_bundles order.
    /// Instruction::bundle_inputs exposes each individual bundle.
    pub bundle_inputs: &'a [OperandId],
    /// Empty for call, normal/unwind for invoke, default/indirect for callbr.
    pub destinations: &'a [OperandId],
}

/// Operand roles for every instruction family supported by the primary graph.
/// Properties (predicates, flags, aggregate indices, clause kinds) remain on
/// the instruction. All fields refer to the existing operand slots.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum InstructionOperands<'a> {
    Return {
        value: Option<OperandId>,
    },
    Branch(BranchOperands),
    Switch(SwitchOperands<'a>),
    IndirectBranch {
        address: OperandId,
        destinations: &'a [OperandId],
    },
    Phi(PhiOperands<'a>),
    Unary {
        input: OperandId,
    },
    Binary {
        lhs: OperandId,
        rhs: OperandId,
    },
    Select {
        condition: OperandId,
        true_value: OperandId,
        false_value: OperandId,
    },
    VAArg {
        list: OperandId,
    },
    ExtractValue {
        aggregate: OperandId,
    },
    InsertValue {
        aggregate: OperandId,
        element: OperandId,
    },
    ExtractElement {
        vector: OperandId,
        index: OperandId,
    },
    InsertElement {
        vector: OperandId,
        element: OperandId,
        index: OperandId,
    },
    ShuffleVector {
        first: OperandId,
        second: OperandId,
        mask: OperandId,
    },
    Alloca {
        count: Option<OperandId>,
    },
    GetElementPtr(GepOperands<'a>),
    Load {
        address: OperandId,
    },
    Store {
        value: OperandId,
        address: OperandId,
    },
    Fence,
    CmpXchg {
        address: OperandId,
        expected: OperandId,
        replacement: OperandId,
    },
    AtomicRmw {
        address: OperandId,
        value: OperandId,
    },
    Call(CallOperands<'a>),
    LandingPad {
        clauses: &'a [OperandId],
    },
    Resume {
        exception: OperandId,
    },
    CatchSwitch {
        parent: OperandId,
        handlers: &'a [OperandId],
        unwind_destination: Option<OperandId>,
    },
    CatchPad {
        parent: OperandId,
        arguments: &'a [OperandId],
    },
    CleanupPad {
        parent: OperandId,
        arguments: &'a [OperandId],
    },
    CatchRet {
        pad: OperandId,
        destination: OperandId,
    },
    CleanupRet {
        pad: OperandId,
        unwind_destination: Option<OperandId>,
    },
    Unreachable,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct PhiOperands<'a> {
    pairs: &'a [OperandId],
}

impl<'a> PhiOperands<'a> {
    pub fn incomings(
        &self,
    ) -> impl ExactSizeIterator<Item = PhiIncoming> + DoubleEndedIterator + Clone + 'a + use<'a>
    {
        self.pairs.chunks_exact(2).map(|pair| PhiIncoming {
            value: pair[0],
            predecessor: pair[1],
        })
    }
}

impl<'a> InstructionRef<'a> {
    /// Named roles for all supported primary instruction shapes. This is a
    /// structural view: it permits unfilled slots and does not verify types,
    /// dominance, or property values. Call and catchswitch need initialized
    /// properties to distinguish argument/bundle/destination roles.
    pub fn operand_roles(self) -> Option<InstructionOperands<'a>> {
        use InstructionForm::*;
        use InstructionOperands as Roles;
        let form =
            InstructionForm::for_operands(&self.opcode, self.instruction.operands.len()).ok()?;
        let slots = self.instruction.operands.as_slice();
        // The shared form classifier has checked every index/slice below.
        // This match is exhaustive so a new supported form requires roles too.
        Some(match form {
            ReturnVoid => Roles::Return { value: None },
            ReturnValue => Roles::Return {
                value: Some(slots[0]),
            },
            Branch | ConditionalBranch => Roles::Branch(self.branch_operands()?),
            Switch => Roles::Switch(self.switch_operands()?),
            IndirectBranch => Roles::IndirectBranch {
                address: slots[0],
                destinations: &slots[1..],
            },
            Phi => Roles::Phi(self.phi_operands()?),
            FloatingNegate | Freeze | Cast => Roles::Unary { input: slots[0] },
            IntegerBinary | FloatingBinary | IntegerCompare | FloatingCompare => Roles::Binary {
                lhs: slots[0],
                rhs: slots[1],
            },
            Select => Roles::Select {
                condition: slots[0],
                true_value: slots[1],
                false_value: slots[2],
            },
            VAArg => Roles::VAArg { list: slots[0] },
            ExtractValue => Roles::ExtractValue {
                aggregate: slots[0],
            },
            InsertValue => Roles::InsertValue {
                aggregate: slots[0],
                element: slots[1],
            },
            ExtractElement => Roles::ExtractElement {
                vector: slots[0],
                index: slots[1],
            },
            InsertElement => Roles::InsertElement {
                vector: slots[0],
                element: slots[1],
                index: slots[2],
            },
            ShuffleVector => Roles::ShuffleVector {
                first: slots[0],
                second: slots[1],
                mask: slots[2],
            },
            Alloca => Roles::Alloca {
                count: slots.first().copied(),
            },
            GetElementPtr => Roles::GetElementPtr(self.gep_operands()?),
            Load => Roles::Load { address: slots[0] },
            Store => Roles::Store {
                value: slots[0],
                address: slots[1],
            },
            Fence => Roles::Fence,
            CmpXchg => Roles::CmpXchg {
                address: slots[0],
                expected: slots[1],
                replacement: slots[2],
            },
            AtomicRmw => Roles::AtomicRmw {
                address: slots[0],
                value: slots[1],
            },
            Call | Invoke | CallBr => Roles::Call(self.call_operands()?),
            LandingPad => Roles::LandingPad { clauses: slots },
            Resume => Roles::Resume {
                exception: slots[0],
            },
            CatchSwitch => {
                let properties = self.catch_switch_properties()?;
                let destinations = &slots[1..];
                let (handlers, unwind_destination) = if properties.unwind_to_caller {
                    (destinations, None)
                } else {
                    let (unwind, handlers) = destinations.split_last()?;
                    (handlers, Some(*unwind))
                };
                if handlers.is_empty() {
                    return None;
                }
                Roles::CatchSwitch {
                    parent: slots[0],
                    handlers,
                    unwind_destination,
                }
            }
            CatchPad => Roles::CatchPad {
                parent: slots[0],
                arguments: &slots[1..],
            },
            CleanupPad => Roles::CleanupPad {
                parent: slots[0],
                arguments: &slots[1..],
            },
            CatchRet => Roles::CatchRet {
                pad: slots[0],
                destination: slots[1],
            },
            CleanupRet => Roles::CleanupRet {
                pad: slots[0],
                unwind_destination: slots.get(1).copied(),
            },
            Unreachable => Roles::Unreachable,
        })
    }

    /// Operand roles for either branch shape. An unexpected opcode or shape
    /// returns None. Slots may be unfilled during staged construction; this
    /// view does not resolve values or perform semantic verification.
    pub fn branch_operands(self) -> Option<BranchOperands> {
        if self.opcode != Opcode::Br {
            return None;
        }
        match *self.instruction.operands.as_slice() {
            [destination] => Some(BranchOperands::Unconditional { destination }),
            [condition, true_destination, false_destination] => Some(BranchOperands::Conditional {
                condition,
                true_destination,
                false_destination,
            }),
            _ => None,
        }
    }

    /// Switch roles, with default separated from the non-default case list.
    pub fn switch_operands(self) -> Option<SwitchOperands<'a>> {
        if self.opcode != Opcode::Switch {
            return None;
        }
        let &[condition, default_destination, ref cases @ ..] =
            self.instruction.operands.as_slice()
        else {
            return None;
        };
        cases.len().is_multiple_of(2).then_some(SwitchOperands {
            condition,
            default_destination,
            cases,
        })
    }

    /// PHI incoming pairs in instruction order, including repeated predecessors.
    /// Empty PHIs under construction produce an empty iterator.
    pub fn phi_incomings(
        self,
    ) -> Option<impl ExactSizeIterator<Item = PhiIncoming> + DoubleEndedIterator + Clone + 'a> {
        Some(self.phi_operands()?.incomings())
    }

    /// Borrowed PHI pairs; unlike an incoming iterator this view is copyable.
    pub fn phi_operands(self) -> Option<PhiOperands<'a>> {
        if self.opcode != Opcode::Phi || !self.instruction.operands.len().is_multiple_of(2) {
            return None;
        }
        Some(PhiOperands {
            pairs: &self.instruction.operands,
        })
    }

    /// GEP base and ordered indices. Source element type and flags live in
    /// gep_properties; uninitialized properties do not hide operand roles.
    pub fn gep_operands(self) -> Option<GepOperands<'a>> {
        if self.opcode != Opcode::GetElementPtr {
            return None;
        }
        let (&base, indices) = self.instruction.operands.split_first()?;
        Some(GepOperands { base, indices })
    }

    /// Separate callee, ordinary arguments, bundle inputs, and CFG destinations
    /// for call/invoke/callbr. Requires initialized call properties and a
    /// compatible operand count, but allows unfilled slots during construction.
    pub fn call_operands(self) -> Option<CallOperands<'a>> {
        if !matches!(self.opcode, Opcode::Call | Opcode::Invoke | Opcode::CallBr) {
            return None;
        }
        let properties = self.call_properties()?;
        let (&callee, remaining) = self.instruction.operands.split_first()?;
        let (arguments, remaining) = remaining.split_at_checked(properties.argument_types.len())?;
        let bundle_count = properties
            .operand_bundles
            .iter()
            .try_fold(0usize, |count, bundle| {
                count.checked_add(bundle.input_types.len())
            })?;
        let (bundle_inputs, destinations) = remaining.split_at_checked(bundle_count)?;
        match self.opcode {
            Opcode::Call if !destinations.is_empty() => return None,
            Opcode::Invoke if destinations.len() != 2 => return None,
            Opcode::CallBr if destinations.is_empty() => return None,
            _ => {}
        }
        Some(CallOperands {
            callee,
            arguments,
            bundle_inputs,
            destinations,
        })
    }
}
