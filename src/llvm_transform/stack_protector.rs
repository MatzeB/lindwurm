//! The stack protector (Python's `llvm_transform/stack_protector.py`): the function attribute
//! `ssp`, `sspstrong` or `sspreq` asks to protect (clang's `-fstack-protector`, `-strong` and
//! `-all`) checks a guard value next to the return address before it returns.
//!
//! [`protect_stack`] is LLVM's StackProtector pass on LLVM IR. Where
//! [`requires_stack_protector`] says so, the entry block stores the guard into a slot of its
//! own,
//!
//! ```text
//! %StackGuardSlot = alloca ptr
//! %StackGuard = load volatile ptr, ptr addrspace(257) inttoptr (i64 40 to ...)
//! call void @llvm.stackprotector(ptr %StackGuard, ptr %StackGuardSlot)
//! ```
//!
//! and each return, `musttail` or `tail` call in front of a return, and `noreturn` call that may
//! throw compares the guard with the slot first, calling `__stack_chk_fail` on a difference.
//! The target says where the guard is ([`StackGuard`]). Selection turns the
//! `llvm.stackprotector` call into the store and marks its slot, which frame layout puts above
//! every other local, below the saved registers (`StackObject::protector`). Both loads are
//! volatile, so nothing keeps the guard in a register or forwards the stored value.
//!
//! A `tail` call may not read the caller's allocas, so its check comes before it and it stays a
//! tail call. Not done are LLVM's layout of arrays nearest the slot and any special handling of
//! `returns_twice` calls.
use crate::bytes::ByteStrExt;
use crate::hash::HashSet;
use crate::llvm_ir::decompose_gep;
use crate::llvm_ir::{
    Attribute, AttributeKind, BlockId, CallProperties, Constant, DataLayout, FunctionId,
    IcmpPredicate, IcmpProperties, InstructionData, InstructionId, MemoryProperties, Module,
    Opcode, OperandOwner, TailCallKind, Type, TypeRef, TypeTable, ValueId, ValueKind, ValueName,
};

pub const STACK_CHECK_FAIL: &str = "__stack_chk_fail";

/// LLVM's default `stack-protector-buffer-size`.
pub const DEFAULT_BUFFER_SIZE: u64 = 8;

/// LLVM's BranchProbabilityInfo::getBranchProbStackProtector(): the check fails one time in
/// 2**20.
const LIKELY_WEIGHT: u64 = (1 << 20) - 1;
const UNLIKELY_WEIGHT: u64 = 1;

/// Where the guard value is: at `offset` in the segment of `address_space` (256 %gs, 257 %fs),
/// or, without one, in the global variable `symbol`.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct StackGuard {
    pub address_space: Option<u32>,
    pub offset: u64,
    pub symbol: String,
}

impl Default for StackGuard {
    fn default() -> Self {
        Self {
            address_space: None,
            offset: 0,
            symbol: "__stack_chk_guard".into(),
        }
    }
}

type Result<T> = std::result::Result<T, String>;

fn ir<T>(result: std::result::Result<T, crate::llvm_ir::IrError>) -> Result<T> {
    result.map_err(|error| error.to_string())
}

/// The names of an attribute list: the kind of a built-in attribute, the key of a string one.
fn attribute_names<'a>(attributes: impl IntoIterator<Item = &'a Attribute>) -> Vec<String> {
    attributes
        .into_iter()
        .map(|attribute| match attribute {
            // Matched against known names, which a name that is no UTF-8 is none of.
            Attribute::String { name, .. } => crate::bytes::ByteStrExt::to_text(name.as_slice()),
            other => other.kind().map(|k| k.to_string()).unwrap_or_default(),
        })
        .collect()
}

/// `sspreq`, `sspstrong` or `ssp`, the strongest the function asks for, or None.
pub fn protection_level(module: &Module, function: FunctionId) -> Result<Option<&'static str>> {
    let names: HashSet<String> = ir(module.function_attributes(function))?
        .into_iter()
        .filter(|attribute| !matches!(attribute, Attribute::String { .. }))
        .map(|attribute| attribute_names([attribute]).remove(0))
        .collect();
    if names.contains("nossp") {
        return Ok(None);
    }
    Ok(["sspreq", "sspstrong", "ssp"]
        .into_iter()
        .find(|level| names.contains(*level)))
}

