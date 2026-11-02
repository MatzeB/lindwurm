//! Transfer LLVM SSA into unscheduled MIR with generic operations.
//!
//! This phase copies blocks, values, operations and phi inputs without selecting machine
//! instructions. A leading state argument on every block and planned state dependencies
//! preserve LLVM's observable order for later selection and scheduling. Instruction fields
//! are copied into the typed properties of the generic operations; no property record keeps
//! the original LLVM instruction. Port of Python's `isel/llvm2mir.py`.
use super::Error;
use super::state::{PlanPolicy, StatePlan, StateRef, compute_state_plan};
use crate::llvm_ir::{
    BlockId, FunctionId, InstructionData, InstructionId, Module as LlvmModule, OperandId, Opcode,
    Type as LlvmType, ValueId as LlvmValueId, ValueKind,
};
use crate::llvm_analysis::branch_probability::{llvm_branch_probabilities, select_probabilities};
use crate::llvm_print::ValuePrinter;
use crate::mir::generic::{
    Field, Flags, GenericProps, IConst, LlvmSource, Plain, Predicate, PropsKind, Symbol,
};
use crate::mir::{
    self, BlockProperties, Context, DataValue, GenericOp, MIFunction, OperationProperties, Type,
    add_mi_operand, new_mi_operation,
};
use crate::ir::{BlockId as MirBlock, OperationId, ValueId as MirValue};
use std::collections::{BTreeMap, HashMap, HashSet};

/// Which loads, calls and divisions leave the state chain.
#[derive(Clone, Copy, Debug)]
pub struct Options {
    pub parallel_loads: bool,
    pub constant_load_state: bool,
    pub pure_call_state: bool,
    pub safe_div_state: bool,
    pub fixed_alloca_state: bool,
    pub no_code_intrinsic_state: bool,
    pub parallel_read_calls: bool,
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
        }
    }
}

fn unsupported<T>(message: impl Into<String>) -> Result<T, Error> {
    Err(Error::Unsupported(message.into()))
}

/// The generic opcode an LLVM instruction becomes.
fn instruction_op(data: &crate::llvm_ir::Instruction) -> Option<GenericOp> {
    if data.opcode == Opcode::GetElementPtr && data.gep_properties().is_some_and(|p| p.ptr_add) {
        return Some(GenericOp::PtrAdd);
    }
    generic_op(data.opcode)
}

