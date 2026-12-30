//! What `x86_allocate_registers` sets up before the allocator runs (Python `x86/regalloc.py`,
//! without the hooks): the reserved registers, the narrowing of classes to their uses and of
//! block arguments to 32 bits, and the cheaper registers of the EVEX classes.

use crate::hash::HashSet;

use crate::ir::{OperandId, OperandOwner, ValueId, ValueProducer};
use crate::mir::{Context, MIFunction, Type};
use crate::x86::extension_analysis::x86_extension_rule;
use crate::x86::extension_analysis::{ExtensionKind, KnownExtensions};
use crate::x86::policy::X86Policy;
use crate::x86::registers::*;

use super::evex::{EvexForms, evex_forms, is_wide_argument, recreated_low};
use crate::regalloc::class_constraints::subclass_of;
use crate::regalloc::support::{operand_constraints, result_tied_operand, set_operand_constraint};

/// The registers the allocator never hands out (Python's `RESERVED`): the stack pointer, the
/// instruction pointers and R16-R31, which are APX and only exist on very recent cores; the
/// register class comes straight from the LLVM tables and lists them regardless.
pub fn reserved() -> Vec<Register> {
    let mut registers = vec![R_RSP, R_EIP, R_RIP];
    registers.extend([
        R_R16, R_R17, R_R18, R_R19, R_R20, R_R21, R_R22, R_R23, R_R24, R_R25, R_R26, R_R27, R_R28,
        R_R29, R_R30, R_R31,
    ]);
    registers
}

/// The units of the `reserved()` registers.
pub fn reserved_units() -> RegisterUnits {
    let mut units = RegisterUnits::EMPTY;
    for register in reserved() {
        units.insert(&register.units());
    }
    units
}

/// Registers whose live ranges may not overlap. They cannot reasonably be copied or spilled, so
/// the scheduler keeps intervening clobbers outside each live range.
pub const UNSPILLABLE_REGISTERS: [Register; 1] = [R_EFLAGS];

/// Give a value the class its uses all accept, where that is a subclass of its own: an EVEX
/// instruction defines `x.vr128x`, xmm0 to xmm31, and a VEX one that reads the result takes
/// only xmm0 to xmm15 (`x.vr128`), as LLVM's constrainRegClass() narrows a virtual register to
/// what each of its instructions accepts. An edge passes the value in its argument's class. A
/// result tied to an operand narrows the operand with it, which may narrow the value the
/// operand reads in turn, and a block argument that may be in xmm16 to xmm31 the values its
/// edges pass. Such an argument is also as narrow as a value an edge can recreate in xmm0 to
/// xmm15 only (`recreated_low()`); what it copies or reloads has an EVEX form of `forms`,
/// whatever class the value itself is in. The allocator picks from the value's class and has no
/// copy for a register outside an operand's.
pub fn narrow_to_use_classes(cx: &mut Context, function: &MIFunction, forms: &EvexForms) {
    let mut pending: Vec<ValueId> = Vec::new();
    for &block in function.blocks(cx) {
        let arguments = cx.block(block).arguments().iter().copied();
        pending.extend(arguments.filter(|&argument| is_wide_argument(cx, argument)));
        for &operation in cx.block(block).operations() {
            pending.extend_from_slice(cx.operation(operation).results());
        }
    }
    while let Some(value) = pending.pop() {
        let Type::Class(class) = cx.value(value).ty.clone() else {
            continue;
        };
        if class.subregister.is_some() {
            continue;
        }
        let uses = cx.value(value).uses().to_vec();
        let number = cx.value(value).number();
        let incoming: Vec<ValueId> = match cx.value(value).owner {
            ValueProducer::Block(block) if is_wide_argument(cx, value) => cx
                .block(block)
                .incoming()
                .iter()
                .map(|&edge| {
                    let operand = cx.edge(edge).operands()[number];
                    cx.operand(operand).value.expect("a value")
                })
                .collect(),
            _ => Vec::new(),
        };
        let bounds: Vec<RegisterClass> = incoming
            .iter()
            .filter_map(|&v| recreated_low(cx, v, forms))
            .collect();
        let Some(narrowed) = use_class(cx, &uses, class.class, &bounds) else {
            continue;
        };
        let mut narrowed_type = class;
        narrowed_type.class = narrowed;
        cx.set_value_type(value, Type::Class(narrowed_type));
        pending.extend(incoming);
        for &use_ in &uses {
            let operand = cx.operand(use_);
            if let OperandOwner::Edge(edge) = operand.owner {
                let argument = cx.block(cx.edge(edge).dest).arguments()[operand.number()];
                if is_wide_argument(cx, argument) {
                    pending.push(argument);
                }
            }
        }
        let ValueProducer::Operation(operation) = cx.value(value).owner else {
            continue;
        };
        let Some(tied) = result_tied_operand(cx, operation, number) else {
            continue;
        };
        if let Some(Type::Class(constraint)) = operand_constraints(cx, operation)[tied]
            && constraint.class != narrowed
            && subclass_of(narrowed, constraint.class)
        {
            let mut constraint = constraint;
            constraint.class = narrowed;
            set_operand_constraint(cx, operation, tied, Type::Class(constraint));
            pending.push(
                cx.operand(cx.operation(operation).operands()[tied])
                    .value
                    .expect("a value"),
            );
        }
    }
}

