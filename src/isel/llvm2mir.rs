//! Transfer LLVM SSA into unscheduled MIR with generic operations.
//!
//! This phase copies blocks, values, operations and phi inputs without selecting machine
//! instructions. A leading state argument on every block and planned state dependencies
//! preserve LLVM's observable order for later selection and scheduling. Instruction fields
//! are copied into the typed properties of the generic operations; no property record keeps
//! the original LLVM instruction. Port of Python's `isel/llvm2mir.py`.
use super::state::{PlanPolicy, StatePlan, StateRef, compute_state_plan};
use super::{Error, calls};
use crate::bytes::{ByteStrExt, ByteString};
use crate::hash::{HashMap, HashSet};
use crate::ir::{BlockId as MirBlock, OperationId, ValueId as MirValue};
use crate::llvm_analysis::branch_probability::{llvm_branch_probabilities, select_probabilities};
use crate::llvm_ir::DataLayout;
use crate::llvm_ir::metadata_kinds::{
    MD_ALIAS_SCOPE, MD_NOALIAS, MD_NONNULL, MD_RANGE, MD_TBAA, MD_UNPREDICTABLE,
};
use crate::llvm_ir::{
    Attribute, BlockId, Constant, FunctionId, InstructionData, InstructionId, Module as LlvmModule,
    Opcode, OperandId, Type as LlvmType, ValueId as LlvmValueId, ValueKind,
};
use crate::llvm_print::ValuePrinter;
use crate::mir::generic::{
    AtomicOrdering, Field, Fields, Flags, GenericProps, IConst, LlvmSource, Plain, Predicate,
    PropsKind, Symbol, TailCallKind,
};
use crate::mir::{
    self, BlockProperties, Context, DataValue, GenericOp, MIFunction, OperationProperties, Type,
    add_mi_operand,
};

/// Which loads, calls and divisions leave the state chain.
#[derive(Clone, Debug)]
pub struct Options {
    pub parallel_loads: bool,
    pub constant_load_state: bool,
    pub pure_call_state: bool,
    pub safe_div_state: bool,
    pub fixed_alloca_state: bool,
    pub no_code_intrinsic_state: bool,
    pub parallel_read_calls: bool,
    /// Target intrinsics that only compute in registers: with `memory(none)` they join the
    /// reads of their block even without `speculatable` (Python
    /// `parallel_memory_free_intrinsics`).
    pub parallel_memory_free_intrinsics: Vec<&'static str>,
    /// Keep every function attribute, as Python's transfer does without `kept_attribute`
    /// (`simplify_test`), not only those the pipeline depends on.
    pub all_attributes: bool,
    /// The blocks where a `__builtin_longjmp` lands, which `lower_builtin_sjlj` made
    /// (`llvm_transform::returns_twice`) before the transfer: Python lowers at its start.
    pub receivers: Vec<BlockId>,
    pub probes: super::pseudo_probes::BlockProbes,
}
impl Default for Options {
    fn default() -> Self {
        Self {
            parallel_loads: true,
            constant_load_state: true,
            pure_call_state: true,
            safe_div_state: true,
            fixed_alloca_state: true,
            no_code_intrinsic_state: true,
            parallel_read_calls: true,
            parallel_memory_free_intrinsics: Vec::new(),
            all_attributes: false,
            receivers: Vec::new(),
            probes: HashMap::default(),
        }
    }
}

fn unsupported<T>(message: impl Into<String>) -> Result<T, Error> {
    Err(Error::Unsupported(message.into()))
}

/// The generic opcode an LLVM instruction becomes.
fn instruction_op(
    llvm: &LlvmModule,
    data: crate::llvm_ir::InstructionRef<'_>,
) -> Result<Option<GenericOp>, Error> {
    if data.opcode == Opcode::GetElementPtr && data.gep_properties().is_some_and(|p| p.ptr_add) {
        return Ok(Some(GenericOp::PtrAdd));
    }
    if matches!(data.opcode, Opcode::Call | Opcode::CallBr) {
        let branching = data.opcode == Opcode::CallBr;
        let callee = data
            .operands()
            .first()
            .and_then(|&o| llvm.operand(o).ok())
            .and_then(|o| o.value)
            .map(|v| llvm.value(v))
            .transpose()?;
        match callee.map(|v| v.kind) {
            Some(ValueKind::Function(function)) => {
                let name = llvm
                    .name(llvm.function(function)?.value)?
                    .unwrap_or_default();
                if name.starts_with(b"llvm.") {
                    return Ok(Some(if branching {
                        GenericOp::BuiltinCallBr
                    } else {
                        GenericOp::BuiltinCall
                    }));
                }
            }
            Some(ValueKind::InlineAsm(_)) => {
                return Ok(Some(if branching {
                    GenericOp::InlineAsmCallBr
                } else {
                    GenericOp::InlineAsmCall
                }));
            }
            _ => {}
        }
        if branching {
            return unsupported("callbr requires inline assembly or a supported intrinsic");
        }
        return Ok(Some(GenericOp::Call));
    }
    if data.opcode == Opcode::Invoke {
        return Ok(Some(GenericOp::Invoke));
    }
    Ok(generic_op(data.opcode))
}

fn generic_op(opcode: Opcode) -> Option<GenericOp> {
    use GenericOp as G;
    Some(match opcode {
        Opcode::Alloca => G::Alloca,
        Opcode::Ret => G::Return,
        Opcode::Unreachable => G::Unreachable,
        Opcode::Br => G::Br,
        Opcode::IndirectBr => G::IndirectBr,
        Opcode::Switch => G::Switch,
        Opcode::Resume => G::Resume,
        Opcode::CatchSwitch => G::CatchSwitch,
        Opcode::CatchPad => G::CatchPad,
        Opcode::CleanupPad => G::CleanupPad,
        Opcode::CatchRet => G::CatchRet,
        Opcode::CleanupRet => G::CleanupRet,
        Opcode::ExtractValue => G::ExtractValue,
        Opcode::InsertValue => G::InsertValue,
        Opcode::VAArg => G::VaArg,
        Opcode::Fence => G::Fence,
        Opcode::CmpXchg => G::AtomicCmpXchg,
        Opcode::AtomicRmw => G::AtomicRmw,
        Opcode::Load => G::Load,
        Opcode::Store => G::Store,
        Opcode::GetElementPtr => G::Gep,
        Opcode::PtrAdd => G::PtrAdd,
        Opcode::Select => G::Select,
        Opcode::ICmp => G::Icmp,
        Opcode::FCmp => G::Fcmp,
        Opcode::FNeg => G::Fneg,
        Opcode::Freeze => G::Freeze,
        Opcode::Trunc => G::Trunc,
        Opcode::SExt => G::Sext,
        Opcode::ZExt => G::Zext,
        Opcode::FPTrunc => G::Fptrunc,
        Opcode::FPExt => G::Fpext,
        Opcode::UIToFP => G::Uitofp,
        Opcode::SIToFP => G::Sitofp,
        Opcode::FPToUI => G::Fptoui,
        Opcode::FPToSI => G::Fptosi,
        Opcode::IntToPtr => G::Inttoptr,
        Opcode::PtrToInt => G::Ptrtoint,
        Opcode::PtrToAddr => G::Ptrtoaddr,
        Opcode::BitCast => G::Bitcast,
        Opcode::AddrSpaceCast => G::AddrSpaceCast,
        Opcode::Add => G::Add,
        Opcode::Sub => G::Sub,
        Opcode::FAdd => G::Fadd,
        Opcode::FSub => G::Fsub,
        Opcode::Mul => G::Mul,
        Opcode::FMul => G::Fmul,
        Opcode::UDiv => G::Udiv,
        Opcode::SDiv => G::Sdiv,
        Opcode::FDiv => G::Fdiv,
        Opcode::URem => G::Urem,
        Opcode::SRem => G::Srem,
        Opcode::FRem => G::Frem,
        Opcode::Shl => G::Shl,
        Opcode::LShr => G::Lshr,
        Opcode::AShr => G::Ashr,
        Opcode::And => G::And,
        Opcode::Or => G::Or,
        Opcode::Xor => G::Xor,
        Opcode::ExtractElement => G::ExtractElement,
        Opcode::InsertElement => G::InsertElement,
        Opcode::ShuffleVector => G::ShuffleVector,
        _ => return None,
    })
}

/// Ordered effects and allocas: the instructions that produce a state result.
fn effectful(opcode: Opcode) -> bool {
    opcode == Opcode::Alloca || super::state::opcode_needs_state(opcode)
}

/// The literal integer constant an operand reads, if it is one.
pub(super) fn constant_integer(
    llvm: &LlvmModule,
    operand: OperandId,
) -> Option<num_bigint::BigInt> {
    let value = llvm.operand(operand).ok()?.value?;
    match llvm.value(value).ok()?.constant()? {
        crate::llvm_ir::Constant::Integer(v) => Some(v.to_bigint()),
        crate::llvm_ir::Constant::Bool(b) => Some(u8::from(*b).into()),
        _ => None,
    }
}

/// A constant-size alloca of the entry block that a frame slot can hold: aligned no more
/// than the stack, or 16 bytes, which most 64-bit ABIs keep, where the layout does not say.
/// One aligned beyond it moves the stack pointer, which it has to be ordered against.
fn fixed_entry_alloca(
    llvm: &LlvmModule,
    layout: &DataLayout,
    instruction: InstructionId,
    entry: BlockId,
) -> bool {
    let Ok(data) = llvm.instruction(instruction) else {
        return false;
    };
    let Some(properties) = data.alloca_properties() else {
        return false;
    };
    if data.opcode != Opcode::Alloca
        || data.parent != entry
        || properties.inalloca
        || properties.swifterror
        || properties.address_space != 0
    {
        return false;
    }
    let alignment = match properties.alignment {
        Some(a) if a != 0 => a,
        _ => match layout.abi_alignment(llvm.types(), llvm.ty(properties.allocated_type)) {
            Ok(a) => a,
            Err(_) => return false,
        },
    };
    if alignment > layout.stack_alignment().unwrap_or(16) {
        return false;
    }
    match data.operands().first() {
        // The implicit count is the constant 1.
        None => true,
        Some(&count) => {
            constant_integer(llvm, count).is_some_and(|c| c.sign() != num_bigint::Sign::Minus)
        }
    }
}