fn generic_op(opcode: Opcode) -> Option<GenericOp> {
    use GenericOp as G;
    Some(match opcode {
        Opcode::Alloca => G::Alloca,
        Opcode::Ret => G::Return,
        Opcode::Unreachable => G::Unreachable,
        Opcode::Br => G::Br,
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

/// Reserve `name`, adding a numeric suffix if it is taken already.
fn unique_name(names: &mut HashSet<String>, name: &str) -> String {
    let mut candidate = name.to_string();
    let mut index = 0;
    while names.contains(&candidate) {
        candidate = format!("{name}.{index}");
        index += 1;
    }
    names.insert(candidate.clone());
    candidate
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
    function: FunctionId,
    entry: MirBlock,
    blocks: HashMap<BlockId, MirBlock>,
    values: HashMap<LlvmValueId, MirValue>,
    /// Literal constants are one definition per use, as in Python's per-occurrence objects.
    constants: HashMap<OperandId, MirValue>,
    operations: HashMap<InstructionId, OperationId>,
    state_out: HashMap<BlockId, MirValue>,
    plan: StatePlan,
    joins: HashMap<usize, MirValue>,
    arbitrary_state: Option<MirValue>,
    value_names: HashSet<String>,
}

impl Transfer<'_> {
    fn value_type(&self, ty: &LlvmType) -> Result<Type, Error> {
        Ok(Type::Llvm(self.printer.type_text(ty)?))
    }

    fn name_value(&mut self, value: MirValue, source: LlvmValueId) -> Result<(), Error> {
        if let Some(name) = self.llvm.name(source)?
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
            StateRef::Instruction(instruction) => {
                *self.context.operation(self.operations[&instruction]).results().last().unwrap()
            }
            StateRef::Join(join) => {
                if let Some(&known) = self.joins.get(&join.0) {
                    return known;
                }
                let (block, inputs) = self.plan.joins[join.0].clone();
                let inputs: Vec<_> = inputs.into_iter().map(|input| self.state(input)).collect();
                let known = self.join_states(self.blocks[&block], inputs);
                self.joins.insert(join.0, known);
                known
            }
        }
    }

    /// Combine states, flattening joins of the same block and dropping repeated inputs.
    fn join_states(&mut self, block: MirBlock, states: Vec<MirValue>) -> MirValue {
        let mut inputs: Vec<MirValue> = Vec::new();
        let mut visited = HashSet::new();
        let mut pending: Vec<_> = states.into_iter().rev().collect();
        while let Some(value) = pending.pop() {
            if !visited.insert(value) {
                continue;
            }
            if let crate::ir::ValueProducer::Operation(owner) = self.context.value(value).owner
                && self.context.opcode(owner) == GenericOp::StateJoin.id()
                && self.context.operation(owner).block == Some(block)
            {
                for &operand in self.context.operation(owner).operands().iter().rev() {
                    pending.push(self.context.operand(operand).value.unwrap());
                }
                continue;
            }
            inputs.push(value);
        }
        assert!(!inputs.is_empty(), "an empty state join needs a fallback");
        if let [only] = inputs[..] {
            return only;
        }
        let operation = new_mi_operation(
            self.context,
            block,
            GenericOp::StateJoin,
            OperationProperties::new(GenericProps::Plain(Plain)),
        );
        for input in inputs {
            add_mi_operand(self.context, operation, Some(input), Some(Type::State));
        }
        self.context.add_result(operation, Type::State)
    }

    /// The MIR value an operand reads.
    fn operand_value(&mut self, operand: OperandId) -> Result<MirValue, Error> {
        let source = self
            .llvm
            .operand(operand)?
            .value
            .ok_or(crate::llvm_ir::IrError::BrokenLink)?;
        if self.llvm.value(source)?.kind == ValueKind::Constant {
            if let Some(&known) = self.constants.get(&operand) {
                return Ok(known);
            }
            let result = self.define(source)?;
            self.constants.insert(operand, result);
            return Ok(result);
        }
        if let Some(&known) = self.values.get(&source) {
            return Ok(known);
        }
        let result = self.define(source)?;
        self.values.insert(source, result);
        Ok(result)
    }

    /// Define a constant or global in the entry block.
    fn define(&mut self, source: LlvmValueId) -> Result<MirValue, Error> {
        let value = self.llvm.value(source)?;
        let (name, properties) = match (&value.kind, &value.constant) {
            (ValueKind::Global(_) | ValueKind::Function(_) | ValueKind::IndirectSymbol(_), _) => {
                let symbol = self.llvm.name(source)?.unwrap_or_default().to_string();
                let thread_local = match value.kind {
                    ValueKind::Global(global) => self.llvm.global(global)?.properties().thread_local.is_some(),
                    _ => false,
                };
                (
                    if thread_local { GenericOp::ThreadLocal } else { GenericOp::Global },
                    GenericProps::LlvmSource(LlvmSource {
                        payload: DataValue::Symbol(symbol),
                        attributes: Default::default(),
                    }),
                )
            }
            (ValueKind::Constant, Some(constant)) => self.constant(source, constant, &value.ty)?,
            _ => return unsupported("LLVM value kind without a MIR definition"),
        };
        let operation = self.context.add_operation(
            self.entry,
            name.id(),
            OperationProperties::new(properties),
        );
        self.context.move_operation(operation, self.entry, 0);
        let result = self.context.add_result(operation, self.value_type(&value.ty)?);
        self.name_value(result, source)?;
        Ok(result)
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
                GenericProps::IConst(IConst {
                    value: value.to_bigint(),
                }),
            ),
            C::Bool(value) => (
                GenericOp::Iconst,
                GenericProps::IConst(IConst {
                    value: u8::from(*value).into(),
                }),
            ),
            C::Floating(bits) => (
                GenericOp::Fconst,
                GenericProps::FConst(mir::generic::FConst {
                    text: crate::llvm_print::format_value_literal(ty, *bits).or_else(|| Some(format!("0x{bits:x}")))
                        .ok_or_else(|| Error::Unsupported("floating constant".into()))?,
                }),
            ),
            _ => (
                GenericOp::Constant,
                GenericProps::LlvmSource(LlvmSource {
                    payload: DataValue::Null,
                    attributes: [(
                        "constant".to_string(),
                        DataValue::String(self.printer.typed(source)?),
                    )]
                    .into(),
                }),
            ),
        })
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
    let policy = PlanPolicy {
        parallel_loads: options.parallel_loads,
        independent: &|_| false,
        transparent: &|_| false,
        parallel_read: &|_| false,
        extra_ordered: &|instruction| {
            llvm.instruction(instruction).is_ok_and(|i| i.opcode == Opcode::Alloca)
        },
    };
    let plan = compute_state_plan(llvm, &layout_blocks, &policy)?;
    let name = llvm
        .name(function.value)?
        .unwrap_or_default()
        .to_string();
    let mir_function = MIFunction::new(&mut module.context, name);
    let context = &mut module.context;
    let mut block_names = HashSet::new();
    let mut blocks = HashMap::new();
    for (index, &source) in layout_blocks.iter().enumerate() {
        let label = match llvm.name(llvm.block(source)?.value)? {
            Some(name) if !name.is_empty() => name.to_string(),
            _ if index == 0 => "entry".to_string(),
            _ => format!("bb{index}"),
        };
        let label = unique_name(&mut block_names, &label);
        let block = context.add_block(mir_function.body, label, BlockProperties::default());
        blocks.insert(source, block);
    }
    let exit_label = if block_names.contains("exit") { "abi_exit" } else { "exit" };
    let exit_block = context.add_block(mir_function.body, exit_label, BlockProperties::default());
    let entry = blocks[&layout_blocks[0]];

    let mut transfer = Transfer {
        llvm,
        printer,
        context,
        function: function_id,
        entry,
        blocks,
        values: HashMap::new(),
        constants: HashMap::new(),
        operations: HashMap::new(),
        state_out: HashMap::new(),
        plan,
        joins: HashMap::new(),
        arbitrary_state: None,
        value_names: HashSet::new(),
    };
    // Block arguments: the state, then the phis.
    for &source in &layout_blocks {
        let block = transfer.blocks[&source];
        transfer.context.add_argument(block, Type::State);
        for &instruction in llvm.block(source)?.instructions() {
            let data = llvm.instruction(instruction)?;
            if data.opcode != Opcode::Phi {
                continue;
            }
            let result = data.result.ok_or(crate::llvm_ir::IrError::BrokenLink)?;
            let ty = transfer.value_type(&llvm.value(result)?.ty)?;
            let argument = transfer.context.add_argument(block, ty);
            transfer.values.insert(result, argument);
            transfer.name_value(argument, result)?;
        }
    }
    for &argument in function.arguments() {
        let ty = transfer.value_type(&llvm.value(argument)?.ty)?;
        let value = transfer.context.add_argument(entry, ty);
        transfer.values.insert(argument, value);
        transfer.name_value(value, argument)?;
    }
    transfer.context.add_argument(exit_block, Type::State);
    if function.return_type != LlvmType::Void {
        let ty = transfer.value_type(&function.return_type)?;
        transfer.context.add_argument(exit_block, ty);
    }
    if !transfer.plan.independent.is_empty() {
        let arbitrary = transfer.context.add_operation(
            entry,
            GenericOp::Arbitrary.id(),
            OperationProperties::new(GenericProps::from_attributes(PropsKind::Arbitrary, BTreeMap::new()).map_err(Error::Unsupported)?),
        );
        transfer.arbitrary_state = Some(transfer.context.add_result(arbitrary, Type::State));
    }

    // Make all definitions first so forward references and loops can be wired.
    for &source in &layout_blocks {
        let block = transfer.blocks[&source];
        for &instruction in llvm.block(source)?.instructions() {
            let data = llvm.instruction(instruction)?;
            if data.opcode == Opcode::Phi {
                continue;
            }
            let Some(op) = instruction_op(data) else {
                return unsupported(format!("LLVM-to-MIR transfer of {:?}", data.opcode));
            };
            let operation = transfer.context.add_operation(
                block,
                op.id(),
                OperationProperties::new(GenericProps::Plain(Plain)),
            );
            transfer.operations.insert(instruction, operation);
            if let Some(result) = data.result {
                let ty = transfer.value_type(&llvm.value(result)?.ty)?;
                let value = transfer.context.add_result(operation, ty);
                transfer.values.insert(result, value);
                transfer.name_value(value, result)?;
            }
            if effectful(data.opcode) && !transfer.plan.transparent.contains(&instruction) {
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
                for &operand in data.operands() {
                    let value = llvm.operand(operand)?.value.ok_or(crate::llvm_ir::IrError::BrokenLink)?;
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
                    .is_some_and(|v| matches!(llvm.value(v).map(|v| &v.kind), Ok(ValueKind::Block(_))))
            });
            if effectful(data.opcode) && !transfer.plan.transparent.contains(&instruction) {
                let reference = transfer.plan.inputs[&instruction];
                let state = transfer.state(reference);
                add_mi_operand(transfer.context, operation, Some(state), None);
            } else if data.opcode.is_terminator() && !has_block_operand && data.opcode != Opcode::Ret {
                let reference = transfer.plan.inputs[&instruction];
                let state = transfer.state(reference);
                add_mi_operand(transfer.context, operation, Some(state), None);
            }
        }
        let terminator = *llvm.block(source)?.instructions().last().unwrap();
        let opcode = llvm.instruction(terminator)?.opcode;
        let out = if effectful(opcode) {
            *transfer.context.operation(transfer.operations[&terminator]).results().last().unwrap()
        } else {
            let end = transfer.plan.ends[&source];
            transfer.state(end)
        };
        transfer.state_out.insert(source, out);
    }
    // Edges.
    for &source in &layout_blocks {
        let block = transfer.blocks[&source];
        let terminator = *llvm.block(source)?.instructions().last().unwrap();
        let data = llvm.instruction(terminator)?;
        if data.opcode == Opcode::Ret {
            let mut edge_values = vec![transfer.state_out[&source]];
            if let Some(&operand) = data.operands().first() {
                edge_values.push(transfer.operand_value(operand)?);
            }
            transfer.context.add_successor(block, exit_block, &edge_values);
        }
        let mut occurrences: HashMap<BlockId, usize> = HashMap::new();
        for destination in llvm.successors(source)? {
            let occurrence = *occurrences.entry(destination).and_modify(|n| *n += 1).or_insert(0);
            let mut edge_values = vec![transfer.state_out[&source]];
            for &phi in llvm.block(destination)?.instructions() {
                let phi_data = llvm.instruction(phi)?;
                if phi_data.opcode != Opcode::Phi {
                    break;
                }
                let input = phi_input(llvm, phi, source, occurrence)?;
                edge_values.push(transfer.operand_value(input)?);
            }
            transfer.context.add_successor(block, transfer.blocks[&destination], &edge_values);
        }
    }
    // Properties.
    for (&instruction, &operation) in transfer.operations.clone().iter() {
        let properties = instruction_properties(llvm, printer, instruction)?;
        transfer.context.set_properties(operation, properties);
    }
    // The successors in the order of the IR's, which the edges keep.
    for (source, probabilities) in llvm_branch_probabilities(llvm, function_id)? {
        let terminator = *llvm.block(source)?.instructions().last().unwrap();
        let operation = transfer.operations[&terminator];
        let probabilities = probabilities.into_iter().map(|p| p as u32).collect();
        transfer
            .context
            .properties_mut::<OperationProperties>(operation)
            .expect("MIR properties")
            .successor_probabilities = Some(probabilities);
    }
    module.functions.push(mir_function);
    Ok(())
}

