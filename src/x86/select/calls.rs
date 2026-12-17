//! Calls through registers (Python's `_isel_call`): direct, through a register and through memory,
//! with scalar arguments in registers and at most one scalar result.
//!
//! Stack arguments, aggregates, variadic functions, operand bundles, tail calls (and a return that
//! follows a call), invokes, x87 results, intrinsics and inline assembly are not selected yet.
use super::fold::Fold;
use super::memory_arguments::ByvalSource;
use super::{Result, Selected, Selector};
use crate::hash::HashMap;
use crate::ir::{BlockId, OperationId, ValueId};
use crate::isel::rewrite::matchers;
use crate::mir::{FixedRegister, GenericOp, LlvmType, Type};
use crate::x86::abi::Location;
use crate::x86::builder::{Address, Input, MachineBuilder};
use crate::x86::instructions::*;
use crate::x86::operands::{AddressTarget, ConstantAddress, Relocation};
use crate::x86::policy::ObjectFormat;
use crate::x86::registers::*;

/// The frame's stack alignment: what a slot can be aligned to.
const STACK_ALIGNMENT: i64 = 16;

/// Memory in the frame for a result: a slot, or a pointer into one.
#[derive(Clone, Copy)]
pub(super) enum ResultMemory {
    Slot(usize),
    Pointer(ValueId),
}

