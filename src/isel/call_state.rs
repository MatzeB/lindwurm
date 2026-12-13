//! Which calls take part in the state chain: one rule on their attributes, which the LLVM-to-MIR
//! transfer follows and the verifier checks (Python's `isel/call_state.py`).
//!
//! A call is ordered against other effects through the state it reads and writes unless its
//! attributes and its callee's say there is nothing to order. [`call_order`] sorts it into one of
//! three kinds:
//!
//! - `None`: an intrinsic that makes no code and is no boundary for memory, `llvm.assume` and the
//!   `llvm.dbg.*` ones, of void type; it takes no state.
//! - `Unordered`: `speculatable`, `willreturn`, `nounwind` and `memory(none)` (or `readnone`):
//!   nothing to order and safe to run anywhere. The transfer gives it the arbitrary state; it may
//!   also have none. `speculatable` matters: LLVM leaves target intrinsics such as
//!   `llvm.x86.sse2.pmovmskb.128` without it, as a call behind a check of the CPU's features must
//!   not move ahead of it. A call the compiler builds itself says what it is on its call site
//!   ([`unordered_attributes`]): an intrinsic it uses only where the function's features allow, or
//!   a runtime function that stands for a pure operation (`frem` as `fmod`).
//! - `Ordered`: anything else, including every call with operand bundles or an unknown callee,
//!   threads a real state.
//!
//! Lifetime markers emit no code but stay ordered: stack coloring may reuse storage across them.