/// The smallest class that operand uses ask for or `bounds` names, if it lies within
/// `register_class` and within every other of them.
pub fn use_class(
    cx: &Context,
    uses: &[OperandId],
    register_class: RegisterClass,
    bounds: &[RegisterClass],
) -> Option<RegisterClass> {
    let mut classes = vec![register_class];
    classes.extend_from_slice(bounds);
    for &use_ in uses {
        let operand = cx.operand(use_);
        match operand.owner {
            OperandOwner::Edge(edge) => {
                let dest = cx.edge(edge).dest;
                let argument = cx.block(dest).arguments()[operand.number()];
                if let Type::Class(class) = &cx.value(argument).ty
                    && class.subregister.is_none()
                {
                    classes.push(class.class);
                }
            }
            OperandOwner::Operation(owner) => {
                if let Some(Type::Class(class)) = &operand_constraints(cx, owner)[operand.number()]
                    && class.outer.is_none()
                    // A part of a value in xmm0 to xmm15, such as VPINSRQ's source in a YMM
                    // register, counts too.
                    && (class.subregister.is_none()
                        || class.class == CLS_VR128
                        || class.class == CLS_VR256)
                {
                    classes.push(class.class);
                }
            }
        }
    }
    // The first of the smallest, as Python's min().
    let smallest = classes
        .iter()
        .copied()
        .min_by_key(|c| c.info().members.len())
        .expect("a class");
    if smallest == register_class || !classes.iter().all(|&c| subclass_of(smallest, c)) {
        return None;
    }
    Some(smallest)
}

/// Make the block arguments that are read only narrow (`narrow_reads()`, the hook of
/// `x86/mutate.py`) narrow values, which their readers, copies and slots then treat as such, and
/// return the results of operations that are, whose types say what their instructions write.
pub fn narrow_arguments(
    cx: &mut Context,
    function: &MIFunction,
    narrow_reads: &dyn Fn(&Context, &MIFunction) -> HashSet<ValueId>,
) -> HashSet<ValueId> {
    let mut narrow = narrow_reads(cx, function);
    for value in narrow.clone() {
        if matches!(cx.value(value).owner, ValueProducer::Block(_)) {
            let ty = match cx.value(value).ty.clone() {
                Type::Class(mut class) => {
                    class.subregister = Some(sub_32bit);
                    Type::Class(class)
                }
                Type::Register(mut fixed) => {
                    fixed.subregister = Some(sub_32bit);
                    Type::Register(fixed)
                }
                other => panic!("a register type, not {other:?}"),
            };
            cx.set_value_type(value, ty);
            narrow.remove(&value);
        }
    }
    narrow
}

/// Make a narrow block argument whose register is known to hold its sign beyond bit 31 a full
/// register value.
///
/// Combining removes a sign extension of an argument whose incoming values all are
/// sign-extended already (x86/extension_analysis.py), and the readers then take the argument's whole
/// register. The narrow copies, spills and reloads of x86/mutate.py would clear its upper half
/// instead. Facts of zeros above the value survive them, and any other narrow value's facts lie
/// within 32 bits: only an argument, the meet of its incoming values, can have a 32-bit type and
/// a 64-bit sign extension.
///
/// `is_narrow` is the hook of `x86/mutate.py`.
pub fn widen_sign_extended_arguments(
    cx: &mut Context,
    function: &MIFunction,
    is_narrow: &dyn Fn(&Context, ValueId) -> bool,
) {
    let mut known = KnownExtensions::new(x86_extension_rule);
    for block in function.blocks(cx).to_vec() {
        for argument in cx.block(block).arguments().to_vec() {
            let Type::Class(mut class) = cx.value(argument).ty.clone() else {
                continue;
            };
            if !is_narrow(cx, argument) {
                continue;
            }
            if known
                .facts(cx, argument)
                .iter()
                .any(|fact| fact.kind == ExtensionKind::Sign && fact.bits <= 32 && 32 < fact.width)
            {
                class.subregister = None;
                cx.set_value_type(argument, Type::Class(class));
            }
        }
    }
}

/// The free xmm0 to xmm15 kept for values that VEX instructions read, which cannot be in xmm16
/// to xmm31 (x86/evex.py), once a value that may be in either takes its register. Four keep
/// libquantum's quantum_swaptheleads from spilling around its vextracti128 and change few other
/// functions; taking xmm16 to xmm31 first everywhere costs an EVEX prefix byte or two in every
/// instruction that names one.
pub const LOW_VECTOR_RESERVE: usize = 4;

/// Under AVX-512, take xmm0 to xmm15 first for values of the EVEX classes, which VEX encodes in
/// fewer bytes, until `LOW_VECTOR_RESERVE` are left, then xmm16 to xmm31
/// (`RegAllocContext.cheaper_registers`), in the order of Python's dict.
pub fn cheaper_registers(policy: &X86Policy) -> Vec<(RegisterClass, (RegisterClass, usize))> {
    if evex_forms(&policy.features).is_empty() {
        return Vec::new();
    }
    vec![
        (CLS_VR128X, (CLS_VR128, LOW_VECTOR_RESERVE)),
        (CLS_VR256X, (CLS_VR256, LOW_VECTOR_RESERVE)),
    ]
}