/// A division that cannot trap: its divisor is a constant that is not zero (nor -1 with a
/// dividend that overflows).
fn safe_division(llvm: &LlvmModule, instruction: InstructionId) -> bool {
    let Ok(data) = llvm.instruction(instruction) else {
        return false;
    };
    if !matches!(
        data.opcode,
        Opcode::UDiv | Opcode::URem | Opcode::SDiv | Opcode::SRem
    ) {
        return false;
    }
    let Some(result) = data.result else {
        return false;
    };
    let ty = llvm.value_type(result);
    let unsigned = matches!(data.opcode, Opcode::UDiv | Opcode::URem);
    if let Ok(LlvmType::Vector { element, .. }) = ty
        && let LlvmType::Integer(width) = *llvm.ty(*element)
    {
        // Every lane a constant that cannot trap, as LLVM's isSafeToSpeculativelyExecute() takes
        // a vector divisor: nonzero, and for a signed division not -1, whatever the dividend's
        // lanes.
        let mask = (num_bigint::BigInt::from(1) << width) - 1;
        let Some(divisor) = llvm.operand(data.operands()[1]).ok().and_then(|o| o.value) else {
            return false;
        };
        let Some(crate::llvm_ir::Constant::Aggregate(lanes)) =
            llvm.value(divisor).ok().and_then(|v| v.constant())
        else {
            return false;
        };
        return !lanes.is_empty()
            && lanes.iter().all(|&lane| {
                constant_integer(llvm, lane).is_some_and(|value| {
                    let bits = value & &mask;
                    bits != num_bigint::BigInt::from(0) && (unsigned || bits != mask)
                })
            });
    }
    let Ok(&LlvmType::Integer(width)) = ty else {
        return false;
    };
    if width == 0 {
        return false;
    }
    let modulus = num_bigint::BigInt::from(1) << width;
    let masked = |v: num_bigint::BigInt| ((v % &modulus) + &modulus) % &modulus;
    if let Some(divisor) = constant_integer(llvm, data.operands()[1]) {
        let bits = masked(divisor);
        if bits == num_bigint::BigInt::from(0) {
            return false;
        }
        if unsigned {
            return true;
        }
        if bits != &modulus - 1 {
            return true;
        }
        return constant_integer(llvm, data.operands()[0])
            .is_some_and(|d| masked(d) != num_bigint::BigInt::from(1) << (width - 1));
    }
    // An OR with a nonzero constant bit mask cannot produce zero, regardless of the other
    // input. Keep signed division ordered: it could still see -1.
    if unsigned
        && let Some(divisor) = llvm.operand(data.operands()[1]).ok().and_then(|o| o.value)
        && let Ok(ValueKind::Instruction(or)) = llvm.value(divisor).map(|v| v.kind)
        && let Ok(or_data) = llvm.instruction(or)
        && or_data.opcode == Opcode::Or
    {
        return or_data.operands().iter().any(|&operand| {
            constant_integer(llvm, operand).is_some_and(|v| v.sign() != num_bigint::Sign::NoSign)
        });
    }
    false
}

/// The constant global and byte offset a pointer constant or constant getelementptr chain
/// addresses.
fn constant_global_address(
    llvm: &LlvmModule,
    layout: &DataLayout,
    pointer: LlvmValueId,
    depth: usize,
) -> Option<(crate::llvm_ir::GlobalId, i128)> {
    use num_traits::ToPrimitive;
    if depth >= 8 {
        return None;
    }
    let value = llvm.value(pointer).ok()?;
    let offset = match value.kind {
        ValueKind::Global(global) => return Some((global, 0)),
        ValueKind::Instruction(id)
            if llvm.instruction(id).ok()?.opcode == Opcode::GetElementPtr =>
        {
            crate::llvm_ir::decompose_gep(llvm, id, layout).ok()?
        }
        ValueKind::Constant
            if matches!(
                value.constant(),
                Some(crate::llvm_ir::Constant::GetElementPtr { .. })
            ) =>
        {
            crate::llvm_ir::decompose_gep_constant(llvm, pointer, layout).ok()?
        }
        _ => return None,
    };
    if !offset.terms.is_empty() {
        return None;
    }
    let (global, base) = constant_global_address(llvm, layout, offset.base, depth + 1)?;
    Some((global, base + offset.constant.to_bigint().to_i128()?))
}

/// A load of a local constant global at an offset inside it: the data cannot change, so the
/// load needs no place in the state chain.
fn constant_global_load(
    llvm: &LlvmModule,
    layout: &DataLayout,
    instruction: InstructionId,
) -> bool {
    use super::state::is_parallel_load;
    if !is_parallel_load(llvm, instruction).unwrap_or(false) {
        return false;
    }
    let Ok(data) = llvm.instruction(instruction) else {
        return false;
    };
    let Some(pointer) = llvm.operand(data.operands()[0]).ok().and_then(|o| o.value) else {
        return false;
    };
    let Some((global_id, offset)) = constant_global_address(llvm, layout, pointer, 0) else {
        return false;
    };
    let Ok(global) = llvm.global(global_id) else {
        return false;
    };
    if !immutable_global(global) {
        return false;
    }
    let Some(result) = data.result else {
        return false;
    };
    let Ok(ty) = llvm.value_type(result) else {
        return false;
    };
    let types = llvm.types();
    let (Ok(size), Ok(available), Ok(abi)) = (
        layout.store_size(types, ty),
        layout.alloc_size(types, llvm.ty(global.value_type)),
        layout.abi_alignment(types, ty),
    ) else {
        return false;
    };
    let required = data
        .memory_properties()
        .and_then(|m| m.alignment)
        .filter(|&a| a != 0)
        .unwrap_or(abi);
    let Ok(base_abi) = layout.abi_alignment(types, llvm.ty(global.value_type)) else {
        return false;
    };
    let base = global.alignment.filter(|&a| a != 0).unwrap_or(base_abi);
    offset >= 0
        && offset + i128::from(size) <= i128::from(available)
        && base >= required
        && offset % i128::from(required) == 0
}

/// A global whose bytes nothing in the program writes (Python `_immutable_global`).
fn immutable_global(global: &crate::llvm_ir::Global) -> bool {
    let properties = global.properties();
    global.constant
        && properties.linkage.is_local()
        && global.initializer.is_some()
        && !properties.externally_initialized
        && properties.thread_local.is_none()
}

/// An ordinary load through a pointer based on an immutable global, whatever its offset, such as
/// `@kp[i][j]` of almabench's tables. The pointer may address only that global's bytes, as LLVM's
/// `pointsToConstantMemory()` reasons from the underlying object, so stores and calls never
/// change what it reads. Unlike `constant_global_load`, the offset may be out of bounds on a path
/// that does not execute the load, so it must not be speculated.
///
/// A load read by an ordered effect, one that is not a pure call such as `llvm.fmuladd`, stays in
/// the chain: selection folds a load into an effect it precedes, such as the jump through a
/// computed goto's table (`jmpq *table(,%rax,8)`), only along the chain (Python
/// `_constant_global_based_load`).
fn constant_global_based_load(llvm: &LlvmModule, instruction: InstructionId) -> bool {
    use super::state::{is_parallel_load, opcode_needs_state};
    if !is_parallel_load(llvm, instruction).unwrap_or(false) {
        return false;
    }
    let Ok(data) = llvm.instruction(instruction) else {
        return false;
    };
    if let Some(result) = data.result
        && let Ok(uses) = llvm.uses(result)
    {
        for use_ in uses {
            let Ok(operand) = llvm.operand(use_) else {
                continue;
            };
            let crate::llvm_ir::OperandOwner::Instruction(user) = operand.owner else {
                continue;
            };
            let Ok(user_data) = llvm.instruction(user) else {
                continue;
            };
            if user_data.opcode.is_terminator()
                || (opcode_needs_state(user_data.opcode) && !calls::state_free_call(llvm, user))
            {
                return false;
            }
        }
    }
    let Some(mut pointer) = llvm.operand(data.operands()[0]).ok().and_then(|o| o.value) else {
        return false;
    };
    for _ in 0..8 {
        let Ok(value) = llvm.value(pointer) else {
            return false;
        };
        let base = match value.kind {
            ValueKind::Global(global) => {
                return llvm.global(global).is_ok_and(immutable_global);
            }
            ValueKind::Instruction(id) => {
                let Ok(data) = llvm.instruction(id) else {
                    return false;
                };
                if !matches!(data.opcode, Opcode::GetElementPtr | Opcode::PtrAdd) {
                    return false;
                }
                data.operands()[0]
            }
            ValueKind::Constant => match value.constant() {
                Some(constant @ crate::llvm_ir::Constant::GetElementPtr { .. }) => {
                    constant.operands()[0]
                }
                _ => return false,
            },
            _ => return false,
        };
        let Some(next) = llvm.operand(base).ok().and_then(|o| o.value) else {
            return false;
        };
        pointer = next;
    }
    false
}

/// A call of `llvm.assume` or a debug intrinsic: no code. Lifetime boundaries are not: they
/// must order memory operations even though they emit no instructions.
fn no_code_intrinsic(llvm: &LlvmModule, instruction: InstructionId) -> bool {
    calls::call_order_of(llvm, instruction) == Some(crate::isel::call_state::CallOrder::None)
}

/// `llvm.threadlocal.address(@var)`: the address of the thread-local variable in this
/// thread, which is what `@var` itself transfers to. The call is no operation of its own.
fn threadlocal_address(llvm: &LlvmModule, instruction: InstructionId) -> Result<bool, Error> {
    let data = llvm.instruction(instruction)?;
    if data.opcode != Opcode::Call {
        return Ok(false);
    }
    let Some(name) = calls::callee_name(llvm, instruction) else {
        return Ok(false);
    };
    if !name.starts_with("llvm.threadlocal.address.") {
        return Ok(false);
    }
    let operands = data
        .call_operands()
        .ok_or(crate::llvm_ir::IrError::InvalidCall)?;
    let thread_local = operands.arguments.len() == 1
        && data
            .call_properties()
            .is_some_and(|p| p.operand_bundles.is_empty())
        && llvm
            .operand(operands.arguments[0])?
            .value
            .and_then(|v| llvm.value(v).ok())
            .is_some_and(|v| match v.kind {
                ValueKind::Global(global) => llvm
                    .global(global)
                    .is_ok_and(|g| g.properties().thread_local.is_some()),
                _ => false,
            });
    if !thread_local {
        return unsupported(format!(
            "invalid {}: needs a thread-local variable",
            name.escaped()
        ));
    }
    Ok(true)
}