/// The call-site attributes of a call the compiler builds that orders against nothing, which its
/// callee's declaration may not say (Python's `UNORDERED_ATTRIBUTES`).
pub fn unordered_attributes() -> crate::mir::DataValue {
    use crate::isel::calls::{Argument, PyAttribute, attributes_data};
    let flag = |name: &str| PyAttribute {
        name: name.to_string().into(),
        argument: Argument::None,
        is_string: false,
    };
    attributes_data(&[
        PyAttribute {
            name: "memory".to_string().into(),
            argument: Argument::Text("none".to_string().into()),
            is_string: false,
        },
        flag("nounwind"),
        flag("speculatable"),
        flag("willreturn"),
    ])
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum CallOrder {
    None,
    Unordered,
    Ordered,
}

/// The kind of a direct call of `callee` (None for an unknown one) with the call site's and the
/// callee's non-string function `attributes` together, as `(name, argument)` pairs.
pub fn call_order(
    callee: Option<&str>,
    attributes: &[(String, Option<String>)],
    bundles: bool,
    void: bool,
) -> CallOrder {
    let Some(callee) = callee else {
        return CallOrder::Ordered;
    };
    if bundles {
        return CallOrder::Ordered;
    }
    if void && (callee == "llvm.assume" || callee.starts_with("llvm.dbg.")) {
        return CallOrder::None;
    }
    let has = |name: &str, argument: Option<&str>| {
        attributes
            .iter()
            .any(|(n, a)| n == name && a.as_deref() == argument)
    };
    if has("speculatable", None)
        && has("willreturn", None)
        && has("nounwind", None)
        && (has("memory", Some("none")) || has("readnone", None))
    {
        return CallOrder::Unordered;
    }
    CallOrder::Ordered
}

/// `call_order()` of a generic call: its call site's attributes with its callee's, those LLVM gives
/// an intrinsic by its name, or those of the function its `g.global` callee names in the module's
/// `data`. Inline assembly and an unknown callee are ordered (Python's `generic_call_order`).
pub fn generic_call_order(
    context: &crate::mir::Context,
    data: Option<&crate::llvm_ir::Module>,
    call: crate::ir::OperationId,
) -> CallOrder {
    use crate::isel::rewrite::matchers;
    let (callee, attributes) = callee_attributes(context, data, call);
    let Some(view) = matchers::call_view(context, call) else {
        return CallOrder::Ordered;
    };
    let mut all = crate::isel::calls::call_attribute_pairs(context, call);
    all.extend(attributes);
    let void = context
        .operation(call)
        .results()
        .iter()
        .all(|&result| context.value(result).ty == crate::mir::Type::State);
    call_order(callee.as_deref(), &all, !view.bundles.is_empty(), void)
}

/// Whether `operation` is a generic call that its own attributes or its callee's declare `noreturn`.
pub fn is_noreturn_call(
    context: &crate::mir::Context,
    data: Option<&crate::llvm_ir::Module>,
    operation: crate::ir::OperationId,
) -> bool {
    crate::isel::rewrite::matchers::call_view(context, operation).is_some()
        && crate::isel::calls::call_attribute_pairs(context, operation)
            .iter()
            .chain(&callee_attributes(context, data, operation).1)
            .any(|(name, _)| name == "noreturn")
}

/// The name and the function attributes of the callee, as far as known.
fn callee_attributes(
    context: &crate::mir::Context,
    data: Option<&crate::llvm_ir::Module>,
    call: crate::ir::OperationId,
) -> (Option<String>, Vec<(String, Option<String>)>) {
    use crate::isel::rewrite::matchers;
    use crate::mir::generic::GenericProps;
    let mut callee: Option<String> = None;
    let mut attributes: Vec<(String, Option<String>)> = Vec::new();
    match matchers::generic(context, call) {
        GenericProps::BuiltinCall(record) => {
            callee = Some(record.callee_name.to_text());
            if let Some(table) = record
                .callee_name
                .to_str()
                .and_then(crate::llvm_analysis::python_intrinsics::lookup)
            {
                attributes.extend(
                    table
                        .iter()
                        .map(|&(name, argument)| (name.to_string(), argument.map(str::to_string))),
                );
            }
        }
        GenericProps::Call(_) => {
            if let Some(name) = matchers::direct_callee(context, call)
                && let Some(data) = data
                && let Some(function) = crate::isel::calls::declared_function(data, name)
            {
                callee = Some(name.to_text());
                attributes.extend(crate::isel::calls::function_attribute_pairs(data, function));
            }
        }
        _ => {}
    }
    (callee, attributes)
}

#[cfg(test)]
mod tests {
    use super::{CallOrder, call_order};

    fn pairs(names: &[(&str, Option<&str>)]) -> Vec<(String, Option<String>)> {
        names
            .iter()
            .map(|&(name, argument)| (name.to_string(), argument.map(str::to_string)))
            .collect()
    }

    const PURE: [(&str, Option<&str>); 3] = [
        ("memory", Some("none")),
        ("nounwind", None),
        ("willreturn", None),
    ];

    /// Python's `test_call_order`.
    #[test]
    fn calls_are_ordered_by_their_attributes() {
        let speculatable = pairs(&[PURE[0], PURE[1], PURE[2], ("speculatable", None)]);
        let pure = pairs(&PURE);
        let pmovmskb = "llvm.x86.sse2.pmovmskb.128";
        assert_eq!(
            call_order(Some("f"), &speculatable, false, false),
            CallOrder::Unordered
        );
        // Without `speculatable` it might move ahead of a check of its preconditions, as of the
        // CPU's features for a target intrinsic.
        assert_eq!(
            call_order(Some("f"), &pure, false, false),
            CallOrder::Ordered
        );
        assert_eq!(
            call_order(Some(pmovmskb), &pure, false, false),
            CallOrder::Ordered
        );
        // What a pass that builds the call itself says on its call site.
        assert_eq!(
            call_order(Some(pmovmskb), &speculatable, false, false),
            CallOrder::Unordered
        );
        assert_eq!(
            call_order(Some(pmovmskb), &speculatable, true, false),
            CallOrder::Ordered
        );
        assert_eq!(
            call_order(Some("llvm.assume"), &[], false, true),
            CallOrder::None
        );
        assert_eq!(
            call_order(Some("llvm.dbg.value"), &[], false, true),
            CallOrder::None
        );
        assert_eq!(
            call_order(None, &speculatable, false, false),
            CallOrder::Ordered
        );
    }

    /// Python's `test_intrinsics_by_their_attributes`: the attributes LLVM gives an intrinsic.
    #[test]
    fn intrinsics_are_ordered_by_the_attributes_llvm_gives_them() {
        let order = |name: &str, void: bool| {
            let table = crate::llvm_analysis::python_intrinsics::lookup(name).expect(name);
            let attributes: Vec<(String, Option<String>)> = table
                .iter()
                .map(|&(name, argument)| (name.to_string(), argument.map(str::to_string)))
                .collect();
            call_order(Some(name), &attributes, false, void)
        };
        assert_eq!(order("llvm.fma.f64", false), CallOrder::Unordered);
        assert_eq!(
            order("llvm.x86.sse2.pmovmskb.128", false),
            CallOrder::Ordered
        );
        // Lifetime markers make no code but order memory for stack coloring.
        assert_eq!(order("llvm.lifetime.start.p0", true), CallOrder::Ordered);
        assert_eq!(order("llvm.memcpy.p0.p0.i64", true), CallOrder::Ordered);
    }
}