/// `"stack-protector-buffer-size"`: the bytes from which `ssp` protects a character array.
pub fn buffer_size(module: &Module, function: FunctionId) -> Result<u64> {
    for attribute in ir(module.function_attributes(function))? {
        if let Attribute::String {
            name,
            value: Some(value),
        } = attribute
            && name == b"stack-protector-buffer-size"
        {
            if !value.is_empty() && value.iter().all(|b| b.is_ascii_digit()) {
                // Python's int() has no upper bound.
                return Ok(value.parse_ascii().unwrap_or(u64::MAX));
            }
            let name = module.name(module.function(function).map_err(|e| e.to_string())?.value);
            return Err(format!(
                "@{}: invalid stack-protector-buffer-size \"{}\"",
                name.ok().flatten().unwrap_or_default().escaped(),
                value.escaped()
            ));
        }
    }
    Ok(DEFAULT_BUFFER_SIZE)
}

/// The integer of a constant, as Python's `ConstantInt.value`.
fn constant_integer(module: &Module, value: ValueId) -> Option<num_bigint::BigInt> {
    match module.value(value).ok()?.constant() {
        Some(Constant::Integer(integer)) => Some(integer.to_bigint()),
        Some(Constant::Bool(flag)) => Some(num_bigint::BigInt::from(u8::from(*flag))),
        _ => None,
    }
}

/// As LLVM's `StackProtector::requiresStackProtector()`: `sspreq` always; `ssp` for an alloca
/// of a size known only at run time, an array of `stack-protector-buffer-size` bytes or more
/// counted out by the alloca, or a character array (also in a struct) of that size;
/// `sspstrong` also for smaller arrays of any type and for allocas whose address is taken.
pub fn requires_stack_protector(
    module: &Module,
    function: FunctionId,
    layout: &DataLayout,
    darwin: bool,
) -> Result<bool> {
    let Some(level) = protection_level(module, function)? else {
        return Ok(false);
    };
    if level == "sspreq" {
        return Ok(true);
    }
    let strong = level == "sspstrong";
    let size = buffer_size(module, function)?;
    for &block in ir(module.function(function))?.blocks() {
        for &id in ir(module.block(block))?.instructions() {
            let instruction = ir(module.instruction(id))?;
            if instruction.opcode != Opcode::Alloca {
                continue;
            }
            // Without a count operand, the count is 1.
            let count = match instruction.operands().first() {
                Some(&operand) => Some(
                    ir(module.operand(operand))?
                        .value
                        .ok_or("an alloca without its count")?,
                ),
                None => None,
            };
            let value = match count {
                Some(count) => match constant_integer(module, count) {
                    Some(value) => value,
                    None => return Ok(true),
                },
                None => num_bigint::BigInt::from(1),
            };
            if let Some(count) = count
                && value != num_bigint::BigInt::from(1)
            {
                // An array allocation; LLVM reads the count as unsigned.
                let Type::Integer(bits) = *module.ty(ir(module.value(count))?.ty) else {
                    return Err("an alloca counts an integer".into());
                };
                let modulus = num_bigint::BigInt::from(1) << bits;
                let elements = ((value % &modulus) + &modulus) % &modulus;
                if elements >= num_bigint::BigInt::from(size) || strong {
                    return Ok(true);
                }
            }
            let allocated = module.ty(instruction
                .alloca_properties()
                .ok_or("an alloca without its record")?
                .allocated_type);
            if protectable_array(module, allocated, layout, size, strong, darwin)? {
                return Ok(true);
            }
            if strong {
                let alloc_size = layout
                    .alloc_size(module.types(), allocated)
                    .map_err(|e| e.to_string())?;
                let result = instruction.result.ok_or("an alloca without its result")?;
                if address_taken(
                    module,
                    result,
                    i128::from(alloc_size),
                    &mut HashSet::default(),
                )? {
                    return Ok(true);
                }
            }
        }
    }
    Ok(false)
}