impl Selector<'_> {
    /// The type of what `call` gives, which `legalize_boundary_values()` may have made another than
    /// that of its function type.
    pub(super) fn call_result_type(&self, call: OperationId) -> Result<LlvmType> {
        let declared = self.invoke_return_type(call)?;
        if declared == LlvmType::Void {
            return Ok(declared);
        }
        let result = matchers::result_value(self.cx, call);
        Ok(matchers::value_type(self.cx, result)
            .resolved()
            .into_owned())
    }

    /// Memory in the frame for a result of `ty`, as the base of accesses and as a pointer. LLVM's
    /// callees store a vector of 32 or 64 bytes as aligned as its type is: where that is more than
    /// the frame, the pointer is the aligned address in a slot with room for the difference.
    fn allocate_result(&mut self, ty: &LlvmType) -> Result<(ResultMemory, ValueId)> {
        let llvm = ty.to_llvm().ok_or("a result the layout cannot size")?;
        let size = self
            .layout
            .alloc_size(&llvm.types, llvm.get())
            .map_err(|e| e.to_string())?;
        let align = self
            .layout
            .abi_alignment(&llvm.types, llvm.get())
            .map_err(|e| e.to_string())?;
        let slot = self.argument_slot(None, None);
        self.slots[slot].size = size;
        self.slots[slot].alignment = align;
        let room = align as i64 - STACK_ALIGNMENT;
        if room <= 0 {
            return Ok((ResultMemory::Slot(slot), self.stack_pointer(slot, 0)?));
        }
        self.slots[slot].size = size + room as u64;
        self.slots[slot].alignment = STACK_ALIGNMENT as _;
        let above = self.stack_pointer(slot, room)?;
        let entry = self.entry;
        let aligned = self.build(
            MachineBuilder::new(AND64ri32, entry)
                .reg("src1", Input::Now(above))
                .imm("src2", -i128::from(align)),
        )?;
        let pointer = aligned.result("dst");
        Ok((ResultMemory::Pointer(pointer), pointer))
    }

    /// The pieces of a result declared as `result` that came back in `memory`
    /// (`allocate_result()`), loaded in `block` from `state` on; and the state behind the loads.
    pub(super) fn load_memory_result(
        &mut self,
        result: &LlvmType,
        memory: ResultMemory,
        state: ValueId,
        block: crate::ir::BlockId,
    ) -> Result<(Vec<ValueId>, ValueId)> {
        let mut chain = state;
        let mut parts = Vec::new();
        for (offset, member) in crate::x86::abi::memory_pieces(result, &self.layout)? {
            let offset = offset as i64;
            let (address, frame) = match memory {
                ResultMemory::Slot(slot) => {
                    let frame = self.frame_setup();
                    (
                        Address::constant(self.stack_address(slot, offset)),
                        Some(frame),
                    )
                }
                ResultMemory::Pointer(pointer) => (Address::base(pointer, offset), None),
            };
            let (after, loaded) =
                self.member_load(block, Input::Now(chain), &member, address, frame)?;
            chain = after;
            parts.push(loaded);
        }
        Ok((parts, chain))
    }

    /// What a call of the C convention may change: the caller-saved general registers, the flags,
    /// every vector register and the mask registers of AVX-512, which no convention preserves.
    pub(super) fn call_clobbers(&self) -> RegisterUnits {
        let mut saved = RegisterUnits::EMPTY;
        for name in super::CALLEE_SAVED {
            saved.insert(
                &Register::by_text_name(name)
                    .expect("a callee-saved register")
                    .units(),
            );
        }
        let mut clobbers = CLS_GR64.info().units.without(&saved);
        clobbers.insert(&R_EFLAGS.units());
        clobbers.insert(&CLS_VR128X.info().units);
        clobbers.insert(&CLS_VK64.info().units);
        clobbers
    }

    /// Whether the symbol is defined here, or otherwise local to the module (Python's
    /// `LLVMGlobalValue.dso_local`).
    fn symbol_dso_local(&self, target: ValueId, name: &[u8]) -> bool {
        super::address::defined_in_pool(self.source.constant_pool.as_deref(), name)
            || match self
                .data
                .and_then(|data| data.named_global(name).map(|g| (data, g)))
            {
                Some((data, global)) => data.global_value_is_dso_local(global).unwrap_or(false),
                None => matchers::global_declares_dso_local(self.cx, target),
            }
    }

    /// Whether an ELF call to a preemptible function goes through an eager GOT entry: one marked
    /// `nonlazybind`, or one that takes a static chain.
    fn call_uses_got(
        &self,
        call: OperationId,
        target: ValueId,
        name: &[u8],
        static_chain: bool,
    ) -> bool {
        if self.symbol_dso_local(target, name) || self.policy.object_format != ObjectFormat::Elf {
            return false;
        }
        if static_chain {
            // The lazy PLT resolver can overwrite the incoming R10 static chain.
            return true;
        }
        if self.policy.rtlib_use_got
            && matchers::call_record(self.cx, call).is_some_and(|c| c.runtime_call)
        {
            return true;
        }
        let Some(data) = self.data else { return false };
        let Some(value) = data.named_global(name) else {
            return false;
        };
        let Ok(kind) = data.value(value).map(|v| v.kind) else {
            return false;
        };
        let crate::llvm_ir::ValueKind::Function(function) = kind else {
            return false;
        };
        data.function_attributes(function)
            .map(|attributes| {
                attributes
                    .iter()
                    .any(|a| a.kind().is_some_and(|k| k.to_string() == "nonlazybind"))
            })
            .unwrap_or(false)
    }

    pub(super) fn select_call_state(&mut self, call: OperationId) -> Result<Selected> {
        Ok(self.call(call, false)?.0)
    }

    pub(super) fn select_call_value(&mut self, call: OperationId) -> Result<Selected> {
        match self.call(call, false)?.1 {
            Some(value) => Ok(Selected::Value(value)),
            None => Err("a call without a value was asked for one".into()),
        }
    }

    /// A call, or with `tail` the jump a call in tail position becomes.
    pub(super) fn call(
        &mut self,
        call: OperationId,
        tail: bool,
    ) -> Result<(Selected, Option<ValueId>)> {
        self.call_or_invoke(call, tail, false)
    }

    /// A copy of `source` in GR64_TC (Python `_isel_constrained_register`): tail targets must leave
    /// callee-saved registers before the epilogue pops them. A class constraint alone cannot read
    /// an inline-asm result fixed in such a register; the explicit copy provides that transition.
    /// The combiner bypasses the copy when the target is also an argument.
    fn tail_call_register(&mut self, block: crate::ir::BlockId, source: Input) -> Result<ValueId> {
        let built = self.build(MachineBuilder::new(MOV64rr, block).reg("src", source))?;
        let copy = built.result("dst");
        self.cx.set_value_type(
            copy,
            Type::Class(crate::mir::ClassConstraint::new(
                crate::x86::registers::CLS_GR64_TC,
            )),
        );
        Ok(copy)
    }

    /// The calling convention of `call`: the ABI plan's, or decided from the call's types; with
    /// `tail` one that returns in RAX what a call forwarding our sret pointer returns (Python
    /// `_call_convention`).
    pub(super) fn call_convention(
        &self,
        call: OperationId,
        view: &matchers::CallView<'_>,
        result: &LlvmType,
        tail: bool,
    ) -> Result<crate::x86::abi::CallingConvention> {
        let plan = self.source.abi_plan.as_ref();
        let planned = plan
            .and_then(|plan| plan.calls.iter().find(|(op, _)| *op == call))
            .map(|(_, plan)| plan.convention.clone());
        Ok(match planned {
            Some(convention) => convention,
            None => decided_call_convention(
                self.cx,
                self.data,
                &self.layout,
                call,
                view,
                result,
                tail,
                crate::x86::vector_policy::vector_register_bits(&self.policy),
            )?,
        })
    }

    /// A call, the jump a call in tail position becomes, or with `invoke` the call that ends its
    /// block with a normal and an unwind edge.
    pub(super) fn call_or_invoke(
        &mut self,
        call: OperationId,
        tail: bool,
        invoke: bool,
    ) -> Result<(Selected, Option<ValueId>)> {
        let opcode = if invoke {
            GenericOp::Invoke
        } else {
            GenericOp::Call
        };
        if self.cx.opcode(call) != opcode.id() {
            return Err("this kind of call is not selected yet".into());
        }
        let view = matchers::call_view(self.cx, call).ok_or("a call without its record")?;
        let forwards_variadic = view.forwards_variadic_arguments;
        if !tail && view.tail_kind == crate::mir::generic::TailCallKind::Musttail {
            // `match_tail_call` refuses with a reason what is in tail position.
            return Err("Unsupported musttail call: it is not in tail position".into());
        }
        if !view.bundles.is_empty() {
            return Err("calls with operand bundles are not selected yet".into());
        }
        let Type::Llvm(text) = view.function_type else {
            return Err("a call without its function type".into());
        };
        let LlvmType::Function {
            result, variadic, ..
        } = LlvmType::from_mir_text(text)
        else {
            return Err("a call without its function type".into());
        };
        let result = Box::new(result.resolved().into_owned());
        let operands = self.cx.operation(call).operands().to_vec();
        let target = matchers::operand_value(self.cx, operands[0]);
        let call_arguments = matchers::call_arguments(self.cx, call);
        let convention = self.call_convention(call, &view, &result, tail)?;
        // What the call gives is of the types its result crosses in.
        let declared = result;
        let result = self.call_result_type(call)?;
        let result_parts = crate::x86::abi::abi_parts(&result);
        // Results on the x87 stack drain into XMM registers in the call's pseudo.
        let returned_types = result_parts.clone().unwrap_or_else(|| vec![result.clone()]);
        let x87_results: Vec<(usize, u32)> = convention
            .return_values
            .iter()
            .enumerate()
            .filter(|(_, name)| matches!(name.as_str(), "st0" | "st1"))
            .map(|(index, _)| {
                let bits = match returned_types.get(index) {
                    Some(LlvmType::X86Fp80) => 80,
                    Some(LlvmType::Float) => 32,
                    _ => 64,
                };
                (index, bits)
            })
            .collect();
        if !x87_results.is_empty() {
            use crate::x86::features::{FeatureSSE1, FeatureSSE2, FeatureX87};
            let features = &self.policy.features;
            if !(features.contains(FeatureX87)
                && features.contains(FeatureSSE1)
                && features.contains(FeatureSSE2))
            {
                return Err("The x87 result ABI requires x87 and SSE2".into());
            }
        }
        let call_opcode = |native: Opcode| -> Result<Opcode> {
            if x87_results.is_empty() {
                return Ok(native);
            }
            crate::x86::fp80_opcodes::call_opcode(native, &x87_results).ok_or_else(|| {
                format!(
                    "no x87 call form of {} with results {x87_results:?}",
                    native.name()
                )
            })
        };
        if convention.return_values.len() > 1 && result_parts.is_none() {
            return Err("calls returning several registers are not selected yet".into());
        }
        let constraints = self
            .cx
            .operation(call)
            .properties::<crate::mir::OperationProperties>()
            .map(|p| p.operand_constraints.clone())
            .unwrap_or_default();
        let block = self.parent(call);
        let mut state_input = self.state_input(call);
        let global = matchers::global_symbol(self.cx, target).cloned();
        let mut memory_target = None;
        // AL carries the vector-register count of a variadic call. With all six integer
        // arguments, only R11 remains for an indirect target; a complex address is materialized
        // before the tail jump instead.
        // Only calls, which push a return address, were seen to suffer from the folded load.
        if global.is_none() && !(tail && variadic) && (tail || self.policy.fold_call_target_loads) {
            memory_target = self.match_load_address_operand(target, &Fold::default())?;
            if let Some((load, _)) = memory_target.as_ref() {
                match self.contract_load_state_public(*load, call) {
                    Some(contracted) => state_input = contracted,
                    None => memory_target = None,
                }
            }
        }
        // With a dynamic stack, the arrays start at RSP, where the outgoing argument area would
        // be: each call allocates its own instead. A tail call stores into the caller's incoming
        // slots, addressed through the frame pointer. An invoke cannot release its area behind
        // it, being a terminator: `save_stack_around_invokes()` saved RSP before it and restores
        // it on both edges.
        let mut area: Option<(ValueId, i64, Option<ValueId>)> = None;
        let stack_end = stack_end(&convention);
        if stack_end != 0
            && self
                .function
                .properties
                .contains(&crate::mir::FunctionProperty::DynamicStack)
            && !tail
        {
            if invoke && !super::dynamic_stack::saves_stack_before(self.cx, call) {
                return Err(
                    "Stack arguments of an invoke in a function with a dynamic stack \
                     whose stack pointer is not saved around it"
                        .into(),
                );
            }
            let size = (stack_end + 15) & -16;
            let alignment = super::dynamic_stack::call_area_alignment(&convention);
            let (pointer, state, saved) =
                self.select_call_area(call, size, alignment, state_input)?;
            state_input = state;
            area = Some((pointer, size, saved));
        }
        let mut arguments: Vec<ValueId> = Vec::new();
        let mut argument_types: Vec<LlvmType> = Vec::new();
        // The constraint a part's source operand carries, by operand number; only a single
        // value has one.
        let mut argument_numbers: Vec<Option<usize>> = Vec::new();
        let mut result_slot = None;
        if convention.return_pointer {
            // A frame slot for the result, its address the hidden first argument.
            if tail {
                return Err("A tail call returning in memory".into());
            }
            let (memory, pointer) = self.allocate_result(&declared)?;
            arguments.push(pointer);
            argument_types.push(LlvmType::Pointer { address_space: 0 });
            argument_numbers.push(None);
            result_slot = Some(memory);
        }
        for (number, &argument) in call_arguments.iter().enumerate() {
            let ty = matchers::value_type(self.cx, argument);
            if let Some(members) = crate::x86::abi::abi_parts(&ty) {
                for (part, member) in self.passed_values(argument)?.into_iter().zip(members) {
                    arguments.push(part);
                    argument_types.push(member);
                    argument_numbers.push(None);
                }
            } else {
                arguments.push(argument);
                argument_types.push(ty);
                argument_numbers.push(Some(number));
            }
        }
        if arguments.len() != convention.argument_locations.len() {
            return Err("the arguments do not match the calling convention".into());
        }
        // A tail call stores its stack arguments over the incoming ones, whose values the entry
        // loaded, and copies byval memory from where it might itself be: from a temporary first.
        let byval_sources = if tail {
            self.tail_byval_sources(
                call,
                block,
                &mut state_input,
                &arguments,
                &argument_numbers,
                &argument_types,
                &convention,
            )?
        } else {
            HashMap::default()
        };
        // Arguments on the stack are stored first, in a chain of states the call then follows.
        // The first of them, whose state operand orders the call behind the one before it
        // (Python `_MemoryAccess.first_state`).
        let mut first_store: Option<OperationId> = None;
        for (index, ((argument, location), ty)) in arguments
            .iter()
            .zip(&convention.argument_locations)
            .zip(&argument_types)
            .enumerate()
        {
            if tail && self.passed_in_place(call, argument_numbers[index], location) {
                continue;
            }
            if let Location::Block {
                offset,
                size,
                align,
            } = location
                && *ty == LlvmType::X86Fp80
            {
                let (address, _) = if tail {
                    self.incoming_destination(*offset, *size, *align)
                } else {
                    self.outgoing_destination(area.map(|(p, ..)| p), *offset, 16, 16)?
                };
                let builder = MachineBuilder::new(X87_STORE80, block)
                    .state(self.input_of(state_input))
                    .reg("src1", self.input_of(*argument))
                    .address("mem", address);
                let builder = self.with_scratch(builder, false);
                let store = self.build(builder)?;
                first_store.get_or_insert(store.op);
                state_input = store.state().expect("a store's state");
                continue;
            }
            if let Location::Block { offset, .. } = location
                && matches!(ty, LlvmType::Vector { .. })
            {
                let (address, frame) = if tail {
                    self.incoming_destination(*offset, 16, 16)
                } else {
                    self.outgoing_destination(area.map(|(p, ..)| p), *offset, 16, 16)?
                };
                let mut builder = MachineBuilder::new(MOVUPSmr, block)
                    .state(self.input_of(state_input))
                    .reg("src", self.input_of(*argument))
                    .address("dst", address);
                if let Some(frame) = frame {
                    builder = builder.frame_state(frame);
                }
                let store = self.build(builder)?;
                first_store.get_or_insert(store.op);
                state_input = store.state().expect("a store's state");
                continue;
            }
            if let Location::Block {
                offset,
                size,
                align,
            } = location
                && tail
            {
                let number = argument_numbers[index].ok_or("a byval argument of parts")?;
                let (source, alignment) = match byval_sources.get(&index) {
                    Some(&temporary) => (ByvalSource::Slot(temporary), (*align as u64).min(16)),
                    None => (
                        ByvalSource::Value(*argument),
                        self.byval_source_alignment(call, number)?,
                    ),
                };
                let destination = self.incoming_slot(*offset, *size, *align);
                state_input = self
                    .copy_byval(
                        block,
                        state_input,
                        source,
                        location,
                        None,
                        alignment,
                        Some(destination),
                    )?
                    .0;
                continue;
            }
            if let Location::Block { .. } = location {
                let number = argument_numbers[index].ok_or("a byval argument of parts")?;
                let source_alignment = self.byval_source_alignment(call, number)?;
                let first;
                (state_input, first) = self.copy_byval(
                    block,
                    state_input,
                    ByvalSource::Value(*argument),
                    location,
                    area.map(|(p, ..)| p),
                    source_alignment,
                    None,
                )?;
                if let Some(first) = first {
                    first_store.get_or_insert(first);
                }
                continue;
            }
            let Location::Stack(offset) = location else {
                continue;
            };
            // A narrow argument's upper bits are unspecified by the ABI, and so are those above a
            // `half` in its XMM register.
            let scalar = match ty {
                // One lane, passed as the scalar.
                LlvmType::Vector {
                    count: 1, element, ..
                } => element,
                ty => ty,
            };
            let opcode = match scalar {
                LlvmType::Float | LlvmType::Half | LlvmType::BFloat => MOVSSmr,
                LlvmType::Double => MOVSDmr,
                LlvmType::X86Fp80 | LlvmType::Vector { .. } => {
                    return Err("stack arguments of this type are not selected yet".into());
                }
                _ => MOV64mr,
            };
            let (address, frame) = if tail {
                self.incoming_destination(*offset, 8, 8)
            } else {
                self.outgoing_destination(area.map(|(p, ..)| p), *offset, 8, 8)?
            };
            let mut builder = self
                .store_source(block, opcode, self.input_of(*argument))
                .state(self.input_of(state_input))
                .address("dst", address);
            if let Some(frame) = frame {
                builder = builder.frame_state(frame);
            }
            let store = self.build(builder)?;
            first_store.get_or_insert(store.op);
            state_input = store.state().expect("a store's state");
        }
        let mut clobbers = self.call_clobbers();
        if convention.preserve_none {
            // preserve_none saves RBP alone (LLVM's CSR_64_NoneRegs): a call of it changes RBX
            // and R12 to R15 too.
            for name in super::CALLEE_SAVED {
                if !super::PRESERVE_NONE_CALLEE_SAVED.contains(&name) {
                    clobbers.insert(&Register::by_text_name(name).expect("a register").units());
                }
            }
        }
        if convention
            .return_values
            .iter()
            .any(|name| matches!(name.as_str(), "st0" | "st1"))
        {
            // Only result-bearing calls expose the x87 bank in MIR, including its unused
            // physical stack registers.
            clobbers.insert(&crate::x86::registers::CLS_RST.info().units);
        }
        let mut builder;
        // The sources of the GR64_TC copies a tail jump's target registers are.
        let mut tail_copies: Vec<Input> = Vec::new();
        if let Some(name) = global.as_deref() {
            if self.call_uses_got(call, target, name, convention.passes_static_chain()) {
                let address = ConstantAddress {
                    offset: 0,
                    relocation: Relocation::GotPcRel,
                    target: AddressTarget::Symbol(name.into()),
                };
                builder = if tail {
                    MachineBuilder::new(TAILJMPm64, block)
                } else {
                    MachineBuilder::new(
                        call_opcode(if invoke { CALL64m_INVOKE } else { CALL64m })?,
                        block,
                    )
                    .clobbers(clobbers)
                };
                builder = builder
                    .state(self.input_of(state_input))
                    .address("dst", Address::constant(address));
            } else {
                let relocation = if self.symbol_dso_local(target, name) {
                    Relocation::RipRel
                } else {
                    Relocation::Plt
                };
                let address = ConstantAddress {
                    offset: 0,
                    relocation,
                    target: AddressTarget::Symbol(name.into()),
                };
                builder = if tail {
                    MachineBuilder::new(TAILJMPd64, block).symbol("dst", address)
                } else {
                    MachineBuilder::new(
                        call_opcode(if invoke {
                            CALL64pcrel32_INVOKE
                        } else {
                            CALL64pcrel32
                        })?,
                        block,
                    )
                    .symbol("dst", address)
                    .clobbers(clobbers)
                };
                builder = builder.state(self.input_of(state_input));
            }
        } else if let Some((_, address)) = memory_target.as_ref() {
            if tail {
                // The target's address registers must survive the epilogue's restoration of the
                // callee-saved registers: LLVM's GR64_TC excludes them.
                // They are copied once the jump exists, as Python sets them.
                let (mut address, frame) = self.address_input(address, false)?;
                for register in [&mut address.base, &mut address.index]
                    .into_iter()
                    .flatten()
                {
                    tail_copies.push(std::mem::replace(register, Input::Empty));
                }
                builder = MachineBuilder::new(TAILJMPm64, block)
                    .state(self.input_of(state_input))
                    .address("dst", address)
                    .address_class("dst", crate::x86::registers::CLS_GR64_TC);
                if let Some(frame) = frame {
                    builder = builder.frame_state(frame);
                }
            } else {
                builder = MachineBuilder::new(
                    call_opcode(if invoke { CALL64m_INVOKE } else { CALL64m })?,
                    block,
                )
                .clobbers(clobbers)
                .state(self.input_of(state_input));
                builder = self.with_address(builder, "dst", address, false)?;
            }
        } else if tail {
            tail_copies.push(Input::Later(target));
            builder = MachineBuilder::new(TAILJMPr64, block)
                .state(self.input_of(state_input))
                .reg("dst", Input::Empty);
        } else {
            builder = MachineBuilder::new(
                call_opcode(if invoke { CALL64r_INVOKE } else { CALL64r })?,
                block,
            )
            .clobbers(clobbers)
            .state(self.input_of(state_input))
            .reg("dst", Input::Later(target));
        }
        if invoke {
            // Normal destination, then landing pad: the generic invoke's order.
            let probabilities = self.source_probabilities(call);
            builder = builder.source_probabilities(probabilities);
        }
        for (index, (argument, location)) in arguments
            .iter()
            .zip(&convention.argument_locations)
            .enumerate()
        {
            let Location::Register(name) = location else {
                continue;
            };
            let register =
                Register::by_text_name(name).ok_or_else(|| format!("unknown register {name}"))?;
            let constraint = match argument_numbers[index].and_then(|n| constraints.get(n + 1)) {
                Some(Some(Type::Register(fixed))) => Type::Register(*fixed),
                _ => Type::Register(FixedRegister {
                    register,
                    subregister: None,
                    early_clobber: false,
                }),
            };
            let input = if self.is_selected(*argument) {
                Input::Now(*argument)
            } else {
                Input::Later(*argument)
            };
            builder = builder.extra_operand(constraint, input);
        }
        let mut vector_count = None;
        if tail && forwards_variadic {
            // The variadic arguments the function received stay where they are: in the
            // registers the named ones leave, and AL counts them all.
            let named: Vec<String> = convention
                .argument_locations
                .iter()
                .filter_map(|l| match l {
                    Location::Register(name) => Some(name.clone()),
                    _ => None,
                })
                .collect();
            for name in VARIADIC_REGISTERS {
                if named.iter().any(|n| n == name) {
                    continue;
                }
                let register = Register::by_text_name(name).expect("an argument register");
                let value = self.received_register(name);
                builder = builder.extra_operand(
                    Type::Register(FixedRegister {
                        register,
                        subregister: None,
                        early_clobber: false,
                    }),
                    Input::Now(value),
                );
            }
        } else if variadic {
            // SysV AL counts the vector registers used by all arguments, including named
            // parameters. A 32-bit constant like any other, so that it can share a register with
            // another zero; the call reads only its low byte.
            let count = convention
                .argument_locations
                .iter()
                .filter(|l| matches!(l, Location::Register(name) if crate::x86::abi::is_vector_register(name)))
                .count();
            vector_count = Some(count);
            let rax = Register::by_text_name("rax").expect("rax");
            let constraint = Type::Register(FixedRegister {
                register: rax,
                subregister: Some(crate::x86::registers::sub_8bit),
                early_clobber: false,
            });
            builder = builder.extra_operand(constraint, Input::Empty);
        }
        // Ordinary calls need the aligned body stack even without stack arguments. Tail jumps use
        // the caller's restored stack: their argument stores and stack-based targets carry any
        // frame dependencies themselves, and a readiness operand would pin the frame to a fast
        // tail-call path. (The frame setup is made after the call's state input, as Python does.)
        if !tail {
            builder = builder.extra_operand(Type::State, Input::Empty);
        }
        if !x87_results.is_empty() {
            builder = self.with_scratch(builder, true);
        }
        if result_parts.is_some() {
            for (index, name) in convention.return_values.iter().enumerate() {
                let register = Register::by_text_name(name)
                    .ok_or_else(|| format!("unknown register {name}"))?;
                let constraint = if matches!(name.as_str(), "st0" | "st1") {
                    Type::Class(crate::mir::ClassConstraint::new(
                        crate::x86::registers::CLS_VR128,
                    ))
                } else {
                    Type::Register(FixedRegister {
                        register,
                        subregister: None,
                        early_clobber: false,
                    })
                };
                builder = builder.extra_result(&format!("return{index}"), constraint);
            }
        } else if let Some(name) = convention.return_values.first() {
            let register =
                Register::by_text_name(name).ok_or_else(|| format!("unknown register {name}"))?;
            // A void call has none: the sret pointer a tail call forwards comes back in RAX.
            let source_result = self
                .cx
                .operation(call)
                .results()
                .iter()
                .copied()
                .find(|&r| self.cx.value(r).ty != Type::State);
            let constraint = match source_result.map(|r| self.cx.value(r).ty.clone()) {
                Some(Type::Fixed(_, c)) => Register::by_text_name(&c.register)
                    .map(|r| {
                        Type::Register(FixedRegister {
                            register: r,
                            subregister: None,
                            early_clobber: false,
                        })
                    })
                    .unwrap_or(Type::Register(FixedRegister {
                        register,
                        subregister: None,
                        early_clobber: false,
                    })),
                _ => Type::Register(FixedRegister {
                    register,
                    subregister: None,
                    early_clobber: false,
                }),
            };
            let constraint = if matches!(name.as_str(), "st0" | "st1") {
                Type::Class(crate::mir::ClassConstraint::new(
                    crate::x86::registers::CLS_VR128,
                ))
            } else {
                constraint
            };
            builder = builder.extra_result("return", constraint);
        }
        let built = self.build(builder)?;
        if let Some(probe) = crate::mir::pseudo_probe::call_probe(self.cx, call).cloned() {
            self.cx
                .properties_mut::<crate::mir::OperationProperties>(built.op)
                .unwrap()
                .set_call_probe(Some(probe));
        }
        if let Some(first) = first_store
            && !tail
            && area.is_none()
        {
            let operand = self.cx.operation(first).operands()[0];
            self.stack_argument_starts.push((built.op, operand));
        }
        let mut empties = built.empty.iter();
        for source in tail_copies {
            let copy = self.tail_call_register(block, source)?;
            self.cx
                .set_operand(*empties.next().expect("a tail target operand"), Some(copy));
        }
        if let Some(count) = vector_count {
            let constant = self.int_constant(&num_bigint::BigInt::from(count), 8)?;
            self.cx.set_operand(
                *empties.next().expect("the vector count operand"),
                Some(constant),
            );
        }
        if !tail {
            let frame = self.frame_setup();
            self.cx
                .set_operand(*empties.next().expect("the frame operand"), Some(frame));
        }
        let mut state = Selected::Value(built.state().expect("a call's state"));
        if let Some((load, _)) = memory_target {
            self.map_state(load, state);
        }
        if let Some((pointer, size, saved)) = area
            && !invoke
        {
            let Selected::Value(after) = state else {
                unreachable!()
            };
            state = Selected::Value(self.release_call_area(call, pointer, size, after, saved)?);
        }
        if let Some(slot) = result_slot
            && invoke
        {
            // Its normal destination loads it (`select_invoke`).
            self.invoke_result_slots.insert(call, slot);
            self.map_state(call, state);
            return Ok((state, None));
        }
        let mut loaded_parts = None;
        if let Some(slot) = result_slot {
            let Selected::Value(chain) = state else {
                unreachable!()
            };
            let (parts, after) = self.load_memory_result(&declared, slot, chain, block)?;
            state = Selected::Value(after);
            loaded_parts = Some(parts);
        }
        self.map_state(call, state);
        let mut value = None;
        if let Some(parts) = loaded_parts {
            let block = self.cx.operation(call).block.expect("a placed call");
            let limbs = self.from_abi_parts(&result, parts, block)?;
            self.aggregate_parts
                .insert(matchers::result_value(self.cx, call), limbs);
        } else if result_parts.is_some() {
            let returned: Vec<ValueId> = (0..convention.return_values.len())
                .map(|i| built.result(&format!("return{i}")))
                .collect();
            let block = self.cx.operation(call).block.expect("a placed call");
            let limbs = self.from_abi_parts(&result, returned, block)?;
            self.aggregate_parts
                .insert(matchers::result_value(self.cx, call), limbs);
        } else if result != LlvmType::Void {
            let returned = built.result("return");
            if !invoke {
                self.map_value(matchers::result_value(self.cx, call), returned);
            }
            value = Some(returned);
        } else if !convention.return_values.is_empty() {
            value = Some(built.result("return"));
        }
        Ok((state, value))
    }
}