/// An LLVM type as MIR writes it, quoted inside the brackets where only LLVM's syntax spells
/// it, as for function and target types.
fn llvm_type(printer: &ValuePrinter<'_>, ty: &LlvmType) -> Result<Type, Error> {
    let text = printer.type_text(ty)?;
    Ok(Type::Llvm(
        if matches!(ty, LlvmType::Function { .. }) || text.starts_with("target(") {
            // The quoted text of a `str` is UTF-8.
            crate::mir_parse::quote_string(&text).to_text()
        } else {
            text
        },
    ))
}

/// Names given so far, and for each name asked for the first suffix not yet known to be taken.
/// Names are only added, so the suffixes below it stay taken: asking for one name many times
/// does not try them all again.
#[derive(Default)]
struct UniqueNames {
    taken: HashSet<ByteString>,
    next: HashMap<ByteString, usize>,
}
impl UniqueNames {
    fn contains(&self, name: &[u8]) -> bool {
        self.taken.contains(name)
    }
}

/// Reserve `name`, adding a numeric suffix if it is taken already: the first of `name`,
/// `name.0`, `name.1`, ... that is free.
fn unique_name(names: &mut UniqueNames, name: impl AsRef<[u8]>) -> ByteString {
    let name = name.as_ref();
    // Position in that sequence: 0 is `name`, k > 0 is `name.{k - 1}`.
    let candidate = |k: usize| {
        if k == 0 {
            ByteString::from(name)
        } else {
            name.with_suffix(format_args!(".{}", k - 1))
        }
    };
    let mut k = names.next.get(name).copied().unwrap_or(0);
    let mut chosen = candidate(k);
    while names.taken.contains(&chosen) {
        k += 1;
        chosen = candidate(k);
    }
    names.taken.insert(chosen.clone());
    names.next.insert(name.into(), k + 1);
    chosen
}

fn flags_of(data: &InstructionData) -> Flags {
    let mut bits = 0;
    let mut set = |flag: bool, bit: u32| {
        if flag {
            bits |= bit;
        }
    };
    let fast_math = |bits: &mut u32, f: &crate::llvm_ir::FastMathFlags| {
        for (flag, bit) in [
            (f.reassoc, 64),
            (f.nnan, 128),
            (f.ninf, 256),
            (f.nsz, 512),
            (f.arcp, 1024),
            (f.contract, 2048),
            (f.afn, 4096),
        ] {
            if flag {
                *bits |= bit;
            }
        }
    };
    match data {
        InstructionData::IntegerArithmetic(f) => {
            set(f.nuw, 2);
            set(f.nsw, 1);
            set(f.exact, 4);
            set(f.disjoint, 8);
        }
        InstructionData::FloatingArithmetic(f) | InstructionData::Select(f) => {
            fast_math(&mut bits, f)
        }
        InstructionData::Cast(c) => {
            set(c.flags.nuw, 2);
            set(c.flags.nsw, 1);
            set(c.flags.nneg, 16);
            set(c.flags.nonnull, 8192);
            fast_math(&mut bits, &c.fast_math);
        }
        InstructionData::IntegerCompare(Some(p)) => set(p.samesign, 32),
        InstructionData::FloatingCompare(Some(p)) => fast_math(&mut bits, &p.flags),
        _ => {}
    }
    Flags(bits)
}

struct Transfer<'a> {
    llvm: &'a LlvmModule,
    printer: &'a ValuePrinter<'a>,
    context: &'a mut Context,
    entry: MirBlock,
    blocks: HashMap<BlockId, MirBlock>,
    values: HashMap<LlvmValueId, MirValue>,
    /// Integer constants by type and value: LLVM's are unique, and so are their definitions.
    iconsts: HashMap<(String, String), MirValue>,
    /// Other constants are one definition per use, as in Python's per-occurrence objects.
    constants: HashMap<OperandId, MirValue>,
    operations: HashMap<InstructionId, OperationId>,
    ops: HashMap<InstructionId, GenericOp>,
    state_out: HashMap<BlockId, MirValue>,
    plan: StatePlan,
    joins: HashMap<usize, MirValue>,
    arbitrary_state: Option<MirValue>,
    value_names: UniqueNames,
}

impl Transfer<'_> {
    fn value_type(&self, ty: &LlvmType) -> Result<Type, Error> {
        llvm_type(self.printer, ty)
    }

    fn name_value(&mut self, value: MirValue, source: LlvmValueId) -> Result<(), Error> {
        if !self.llvm.discard_value_names
            && let Some(name) = self.llvm.name(source)?
            && !name.is_empty()
        {
            let name = unique_name(&mut self.value_names, name);
            self.context.set_value_name(value, name);
        }
        Ok(())
    }

    fn state(&mut self, reference: StateRef) -> MirValue {
        match reference {
            StateRef::Block(block) => self.context.block(self.blocks[&block]).arguments()[0],
            StateRef::Instruction(instruction) => *self
                .context
                .operation(self.operations[&instruction])
                .results()
                .last()
                .unwrap(),
            StateRef::Join(join) => {
                if let Some(&known) = self.joins.get(&join.0) {
                    return known;
                }
                let (block, inputs) = self.plan.joins[join.0].clone();
                let inputs: Vec<_> = inputs.into_iter().map(|input| self.state(input)).collect();
                let known =
                    mir::state::join_states(self.context, self.blocks[&block], &inputs, None);
                self.joins.insert(join.0, known);
                known
            }
        }
    }

    /// The MIR value an operand reads.
    fn operand_value(&mut self, operand: OperandId) -> Result<MirValue, Error> {
        let source = self
            .llvm
            .operand(operand)?
            .value
            .ok_or(crate::llvm_ir::IrError::BrokenLink)?;
        if let Some(&known) = self.values.get(&source) {
            return Ok(known);
        }
        let value = self.llvm.value(source)?;
        use crate::llvm_ir::Constant as C;
        if value.kind == ValueKind::Constant
            && !matches!(
                value.constant(),
                Some(C::Integer(_) | C::Bool(_) | C::Floating(_))
            )
        {
            if let Some(&known) = self.constants.get(&operand) {
                return Ok(known);
            }
            let result = self.define(source)?;
            self.constants.insert(operand, result);
            return Ok(result);
        }
        let key = match value.constant() {
            Some(crate::llvm_ir::Constant::Integer(v)) => Some(v.to_bigint().to_string()),
            Some(crate::llvm_ir::Constant::Bool(b)) => Some(u8::from(*b).to_string()),
            _ => None,
        }
        .map(|v| (self.printer.type_text(self.llvm.ty(value.ty)), v));
        if let Some((Ok(ty), v)) = &key
            && let Some(&known) = self.iconsts.get(&(ty.clone(), v.clone()))
        {
            self.values.insert(source, known);
            return Ok(known);
        }
        let result = self.define(source)?;
        if let Some((Ok(ty), v)) = key {
            self.iconsts.insert((ty, v), result);
        }
        self.values.insert(source, result);
        Ok(result)
    }

    /// An integer constant of the transfer's own making, in the entry block.
    fn synthetic_iconst(&mut self, ty: LlvmType, value: i64) -> Result<MirValue, Error> {
        let key = (self.printer.type_text(&ty)?, value.to_string());
        if let Some(&known) = self.iconsts.get(&key) {
            return Ok(known);
        }
        let ty = self.value_type(&ty)?;
        let result = crate::isel::generic_build::build_constant_of(
            self.context,
            self.entry,
            GenericOp::Iconst,
            ty,
            GenericProps::from(IConst {
                value: value.into(),
            }),
        );
        self.iconsts.insert(key, result);
        Ok(result)
    }

    /// Define a constant, a global or a metadata operand in the entry block. A constant or
    /// global is built by the shared constant builder (Python's `build_constant`).
    fn define(&mut self, source: LlvmValueId) -> Result<MirValue, Error> {
        let value = self.llvm.value(source)?;
        let ValueKind::MetadataAsValue(id) = value.kind else {
            let (name, properties) = self.constant_definition(source)?;
            let ty = self.value_type(self.llvm.ty(value.ty))?;
            let result = crate::isel::generic_build::build_constant_of(
                self.context,
                self.entry,
                name,
                ty,
                properties,
            );
            self.name_value(result, source)?;
            return Ok(result);
        };
        let data = self.llvm.metadata_as_value(id)?.data();
        // The payload is the metadata (Python keeps the object); only its string is read, by
        // the constrained floating-point rules, and it is not printed.
        let payload = match data {
            crate::llvm_ir::MetadataAsValueData::String(text) => {
                DataValue::String(text.as_slice().into())
            }
            _ => DataValue::Null,
        };
        let properties = OperationProperties::new(GenericProps::from(LlvmSource {
            payload,
            attributes: Default::default(),
        }));
        let operation =
            self.context
                .add_operation(self.entry, GenericOp::MetadataAsValue.id(), properties);
        self.context.move_operation(operation, self.entry, 0);
        let result = self
            .context
            .add_result(operation, self.value_type(self.llvm.ty(value.ty))?);
        self.name_value(result, source)?;
        // A value in a metadata operand is a use like any other.
        if let crate::llvm_ir::MetadataAsValueData::Value { operand, .. } = data {
            let inner = self.operand_value(*operand)?;
            add_mi_operand(self.context, operation, Some(inner), None);
        }
        Ok(result)
    }

    /// The opcode and properties that define the constant or global `source` (Python's
    /// `constant_operation_name` and `constant_properties`).
    fn constant_definition(&self, source: LlvmValueId) -> Result<(GenericOp, GenericProps), Error> {
        let value = self.llvm.value(source)?;
        match (&value.kind, value.constant()) {
            (ValueKind::Global(_) | ValueKind::Function(_) | ValueKind::IndirectSymbol(_), _) => {
                let symbol = ByteString::from(self.llvm.name(source)?.unwrap_or_default());
                let ty = self.printer.type_text(self.llvm.ty(value.ty))?;
                let payload = if ty == "ptr" {
                    DataValue::Symbol(symbol)
                } else {
                    DataValue::TypedSymbol(ty, symbol)
                };
                let thread_local = match value.kind {
                    ValueKind::Global(global) => self
                        .llvm
                        .global(global)?
                        .properties()
                        .thread_local
                        .is_some(),
                    _ => false,
                };
                Ok((
                    if thread_local {
                        GenericOp::ThreadLocal
                    } else {
                        GenericOp::Global
                    },
                    GenericProps::from(LlvmSource {
                        payload,
                        attributes: Default::default(),
                    }),
                ))
            }
            (ValueKind::Constant, Some(constant)) => {
                self.constant(source, constant, self.llvm.ty(value.ty))
            }
            _ => unsupported("LLVM value kind without a MIR definition"),
        }
    }

    fn constant(
        &self,
        source: LlvmValueId,
        constant: &crate::llvm_ir::Constant,
        ty: &LlvmType,
    ) -> Result<(GenericOp, GenericProps), Error> {
        use crate::llvm_ir::Constant as C;
        Ok(match constant {
            C::Undef => (GenericOp::Undef, GenericProps::Plain(Plain)),
            C::Poison => (GenericOp::Poison, GenericProps::Plain(Plain)),
            C::Integer(value) => (
                GenericOp::Iconst,
                GenericProps::from(IConst {
                    value: value.to_bigint(),
                }),
            ),
            C::Bool(value) => (
                GenericOp::Iconst,
                GenericProps::from(IConst {
                    value: u8::from(*value).into(),
                }),
            ),
            C::Floating(bits) => (
                GenericOp::Fconst,
                GenericProps::FConst(mir::generic::FConst {
                    text: crate::llvm_print::format_value_literal(ty, *bits)
                        .or_else(|| Some(format!("0x{bits:x}")))
                        .ok_or_else(|| Error::Unsupported("floating constant".into()))?,
                }),
            ),
            _ => (
                GenericOp::Constant,
                GenericProps::from(LlvmSource {
                    payload: DataValue::Null,
                    attributes: [(
                        "constant".to_string(),
                        DataValue::String(self.printer.typed(source)?.into()),
                    )]
                    .into(),
                }),
            ),
        })
    }
}

