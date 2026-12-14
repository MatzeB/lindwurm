//! Select entry stack and return addresses using the x86-64 frame layout (Python
//! `x86/isel/_isel_frame_intrinsics.py`).

use super::{Result, Selected, Selector};
use crate::ir::{BlockId, OperationId, ValueId};
use crate::isel::rewrite::matchers;
use crate::x86::builder::{Address, Input, MachineBuilder};
use crate::x86::instructions::{MOV64rm, MOV64rr};
use crate::x86::operands::ConstantAddress;
use crate::x86::policy::FramePointerKind;

/// The intrinsics this module selects (Python `FRAME_INTRINSICS`).
pub const FRAME_INTRINSICS: [&str; 8] = [
    "llvm.addressofreturnaddress",
    "llvm.addressofreturnaddress.p0",
    "llvm.frameaddress",
    "llvm.frameaddress.p0",
    "llvm.returnaddress",
    "llvm.returnaddress.p0",
    "llvm.sponentry",
    "llvm.sponentry.p0",
];

impl Selector<'_> {
    /// A load of the pointer at `address`, from `base` where given, after `state`.
    fn read_pointer(
        &mut self,
        block: BlockId,
        state: Selected,
        address: ConstantAddress,
        base: Option<ValueId>,
    ) -> Result<(Selected, ValueId)> {
        let input = match state {
            Selected::Forward(source) => Input::Later(source),
            Selected::Value(value) => Input::Now(value),
            Selected::Nothing => return Err("a frame read without a state".into()),
        };
        let stack = matches!(
            address.relocation,
            crate::x86::operands::Relocation::StackAddress
        );
        let address = Address {
            constant: Some(address),
            base: base.map(Input::Now),
            ..Address::default()
        };
        let mut builder = MachineBuilder::new(MOV64rm, block)
            .state(input)
            .address("src", address);
        if stack {
            // Selection's direct stack accesses require the frame setup.
            let frame = self.frame_setup();
            builder = builder.frame_state(frame);
        }
        let built = self.build(builder)?;
        Ok((
            Selected::Value(built.state().expect("a load's state")),
            built.result("dst"),
        ))
    }

    /// RBP's value, which the function then keeps as its frame pointer.
    fn frame_pointer(&mut self, block: BlockId) -> Result<ValueId> {
        self.function
            .properties
            .insert(crate::mir::FunctionProperty::FrameAddressTaken);
        let entry = self.callee_saved("rbp").expect("rbp is kept").entry;
        self.register_move(block, MOV64rr, entry)
    }

    /// The state and address of a frame intrinsic call (Python `select_intrinsic`).
    pub(super) fn select_frame_intrinsic(
        &mut self,
        call: OperationId,
        name: &str,
    ) -> Result<(Selected, ValueId)> {
        let block = self.parent(call);
        let stem = name.strip_suffix(".p0").unwrap_or(name);
        let arguments = matchers::call_arguments(self.cx, call);
        let source_state = self.state_input(call);
        let mut state = self.state_ref_value(source_state)?;
        if matches!(stem, "llvm.addressofreturnaddress" | "llvm.sponentry") {
            if !arguments.is_empty() {
                return Err(format!("{stem} takes no arguments"));
            }
            // Incoming argument offsets are relative to the first stack argument, one word above
            // the hardware return slot.
            let slot = self.incoming_slot(-8, 8, 8);
            return Ok((state, self.stack_pointer(slot, 0)?));
        }
        let depth = if arguments.len() == 1 {
            matchers::int_constant(self.cx, arguments[0]).cloned()
        } else {
            None
        };
        let Some(depth) = depth.filter(|d| d.sign() != num_bigint::Sign::Minus) else {
            return Err(format!("{stem} requires a nonnegative constant level"));
        };
        let zero = depth == num_bigint::BigInt::from(0);
        if !zero && self.policy.frame_pointer_attribute != FramePointerKind::All {
            return Err(format!(
                "{stem} level {depth} requires \"frame-pointer\"=\"all\""
            ));
        }
        if stem == "llvm.returnaddress" && zero {
            let slot = self.incoming_slot(-8, 8, 8);
            let address = self.stack_address(slot, 0);
            return self.read_pointer(block, state, address, None);
        }
        let mut frame = self.frame_pointer(block)?;
        let mut remaining = depth;
        while remaining > num_bigint::BigInt::from(0) {
            (state, frame) =
                self.read_pointer(block, state, ConstantAddress::offset(0), Some(frame))?;
            remaining -= 1;
        }
        if stem == "llvm.returnaddress" {
            return self.read_pointer(block, state, ConstantAddress::offset(8), Some(frame));
        }
        Ok((state, frame))
    }
}