/// The size of the stack arguments: where the first variadic one in memory would go.
/// What a variadic call may pass in registers besides its named arguments: the integer and
/// vector argument registers, and in AL the count of the vector ones. A musttail call forwarding
/// variadic arguments passes on what the function received in them.
pub(super) const VARIADIC_REGISTERS: [&str; 15] = [
    "rdi", "rsi", "rdx", "rcx", "r8", "r9", "xmm0", "xmm1", "xmm2", "xmm3", "xmm4", "xmm5", "xmm6",
    "xmm7", "rax",
];

pub(super) fn stack_end(convention: &crate::x86::abi::CallingConvention) -> i64 {
    let mut end = 0;
    for location in &convention.argument_locations {
        match location {
            Location::Block { offset, size, .. } => end = end.max(offset + size),
            Location::Stack(offset) => end = end.max(offset + 8),
            Location::Register(_) => {}
        }
    }
    (end + 7) & -8
}

impl Selector<'_> {
    /// Where an outgoing stack argument goes: its slot in the frame, or with a call `area` the
    /// pointer to it plus the offset. A frame slot needs the frame set up.
    /// The incoming argument slot a tail call stores a stack argument to, with the frame.
    fn incoming_destination(
        &mut self,
        offset: i64,
        size: i64,
        align: i64,
    ) -> (Address, Option<ValueId>) {
        let slot = self.incoming_slot(offset, size, align);
        let frame = self.frame_setup();
        (Address::constant(self.stack_address(slot, 0)), Some(frame))
    }

    /// Whether a tail call's stack argument is the caller's own incoming one at the same place,
    /// which needs no store or copy: a `byval` argument forwarded as such, or a scalar one.
    fn passed_in_place(
        &self,
        call: OperationId,
        number: Option<usize>,
        location: &Location,
    ) -> bool {
        let Some(number) = number else {
            return false;
        };
        if matches!(location, Location::Register(_)) {
            return false;
        }
        let argument = matchers::call_arguments(self.cx, call)[number];
        if crate::x86::abi::abi_parts(&matchers::value_type(self.cx, argument)).is_some() {
            return false;
        }
        self.stack_arguments.get(&argument) == Some(location)
    }

    /// Copy the memory of each `byval` argument a tail call does not pass on in place to a
    /// temporary in the frame, before anything overwrites the incoming arguments: the memory may
    /// be one of them, as when a call swaps two. By the argument's position.
    #[allow(clippy::too_many_arguments)] // the call's parts, as the caller has them
    fn tail_byval_sources(
        &mut self,
        call: OperationId,
        block: crate::ir::BlockId,
        state: &mut ValueId,
        arguments: &[ValueId],
        numbers: &[Option<usize>],
        types: &[LlvmType],
        convention: &crate::x86::abi::CallingConvention,
    ) -> Result<HashMap<usize, usize>> {
        let mut temporaries = HashMap::default();
        for (position, (location, ty)) in
            convention.argument_locations.iter().zip(types).enumerate()
        {
            let Location::Block { size, align, .. } = location else {
                continue;
            };
            if matches!(ty, LlvmType::X86Fp80 | LlvmType::Vector { .. })
                || self.passed_in_place(call, numbers[position], location)
            {
                continue;
            }
            let number = numbers[position].ok_or("a byval argument of parts")?;
            let source = matchers::call_arguments(self.cx, call)[number];
            if matchers::matches(self.cx, source, &[GenericOp::Alloca])
                || matchers::global_symbol(self.cx, source).is_some()
            {
                // An alloca or a global is no incoming argument: copied as is.
                continue;
            }
            let alignment = self.byval_source_alignment(call, number)?;
            let temporary = self.argument_slot(None, None);
            self.slots[temporary].size = *size as u64;
            self.slots[temporary].alignment = (*align as u64).min(16);
            *state = self
                .copy_byval(
                    block,
                    *state,
                    ByvalSource::Value(arguments[position]),
                    location,
                    None,
                    alignment,
                    Some(temporary),
                )?
                .0;
            temporaries.insert(position, temporary);
        }
        Ok(temporaries)
    }

    pub(super) fn outgoing_destination(
        &mut self,
        area: Option<ValueId>,
        offset: i64,
        size: u64,
        alignment: u64,
    ) -> Result<(Address, Option<ValueId>)> {
        if let Some(pointer) = area {
            let address = Address {
                constant: Some(ConstantAddress::offset(offset)),
                base: Some(Input::Now(pointer)),
                ..Address::default()
            };
            return Ok((address, None));
        }
        let slot = self.argument_slot(None, Some(offset));
        self.slots[slot].size = size;
        self.slots[slot].alignment = alignment;
        let frame = self.frame_setup();
        Ok((Address::constant(self.stack_address(slot, 0)), Some(frame)))
    }
}