/// Function attributes MIR keeps: those the target policy and the generic passes depend on,
/// from the attribute groups followed by those directly on the function.
/// The attributes of a function the x86 policy reads, as text (Python `policy_attributes`).
pub fn policy_attribute_text(
    llvm: &LlvmModule,
    printer: &ValuePrinter<'_>,
    function: FunctionId,
) -> Result<Option<String>, Error> {
    kept_attributes(llvm, printer, function, false)
}

fn kept_attributes(
    llvm: &LlvmModule,
    printer: &ValuePrinter<'_>,
    function: FunctionId,
    all: bool,
) -> Result<Option<String>, Error> {
    const KEPT: [&str; 20] = [
        "frame-pointer",
        "target-cpu",
        "tune-cpu",
        "target-features",
        "min-legal-vector-width",
        "prefer-vector-width",
        "warn-stack-size",
        "probe-stack",
        "stack-probe-size",
        "no-stack-arg-probe",
        "optsize",
        "minsize",
        "cold",
        "uwtable",
        "naked",
        "nounwind",
        "no-jump-tables",
        "disable-tail-calls",
        "no-builtins",
        "zero-call-used-regs",
    ];
    let mut kept = Vec::new();
    // The groups' attributes before those on the function itself, so that a value there wins.
    let source = llvm.function(function)?;
    let mut attributes = Vec::new();
    for &group in source.attribute_groups() {
        attributes.extend(llvm.attribute_group(group)?.attributes.iter().flatten());
    }
    attributes.extend(source.attributes());
    for attribute in attributes {
        let name = match attribute {
            // Matched against known names, which a name that is no UTF-8 is none of.
            Attribute::String { name, .. } => name.to_text(),
            other => other.kind().map(|k| k.to_string()).unwrap_or_default(),
        };
        if all || KEPT.contains(&name.as_str()) || name.starts_with("no-builtin-") {
            kept.push(printer.attribute_text(attribute)?);
        }
    }
    Ok((!kept.is_empty()).then(|| kept.join(" ")))
}

/// Keep what tells the function's cold blocks, and mark it `Cold` if all of them are. A sampled
/// function that makes calls more often than cold code does has counts its blocks' frequencies
/// miss: it gets none. The driver calls this once the transferred function is simplified (Python
/// `_record_profile_counts`, the end of its `llvm2mir`).
pub fn record_profile_counts(
    llvm: &crate::llvm_ir::Module,
    source: FunctionId,
    context: &Context,
    function: &mut MIFunction,
) {
    use crate::llvm_analysis::profile_summary::{profile_thresholds, sampled_calls};
    let entry = crate::llvm_analysis::branch_probability::function_entry_count(llvm, source);
    let (Some(entry), Some(thresholds)) = (entry, profile_thresholds(llvm)) else {
        return;
    };
    let Some(cold) = thresholds.cold_code else {
        return;
    };
    if thresholds.sample && sampled_calls(llvm, source) > u128::from(cold) {
        return;
    }
    function.profile_counts = Some(crate::mir::ProfileCounts { entry, cold });
    let exit_block = function.exit(context);
    let cold = crate::mir::cold_blocks::cold_blocks(context, function);
    if function
        .blocks(context)
        .iter()
        .all(|block| Some(*block) == exit_block || cold.contains(block))
    {
        function
            .properties
            .insert(crate::mir::FunctionProperty::Cold);
    }
}

