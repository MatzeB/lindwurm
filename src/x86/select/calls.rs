//! Calls through registers (Python's `_isel_call`): direct, through a register and through memory,
//! with scalar arguments in registers and at most one scalar result.
//!
//! Stack arguments, aggregates, variadic functions, operand bundles, tail calls (and a return that
//! follows a call), invokes, x87 results, intrinsics and inline assembly are not selected yet.
use super::fold::Fold;
use super::{Result, Selected, Selector};
use crate::ir::{OperationId, ValueId};
use crate::isel::rewrite::matchers;
use crate::mir::{FixedRegister, GenericOp, LlvmType, Type};
use crate::x86::abi::Location;
use crate::x86::builder::{Address, Input, MachineBuilder};
use crate::x86::instructions::*;
use crate::x86::operands::{AddressTarget, ConstantAddress, Relocation};
use crate::x86::policy::ObjectFormat;
use crate::x86::registers::*;

impl Selector<'_> {
    /// What a call of the C convention may change: the caller-saved general registers, the flags
    /// and every vector register.
    fn call_clobbers(&self) -> RegisterUnits {
        let mut saved = RegisterUnits::EMPTY;
        for name in super::CALLEE_SAVED {
            saved.insert(&Register::by_text_name(name).expect("a callee-saved register").units());
        }
        let mut clobbers = CLS_GR64.info().units.without(&saved);
        clobbers.insert(&R_EFLAGS.units());
        clobbers.insert(&CLS_VR128X.info().units);
        clobbers
    }

    /// Whether the symbol is defined here, or otherwise local to the module (Python's
    /// `LLVMGlobalValue.dso_local`).
    fn symbol_dso_local(&self, name: &str) -> bool {
        super::address::defined_in_pool(self.source.constant_pool.as_deref(), name)
            || self
                .data
                .and_then(|data| data.named_global(name.as_bytes()).and_then(|g| data.global_value_is_dso_local(g).ok()))
                .unwrap_or(false)
    }

    /// Whether an ELF call to a preemptible function marked `nonlazybind` goes through the GOT.
    fn call_uses_got(&self, call: OperationId, name: &str) -> bool {
        if self.symbol_dso_local(name) || self.policy.object_format != ObjectFormat::Elf {
            return false;
        }
        if self.policy.rtlib_use_got && matchers::call_record(self.cx, call).is_some_and(|c| c.runtime_call) {
            return true;
        }
        let Some(data) = self.data else { return false };
        let Some(value) = data.named_global(name.as_bytes()) else { return false };
        let Ok(kind) = data.value(value).map(|v| v.kind.clone()) else { return false };
        let crate::llvm_ir::ValueKind::Function(function) = kind else { return false };
        data.function_attributes(function)
            .map(|attributes| attributes.iter().any(|a| a.kind().is_some_and(|k| k.to_string() == "nonlazybind")))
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
    pub(super) fn call(&mut self, call: OperationId, tail: bool) -> Result<(Selected, Option<ValueId>)> {
        if self.cx.opcode(call) != GenericOp::Call.id() {
            return Err("this kind of call is not selected yet".into());
        }
        let view = matchers::call_view(self.cx, call).ok_or("a call without its record")?;
        if !view.bundles.is_empty() {
            return Err("calls with operand bundles are not selected yet".into());
        }
        let Type::Llvm(text) = view.function_type else { return Err("a call without its function type".into()) };
        let LlvmType::Function { result, variadic, .. } = LlvmType::from_mir_text(text) else {
            return Err("a call without its function type".into());
        };
        if variadic {
            return Err("variadic calls are not selected yet".into());
        }
        let scalar_result = matches!(
            *result,
            LlvmType::Void | LlvmType::Integer(_) | LlvmType::Pointer { .. } | LlvmType::Float | LlvmType::Double
        );
        if !scalar_result {
            return Err("calls returning this type are not selected yet".into());
        }
        let plan = self
            .source
            .abi_plan
            .as_ref()
            .and_then(|plan| plan.calls.iter().find(|(op, _)| *op == call))
            .map(|(_, plan)| plan.clone())
            .ok_or("this call's calling convention is not planned yet")?;
        let convention = plan.convention;
        if convention.argument_locations.iter().any(|l| !matches!(l, Location::Register(_))) {
            return Err("stack arguments are not selected yet".into());
        }
        if convention.return_values.len() > 1 {
            return Err("calls returning several registers are not selected yet".into());
        }
        let operands = self.cx.operation(call).operands().to_vec();
        let target = matchers::operand_value(self.cx, operands[0]);
        let arguments: Vec<ValueId> = (0..convention.argument_locations.len())
            .map(|i| matchers::operand_value(self.cx, operands[i + 1]))
            .collect();
        let constraints = self
            .cx
            .operation(call)
            .properties::<crate::mir::OperationProperties>()
            .map(|p| p.operand_constraints.clone())
            .unwrap_or_default();
        let block = self.parent(call);
        let mut state_input = self.state_input(call);
        let global = matchers::global_symbol(self.cx, target).map(str::to_string);
        let mut memory_target = None;
        if global.is_none() {
            memory_target = self.match_load_address_operand(target, &Fold::default())?;
            if let Some((load, _)) = memory_target.as_ref() {
                match self.contract_load_state_public(*load, call) {
                    Some(contracted) => state_input = contracted,
                    None => memory_target = None,
                }
            }
        }
        let clobbers = self.call_clobbers();
        let mut builder;
        if let Some(name) = global.as_deref() {
            if self.call_uses_got(call, name) {
                let address = ConstantAddress {
                    offset: 0,
                    relocation: Relocation::GotPcRel,
                    target: AddressTarget::Symbol(name.to_string()),
                };
                builder = if tail {
                    MachineBuilder::new(TAILJMPm64, block)
                } else {
                    MachineBuilder::new(CALL64m, block).clobbers(clobbers)
                };
                builder = builder.state(Input::Later(state_input)).address("dst", Address::constant(address));
            } else {
                let relocation = if self.symbol_dso_local(name) { Relocation::RipRel } else { Relocation::Plt };
                let address = ConstantAddress { offset: 0, relocation, target: AddressTarget::Symbol(name.to_string()) };
                builder = if tail {
                    MachineBuilder::new(TAILJMPd64, block).symbol("dst", address)
                } else {
                    MachineBuilder::new(CALL64pcrel32, block).symbol("dst", address).clobbers(clobbers)
                };
                builder = builder.state(Input::Later(state_input));
            }
        } else if let Some((_, address)) = memory_target.as_ref() {
            builder = MachineBuilder::new(CALL64m, block).clobbers(clobbers).state(Input::Later(state_input));
            builder = self.with_address(builder, "dst", address, false)?;
        } else {
            builder = MachineBuilder::new(CALL64r, block)
                .clobbers(clobbers)
                .state(Input::Later(state_input))
                .reg("dst", Input::Later(target));
        }
        for (index, (argument, location)) in arguments.iter().zip(&convention.argument_locations).enumerate() {
            let Location::Register(name) = location else { unreachable!() };
            let register = Register::by_text_name(name).ok_or_else(|| format!("unknown register {name}"))?;
            let constraint = match constraints.get(index + 1) {
                Some(Some(Type::Register(fixed))) => Type::Register(*fixed),
                _ => Type::Register(FixedRegister { register, subregister: None }),
            };
            let input = if self.is_selected(*argument) { Input::Now(*argument) } else { Input::Later(*argument) };
            builder = builder.extra_operand(constraint, input);
        }
        // Calls need the aligned body stack even without explicit stack arguments.
        // (The frame setup is made after the call's state input, as Python does.)
        builder = builder.extra_operand(Type::State, Input::Empty);
        if let Some(name) = convention.return_values.first() {
            let register = Register::by_text_name(name).ok_or_else(|| format!("unknown register {name}"))?;
            let source_result = matchers::result_value(self.cx, call);
            let constraint = match &self.cx.value(source_result).ty {
                Type::Fixed(_, c) => Register::by_text_name(&c.register)
                    .map(|r| Type::Register(FixedRegister { register: r, subregister: None }))
                    .unwrap_or(Type::Register(FixedRegister { register, subregister: None })),
                _ => Type::Register(FixedRegister { register, subregister: None }),
            };
            builder = builder.extra_result("return", constraint);
        }
        let built = self.build(builder)?;
        let frame = self.frame_setup();
        self.cx.set_operand(built.empty[0], Some(frame));
        let state = Selected::Value(built.state().expect("a call's state"));
        if let Some((load, _)) = memory_target {
            self.map_state(load, state);
        }
        self.map_state(call, state);
        let mut value = None;
        if !matches!(*result, LlvmType::Void) {
            let returned = built.result("return");
            self.map_value(matchers::result_value(self.cx, call), returned);
            value = Some(returned);
        }
        Ok((state, value))
    }
}

#[allow(dead_code)]
fn unused(_: Address) {}
