//! Function setup shared by instruction selectors.
use crate::ir::{BlockId, ValueId};
use crate::mir::{BlockProperties, Context, MIFunction, Type};

/// Copy the metadata and make the entry and exit states, before adding ABI arguments.
pub(crate) fn isel_begin_function(
    cx: &mut Context,
    source: &MIFunction,
) -> (MIFunction, BlockId, BlockId, ValueId) {
    let mut function = MIFunction::new(cx, source.name.clone());
    function.attributes = source.attributes.clone();
    function.policy = source.policy.clone();
    function.section_prefix = source.section_prefix.clone();
    function.profile_counts = source.profile_counts;
    function.personality = source.personality.clone();
    function.block_addresses = source.block_addresses.clone();
    function.debug = source.debug.clone();
    for property in [
        crate::mir::FunctionProperty::Profiled,
        crate::mir::FunctionProperty::NeverEntered,
        crate::mir::FunctionProperty::HotEntry,
        crate::mir::FunctionProperty::Cold,
    ] {
        if source.properties.contains(&property) {
            function.properties.insert(property);
        }
    }
    function.constant_pool = source.constant_pool.clone();
    let region = function.body;
    let entry = cx.add_block(region, "entry", BlockProperties::default());
    let exit = cx.add_block(region, "exit", BlockProperties::default());
    let entry_state = cx.add_argument(entry, Type::State);
    cx.add_argument(exit, Type::State);
    (function, entry, exit, entry_state)
}