/// Copy a defined LLVM function into unscheduled MIR with planned state.
pub fn llvm2mir(
    llvm: &LlvmModule,
    printer: &ValuePrinter<'_>,
    function_id: FunctionId,
    module: &mut mir::Module,
    options: &Options,
) -> Result<(), Error> {
    let function = llvm.function(function_id)?;
    if function.blocks().is_empty() {
        return unsupported("cannot transfer a function declaration");
    }
    let layout_blocks: Vec<BlockId> = function.blocks().to_vec();
    let layout =
        DataLayout::for_module_with_default(llvm, crate::llvm_transform::x86_default_data_layout());
    let entry_block = layout_blocks[0];
    let policy = PlanPolicy {
        parallel_loads: options.parallel_loads,
        independent: &|instruction| {
            (options.constant_load_state && constant_global_load(llvm, &layout, instruction))
                || (options.safe_div_state && safe_division(llvm, instruction))
                || (options.pure_call_state && calls::state_free_call(llvm, instruction))
        },
        transparent: &|instruction| {
            (options.fixed_alloca_state
                && fixed_entry_alloca(llvm, &layout, instruction, entry_block))
                || (options.no_code_intrinsic_state && no_code_intrinsic(llvm, instruction))
                || crate::isel::debug_records::is_debug_call(llvm, instruction)
                || threadlocal_address(llvm, instruction).unwrap_or(false)
        },
        unordered: &|instruction| {
            options.constant_load_state && constant_global_based_load(llvm, instruction)
        },
        parallel_read: &|instruction| {
            options.parallel_read_calls
                && calls::parallel_read_call(
                    llvm,
                    printer,
                    instruction,
                    &options.parallel_memory_free_intrinsics,
                )
        },
        extra_ordered: &|instruction| {
            llvm.instruction(instruction)
                .is_ok_and(|i| i.opcode == Opcode::Alloca)
        },
    };
    let plan = compute_state_plan(llvm, &layout_blocks, &policy)?;
    let name = ByteString::from(llvm.name(function.value)?.unwrap_or_default());
    // The function's own arena; it joins the module with the function.
    let mut function_context = module.new_context();
    function_context.discard_value_names = llvm.discard_value_names;
    let mut mir_function = MIFunction::new(&mut function_context, name);
    mir_function.attributes = kept_attributes(llvm, printer, function_id, options.all_attributes)?;
    mir_function.debug = crate::isel::debug_records::function_debug(llvm, function_id)?;
    for data in function.data() {
        if data.kind == crate::llvm_ir::FunctionDataKind::Personality {
            let value = llvm
                .operand(data.operand)?
                .value
                .ok_or(crate::llvm_ir::IrError::BrokenLink)?;
            mir_function.personality = Some(printer.typed(value)?);
        }
    }
    // A count of 0 means training never entered the function: its branches carry no profile
    // weights, only the static estimate.
    let entry_count =
        crate::llvm_analysis::branch_probability::function_entry_count(llvm, function_id);
    if entry_count == Some(0) {
        mir_function
            .properties
            .insert(crate::mir::FunctionProperty::NeverEntered);
    } else if let Some(entry_count) = entry_count {
        mir_function
            .properties
            .insert(crate::mir::FunctionProperty::Profiled);
        if crate::llvm_analysis::branch_probability::module_hot_count(llvm)
            .is_some_and(|hot| entry_count >= hot)
        {
            mir_function
                .properties
                .insert(crate::mir::FunctionProperty::HotEntry);
        }
    }
    let context = &mut function_context;
    let mut block_names = UniqueNames::default();
    let mut blocks = HashMap::default();
    for (index, &source) in layout_blocks.iter().enumerate() {
        let label = match llvm.name(llvm.block(source)?.value)? {
            Some(name) if !name.is_empty() => unique_name(&mut block_names, name),
            _ if index == 0 => unique_name(&mut block_names, "entry"),
            _ => unique_name(&mut block_names, format!("bb{index}")),
        };
        let block = context.add_block(mir_function.body, label, BlockProperties::default());
        blocks.insert(source, block);
    }
    let exit_label = if block_names.contains(b"exit") {
        "abi_exit"
    } else {
        "exit"
    };
    let exit_block = context.add_block(mir_function.body, exit_label, BlockProperties::default());
    let entry = blocks[&layout_blocks[0]];

    let mut transfer = Transfer {
        llvm,
        printer,
        context,
        entry,
        blocks,
        values: HashMap::default(),
        iconsts: HashMap::default(),
        constants: HashMap::default(),
        operations: HashMap::default(),
        ops: HashMap::default(),
        state_out: HashMap::default(),
        plan,
        joins: HashMap::default(),
        arbitrary_state: None,
        value_names: UniqueNames::default(),
    };
    // Block arguments: the state, then the phis. A landingpad is an input of its block as its
    // phis are: the pad of each invoke that unwinds here passes on what the unwinder set.
    let mut phi_inputs: HashMap<BlockId, Vec<PhiInputs>> = HashMap::default();
    let mut landing_pads: HashMap<BlockId, InstructionId> = HashMap::default();
    for &source in &layout_blocks {
        let block = transfer.blocks[&source];
        transfer.context.add_argument(block, Type::State);
        for &instruction in llvm.block(source)?.instructions() {
            let data = llvm.instruction(instruction)?;
            if !matches!(data.opcode, Opcode::Phi | Opcode::LandingPad) {
                continue;
            }
            if data.opcode == Opcode::Phi {
                phi_inputs
                    .entry(source)
                    .or_default()
                    .push(index_phi_inputs(llvm, instruction)?);
            } else {
                landing_pads.entry(source).or_insert(instruction);
            }
            let result = data.result.ok_or(crate::llvm_ir::IrError::BrokenLink)?;
            let ty = transfer.value_type(llvm.value_type(result)?)?;
            let argument = transfer.context.add_argument(block, ty);
            transfer.values.insert(result, argument);
            transfer.name_value(argument, result)?;
        }
    }
    for &argument in function.arguments() {
        let ty = transfer.value_type(llvm.value_type(argument)?)?;
        let value = transfer.context.add_argument(entry, ty);
        transfer.values.insert(argument, value);
        transfer.name_value(value, argument)?;
    }
    transfer.context.add_argument(exit_block, Type::State);
    if function.return_type != crate::llvm_ir::TypeRef::VOID {
        let ty = transfer.value_type(transfer.llvm.ty(function.return_type))?;
        transfer.context.add_argument(exit_block, ty);
    }
    if !transfer.plan.independent.is_empty() {
        let arbitrary = transfer.context.add_operation(
            entry,
            GenericOp::ArbitraryState.id(),
            OperationProperties::new(GenericProps::Plain(Plain)),
        );
        transfer.arbitrary_state = Some(transfer.context.add_result(arbitrary, Type::State));
    }

    // Make all definitions first so forward references and loops can be wired. Debug records
    // and `llvm.dbg.*` calls make no operation: what they say is on the function (`debug`),
    // and their operands must not count as uses.
    for &source in &layout_blocks {
        let block = transfer.blocks[&source];
        for &instruction in llvm.block(source)?.instructions() {
            let data = llvm.instruction(instruction)?;
            if matches!(data.opcode, Opcode::Phi | Opcode::LandingPad)
                || crate::isel::debug_records::is_debug_call(llvm, instruction)
            {
                continue;
            }
            if threadlocal_address(llvm, instruction)? {
                // The call is no operation of its own: it is the variable's address.
                let callee = transfer.operand_value(data.call_operands().unwrap().arguments[0])?;
                transfer.values.insert(data.result.unwrap(), callee);
                continue;
            }
            let Some(op) = instruction_op(llvm, data)? else {
                return unsupported(format!("LLVM-to-MIR transfer of {:?}", data.opcode));
            };
            transfer.ops.insert(instruction, op);
            let operation = transfer.context.add_operation(
                block,
                op.id(),
                OperationProperties::new(GenericProps::Plain(Plain)),
            );
            transfer.operations.insert(instruction, operation);
            if let Some(result) = data.result {
                let ty = transfer.value_type(llvm.value_type(result)?)?;
                let value = transfer.context.add_result(operation, ty);
                transfer.values.insert(result, value);
                transfer.name_value(value, result)?;
            }
            if effectful(data.opcode)
                && !transfer.plan.transparent.contains(&instruction)
                && !(transfer.plan.independent.contains(&instruction)
                    && safe_division(llvm, instruction))
            {
                transfer.context.add_result(operation, Type::State);
            }
        }
    }

    // Copy data dependencies, then resolve planned state references.
    for &source in &layout_blocks {
        for &instruction in llvm.block(source)?.instructions() {
            let data = llvm.instruction(instruction)?;
            let Some(&operation) = transfer.operations.get(&instruction) else {
                continue;
            };
            if data.opcode != Opcode::Ret {
                let special = matches!(
                    transfer.ops[&instruction],
                    GenericOp::BuiltinCall
                        | GenericOp::InlineAsmCall
                        | GenericOp::BuiltinCallBr
                        | GenericOp::InlineAsmCallBr
                );
                for (number, &operand) in data.operands().iter().enumerate() {
                    if special && number == 0 {
                        continue;
                    }
                    let value = llvm
                        .operand(operand)?
                        .value
                        .ok_or(crate::llvm_ir::IrError::BrokenLink)?;
                    if matches!(llvm.value(value)?.kind, ValueKind::Block(_)) {
                        continue;
                    }
                    let mir_value = transfer.operand_value(operand)?;
                    add_mi_operand(transfer.context, operation, Some(mir_value), None);
                }
            }
            let has_block_operand = data.operands().iter().any(|&operand| {
                llvm.operand(operand)
                    .ok()
                    .and_then(|o| o.value)
                    .is_some_and(|v| {
                        matches!(llvm.value(v).map(|v| v.kind), Ok(ValueKind::Block(_)))
                    })
            });
            if data.opcode == Opcode::Alloca && data.operands().is_empty() {
                // The implicit element count.
                let one = transfer.synthetic_iconst(LlvmType::Integer(32), 1)?;
                add_mi_operand(transfer.context, operation, Some(one), None);
            }
            if effectful(data.opcode) && !transfer.plan.transparent.contains(&instruction) {
                let state = if transfer.plan.independent.contains(&instruction) {
                    transfer
                        .arbitrary_state
                        .expect("independent instructions have an arbitrary state")
                } else {
                    let reference = transfer.plan.inputs[&instruction];
                    transfer.state(reference)
                };
                add_mi_operand(transfer.context, operation, Some(state), None);
            } else if data.opcode.is_terminator()
                && !has_block_operand
                && data.opcode != Opcode::Ret
            {
                let reference = transfer.plan.inputs[&instruction];
                let state = transfer.state(reference);
                add_mi_operand(transfer.context, operation, Some(state), None);
            }
        }
        let terminator = *llvm.block(source)?.instructions().last().unwrap();
        let opcode = llvm.instruction(terminator)?.opcode;
        let out = if effectful(opcode) {
            *transfer
                .context
                .operation(transfer.operations[&terminator])
                .results()
                .last()
                .unwrap()
        } else {
            let end = transfer.plan.ends[&source];
            transfer.state(end)
        };
        transfer.state_out.insert(source, out);
    }
    // Edges.
    // The pads of each landing block, put before it at the end.
    let mut unwind_pads: HashMap<MirBlock, Vec<MirBlock>> = HashMap::default();
    for &source in &layout_blocks {
        let block = transfer.blocks[&source];
        let terminator = *llvm.block(source)?.instructions().last().unwrap();
        let data = llvm.instruction(terminator)?;
        if data.opcode == Opcode::Ret {
            let mut edge_values = vec![transfer.state_out[&source]];
            if let Some(&operand) = data.operands().first() {
                edge_values.push(transfer.operand_value(operand)?);
            }
            transfer
                .context
                .add_successor(block, exit_block, &edge_values);
        }
        let mut occurrences: HashMap<BlockId, usize> = HashMap::default();
        let mut destinations = llvm.successors(source)?;
        if data.opcode == Opcode::IndirectBr {
            // An `indirectbr` that lists a block twice still has one edge to it.
            let mut seen = HashSet::default();
            destinations.retain(|d| seen.insert(*d));
        }
        for destination in destinations {
            let occurrence = *occurrences
                .entry(destination)
                .and_modify(|n| *n += 1)
                .or_insert(0);
            let mut edge_values = vec![transfer.state_out[&source]];
            for incoming in phi_inputs.get(&destination).into_iter().flatten() {
                let matches = incoming.get(&source).map_or(&[][..], Vec::as_slice);
                let input = phi_input(matches, occurrence)?;
                edge_values.push(transfer.operand_value(input)?);
            }
            let landing = transfer.blocks[&destination];
            let Some(&landing_pad) = landing_pads.get(&destination) else {
                transfer.context.add_successor(block, landing, &edge_values);
                continue;
            };
            // The unwind edge of the invoke, into a landing pad of its own: where the unwinder
            // lands, with the block's state and the exception value as its arguments. The
            // invoke's edge feeds the latter an ARBITRARY value, which stands for nothing the
            // invoke computes. The pad jumps on to the block of the `landingpad`, which several
            // invokes may unwind to, with the edge's values and the exception value behind them.
            debug_assert_eq!(data.opcode, Opcode::Invoke);
            let label = unique_name(
                &mut block_names,
                transfer.context.block(landing).label.with_suffix(".pad"),
            );
            let mut properties = BlockProperties {
                landing_pad: true,
                ..Default::default()
            };
            properties.landing_pad_actions = Some(landing_pad_actions(llvm, landing_pad)?);
            let pad = transfer
                .context
                .add_block(mir_function.body, label, properties);
            unwind_pads.entry(landing).or_default().push(pad);
            let state = transfer.context.add_argument(pad, Type::State);
            let result = llvm
                .instruction(landing_pad)?
                .result
                .ok_or(crate::llvm_ir::IrError::BrokenLink)?;
            let ty = transfer.value_type(llvm.value_type(result)?)?;
            let exception = transfer.context.add_argument(pad, ty.clone());
            let arbitrary = transfer.context.add_operation(
                block,
                GenericOp::Arbitrary.id(),
                OperationProperties::new(GenericProps::Arbitrary(crate::mir::generic::Arbitrary {
                    register_class: None,
                })),
            );
            let unset = transfer.context.add_result(arbitrary, ty);
            let last = transfer.context.block(block).operations().len() - 1;
            transfer.context.move_operation(arbitrary, block, last - 1);
            transfer
                .context
                .add_successor(block, pad, &[edge_values[0], unset]);
            transfer.context.add_operation(
                pad,
                GenericOp::Br.id(),
                OperationProperties::new(
                    GenericProps::from_attributes(PropsKind::Branch, Default::default())
                        .map_err(Error::Unsupported)?,
                ),
            );
            let mut passed = vec![state];
            passed.extend_from_slice(&edge_values[1..]);
            passed.push(exception);
            transfer.context.add_successor(pad, landing, &passed);
        }
    }
    if !unwind_pads.is_empty() {
        // As with successive insertions before the destination, keep each destination's pads in
        // the order its invokes were transferred.
        let pads: HashSet<MirBlock> = unwind_pads.values().flatten().copied().collect();
        let mut ordered = Vec::new();
        for &block in mir_function.blocks(transfer.context) {
            if pads.contains(&block) {
                continue;
            }
            if let Some(before) = unwind_pads.get(&block) {
                ordered.extend_from_slice(before);
            }
            ordered.push(block);
        }
        transfer.context.reorder_blocks(mir_function.body, ordered);
    }
    transfer_block_addresses(
        llvm,
        printer,
        function_id,
        &mut mir_function,
        &transfer.blocks,
        transfer.context,
    )?;
    // Only modules with descriptors have call probes.
    let mut reader = super::pseudo_probes::has_pseudo_probes(llvm)
        .then(super::pseudo_probes::CallProbes::default);
    for (&instruction, &operation) in transfer.operations.clone().iter() {
        let mut properties = instruction_properties(
            llvm,
            printer,
            instruction,
            transfer.ops[&instruction],
            &mut module.alias_fact_pool,
        )?;
        module
            .call_attribute_pool
            .intern_record(properties.generic_mut());
        if let Some(reader) = &mut reader
            && matches!(
                properties.generic(),
                GenericProps::Call(_)
                    | GenericProps::BuiltinCall(_)
                    | GenericProps::InlineAsmCall(_)
            )
        {
            properties.set_call_probe(reader.probe(llvm, instruction));
        }
        transfer
            .context
            .properties_mut::<OperationProperties>(operation)
            .expect("MIR properties")
            .set_generic(properties.into_generic());
    }
    // The successors in the order of the IR's, which the edges keep.
    let mut weighted = HashSet::default();
    for (source, probabilities) in
        llvm_branch_probabilities(llvm, function_id, Some(&mut weighted))?
    {
        let terminator = *llvm.block(source)?.instructions().last().unwrap();
        let mut probabilities: Vec<u32> = probabilities.into_iter().map(|p| p as u32).collect();
        if llvm.instruction(terminator)?.opcode == Opcode::IndirectBr {
            // The probabilities of a block it lists several times are added up.
            let targets = llvm.successors(source)?;
            let mut merged: Vec<(BlockId, u32)> = Vec::new();
            for (target, probability) in targets.into_iter().zip(probabilities) {
                match merged.iter_mut().find(|(t, _)| *t == target) {
                    Some((_, total)) => *total += probability,
                    None => merged.push((target, probability)),
                }
            }
            probabilities = merged.into_iter().map(|(_, p)| p).collect();
        }
        crate::mir::set_successor_probabilities(
            transfer.context,
            transfer.blocks[&source],
            Some(probabilities),
            weighted.contains(&source),
        );
    }
    for (&source, probes) in &options.probes {
        if let Some(&block) = transfer.blocks.get(&source) {
            transfer
                .context
                .block_properties_mut(block)
                .pseudo_probes
                .0
                .clone_from(probes);
        }
    }
    for (&source, &block) in &transfer.blocks {
        let terminator = *llvm.block(source)?.instructions().last().unwrap();
        if let Some(weight) =
            crate::llvm_analysis::branch_probability::irr_loop_header_weight(llvm, terminator)
        {
            transfer.context.block_properties_mut(block).irr_loop_weight = Some(weight);
        }
    }
    if !options.receivers.is_empty() {
        // A `__builtin_longjmp` jumps to the address of its receiver.
        for &receiver in &options.receivers {
            let label = printer
                .spelling(llvm.block(receiver)?.value)?
                .trim_start_matches('%')
                .to_string();
            transfer
                .context
                .block_properties_mut(transfer.blocks[&receiver])
                .block_address = Some(label);
        }
    }
    let receivers: Vec<MirBlock> = options
        .receivers
        .iter()
        .map(|receiver| transfer.blocks[receiver])
        .collect();
    super::returns_twice::add_abnormal_edges(
        transfer.context,
        &mir_function,
        Some(llvm),
        &layout,
        &receivers,
    )
    .map_err(Error::Unsupported)?;
    // After the instructions' properties: the merged indirectbrs are gone.
    let mut sources = Vec::new();
    for &source in llvm.function(function_id)?.blocks() {
        let terminator = *llvm.block(source)?.instructions().last().unwrap();
        if llvm.instruction(terminator)?.opcode == Opcode::IndirectBr {
            sources.push(transfer.blocks[&source]);
        }
    }
    super::indirect_dispatch::merge_indirect_branches(
        &mut function_context,
        &mir_function,
        &sources,
        &mut block_names,
        unique_name,
    );
    // Abnormal edges and merged indirect branches can also reach blocks.
    crate::mir::unreachable::remove_unreachable_blocks(&mut function_context, &mir_function);
    super::infinite_loops::end_infinite_loops(&mut function_context, &mir_function);
    mir_function
        .generic_phase
        .set(Some(super::phases::GenericPhase::Transferred));
    module.push_function(function_context, mir_function);
    Ok(())
}