fn phi_input(
    llvm: &LlvmModule,
    phi: InstructionId,
    source: BlockId,
    occurrence: usize,
) -> Result<OperandId, Error> {
    let data = llvm.instruction(phi)?;
    let mut matches = Vec::new();
    for incoming in data.phi_incomings().ok_or(crate::llvm_ir::IrError::BrokenLink)? {
        let predecessor = llvm.operand(incoming.predecessor)?.value;
        if predecessor.is_some_and(|p| llvm.value(p).is_ok_and(|v| v.kind == ValueKind::Block(source))) {
            matches.push(incoming.value);
        }
    }
    match matches.get(occurrence) {
        Some(&value) if matches.len() == 1 || occurrence < matches.len() => Ok(value),
        _ => unsupported("missing incoming value for phi"),
    }
}

/// The fields MIR keeps of an instruction, by the names of the text format.
#[derive(Default)]
struct Fields(BTreeMap<String, DataValue>);
impl Fields {
    fn set<T: Field>(&mut self, name: &str, value: T) {
        self.0.insert(name.to_string(), value.to_data());
    }
    /// Set a field the record omits at its default (zero, false, absent).
    fn set_if(&mut self, name: &str, present: bool, value: impl FnOnce() -> DataValue) {
        if present {
            self.0.insert(name.to_string(), value());
        }
    }
}