/// The types a call passes its arguments as. An operand has its type but for an extended narrow
/// integer, which is 32 bits wide by then: that one has its parameter's type, as preserve_none
/// chooses registers by width.
fn call_argument_types(
    cx: &crate::mir::Context,
    call: OperationId,
    view: &matchers::CallView<'_>,
) -> Vec<LlvmType> {
    let mut types: Vec<LlvmType> = matchers::call_arguments(cx, call)
        .iter()
        .map(|&argument| matchers::value_type(cx, argument))
        .collect();
    if let Type::Llvm(text) = view.function_type
        && let LlvmType::Function { parameters, .. } = LlvmType::from_mir_text(text)
    {
        // A variadic call has more arguments than parameters.
        for (ty, parameter) in types.iter_mut().zip(parameters) {
            if matches!(parameter, LlvmType::Integer(..32)) && matches!(ty, LlvmType::Integer(_)) {
                *ty = parameter;
            }
        }
    }
    types
}

/// The calling convention selection decides from a call's types where the ABI plan has none
/// (Python `_call_convention` without a plan); with `tail` one that returns in RAX what a call
/// forwarding our sret pointer returns. `vector_bits` is the widest vector register the
/// convention passes in.
#[allow(clippy::too_many_arguments)] // Python's parameters, with the selector's context
pub(crate) fn decided_call_convention(
    cx: &crate::mir::Context,
    data: Option<&crate::llvm_ir::Module>,
    layout: &crate::llvm_ir::DataLayout,
    call: OperationId,
    view: &matchers::CallView<'_>,
    result: &LlvmType,
    tail: bool,
    vector_bits: u32,
) -> Result<crate::x86::abi::CallingConvention> {
    let types = call_argument_types(cx, call, view);
    let convention = view.calling_convention as u16;
    crate::x86::abi::convention_rules(convention, true)?;
    let variadic = match view.function_type {
        Type::Llvm(text) => matches!(
            LlvmType::from_mir_text(text),
            LlvmType::Function { variadic: true, .. }
        ),
        _ => false,
    };
    if variadic && convention == crate::x86::abi::PRESERVE_NONE {
        return Err("Unsupported variadic preserve_none function".into());
    }
    let mut byval = match matchers::called_function(cx, call) {
        Some(name) => {
            super::memory_arguments::declared_memory_arguments(data, layout, name, types.len())
                .unwrap_or_default()
                .0
        }
        None => Vec::new(),
    };
    // Python reads a parameter's `byval` from the call's attributes and the declared
    // function's together.
    byval.resize(types.len(), None);
    for (index, slot) in byval.iter_mut().enumerate() {
        if slot.is_none()
            && let Some(attributes) = view.argument_attributes.get(index)
        {
            *slot = super::memory_arguments::call_site_memory_argument(attributes, layout)?;
        }
        // The call's `align` comes first, then the declaration's, then the type's.
        if let Some((_, align)) = slot {
            *align = super::memory_arguments::byval_source_alignment(cx, data, layout, call, index)?
                .max(8) as i64;
        }
    }
    let call_sret = super::memory_arguments::call_sret_index(cx, data, call, view).is_some();
    crate::x86::abi::decide_calling_conv_full(
        result,
        &types,
        vector_bits,
        &byval,
        // What a tail call forwarding our sret pointer returns in RAX.
        tail && call_sret,
        super::memory_arguments::call_nest_index(cx, data, call, view)?,
        convention,
        true,
        variadic,
    )
    .map_err(|reason| format!("this call's calling convention is not planned yet [{reason}]"))
}