/// The symbol of a type info a clause names; none for null, which catches everything.
fn clause_type_info(llvm: &LlvmModule, value: LlvmValueId) -> Result<Option<ByteString>, Error> {
    let data = llvm.value(value)?;
    match (&data.kind, data.constant()) {
        (_, Some(Constant::Null)) => Ok(None),
        (ValueKind::Global(_) | ValueKind::Function(_) | ValueKind::IndirectSymbol(_), _) => {
            Ok(Some(llvm.name(value)?.unwrap_or_default().into()))
        }
        _ => unsupported("a landingpad clause that names no global".to_string()),
    }
}

/// What a `landingpad` catches, with its type infos by their symbols, as MIR writes it:
/// `cleanup, catch @_ZTIi, catch null, filter [@_ZTIc]` (Python's `_landing_pad_actions` and
/// `format_landing_pad_actions`).
fn landing_pad_actions(llvm: &LlvmModule, landing_pad: InstructionId) -> Result<String, Error> {
    let data = llvm.instruction(landing_pad)?;
    let properties = data
        .landing_pad_properties()
        .ok_or_else(|| Error::Unsupported("landingpad without properties".into()))?;
    let mut parts = Vec::new();
    if properties.cleanup {
        parts.push("cleanup".to_string());
    }
    let text = |info: &Option<ByteString>| crate::mir_print::type_info_text(info.as_deref());
    for (clause, &operand) in properties.clauses.iter().zip(data.operands()) {
        let value = llvm
            .operand(operand)?
            .value
            .ok_or(crate::llvm_ir::IrError::BrokenLink)?;
        if clause.as_str() == "catch" {
            parts.push(format!("catch {}", text(&clause_type_info(llvm, value)?)));
            continue;
        }
        let infos = match llvm.value(value)?.constant() {
            Some(Constant::ZeroInitializer) => {
                let count = match llvm.resolve_type(llvm.value_type(value)?) {
                    Ok(LlvmType::Array { count, .. }) => *count as usize,
                    _ => 0,
                };
                vec![None; count]
            }
            Some(Constant::Aggregate(operands)) => {
                let mut infos = Vec::new();
                for &operand in operands {
                    let element = llvm
                        .operand(operand)?
                        .value
                        .ok_or(crate::llvm_ir::IrError::BrokenLink)?;
                    infos.push(clause_type_info(llvm, element)?);
                }
                infos
            }
            _ => return unsupported("a landingpad filter that is no array".to_string()),
        };
        let list: Vec<_> = infos.iter().map(text).collect();
        parts.push(format!("filter [{}]", list.join(", ")));
    }
    Ok(parts.join(", "))
}

/// A phi's inputs by predecessor block, each predecessor's in LLVM operand order.
type PhiInputs = HashMap<BlockId, Vec<OperandId>>;

/// Index each predecessor's inputs of `phi` in LLVM operand order (Python `_index_phi_inputs`).
fn index_phi_inputs(llvm: &LlvmModule, phi: InstructionId) -> Result<PhiInputs, Error> {
    let data = llvm.instruction(phi)?;
    let mut incoming: PhiInputs = HashMap::default();
    for input in data
        .phi_incomings()
        .ok_or(crate::llvm_ir::IrError::BrokenLink)?
    {
        let predecessor = llvm.operand(input.predecessor)?.value;
        if let Some(ValueKind::Block(block)) =
            predecessor.and_then(|p| llvm.value(p).ok().map(|v| v.kind))
        {
            incoming.entry(block).or_default().push(input.value);
        }
    }
    Ok(incoming)
}

fn phi_input(matches: &[OperandId], occurrence: usize) -> Result<OperandId, Error> {
    if matches.len() == 1 {
        return Ok(matches[0]);
    }
    match matches.get(occurrence) {
        Some(&value) => Ok(value),
        None => unsupported("missing incoming value for phi"),
    }
}

fn ordering_symbol(ordering: crate::llvm_ir::AtomicOrdering) -> AtomicOrdering {
    use crate::llvm_ir::AtomicOrdering as L;
    match ordering {
        L::Unordered => AtomicOrdering::Unordered,
        L::Monotonic => AtomicOrdering::Monotonic,
        L::Acquire => AtomicOrdering::Acquire,
        L::Release => AtomicOrdering::Release,
        L::AcqRel => AtomicOrdering::AcquireRelease,
        L::SeqCst => AtomicOrdering::SequentiallyConsistent,
    }
}

