use llparse::hash::HashMap;
use llparse::llvm_analysis::{lsr_fixups::FixupGroups, recurrence::LoopRecurrences};
use llparse::llvm_ir::InstructionId;
#[path = "recurrence.rs"]
pub(crate) mod recurrence_format;
pub fn rows(
    analysis: &LoopRecurrences<'_>,
    groups: &FixupGroups,
    labels: &HashMap<InstructionId, (usize, String)>,
) -> Vec<String> {
    let module = analysis.module();
    let mut rows = Vec::new();
    for (index, group) in groups.groups.iter().enumerate() {
        let base = group
            .expression
            .base
            .and_then(|v| module.name_str(v).unwrap())
            .unwrap_or("-");
        let access = group
            .access
            .as_ref()
            .map(|ty| {
                llparse::llvm_print::display_type(module, ty)
                    .unwrap()
                    .to_string()
            })
            .unwrap_or_else(|| "-".into());
        rows.push(format!(
            "group\t{index}\t{}\t{access}\t{}\t{}\t{}\t{base}\t{}\t{}",
            group.kind.as_str(),
            group.min_offset,
            group.max_offset,
            group.all_fixups_outside_loop,
            recurrence_format::linear(analysis.expressions(), module, &group.expression.start),
            recurrence_format::linear(analysis.expressions(), module, &group.expression.step)
        ));
        // One row per slot, as the fixture has them: a fixup stands for every slot of its user
        // that reads its operand.
        for fixup in group.fixups.iter().flat_map(|fixup| fixup.per_slot()) {
            let llparse::llvm_ir::ValueKind::Instruction(source) =
                module.value(fixup.operand).unwrap().kind
            else {
                unreachable!()
            };
            rows.push(format!(
                "fixup\t{index}\t{}\t{}\t{}\t{}\t{}\t{}",
                labels[&source].1,
                labels[&fixup.user].1,
                module.operand(fixup.slot).unwrap().index,
                fixup.post_increment,
                fixup.offset,
                fixup.fully_outside_loop
            ));
        }
    }
    rows
}