/// LLVM's `ContainsProtectableArray()` for `ssp`. Darwin also counts large non-character
/// arrays outside structs.
fn protectable_array(
    module: &Module,
    ty: &Type,
    layout: &DataLayout,
    size: u64,
    strong: bool,
    darwin: bool,
) -> Result<bool> {
    let ty = match ty {
        Type::Named(_) | Type::Identified(_) => match module.resolve_type(ty) {
            Ok(resolved) => resolved,
            // An opaque struct has no members.
            Err(_) => return Ok(false),
        },
        other => other,
    };
    match ty {
        Type::Array { element, .. } => {
            if !darwin && !matches!(module.ty(*element), Type::Integer(8)) {
                return Ok(strong);
            }
            Ok(strong
                || layout
                    .alloc_size(module.types(), ty)
                    .map_err(|e| e.to_string())?
                    >= size)
        }
        Type::Struct { fields, .. } => {
            for field in fields {
                if protectable_array(module, module.ty(*field), layout, size, strong, false)? {
                    return Ok(true);
                }
            }
            Ok(false)
        }
        _ => Ok(false),
    }
}

/// Python's legacy `Type.size_bytes()`, 0 where it has none.
fn python_size_bytes(types: &TypeTable, ty: &Type) -> i128 {
    match ty {
        Type::Integer(bits) | Type::Byte(bits) => (i128::from(*bits) + 7) / 8,
        Type::Pointer { .. } => 8,
        Type::Array { count, element } => {
            i128::from(*count) * python_size_bytes(types, &types[*element])
        }
        Type::Half | Type::BFloat => 2,
        Type::Float => 4,
        Type::Double => 8,
        Type::X86Fp80 | Type::Fp128 | Type::PpcFp128 => 16,
        _ => 0,
    }
}

/// As LLVM's `HasAddressTaken()`: whether an alloca's address `value`, with `size` bytes from it
/// inside the alloca, escapes or reaches an access that may leave the alloca.
fn address_taken(
    module: &Module,
    value: ValueId,
    size: i128,
    visited: &mut HashSet<ValueId>,
) -> Result<bool> {
    for use_id in ir(module.uses(value))? {
        let operand = ir(module.operand(use_id))?;
        let OperandOwner::Instruction(user) = operand.owner else {
            continue;
        };
        let index = operand.index;
        let instruction = ir(module.instruction(user))?;
        let result_type = |module: &Module| -> Result<TypeRef> {
            let result = instruction
                .result
                .ok_or("an instruction without its result")?;
            Ok(ir(module.value(result))?.ty)
        };
        match instruction.opcode {
            Opcode::Store => {
                if index == 0 {
                    return Ok(true);
                }
                let stored = ir(module.operand(instruction.operands()[0]))?
                    .value
                    .ok_or("a store without its value")?;
                if python_size_bytes(module.types(), module.ty(ir(module.value(stored))?.ty)) > size
                {
                    return Ok(true);
                }
            }
            Opcode::Load => {
                if python_size_bytes(module.types(), module.ty(result_type(module)?)) > size {
                    return Ok(true);
                }
            }
            Opcode::CmpXchg | Opcode::AtomicRmw => {
                if index != 0 {
                    return Ok(true);
                }
            }
            opcode if opcode.is_call_like() => {
                if !ignored_call(module, user)? {
                    return Ok(true);
                }
            }
            Opcode::GetElementPtr => {
                let offset = constant_offset(module, user);
                let Some(offset) = offset.filter(|&offset| 0 <= offset && offset <= size) else {
                    return Ok(true);
                };
                let result = instruction.result.ok_or("a GEP without its result")?;
                if address_taken(module, result, size - offset, visited)? {
                    return Ok(true);
                }
            }
            Opcode::BitCast | Opcode::AddrSpaceCast | Opcode::Select => {
                let result = instruction.result.ok_or("a cast without its result")?;
                if address_taken(module, result, size, visited)? {
                    return Ok(true);
                }
            }
            Opcode::Phi => {
                let result = instruction.result.ok_or("a phi without its result")?;
                if visited.insert(result) && address_taken(module, result, size, visited)? {
                    return Ok(true);
                }
            }
            // Any other instruction that takes an address, `ptradd`, `ptrtoint` and comparisons
            // included, as LLVM's conservative default.
            _ => return Ok(true),
        }
    }
    Ok(false)
}