impl Selector<'_> {
    /// Serialize calls using the fixed outgoing argument area (Python
    /// `_order_outgoing_stack_arguments`).
    ///
    /// Even a call with no source-level effects reads that area. Its stores and the call are
    /// already a state chain; the next call's chain must start after it. Definition order
    /// respects calls used as arguments to other calls even when their memory states are
    /// independent.
    pub(super) fn order_outgoing_stack_arguments(&mut self) {
        if self.stack_argument_starts.len() < 2 {
            return;
        }
        let starts: HashMap<OperationId, crate::ir::OperandId> =
            self.stack_argument_starts.iter().copied().collect();
        let mut counts: Vec<(BlockId, usize)> = Vec::new();
        for &(call, _) in &self.stack_argument_starts {
            let block = self.cx.operation(call).block.expect("a placed call");
            match counts.iter_mut().find(|(b, _)| *b == block) {
                Some((_, count)) => *count += 1,
                None => counts.push((block, 1)),
            }
        }
        let blocks: Vec<BlockId> = counts
            .into_iter()
            .filter(|&(_, count)| count > 1)
            .map(|(block, _)| block)
            .collect();
        let mut order = crate::mir::definition_order::definition_order(self.cx, &blocks);
        for block in blocks {
            let operations = order.remove(&block).expect("a block's order");
            let mut completed: HashMap<ValueId, usize> = HashMap::default();
            let mut previous: Option<ValueId> = None;
            let mut calls = 0;
            for operation in operations {
                // A state inherits the latest call it already waits for, if any.
                let rank = self
                    .cx
                    .operation(operation)
                    .operands()
                    .iter()
                    .filter_map(|&o| self.cx.operand(o).value)
                    .map(|v| completed.get(&v).copied().unwrap_or(0))
                    .max()
                    .unwrap_or(0);
                if let Some(&incoming) = starts.get(&operation) {
                    let value = self.cx.operand(incoming).value.expect("a set state");
                    if let Some(previous) = previous
                        && completed.get(&value).copied().unwrap_or(0) < calls
                    {
                        let states = if crate::mir::state::is_arbitrary(self.cx, value) {
                            vec![previous]
                        } else {
                            vec![value, previous]
                        };
                        let joined = crate::mir::state::join_states(self.cx, block, &states, None);
                        self.cx.set_operand(incoming, Some(joined));
                    }
                    calls += 1;
                    let result = crate::mir::state::state_result(self.cx, operation);
                    previous = Some(result);
                    completed.insert(result, calls);
                } else if rank != 0 {
                    for &result in self.cx.operation(operation).results() {
                        if self.cx.value(result).ty == Type::State {
                            completed.insert(result, rank);
                        }
                    }
                }
            }
        }
    }
}