fn sync_scope_bytes(llvm: &LlvmModule, scope: Option<crate::llvm_ir::SyncScopeId>) -> Vec<u8> {
    scope
        .and_then(|id| llvm.sync_scope(id).ok())
        .map(<[u8]>::to_vec)
        .unwrap_or_default()
}

/// Of the metadata, what passes interpret becomes fields: `unpredictable`, `nonnull`, the pairs of
/// `!range` as `range`, and the alias facts of `!tbaa`, `!alias.scope` and `!noalias`, for the
/// records that have them.
fn metadata_fields(
    pool: &mut super::alias_metadata::AliasFactPool,
    llvm: &LlvmModule,
    instruction: InstructionId,
    kind: PropsKind,
    fields: &mut Fields,
) -> Result<super::alias_metadata::AliasFacts, Error> {
    let mut facts = super::alias_metadata::AliasFacts::default();
    let has_value_fields = matches!(
        kind,
        PropsKind::Cast
            | PropsKind::BinOp
            | PropsKind::Compare
            | PropsKind::Load
            | PropsKind::Call
            | PropsKind::BuiltinCall
            | PropsKind::InlineAsmCall
    );
    let has_unpredictable =
        has_value_fields || matches!(kind, PropsKind::Select | PropsKind::Branch);
    // LLVM's alias metadata on loads and stores (`alias_metadata`).
    let memory_access = matches!(kind, PropsKind::Load | PropsKind::Store);
    for attachment in llvm.instruction(instruction)?.metadata() {
        match attachment.kind {
            MD_UNPREDICTABLE if has_unpredictable => {
                fields
                    .0
                    .insert("unpredictable".into(), DataValue::Bool(true));
            }
            MD_NONNULL if has_value_fields => {
                fields.0.insert("nonnull".into(), DataValue::Bool(true));
            }
            MD_TBAA if memory_access => facts.tbaa = pool.tag_from_node(llvm, attachment.node),
            MD_ALIAS_SCOPE if memory_access => {
                facts.alias_scopes = pool.scopes_from_node(llvm, attachment.node)
            }
            MD_NOALIAS if memory_access => {
                facts.noalias_scopes = pool.scopes_from_node(llvm, attachment.node)
            }
            MD_RANGE if has_value_fields => {
                if let Some(pairs) = range_pairs(llvm, attachment.node) {
                    fields.set("range", pairs);
                }
            }
            _ => {}
        }
    }
    Ok(facts)
}

/// The bounds of `!range !{iN lower, iN upper, ...}`, in order.
fn range_pairs(llvm: &LlvmModule, node: crate::llvm_ir::MetadataId) -> Option<Vec<i64>> {
    use crate::llvm_ir::{IntegerConstantFold, MetadataNodeData, MetadataValue};
    let Some(MetadataNodeData::Tuple { operands }) = &llvm.metadata_node(node).ok()?.data else {
        return None;
    };
    operands
        .iter()
        .map(|operand| {
            let MetadataValue::TypedValue { operand, .. } = operand else {
                return None;
            };
            let value = llvm.operand(*operand).ok()?.value?;
            match llvm.fold_integer_constant(value).ok()? {
                IntegerConstantFold::Value(v) => {
                    use num_traits::ToPrimitive;
                    v.to_bigint().to_i64()
                }
                _ => None,
            }
        })
        .collect()
}

fn fast_math_bits(f: &crate::llvm_ir::FastMathFlags) -> u32 {
    [
        (f.reassoc, 64),
        (f.nnan, 128),
        (f.ninf, 256),
        (f.nsz, 512),
        (f.arcp, 1024),
        (f.contract, 2048),
        (f.afn, 4096),
    ]
    .into_iter()
    .filter(|(flag, _)| *flag)
    .fold(0, |bits, (_, bit)| bits | bit)
}

/// The fields of a call, invoke or callbr, and of the intrinsic or inline assembly it calls.
fn call_fields(
    llvm: &LlvmModule,
    printer: &ValuePrinter<'_>,
    instruction: InstructionId,
    op: GenericOp,
    fields: &mut Fields,
) -> Result<(), Error> {
    use calls::{PyAttribute, attributes_data};
    let data = llvm.instruction(instruction)?;
    let properties = data
        .call_properties()
        .ok_or_else(|| Error::Unsupported("call without properties".into()))?;
    let function_type = properties.function_type.map_or_else(
        || LlvmType::Function {
            result: properties.return_type,
            parameters: properties.argument_types.clone(),
            variadic: false,
        },
        |ty| llvm.ty(ty).clone(),
    );
    fields.set("function_type", llvm_type(printer, &function_type)?);
    fields.set("num_arguments", properties.argument_types.len() as i64);
    fields.set_if(
        "calling_convention",
        properties.calling_convention.number() != 0,
        || DataValue::integer(properties.calling_convention.number()),
    );
    let tail = match properties.tail_kind {
        crate::llvm_ir::TailCallKind::None => None,
        crate::llvm_ir::TailCallKind::Tail => Some("tail"),
        crate::llvm_ir::TailCallKind::MustTail => Some("musttail"),
        crate::llvm_ir::TailCallKind::NoTail => Some("notail"),
    };
    if let Some(name) = tail {
        fields.set(
            "tail_kind",
            TailCallKind::from_name(name).expect("known tail call kind"),
        );
    }
    let flags = Flags(fast_math_bits(&properties.fast_math));
    fields.set_if("flags", flags.0 != 0, || flags.to_data());
    let convert = |attributes: &[&Attribute]| -> Result<Vec<PyAttribute>, Error> {
        attributes
            .iter()
            .map(|a| PyAttribute::from_llvm(printer, a))
            .collect()
    };
    let own = convert(&llvm.call_attributes(instruction)?)?;
    fields.set_if("attributes", !own.is_empty(), || attributes_data(&own));
    let per_argument: Vec<Vec<PyAttribute>> = properties
        .argument_attributes
        .iter()
        .map(|attributes| convert(&attributes.iter().collect::<Vec<_>>()))
        .collect::<Result<_, _>>()?;
    fields.set_if(
        "argument_attributes",
        per_argument.iter().any(|a| !a.is_empty()),
        || DataValue::Tuple(per_argument.iter().map(|a| attributes_data(a)).collect()),
    );
    let returned = convert(&properties.return_attributes.iter().collect::<Vec<_>>())?;
    fields.set_if("return_attributes", !returned.is_empty(), || {
        attributes_data(&returned)
    });
    fields.set_if(
        "forwards_variadic_arguments",
        properties.forward_varargs,
        || DataValue::Bool(true),
    );
    if !properties.operand_bundles.is_empty() {
        // Positions among the operands: after the callee, which the special calls do not keep.
        let special = !matches!(op, GenericOp::Call | GenericOp::Invoke);
        let mut position = usize::from(!special) + properties.argument_types.len();
        let mut bundles = Vec::new();
        for bundle in &properties.operand_bundles {
            let end = position + bundle.input_types.len();
            bundles.push(DataValue::Constructor(
                "OperandBundle".into(),
                vec![
                    ("tag".into(), DataValue::Bytes(bundle.tag.clone())),
                    ("start".into(), DataValue::integer(position)),
                    ("end".into(), DataValue::integer(end)),
                ],
            ));
            position = end;
        }
        fields.0.insert("bundles".into(), DataValue::Tuple(bundles));
    }
    let callee = data
        .operands()
        .first()
        .and_then(|&o| llvm.operand(o).ok())
        .and_then(|o| o.value)
        .map(|v| llvm.value(v))
        .transpose()?;
    match (op, callee.map(|v| v.kind)) {
        (
            GenericOp::BuiltinCall | GenericOp::BuiltinCallBr,
            Some(ValueKind::Function(function)),
        ) => {
            let target = llvm.function(function)?;
            fields.set(
                "callee_name",
                ByteString::from(llvm.name(target.value)?.unwrap_or_default()),
            );
            let returned = convert(&target.return_attributes().iter().collect::<Vec<_>>())?;
            fields.set_if("callee_return_attributes", !returned.is_empty(), || {
                attributes_data(&returned)
            });
            let parameters: Vec<Vec<PyAttribute>> = (0..target.arguments().len())
                .map(|i| {
                    convert(
                        &target
                            .argument_attributes(i)
                            .unwrap_or(&[])
                            .iter()
                            .collect::<Vec<_>>(),
                    )
                })
                .collect::<Result<_, _>>()?;
            fields.set_if(
                "callee_argument_attributes",
                parameters.iter().any(|a| !a.is_empty()),
                || DataValue::Tuple(parameters.iter().map(|a| attributes_data(a)).collect()),
            );
        }
        (
            GenericOp::InlineAsmCall | GenericOp::InlineAsmCallBr,
            Some(ValueKind::InlineAsm(asm)),
        ) => {
            let asm = llvm.inline_asm(asm)?;
            let p = &asm.properties;
            fields.set("asm_string", p.assembly.clone());
            fields.set("constraints", p.constraints.clone());
            fields.set_if("side_effects", p.side_effects, || DataValue::Bool(true));
            fields.set_if("align_stack", p.align_stack, || DataValue::Bool(true));
            fields.set_if(
                "intel_dialect",
                p.dialect == crate::llvm_ir::AsmDialect::Intel,
                || DataValue::Bool(true),
            );
            fields.set_if("can_unwind", p.can_unwind, || DataValue::Bool(true));
        }
        _ => {}
    }
    Ok(())
}