/// Lifetime markers, which LLVM's analysis passes over.
fn ignored_call(module: &Module, call: InstructionId) -> Result<bool> {
    let Some(function) = ir(module.called_function(call))? else {
        return Ok(false);
    };
    let name = ir(module.name(ir(module.function(function))?.value))?.unwrap_or_default();
    Ok(name.starts_with(b"llvm.lifetime.") || name.starts_with(b"llvm.dbg."))
}

fn constant_offset(module: &Module, gep: InstructionId) -> Option<i128> {
    let offset = decompose_gep(module, gep, &DataLayout::for_module(module)).ok()?;
    if !offset.terms.is_empty() {
        return None;
    }
    i128::try_from(offset.constant.to_bigint()).ok()
}

/// Names unused in a function: `base`, then `base1`, `base2`, ..., as Python's `Namer`.
pub(crate) struct Namer {
    names: HashSet<Vec<u8>>,
    serials: crate::hash::HashMap<Vec<u8>, u64>,
}

impl Namer {
    pub(crate) fn new(module: &Module, function: FunctionId) -> Result<Self> {
        let data = ir(module.function(function))?;
        let mut values = data.arguments().to_vec();
        for &block in data.blocks() {
            let block = ir(module.block(block))?;
            values.push(block.value);
            for &instruction in block.instructions() {
                values.extend(ir(module.instruction(instruction))?.result);
            }
        }
        let mut names = HashSet::default();
        for value in values {
            if let Some(ValueName::Named(name)) = ir(module.value_name(value))? {
                names.insert(name.clone());
            }
        }
        Ok(Self {
            names,
            serials: Default::default(),
        })
    }

    pub(crate) fn name(&mut self, base: impl AsRef<[u8]>) -> ValueName {
        let base = base.as_ref();
        let mut name = base.to_vec();
        let mut serial = self.serials.get(base).copied().unwrap_or(0);
        while self.names.contains(&name) {
            serial += 1;
            name = [base, serial.to_string().as_bytes()].concat();
        }
        self.serials.insert(base.to_vec(), serial);
        self.names.insert(name.clone());
        ValueName::Named(name)
    }
}

/// Insert the stack protector where [`requires_stack_protector`] says so; whether it did.
pub fn protect_stack(
    module: &mut Module,
    function: FunctionId,
    guard: &StackGuard,
    darwin: bool,
) -> Result<bool> {
    let blocks = ir(module.function(function))?.blocks().to_vec();
    if blocks.is_empty() {
        return Ok(false);
    }
    // The module's own layout, which knows its named types: the target layout alone cannot size
    // a struct.
    let layout = DataLayout::for_module(module);
    if !requires_stack_protector(module, function, &layout, darwin)? {
        return Ok(false);
    }
    let mut namer = Namer::new(module, function)?;
    let pointer = TypeRef::PTR;
    let first = ir(module.block(blocks[0]))?.instructions()[0];
    let slot_name = namer.name("StackGuardSlot");
    let slot = ir(module.insert_instruction_with_operands_before(
        first,
        Opcode::Alloca,
        Some((pointer, Some(slot_name))),
        InstructionData::Alloca(Some(crate::llvm_ir::AllocaProperties {
            allocated_type: pointer,
            inalloca: false,
            swifterror: false,
            alignment: Some(8),
            address_space: 0,
        })),
        &[],
    ))?;
    let slot = ir(module.instruction(slot))?.result.expect("the slot");
    let guard_name = namer.name("StackGuard");
    let value = load_guard(module, guard, first, guard_name)?;
    let protector = declaration(module, "llvm.stackprotector", &[pointer, pointer], &[])?;
    let callee = ir(module.function(protector))?.value;
    let properties = CallProperties::new(TypeRef::VOID, vec![pointer, pointer]);
    ir(module.insert_instruction_with_operands_before(
        first,
        Opcode::Call,
        None,
        InstructionData::Call(Some(properties)),
        &[callee, value, slot],
    ))?;
    let mut failure: Option<BlockId> = None;
    for block in blocks {
        let Some(location) = check_location(module, block)? else {
            continue;
        };
        let failure = match failure {
            Some(failure) => failure,
            None => *failure.insert(failure_block(module, function, &mut namer)?),
        };
        insert_check(module, location, slot, guard, failure, &mut namer)?;
    }
    if let Some(failure) = failure {
        // Behind every other block, as LLVM puts it.
        ir(module.move_block_to_end(failure))?;
    }
    Ok(true)
}

