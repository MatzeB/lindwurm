//! Lower `__builtin_setjmp` and `__builtin_longjmp` on LLVM IR, before the transfer (Python's
//! `llvm_transform/returns_twice.py`).
//!
//! [`lower_builtin_sjlj`] makes each `llvm.eh.sjlj.setjmp` a store of the address of a new
//! *receiver* block into the buffer, where a `__builtin_longjmp` lands, and its result a phi of 0
//! from the setjmp and 1 from the receiver; each `llvm.eh.sjlj.longjmp` becomes the inline
//! assembly that restores the frame and stack pointers and jumps, as LLVM's x86 backend expands
//! it. The receivers are returned: the transfer gives them their abnormal edges with those of the
//! returns-twice calls (`isel::returns_twice`, doc/returns_twice.md). For example
//!
//! ```text
//!   %r = call i32 @llvm.eh.sjlj.setjmp(ptr %buf)
//!   %c = icmp eq i32 %r, 0
//! ```
//!
//! becomes
//!
//! ```text
//!   %slot = getelementptr inbounds i8, ptr %buf, i64 8
//!   store ptr blockaddress(@f, %bb.receiver), ptr %slot
//!   br label %bb.arrival
//! bb.arrival:
//!   %r = phi i32 [ 0, %bb ], [ 1, %bb.receiver ]
//!   %c = icmp eq i32 %r, 0
//!   ...
//! bb.receiver:
//!   br label %bb.arrival
//! ```
//!
//! The receiver needs a block LLVM can name in a `blockaddress`, which MIR cannot make, so this
//! stays on LLVM IR. Python lowers each function at the start of its transfer; the driver does
//! it for every function to transfer before the first, which changes nothing else.
use crate::llvm_ir::{
    Attribute, AttributeKind, BlockId, CallProperties, FastMathFlags, FunctionId, GepProperties,
    InlineAsmProperties, InstructionData, InstructionId, MemoryProperties, Module, Opcode, Type,
    ValueName,
};
use crate::llvm_transform::stack_protector::Namer;

pub const SJLJ_SETJMP: &str = "llvm.eh.sjlj.setjmp";
pub const SJLJ_LONGJMP: &str = "llvm.eh.sjlj.longjmp";

/// Loads the receiver and stack pointer before the frame pointer, which may be the buffer's
/// register. `isel::returns_twice` knows the jump by it.
pub const LONGJMP_ASM: &[u8] =
    b"movq 8($0), %rcx\n\tmovq 16($0), %rdx\n\tmovq ($0), %rbp\n\tmovq %rdx, %rsp\n\tjmpq *%rcx";

type Result<T> = std::result::Result<T, String>;

fn ir<T>(result: std::result::Result<T, crate::llvm_ir::IrError>) -> Result<T> {
    result.map_err(|error| error.to_string())
}

/// The name of the intrinsic `call` calls, if it calls one.
fn intrinsic(module: &Module, call: InstructionId) -> Result<Option<String>> {
    let instruction = ir(module.instruction(call))?;
    if !instruction.opcode.is_call_like() {
        return Ok(None);
    }
    let Some(function) = ir(module.called_function(call))? else {
        return Ok(None);
    };
    let name = ir(module.name(ir(module.function(function))?.value))?.unwrap_or("");
    Ok(name.starts_with("llvm.").then(|| name.to_string()))
}

/// Lower as the module docs say; the receivers, in function order.
pub fn lower_builtin_sjlj(module: &mut Module, function: FunctionId) -> Result<Vec<BlockId>> {
    let mut setjmps = Vec::new();
    for &block in ir(module.function(function))?.blocks() {
        for &instruction in ir(module.block(block))?.instructions() {
            if intrinsic(module, instruction)?.as_deref() == Some(SJLJ_SETJMP) {
                setjmps.push(instruction);
            }
        }
    }
    let mut receivers = Vec::new();
    if !setjmps.is_empty() {
        let mut namer = Namer::new(module, function)?;
        for call in setjmps {
            if ir(module.instruction(call))?.opcode == Opcode::Invoke {
                return Err("An invoke of llvm.eh.sjlj.setjmp".into());
            }
            receivers.push(lower_builtin_setjmp(module, function, call, &mut namer)?);
        }
    }
    lower_builtin_longjmp(module, function)?;
    Ok(receivers)
}

/// Replace each `llvm.eh.sjlj.longjmp(buf)` by its jump, as LLVM's x86 backend makes it: the
/// frame pointer from `buf[0]`, the stack pointer from `buf[2]`, then a jump to the receiver at
/// `buf[1]`.
pub fn lower_builtin_longjmp(module: &mut Module, function: FunctionId) -> Result<()> {
    let pointer = Type::Pointer { address_space: 0 };
    for block in ir(module.function(function))?.blocks().to_vec() {
        for call in ir(module.block(block))?.instructions().to_vec() {
            if intrinsic(module, call)?.as_deref() != Some(SJLJ_LONGJMP) {
                continue;
            }
            let function_type = Type::Function {
                result: Box::new(Type::Void),
                parameters: vec![pointer.clone()],
                variadic: false,
            };
            let jump = ir(module.add_inline_asm(
                function_type,
                0,
                InlineAsmProperties {
                    assembly: LONGJMP_ASM.to_vec(),
                    constraints: b"r,~{rcx},~{rdx},~{memory}".to_vec(),
                    side_effects: true,
                    align_stack: false,
                    dialect: Default::default(),
                    can_unwind: false,
                },
            ))?;
            let jump = ir(module.inline_asm(jump))?.value;
            let data = ir(module.instruction(call))?;
            let buffer = ir(module.operand(data.operands()[1]))?
                .value
                .ok_or("a longjmp without its buffer")?;
            let mut properties = CallProperties::new(Type::Void, vec![pointer.clone()]);
            properties.attributes = vec![
                Attribute::Flag(AttributeKind::NoReturn),
                Attribute::Flag(AttributeKind::NoUnwind),
            ];
            ir(module.insert_instruction_with_operands_before(
                call,
                Opcode::Call,
                None,
                InstructionData::Call(Some(properties)),
                &[jump, buffer],
            ))?;
            ir(module.erase_instruction(call))?;
        }
    }
    Ok(())
}

