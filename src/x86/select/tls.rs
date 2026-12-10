//! Thread-local operations of the x86 dialect (Python's `_isel_tls.py`). The address matcher
//! folds most of them into the memory operands that use them; what is left here is the value.
use super::{Result, Selected, Selector};
use crate::ir::{OperationId, ValueId};
use crate::isel::rewrite::matchers;
use crate::mir::x86_ops::X86Op;
use crate::mir::{DataValue, Type};
use crate::x86::builder::{Address, Input, MachineBuilder};
use crate::x86::instructions::*;
use crate::x86::operands::{AddressTarget, ConstantAddress, Relocation, Segment};
use crate::x86::registers::*;

impl Selector<'_> {
    fn tls_attribute(&self, operation: OperationId, key: &str) -> Option<DataValue> {
        let result = self.cx.operation(operation).results().first().copied()?;
        matchers::source(self.cx, result)?
            .attributes
            .get(key)
            .cloned()
    }

    fn tls_symbol(&self, operation: OperationId) -> Result<crate::bytes::ByteString> {
        match self.tls_attribute(operation, "symbol") {
            Some(DataValue::String(s)) => Ok(s),
            _ => Err("a thread-local operation without its symbol".into()),
        }
    }

    fn tls_model(&self, operation: OperationId) -> Option<String> {
        match self.tls_attribute(operation, "model") {
            Some(DataValue::Enum(name)) => Some(name),
            _ => None,
        }
    }

    /// A load of memory nobody writes while the function runs: it takes the ARBITRARY state, as
    /// a constant pool load, and is free to move.
    fn tls_load(&mut self, operation: OperationId, address: Address) -> Result<ValueId> {
        let block = self.parent(operation);
        let built = self.build(
            MachineBuilder::new(MOV64rm, block)
                .state(Input::Empty)
                .address("src", address),
        )?;
        let arbitrary = self.arbitrary_state();
        self.cx.set_operand(built.empty[0], Some(arbitrary));
        Ok(built.result("dst"))
    }

    fn tls_call(
        &mut self,
        operation: OperationId,
        opcode: Opcode,
        address: ConstantAddress,
        clobbers: RegisterUnits,
    ) -> Result<ValueId> {
        let block = self.parent(operation);
        let frame = self.frame_setup();
        let built = self.build(
            MachineBuilder::new(opcode, block)
                .clobbers(clobbers)
                .address("sym", Address::constant(address))
                .extra_operand(Type::State, Input::Now(frame)),
        )?;
        Ok(built.result("rax"))
    }

    pub(super) fn select_tls(&mut self, operation: OperationId, op: X86Op) -> Result<Selected> {
        let value = match op {
            X86Op::ThreadPointer => {
                // `movq %fs:0, %r`: the thread control block starts with its own address.
                let mut address = Address::constant(ConstantAddress::offset(0));
                address.segment = Some(Segment::Fs);
                self.tls_load(operation, address)?
            }
            X86Op::TlsOffset => {
                let symbol = self.tls_symbol(operation)?;
                let model = self.tls_model(operation).unwrap_or_default();
                if model == "g.tls.initial_exec" {
                    // The dynamic linker writes the offset into the GOT.
                    let address = ConstantAddress {
                        offset: 0,
                        relocation: Relocation::GotTpOff,
                        target: AddressTarget::Symbol(symbol),
                    };
                    self.tls_load(operation, Address::constant(address))?
                } else {
                    let relocation = if model == "g.tls.local_exec" {
                        Relocation::TpOff
                    } else {
                        Relocation::DtpOff
                    };
                    let address = ConstantAddress {
                        offset: 0,
                        relocation,
                        target: AddressTarget::Symbol(symbol),
                    };
                    let block = self.parent(operation);
                    self.build(MachineBuilder::new(MOV64ri32, block).symbol("src", address))?
                        .result("dst")
                }
            }
            X86Op::TlsAddress | X86Op::TlsModuleBase | X86Op::TlsDescriptor | X86Op::TlvAddress => {
                let symbol = self.tls_symbol(operation)?;
                let (opcode, relocation, clobbers) = match op {
                    X86Op::TlsAddress => (TLS_addr64, Relocation::TlsGd, self.call_clobbers()),
                    X86Op::TlsModuleBase => {
                        (TLS_base_addr64, Relocation::TlsLd, self.call_clobbers())
                    }
                    X86Op::TlsDescriptor => {
                        let mut units = RegisterUnits::EMPTY;
                        units.insert(&R_RAX.units());
                        units.insert(&R_EFLAGS.units());
                        (TLS_desc64, Relocation::TlsDesc, units)
                    }
                    _ => {
                        let mut units = RegisterUnits::EMPTY;
                        units.insert(&R_RAX.units());
                        units.insert(&R_RDI.units());
                        units.insert(&R_EFLAGS.units());
                        units.insert(&CLS_VR128X.info().units);
                        (TLSCall_64, Relocation::Tlvp, units)
                    }
                };
                let address = ConstantAddress {
                    offset: 0,
                    relocation,
                    target: AddressTarget::Symbol(symbol),
                };
                self.tls_call(operation, opcode, address, clobbers)?
            }
            other => return Err(format!("No x86 value rewrite for {}", other.spelling())),
        };
        Ok(Selected::Value(value))
    }

    /// A pointer plus a thread-local part that is a load, as llc writes these addresses:
    /// `addq x@GOTTPOFF(%rip), %r` for an initial exec offset nothing else reads, and
    /// `addq %fs:0, %r` for the thread pointer plus the offset a TLS descriptor call returns.
    pub(super) fn tls_add(&mut self, operation: OperationId) -> Result<Option<Selected>> {
        let inputs = matchers::data_inputs(self.cx, operation);
        let (base, offset) = (inputs[0], inputs[1]);
        let is_op = |this: &Self, value: ValueId, op: X86Op| {
            matchers::defining_op(this.cx, value).is_some_and(|d| this.cx.opcode(d) == op.id())
        };
        let block = self.parent(operation);
        if is_op(self, offset, X86Op::TlsOffset) {
            let offset_op = matchers::defining_op(self.cx, offset).expect("an offset");
            if self.tls_model(offset_op).as_deref() == Some("g.tls.initial_exec")
                && self.cx.value(offset).uses().len() == 1
            {
                let symbol = self.tls_symbol(offset_op)?;
                let address = ConstantAddress {
                    offset: 0,
                    relocation: Relocation::GotTpOff,
                    target: AddressTarget::Symbol(symbol),
                };
                return Ok(Some(Selected::Value(self.add_memory(
                    block,
                    base,
                    Address::constant(address),
                )?)));
            }
        }
        if is_op(self, base, X86Op::ThreadPointer)
            && matches!(
                self.tls_attribute(
                    matchers::defining_op(self.cx, base).expect("a pointer"),
                    "segment"
                ),
                Some(DataValue::Bool(true))
            )
            && is_op(self, offset, X86Op::TlsDescriptor)
        {
            let mut address = Address::constant(ConstantAddress::offset(0));
            address.segment = Some(Segment::Fs);
            return Ok(Some(Selected::Value(
                self.add_memory(block, offset, address)?,
            )));
        }
        Ok(None)
    }

    /// `addq` of memory nobody writes while the function runs to `register`.
    fn add_memory(
        &mut self,
        block: crate::ir::BlockId,
        register: ValueId,
        address: Address,
    ) -> Result<ValueId> {
        let built = self.build(
            MachineBuilder::new(ADD64rm, block)
                .state(Input::Empty)
                .reg("src1", self.input_of(register))
                .address("src2", address),
        )?;
        let arbitrary = self.arbitrary_state();
        self.cx.set_operand(built.empty[0], Some(arbitrary));
        Ok(built.result("dst"))
    }
}