/// What the check goes in front of: the return, or a `musttail` or `tail` call that returns
/// right after it, or a `noreturn` call that may throw, whose unwinding skips the returns'
/// checks.
fn check_location(module: &Module, block: BlockId) -> Result<Option<InstructionId>> {
    let instructions = ir(module.block(block))?.instructions().to_vec();
    let Some(&terminator) = instructions.last() else {
        return Ok(None);
    };
    let ret = ir(module.instruction(terminator))?;
    if ret.opcode == Opcode::Ret {
        if instructions.len() >= 2 {
            let call = instructions[instructions.len() - 2];
            let data = ir(module.instruction(call))?;
            if data.opcode == Opcode::Call
                && data.call_properties().is_some_and(|properties| {
                    matches!(
                        properties.tail_kind,
                        TailCallKind::Tail | TailCallKind::MustTail
                    )
                })
            {
                let returned = match ret.operands().first() {
                    None => None,
                    Some(&operand) => ir(module.operand(operand))?.value,
                };
                if ret.operands().is_empty() || returned == data.result {
                    return Ok(Some(call));
                }
            }
        }
        return Ok(Some(terminator));
    }
    for id in instructions {
        let instruction = ir(module.instruction(id))?;
        if instruction.opcode.is_call_like() && may_throw_without_return(module, id)? {
            return Ok(Some(id));
        }
    }
    Ok(None)
}

fn may_throw_without_return(module: &Module, call: InstructionId) -> Result<bool> {
    let mut names = attribute_names(ir(module.call_attributes(call))?);
    if let Some(function) = ir(module.called_function(call))? {
        names.extend(attribute_names(ir(module.function_attributes(function))?));
    }
    Ok(names.iter().any(|n| n == "noreturn") && !names.iter().any(|n| n == "nounwind"))
}

/// A volatile load of the guard, in front of `anchor`, or at the end of its block if `anchor` is
/// None.
fn load_guard(
    module: &mut Module,
    guard: &StackGuard,
    anchor: InstructionId,
    name: ValueName,
) -> Result<ValueId> {
    let pointer = TypeRef::PTR;
    let address = match guard.address_space {
        Some(space) => {
            let offset = ir(module.add_integer_constant(Type::Integer(64), guard.offset))?;
            ir(module.add_cast_constant(
                Type::Pointer {
                    address_space: space,
                },
                Opcode::IntToPtr,
                offset,
            ))?
        }
        None => match module.named_global(guard.symbol.as_bytes()) {
            Some(existing) => existing,
            None => {
                let global =
                    ir(module.add_global_declaration(guard.symbol.as_str(), pointer, false))?;
                ir(module.global(global))?.value
            }
        },
    };
    let load = ir(module.insert_instruction_with_operands_before(
        anchor,
        Opcode::Load,
        Some((pointer, Some(name))),
        InstructionData::Memory(MemoryProperties {
            volatile: true,
            alignment: Some(8),
            atomic: None,
        }),
        &[address],
    ))?;
    Ok(ir(module.instruction(load))?.result.expect("the load"))
}

