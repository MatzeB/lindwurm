//! The jump-table dispatch (Python `_isel_switch.select_jump_table`): the table's base, the
//! 32-bit relative entry at the index, and a jump to their sum.

use super::{Result, Selected, Selector};
use crate::ir::{BlockId, OperandOwner, OperationId, ValueId};
use crate::isel::rewrite::matchers;
use crate::x86::builder::{Address, Input, MachineBuilder};
use crate::x86::instructions::*;
use crate::x86::operands::{AddressTarget, ConstantAddress, Relocation};

impl Selector<'_> {
    pub(super) fn select_jump_table(&mut self, dispatch: OperationId) -> Result<Selected> {
        let source = self
            .cx
            .operation(dispatch)
            .block
            .expect("a placed dispatch");
        let block = self.block(source);
        let entries = self
            .cx
            .block(source)
            .properties
            .jump_table
            .as_ref()
            .map(|table| table.entries.clone())
            .ok_or("a dispatch without its table")?;
        // Source and selected graphs stay independently mutable. The address names the table by
        // its key; the number it is written with is found from the block order when printing.
        self.cx.block_properties_mut(block).jump_table = Some(crate::mir::JumpTable {
            key: block.index(),
            entries,
        });
        let address = ConstantAddress {
            offset: 0,
            relocation: Relocation::RipRel,
            target: AddressTarget::JumpTable(block.index()),
        };
        let base = self
            .build(MachineBuilder::new(LEA64r, block).address("src", Address::constant(address)))?
            .result("dst");
        let index = matchers::data_inputs(self.cx, dispatch)[0];
        let index = self
            .select_value_now(index)?
            .ok_or("cannot select the dispatch index")?;
        let table_address = Address {
            base: Some(Input::Now(base)),
            index: Some(Input::Now(index)),
            scale: 2,
            ..Address::default()
        };
        let load = self.build(
            MachineBuilder::new(MOVSX64rm32, block)
                .state(Input::Empty)
                .address("src", table_address),
        )?;
        self.set_or_enqueue_block_end(load.empty[0], source)?;
        let state = load.state().expect("a load's state");
        let offset = load.result("dst");
        let target = self
            .build(
                MachineBuilder::new(ADD64rr, block)
                    .reg("src1", Input::Now(base))
                    .reg("src2", Input::Now(offset)),
            )?
            .result("dst");
        let probabilities = self
            .cx
            .operation(dispatch)
            .properties::<crate::mir::OperationProperties>()
            .and_then(|p| p.successor_probabilities.clone());
        let mut jump = MachineBuilder::new(JMP64r, block).reg("dst", Input::Now(target));
        if let Some(probabilities) = probabilities {
            jump = jump.probabilities(probabilities);
        }
        self.build(jump)?;
        for edge in self.cx.block(source).outgoing().to_vec() {
            let dest = self.cx.edge(edge).dest;
            let values: Vec<ValueId> = self.cx.edge(edge).operands()[1..]
                .iter()
                .map(|&o| matchers::operand_value(self.cx, o))
                .collect();
            self.jump_target_with(source, dest, None, state, &values)?;
        }
        Ok(Selected::Nothing)
    }

    /// An edge to the selected destination carrying `state` and `values`.
    pub(super) fn jump_target_with(
        &mut self,
        source_block: BlockId,
        source_dest: BlockId,
        from: Option<BlockId>,
        state: ValueId,
        values: &[ValueId],
    ) -> Result<()> {
        self.add_block_arguments(source_dest)?;
        let source = match from {
            Some(from) => from,
            None => self.block(source_block),
        };
        let dest = self.block(source_dest);
        let edge = self.cx.add_successor(source, dest, &[state]);
        for &value in values {
            let operand = self.cx.add_operand(OperandOwner::Edge(edge), None);
            if self.is_selected(value) {
                self.cx.set_operand(operand, Some(value));
            } else {
                self.set_or_enqueue(operand, value);
            }
        }
        Ok(())
    }
}