fn instruction_properties(
    llvm: &LlvmModule,
    printer: &ValuePrinter<'_>,
    instruction: InstructionId,
) -> Result<OperationProperties, Error> {
    let data = llvm.instruction(instruction)?;
    let op = instruction_op(data).expect("only transferred instructions get properties");
    let flags = flags_of(data.data());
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
                    DataValue::Tuple(probabilities.iter().map(|&p| DataValue::integer(p)).collect()),
                );
            }
        }
        PropsKind::Compare => {
            none(&mut fields);
            let predicate = match data.opcode {
                Opcode::ICmp => data.icmp_predicate().map(|p| p.as_str()),
                _ => data.fcmp_predicate().map(|p| p.as_str()),
            }
            .ok_or_else(|| Error::Unsupported("comparison without predicate".into()))?;
            let predicate = Predicate::from_name(predicate)
                .ok_or_else(|| Error::Unsupported(format!("predicate {predicate}")))?;
            fields.set("pred", predicate);
        }
        PropsKind::Alloca => {
            let properties = data
                .alloca_properties()
                .ok_or_else(|| Error::Unsupported("alloca without properties".into()))?;
            fields.set("allocated_type", Type::Llvm(printer.type_text(&properties.allocated_type)?));
            fields.set_if("align", properties.alignment.is_some_and(|a| a != 0), || {
                DataValue::integer(properties.alignment.unwrap_or(0))
            });
            fields.set_if("inalloca", properties.inalloca, || DataValue::Bool(true));
            fields.set_if("swifterror", properties.swifterror, || DataValue::Bool(true));
        }
        PropsKind::Gep => {
            let properties = data
                .gep_properties()
                .ok_or_else(|| Error::Unsupported("gep without properties".into()))?;
            fields.set(
                "source_element_type",
                Type::Llvm(printer.type_text(&properties.source_element_type)?),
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
            if memory.atomic.is_some() {
                return unsupported("atomic memory access");
            }
        }
        other => return unsupported(format!("properties of {other:?}")),
    }
    let generic = GenericProps::from_attributes(op.info().props, fields.0)
        .map_err(Error::Unsupported)?;
    Ok(OperationProperties::new(generic))
}