/// The declaration of `name` with no result and `parameters`, made with `attributes` (an
/// intrinsic's own) where there is none.
fn declaration(
    module: &mut Module,
    name: &str,
    parameters: &[TypeRef],
    attributes: &[Attribute],
) -> Result<FunctionId> {
    if let Some(existing) = module.named_global(name.as_bytes()) {
        let ValueKind::Function(function) = ir(module.value(existing))?.kind else {
            return Err(format!("@{name} is declared as a variable"));
        };
        let data = ir(module.function(function))?;
        let types: Vec<TypeRef> = data
            .arguments()
            .iter()
            .map(|&argument| module.value(argument).map(|v| v.ty))
            .collect::<std::result::Result<_, _>>()
            .map_err(|e| e.to_string())?;
        if data.return_type != TypeRef::VOID || data.variadic || types != parameters {
            return Err(format!("@{name} is declared with another type"));
        }
        return Ok(function);
    }
    let function = ir(module.add_function_signature(name, TypeRef::VOID, false, true))?;
    for parameter in parameters {
        ir(module.add_argument(function, *parameter, None))?;
    }
    if name.starts_with("llvm.") {
        ir(module.reset_intrinsic_attributes(function))?;
    } else {
        ir(module.set_function_attributes(function, attributes.to_vec()))?;
    }
    Ok(function)
}

/// `call void @__stack_chk_fail()` and `unreachable`.
fn failure_block(module: &mut Module, function: FunctionId, namer: &mut Namer) -> Result<BlockId> {
    let block = ir(module.append_block(function, Some(namer.name("CallStackCheckFailBlk"))))?;
    let noreturn = vec![
        Attribute::Flag(AttributeKind::NoReturn),
        Attribute::Flag(AttributeKind::NoUnwind),
    ];
    let fail = declaration(module, STACK_CHECK_FAIL, &[], &noreturn)?;
    let callee = ir(module.function(fail))?.value;
    let mut properties = CallProperties::new(TypeRef::VOID, vec![]);
    properties.attributes = noreturn;
    ir(module.append_instruction_with_operands(
        block,
        Opcode::Call,
        None,
        InstructionData::Call(Some(properties)),
        &[callee],
    ))?;
    ir(module.append_instruction_with_operands(
        block,
        Opcode::Unreachable,
        None,
        InstructionData::Plain,
        &[],
    ))?;
    Ok(block)
}

/// Split the block of `location` in front of it and compare there.
fn insert_check(
    module: &mut Module,
    location: InstructionId,
    slot: ValueId,
    guard: &StackGuard,
    failure: BlockId,
    namer: &mut Namer,
) -> Result<()> {
    let rest_name = namer.name("SP_return");
    let rest = ir(module.split_block_before(location, Some(rest_name)))?;
    // The split ends the block in a branch to `rest`, which the check replaces.
    let source = previous_block(module, rest)?;
    let old_branch = *ir(module.block(source))?
        .instructions()
        .last()
        .expect("the split's branch");
    let guard_name = namer.name("Guard");
    let expected = load_guard(module, guard, old_branch, guard_name)?;
    let stored_name = namer.name("StackGuardSlotValue");
    let stored = ir(module.insert_instruction_with_operands_before(
        old_branch,
        Opcode::Load,
        Some((TypeRef::PTR, Some(stored_name))),
        InstructionData::Memory(MemoryProperties {
            volatile: true,
            alignment: Some(8),
            atomic: None,
        }),
        &[slot],
    ))?;
    let stored = ir(module.instruction(stored))?.result.expect("the load");
    let same_name = namer.name("SSPCheck");
    let same = ir(module.insert_instruction_with_operands_before(
        old_branch,
        Opcode::ICmp,
        Some((TypeRef::I1, Some(same_name))),
        InstructionData::IntegerCompare(Some(IcmpProperties {
            predicate: IcmpPredicate::Eq,
            samesign: false,
        })),
        &[expected, stored],
    ))?;
    let same = ir(module.instruction(same))?
        .result
        .expect("the comparison");
    ir(module.erase_instruction(old_branch))?;
    let rest_value = ir(module.block(rest))?.value;
    let failure_value = ir(module.block(failure))?.value;
    let branch = ir(module.append_instruction_with_operands(
        source,
        Opcode::Br,
        None,
        InstructionData::Plain,
        &[same, rest_value, failure_value],
    ))?;
    let weights = [
        ir(module.add_integer_constant(Type::Integer(32), LIKELY_WEIGHT))?,
        ir(module.add_integer_constant(Type::Integer(32), UNLIKELY_WEIGHT))?,
    ];
    ir(module.set_instruction_branch_weights(branch, Some(&weights)))?;
    Ok(())
}