/// The name of `block` as a base for the names of blocks made from it.
fn block_base(module: &Module, block: BlockId) -> Result<String> {
    let value = ir(module.block(block))?.value;
    Ok(match ir(module.value_name(value))? {
        Some(ValueName::Named(name)) => String::from_utf8_lossy(name).into_owned(),
        _ => "bb".to_string(),
    })
}

/// `%r = llvm.eh.sjlj.setjmp(buf)`, whose caller has stored the frame and stack pointers to
/// `buf[0]` and `buf[2]`, becomes a store of the receiver's address to `buf[1]`, and a phi of 0
/// from here and 1 from the receiver, where a `__builtin_longjmp` lands. The receiver.
fn lower_builtin_setjmp(
    module: &mut Module,
    function: FunctionId,
    call: InstructionId,
    namer: &mut Namer,
) -> Result<BlockId> {
    let block = ir(module.instruction(call))?.parent;
    let base = block_base(module, block)?;
    // Move what follows the call into a new block behind it, the arrival.
    let instructions = ir(module.block(block))?.instructions().to_vec();
    let index = instructions
        .iter()
        .position(|&i| i == call)
        .ok_or("a setjmp outside its block")?;
    let next = *instructions
        .get(index + 1)
        .ok_or("a setjmp that ends its block")?;
    let arrival_name = namer.name(&format!("{base}.arrival"));
    let arrival = ir(module.split_block_before(next, Some(arrival_name)))?;
    let receiver_name = namer.name(&format!("{base}.receiver"));
    let receiver = ir(module.append_block(function, Some(receiver_name)))?;
    let mut order = ir(module.function(function))?.blocks().to_vec();
    order.retain(|&b| b != receiver);
    let position = order
        .iter()
        .position(|&b| b == arrival)
        .ok_or("the arrival outside its function")?;
    order.insert(position + 1, receiver);
    ir(module.set_block_order(function, &order))?;
    let arrival_value = ir(module.block(arrival))?.value;
    ir(module.append_instruction_with_operands(
        receiver,
        Opcode::Br,
        None,
        InstructionData::Plain,
        &[arrival_value],
    ))?;
    let data = ir(module.instruction(call))?;
    let buffer = ir(module.operand(data.operands()[1]))?
        .value
        .ok_or("a setjmp without its buffer")?;
    let result = data.result.ok_or("a setjmp without its result")?;
    let pointer = Type::Pointer { address_space: 0 };
    let offset = ir(module.add_integer_constant(Type::Integer(64), 8u64))?;
    let slot = ir(module.insert_instruction_with_operands_before(
        call,
        Opcode::GetElementPtr,
        Some((pointer.clone(), None)),
        InstructionData::GetElementPtr(Some(GepProperties {
            source_element_type: Type::Integer(8),
            inbounds: false,
            nusw: false,
            nuw: false,
            inrange: None,
            ptr_add: true,
        })),
        &[buffer, offset],
    ))?;
    let slot = ir(module.instruction(slot))?.result.ok_or("the slot")?;
    let address = ir(module.add_block_address_constant(function, receiver))?;
    ir(module.insert_instruction_with_operands_before(
        call,
        Opcode::Store,
        None,
        InstructionData::Memory(MemoryProperties {
            volatile: false,
            alignment: Some(8),
            atomic: None,
        }),
        &[address, slot],
    ))?;
    let ty = ir(module.value(result))?.ty.clone();
    let zero = ir(module.add_integer_constant(ty.clone(), 0u64))?;
    let one = ir(module.add_integer_constant(ty.clone(), 1u64))?;
    let block_value = ir(module.block(block))?.value;
    let receiver_value = ir(module.block(receiver))?.value;
    let name = match ir(module.value_name(result))? {
        Some(ValueName::Named(name)) => Some(ValueName::Named(name.clone())),
        _ => None,
    };
    ir(module.set_value_name(result, None))?;
    let first = ir(module.block(arrival))?.instructions()[0];
    let phi = ir(module.insert_instruction_with_operands_before(
        first,
        Opcode::Phi,
        Some((ty, name)),
        InstructionData::Phi(FastMathFlags::default()),
        &[zero, block_value, one, receiver_value],
    ))?;
    let phi = ir(module.instruction(phi))?.result.ok_or("the phi")?;
    ir(module.replace_all_uses(result, phi))?;
    ir(module.erase_instruction(call))?;
    Ok(receiver)
}