fn instruction_properties(
    llvm: &LlvmModule,
    printer: &ValuePrinter<'_>,
    instruction: InstructionId,
    op: GenericOp,
    pool: &mut super::alias_metadata::AliasFactPool,
) -> Result<OperationProperties, Error> {
    let data = llvm.instruction(instruction)?;
    let flags = data.small_data().map_or(Flags(0), |data| flags_of(&data));
    let mut fields = Fields::default();
    let none = |fields: &mut Fields| fields.set_if("flags", flags.0 != 0, || flags.to_data());
    match op.info().props {
        PropsKind::Plain | PropsKind::Branch => {}
        PropsKind::FNeg | PropsKind::BinOp | PropsKind::Cast => none(&mut fields),
        PropsKind::Select => {
            none(&mut fields);
            // For the branch a select may become, while its LLVM condition is at hand.
            if let Some(probabilities) = select_probabilities(llvm, instruction) {
                fields.0.insert(
                    "probabilities".into(),
                    DataValue::Tuple(
                        probabilities
                            .iter()
                            .map(|&p| DataValue::integer(p))
                            .collect(),
                    ),
                );
            }
            // The probabilities are the select's own `!prof` weights, not the heuristics'.
            let weights =
                crate::llvm_analysis::branch_probability::branch_weights(llvm, instruction);
            if weights.is_some_and(|w| w.len() == 2) {
                fields.0.insert("profiled".into(), DataValue::Bool(true));
            }
        }
        PropsKind::Compare => {
            none(&mut fields);
            let predicate = match data.opcode {
                Opcode::ICmp => data.icmp_predicate().map(|p| p.as_str()),
                _ => data.fcmp_predicate().map(|p| p.as_str()),
            }
            .ok_or_else(|| Error::Unsupported("comparison without predicate".into()))?;
            let predicate = match predicate {
                "true" => "fcmp_true",
                "false" => "fcmp_false",
                other => other,
            };
            let predicate = Predicate::from_name(predicate)
                .ok_or_else(|| Error::Unsupported(format!("predicate {predicate}")))?;
            fields.set("pred", predicate);
        }
        PropsKind::Alloca => {
            let properties = data
                .alloca_properties()
                .ok_or_else(|| Error::Unsupported("alloca without properties".into()))?;
            fields.set(
                "allocated_type",
                llvm_type(printer, llvm.ty(properties.allocated_type))?,
            );
            fields.set_if(
                "align",
                properties.alignment.is_some_and(|a| a != 0),
                || DataValue::integer(properties.alignment.unwrap_or(0)),
            );
            fields.set_if("inalloca", properties.inalloca, || DataValue::Bool(true));
            fields.set_if("swifterror", properties.swifterror, || {
                DataValue::Bool(true)
            });
        }
        PropsKind::Gep => {
            let properties = data
                .gep_properties()
                .ok_or_else(|| Error::Unsupported("gep without properties".into()))?;
            fields.set(
                "source_element_type",
                llvm_type(printer, llvm.ty(properties.source_element_type))?,
            );
            fields.set_if("inbounds", properties.inbounds, || DataValue::Bool(true));
            fields.set_if("nusw", properties.nusw, || DataValue::Bool(true));
            fields.set_if("nuw", properties.nuw, || DataValue::Bool(true));
        }
        PropsKind::Load | PropsKind::Store => {
            let memory = data
                .memory_properties()
                .ok_or_else(|| Error::Unsupported("memory access without properties".into()))?;
            fields.set_if("align", memory.alignment.is_some_and(|a| a != 0), || {
                DataValue::integer(memory.alignment.unwrap_or(0))
            });
            fields.set_if("volatile", memory.volatile, || DataValue::Bool(true));
            if let Some(atomic) = memory.atomic {
                fields.set("ordering", ordering_symbol(atomic.ordering));
                fields.set_if("sync_scope", atomic.sync_scope.is_some(), || {
                    DataValue::Bytes(sync_scope_bytes(llvm, atomic.sync_scope))
                });
                fields.set_if("elementwise", atomic.elementwise, || DataValue::Bool(true));
            }
        }
        PropsKind::Indices => {
            let indices = data
                .aggregate_indices()
                .ok_or_else(|| Error::Unsupported("aggregate access without indices".into()))?;
            fields.set(
                "indices",
                indices.iter().map(|&i| i as i64).collect::<Vec<i64>>(),
            );
        }
        PropsKind::CatchSwitch => {
            let properties = data
                .catch_switch_properties()
                .ok_or_else(|| Error::Unsupported("catchswitch without properties".into()))?;
            fields.set_if("unwinds_to_caller", properties.unwind_to_caller, || {
                DataValue::Bool(true)
            });
        }
        PropsKind::Fence => {
            let fence = data
                .fence_properties()
                .ok_or_else(|| Error::Unsupported("fence without properties".into()))?;
            fields.set("ordering", ordering_symbol(fence.ordering));
            fields.set_if("sync_scope", fence.sync_scope.is_some(), || {
                DataValue::Bytes(sync_scope_bytes(llvm, fence.sync_scope))
            });
        }
        PropsKind::AtomicCmpXchg => {
            let p = data
                .cmpxchg_properties()
                .ok_or_else(|| Error::Unsupported("cmpxchg without properties".into()))?;
            fields.set_if("align", p.alignment.is_some_and(|a| a != 0), || {
                DataValue::integer(p.alignment.unwrap_or(0))
            });
            fields.set_if("volatile", p.volatile, || DataValue::Bool(true));
            fields.set_if("sync_scope", p.sync_scope.is_some(), || {
                DataValue::Bytes(sync_scope_bytes(llvm, p.sync_scope))
            });
            fields.set("success_ordering", ordering_symbol(p.success));
            fields.set("failure_ordering", ordering_symbol(p.failure));
            fields.set_if("weak", p.weak, || DataValue::Bool(true));
        }
        PropsKind::AtomicRmw => {
            let p = data
                .atomic_rmw_properties()
                .ok_or_else(|| Error::Unsupported("atomicrmw without properties".into()))?;
            fields.set_if("align", p.alignment.is_some_and(|a| a != 0), || {
                DataValue::integer(p.alignment.unwrap_or(0))
            });
            fields.set_if("volatile", p.volatile, || DataValue::Bool(true));
            fields.set_if("sync_scope", p.atomic.sync_scope.is_some(), || {
                DataValue::Bytes(sync_scope_bytes(llvm, p.atomic.sync_scope))
            });
            fields.set("operation", p.operation.as_str().to_string());
            fields.set("ordering", ordering_symbol(p.atomic.ordering));
            fields.set_if("elementwise", p.atomic.elementwise, || {
                DataValue::Bool(true)
            });
        }
        PropsKind::Call | PropsKind::BuiltinCall | PropsKind::InlineAsmCall => {
            call_fields(llvm, printer, instruction, op, &mut fields)?;
        }
        other => return unsupported(format!("properties of {other:?}")),
    }
    let facts = metadata_fields(pool, llvm, instruction, op.info().props, &mut fields)?;
    let mut generic =
        GenericProps::from_attributes(op.info().props, fields.0).map_err(Error::Unsupported)?;
    facts.apply(&mut generic);
    Ok(OperationProperties::new(generic))
}

/// Record the labels a `blockaddress` names, and mark the blocks an `indirectbr` lands in with
/// theirs.
fn transfer_block_addresses(
    llvm: &LlvmModule,
    printer: &ValuePrinter<'_>,
    function_id: FunctionId,
    function: &mut MIFunction,
    blocks: &HashMap<BlockId, MirBlock>,
    context: &mut Context,
) -> Result<(), Error> {
    let layout = llvm.function(function_id)?.blocks().to_vec();
    let is_taken = |block: BlockId| -> Result<bool, Error> {
        for operand in llvm.uses(llvm.block(block)?.value)? {
            if let crate::llvm_ir::OperandOwner::Constant(user) = llvm.operand(operand)?.owner
                && matches!(
                    llvm.value(user)?.constant(),
                    Some(crate::llvm_ir::Constant::BlockAddress(_))
                )
            {
                return Ok(true);
            }
        }
        Ok(false)
    };
    let mut taken = Vec::new();
    for &block in &layout {
        if is_taken(block)? {
            taken.push(block);
        }
    }
    if taken.is_empty() {
        return Ok(());
    }
    let label = |block: BlockId| -> Result<String, Error> {
        Ok(printer
            .spelling(llvm.block(block)?.value)?
            .trim_start_matches('%')
            .to_string())
    };
    function.block_addresses = taken.iter().map(|&b| label(b)).collect::<Result<_, _>>()?;
    for &source in &layout {
        let terminator = *llvm.block(source)?.instructions().last().unwrap();
        if llvm.instruction(terminator)?.opcode != Opcode::IndirectBr {
            continue;
        }
        let mut destinations = llvm.successors(source)?;
        let mut seen = HashSet::default();
        destinations.retain(|d| seen.insert(*d));
        for destination in destinations {
            if taken.contains(&destination) {
                context
                    .block_properties_mut(blocks[&destination])
                    .block_address = Some(label(destination)?);
            }
        }
    }
    Ok(())
}

/// The globals that LLVM definitions refer to, themselves included: what their MIR will
/// refer to once they are transferred, for a driver that writes the data before it compiles
/// them.
pub fn llvm_references(
    llvm: &LlvmModule,
    functions: &[FunctionId],
) -> Result<Vec<LlvmValueId>, Error> {
    fn collect(
        llvm: &LlvmModule,
        value: LlvmValueId,
        seen: &mut HashSet<LlvmValueId>,
        roots: &mut Vec<LlvmValueId>,
    ) -> Result<(), Error> {
        let data = llvm.value(value)?;
        match data.kind {
            ValueKind::Function(_) | ValueKind::Global(_) | ValueKind::IndirectSymbol(_)
                if seen.insert(value) =>
            {
                roots.push(value);
            }
            ValueKind::Constant if seen.insert(value) => {
                if let Some(constant) = data.constant() {
                    for &operand in constant.operands() {
                        if let Some(inner) = llvm.operand(operand)?.value {
                            collect(llvm, inner, seen, roots)?;
                        }
                    }
                }
            }
            _ => {}
        }
        Ok(())
    }
    let mut roots = Vec::new();
    let mut seen = HashSet::default();
    for &function_id in functions {
        let function = llvm.function(function_id)?;
        roots.push(function.value);
        seen.insert(function.value);
        for data in function.data() {
            if let Some(value) = llvm.operand(data.operand)?.value {
                collect(llvm, value, &mut seen, &mut roots)?;
            }
        }
        for &block in function.blocks() {
            for &instruction in llvm.block(block)?.instructions() {
                for &operand in llvm.instruction(instruction)?.operands() {
                    if let Some(value) = llvm.operand(operand)?.value {
                        collect(llvm, value, &mut seen, &mut roots)?;
                    }
                }
            }
        }
    }
    Ok(roots)
}