/// The block in front of `block` in its function's order.
fn previous_block(module: &Module, block: BlockId) -> Result<BlockId> {
    let function = ir(module.block(block))?.parent;
    let blocks = ir(module.function(function))?.blocks();
    let index = blocks
        .iter()
        .position(|&b| b == block)
        .ok_or("a block outside its function")?;
    Ok(blocks[index - 1])
}

#[cfg(test)]
mod tests {
    use super::*;

    const SOURCE: &str = r#"
target triple = "x86_64-unknown-linux-gnu"
declare void @use(ptr)
define void @scalar() sspstrong {
entry:
  %s = alloca i32, align 4
  store volatile i32 1, ptr %s, align 4
  ret void
}
define void @taken() sspstrong {
entry:
  %s = alloca i32, align 4
  call void @use(ptr %s)
  ret void
}
define void @small() ssp "stack-protector-buffer-size"="8" {
entry:
  %buf = alloca [7 x i8], align 1
  call void @use(ptr %buf)
  ret void
}
define void @large() ssp "stack-protector-buffer-size"="8" {
entry:
  %buf = alloca [8 x i8], align 1
  call void @use(ptr %buf)
  ret void
}
define void @required() sspreq {
entry:
  ret void
}
define void @none() {
entry:
  %buf = alloca [64 x i8], align 1
  call void @use(ptr %buf)
  ret void
}
"#;

    #[test]
    fn darwin_counts_non_character_arrays_only_outside_structs() {
        for (ty, expected) in [
            ("[2 x i32]", true),
            ("[1 x i32]", false),
            ("{ [2 x i32] }", false),
        ] {
            let module = crate::llvm_parse::parse_module(format!(
                "define void @f() ssp {{\n  %buf = alloca {ty}\n  ret void\n}}"
            ))
            .unwrap();
            let (id, _) = module.functions().next().unwrap();
            let layout = module.data_layout().clone();
            assert!(!requires_stack_protector(&module, id, &layout, false).unwrap());
            assert_eq!(
                requires_stack_protector(&module, id, &layout, true).unwrap(),
                expected
            );
        }
    }

    #[test]
    fn requirements() {
        let module = crate::llvm_parse::parse_module(SOURCE).unwrap();
        let layout = module.data_layout().clone();
        let required: Vec<(String, bool)> = module
            .functions()
            .filter(|(_, f)| !f.declaration)
            .map(|(id, f)| {
                (
                    module.name_str(f.value).unwrap().unwrap().to_string(),
                    requires_stack_protector(&module, id, &layout, false).unwrap(),
                )
            })
            .collect();
        let expected = [
            ("scalar", false),
            ("taken", true),
            ("small", false),
            ("large", true),
            ("required", true),
            ("none", false),
        ];
        assert_eq!(
            required,
            expected
                .iter()
                .map(|&(name, r)| (name.to_string(), r))
                .collect::<Vec<_>>()
        );
    }

    #[test]
    fn checks_every_return() {
        let mut module = crate::llvm_parse::parse_module(SOURCE).unwrap();
        let (function, _) = module
            .functions()
            .find(|(_, f)| module.name(f.value).unwrap() == Some(&b"taken"[..]))
            .unwrap();
        let guard = StackGuard {
            address_space: Some(257),
            offset: 0x28,
            ..StackGuard::default()
        };
        assert!(protect_stack(&mut module, function, &guard, false).unwrap());
        let names: Vec<String> = module
            .function(function)
            .unwrap()
            .blocks()
            .iter()
            .map(|&b| {
                let value = module.block(b).unwrap().value;
                module.name_str(value).unwrap().unwrap_or("").to_string()
            })
            .collect();
        assert_eq!(names, ["entry", "SP_return", "CallStackCheckFailBlk"]);
        module.verify_function(function).unwrap();
    }
}
